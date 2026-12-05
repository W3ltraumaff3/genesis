class_name GoodsWindow
extends UiWindow
## Goods window (I, ui.md §11d; owner: "where is my coal going, am I
## overdoing it somewhere?"): one row per good with stock, made and used a
## day, the balance and a status; a row opens where it comes from and goes
## to, workshops waiting for it, demand left unmet and one tip. Reads the
## goods record (SimFlows, synced) on hosts and clients alike.

## Productive hours a worker puts in a day, for estimates of buildings.
const WORK_HOURS := 8.0
const REASON_NAMES := {
	"sites": "Building sites", "returned": "Demolished or cancelled", "households": "Households",
	"homes": "Homes (level 4 and up)", "upgrades": "Home upgrades", "tenants": "Tenants",
	"wear": "Worn-out tools", "trader": "Trader", "towns": "Other towns", "festival": "Festivals",
	"gathered": "Gathered by hand", "miracles": "Miracles",
}
const REASON_ICONS := {
	"sites": "hammer", "returned": "chevrons", "households": "people", "homes": "house", "upgrades": "up",
	"tenants": "person", "wear": "tools", "trader": "wagon", "towns": "map", "festival": "star",
	"gathered": "person", "miracles": "sparkle",
}
## Status keys, most urgent first, and their colours.
const STATUS_ORDER: Array[String] = ["short", "low", "falling", "piling", "fine", "idle"]

var selected := ""
var _sig := ""
var _scroll: ScrollContainer
var _content: VBoxContainer
var _period: Label


func _ready() -> void:
	name = "Goods"
	_setup_window(tr("Goods and production"), UiIcons.icon("goods", 64), "I")
	_period = GameUiStyle.label("", "SmallMuted", true)
	body.add_child(_period)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content = GameUiStyle.vbox(6)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_content)
	body.add_child(_scroll)


func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(860.0, vp.x - 470.0)
	var top := float(GameUiStyle.HUD_HEIGHT) + 16.0
	return Rect2(vp.x - w - 16.0, top, w, vp.y - top - 90.0)


## Opens the window, with `good` picked when given.
func open_good(good: String = "") -> void:
	if not good.is_empty():
		selected = good
	_sig = ""
	open()


func pick(good: String) -> void:
	selected = "" if selected == good else good
	_sig = ""
	refresh()


func refresh() -> void:
	if not visible or ui == null or ui.world() == null:
		return
	var w := ui.world()
	var t := ui.town()
	var sig := "%d|%d|%s|%d" % [t.id if t != null else 0, w.tick / World.TICKS_PER_HOUR, selected, w.structures_revision]
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(_content)
	if t == null:
		_period.text = ""
		_content.add_child(GameUiStyle.label(tr("No town yet."), "Small", true))
		return
	var rep := report(w, t)
	var days := int(rep["days"])
	_period.text = tr("Today so far: the first full day is still running.") if days <= 0 \
		else (tr("Per day, the average of the last %d days. Click a good to see where it comes from and goes.") % days
			if days > 1 else tr("Per day, from yesterday. Click a good to see where it comes from and goes."))
	_content.add_child(_header())
	var chain_started := false
	for row: Dictionary in rep["rows"]:
		if bool(row["chain"]) and not chain_started:
			chain_started = true
			var cap := GameUiStyle.label(tr("Chain goods: they stay inside their workshops"), "SectionTitle")
			_content.add_child(cap)
		_content.add_child(_good_row(w, t, row))


# --- Analysis (pure: tests and the HUD tooltips use it) --------------------------

## Every good the town deals with: { days, rows: [ row ] }; a row is
## { good, chain, stock, made, used, net, status, status_text, sources,
##   uses, waits, missed, tip }. sources/uses: [{ why, label, icon, amount, share }].
static func report(w: World, town: Town) -> Dictionary:
	var sum := SimFlows.summary(town)
	var counts := type_counts(w, town)
	var rows: Array[Dictionary] = []
	for good in SimCatalog.GOODS + SimCatalog.CHAIN_GOODS:
		if _shown(w, town, good, sum, counts):
			rows.append(analyse(w, town, good, sum, counts))
	return {"days": int(sum["days"]), "rows": rows}


## One good's numbers, status and tip (see report()).
static func analyse(w: World, town: Town, good: String, sum: Dictionary = {}, counts: Dictionary = {}) -> Dictionary:
	if sum.is_empty():
		sum = SimFlows.summary(town)
	if counts.is_empty():
		counts = type_counts(w, town)
	var g: Dictionary = (sum["goods"] as Dictionary).get(good, {})
	var stock := SimTowns.stock(town, good)
	var made := float(g.get("made", 0.0))
	var used := float(g.get("used", 0.0))
	var net := float(g.get("net", 0.0))
	var row := {"good": good, "chain": SimCatalog.is_chain_good(good), "stock": stock, "made": made, "used": used,
		"net": net, "sources": _parts(g.get("in", {}), made, counts), "uses": _parts(g.get("out", {}), used, counts)}
	# Workshops that stood still without this good.
	var waits: Array[Dictionary] = []
	var waited_need := 0.0
	var wait_all: Dictionary = sum["wait"]
	var wait_types: Array = wait_all.keys()
	wait_types.sort()
	for type in wait_types:
		var h := float((wait_all[type] as Dictionary).get(good, 0.0))
		if h <= 0.0:
			continue
		var c: Dictionary = counts.get(type, {})
		var workers := maxi(1, int(c.get("staffed", 0)))
		var n := int(c.get("n", 0))
		waits.append({"type": str(type), "n": n, "hours": h / float(workers)})
		var b := SimCatalog.building(str(type))
		var key := SimPeople.production_key(b)
		var rate := SimCatalog.balf("production.%s.per_worker_hour" % key, 0.5) * SimProgress.prod_factor(w, town, str(b.get("produces", "")))
		waited_need += h * rate * float(int((SimCatalog.bal("production.%s.inputs" % key, {}) as Dictionary).get(good, 0)))
	waits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["hours"]) > float(b["hours"]))
	row["waits"] = waits
	var missed: Array[Dictionary] = []
	var missed_total := 0.0
	var m: Dictionary = g.get("missed", {})
	for why in m:
		missed.append({"why": str(why), "label": reason_name(str(why)), "amount": float(m[why])})
		missed_total += float(m[why])
	missed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["amount"]) > float(b["amount"]))
	row["missed"] = missed
	var short_by := maxf(0.0, -net) + missed_total + waited_need
	row["short_by"] = short_by
	# Status: short (waiting workshops or unmet demand, or empty while used),
	# low (runs out within 10 days), falling, piling up, fine, idle.
	var status := "fine"
	var text := tr_static("Balanced")
	if missed_total >= 0.5 or waited_need >= 0.5 or (stock <= 0 and used > 0.0):
		status = "short"
		text = tr_static("Short by about %s a day") % amount_text(maxf(1.0, short_by))
	elif net < -0.05 and float(stock) / -net < 10.0:
		status = "low"
		text = tr_static("Runs out in about %d days") % maxi(1, ceili(float(stock) / -net))
	elif net < -0.05:
		status = "falling"
		text = tr_static("Falling slowly")
	elif net > 0.5 and float(stock) > maxf(60.0, used * 10.0):
		status = "piling"
		text = tr_static("Piling up")
	elif made <= 0.0 and used <= 0.0:
		status = "idle"
		text = tr_static("Not made or used yet")
	elif net > 0.5:
		text = tr_static("Growing")
	row["status"] = status
	row["status_text"] = text
	row["tip"] = _tip(w, town, row, sum, counts)
	return row


## The one tip for a good: what holds it back and what would help.
static func _tip(w: World, town: Town, row: Dictionary, sum: Dictionary, counts: Dictionary) -> String:
	var good := str(row["good"])
	var gname := good_name(good).to_lower()
	var status := str(row["status"])
	var out: Array[String] = []
	if status == "piling":
		var users := users_of(town, good)
		var names: Array[String] = []
		for type in users.slice(0, 3):
			names.append(building_name(str(type)).to_lower())
		var surplus := amount_text(float(row["net"]))
		if bool(row["chain"]):
			if names.is_empty():
				return tr_static("You make %s a day more than you use. Fewer workers there would free hands for other jobs.") % surplus
			return tr_static("You make %s a day more than you use. Build something that uses it (%s), or put fewer workers on it.") % [surplus, ", ".join(names)]
		if names.is_empty():
			return tr_static("You make %s a day more than you use. Sell some to the trader or another town (K).") % surplus
		return tr_static("You make %s a day more than you use. Sell some (K) or build something that uses it: %s.") % [surplus, ", ".join(names)]
	if status not in ["short", "low"]:
		return ""
	var waits: Array = row["waits"]
	if not waits.is_empty():
		var top: Dictionary = waits[0]
		out.append(tr_static("%s waits about %s h a day for %s.") % [_counted(str(top["type"]), int(top["n"])),
			amount_text(float(top["hours"])), gname])
	var makers := makers_in_town(good, counts)
	if makers.is_empty():
		var best := best_maker(w, town, good)
		if best.is_empty():
			out.append(tr_static("Nothing here makes %s: buy it from the trader or another town (K).") % gname
				if not bool(row["chain"]) else tr_static("Nothing here makes %s yet.") % gname)
		else:
			out.append(tr_static("Nothing here makes %s yet: a %s makes about %s a day%s.") % [gname,
				building_name(str(best["type"])).to_lower(), amount_text(float(best["per_day"])), _inputs_text(best)])
		return " ".join(out)
	# Causes in the makers before building more of them.
	var open := 0
	var closed := 0
	var closed_why := ""
	for type in makers:
		var c: Dictionary = counts[type]
		open += maxi(0, int(c["slots"]) - int(c["staffed"]))
		closed += int(c["closed"])
		if closed_why.is_empty() and not str(c.get("closed_why", "")).is_empty():
			closed_why = str(c["closed_why"])
	if closed > 0:
		out.append(tr_static("%d of the buildings making it are closed: %s.") % [closed, tr_static(closed_why).to_lower()])
	if open > 0:
		out.append(tr_static("They have %d empty jobs: workers first.") % open)
	for type in makers:
		var inputs := _inputs_of(str(type))
		for inp in inputs:
			var wt := waited_for(sum, counts, str(type), str(inp))
			if wt >= 0.5:
				out.append(tr_static("%s waits about %s h a day for %s: fix that first.") % [_counted(str(type), int(counts[type]["n"])),
					amount_text(wt), good_name(str(inp)).to_lower()])
	if open <= 0 and closed <= 0:
		var best := best_maker(w, town, good)
		var need := float(row["short_by"]) if status == "short" else -float(row["net"])
		if not best.is_empty() and need >= 0.5:
			var k := maxi(1, ceili(need / maxf(0.1, float(best["per_day"]))))
			out.append(tr_static("About %d more %s would cover it (each makes about %s a day%s).") % [k,
				building_name(str(best["type"])).to_lower(), amount_text(float(best["per_day"])), _inputs_text(best)])
	return " ".join(out)


## Hours a day each worker of `type` waited for `good` (record averages).
static func waited_for(sum: Dictionary, counts: Dictionary, type: String, good: String) -> float:
	var h := float(((sum["wait"] as Dictionary).get(type, {}) as Dictionary).get(good, 0.0))
	if h <= 0.0:
		return 0.0
	var c: Dictionary = counts.get(type, {})
	return h / float(maxi(1, int(c.get("staffed", 0))))


## Finished workplaces of the town by type: { type: { n, slots, staffed, closed, closed_why } }.
static func type_counts(w: World, town: Town) -> Dictionary:
	var out := {}
	var tenants := SimTenants.compute_staffing(w, town)
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		var b := SimCatalog.building(s.type)
		var c: Dictionary = out.get(s.type, {"n": 0, "slots": 0, "staffed": 0, "closed": 0, "closed_why": ""})
		out[s.type] = c
		c["n"] = int(c["n"]) + 1
		c["slots"] = int(c["slots"]) + SimCatalog.job_slots(b)
		c["staffed"] = int(c["staffed"]) + SimTowns.workers_of(w, sid) + int(tenants.get(sid, 0))
		if SimCoins.structure_paused(w, s):
			c["closed"] = int(c["closed"]) + 1
			if str(c["closed_why"]).is_empty():
				c["closed_why"] = SimServices.closed_reason(w, s)
	return out


## Types in the town (counts) that make `good`.
static func makers_in_town(good: String, counts: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var types: Array = counts.keys()
	types.sort()
	for type in types:
		if str(SimCatalog.building(str(type)).get("produces", "")) == good:
			out.append(str(type))
	return out


## Buildings the town may build that use `good` as a recipe input.
static func users_of(town: Town, good: String) -> Array[String]:
	var out: Array[String] = []
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		if str(b.get("produces", "")).is_empty() or not SimProgress.is_unlocked(town, b):
			continue
		if _inputs_of(id).has(good):
			out.append(id)
	return out


## The unlocked building making most of `good` per building:
## { type, per_day, inputs: { good: per day } }, or {} when none is unlocked.
static func best_maker(w: World, town: Town, good: String) -> Dictionary:
	var best := {}
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		if str(b.get("produces", "")) != good or SimCatalog.is_landmark(b) or SimCatalog.is_coming_later(b) \
				or not SimProgress.is_unlocked(town, b):
			continue
		var per := per_day(w, town, id)
		if best.is_empty() or per > float(best["per_day"]):
			var ins := {}
			var inputs := _inputs_of(id)
			for g in inputs:
				ins[g] = per * float(int(inputs[g]))
			best = {"type": id, "per_day": per, "inputs": ins}
	return best


## About how much one fully staffed building of `type` makes a day.
static func per_day(w: World, town: Town, type: String) -> float:
	var b := SimCatalog.building(type)
	var key := SimPeople.production_key(b)
	return SimCatalog.balf("production.%s.per_worker_hour" % key, 0.5) * SimProgress.prod_factor(w, town, str(b.get("produces", ""))) \
		* float(SimCatalog.job_slots(b)) * WORK_HOURS


static func _inputs_of(type: String) -> Dictionary:
	return SimCatalog.bal("production.%s.inputs" % SimPeople.production_key(SimCatalog.building(type)), {})


static func _inputs_text(best: Dictionary) -> String:
	var ins: Dictionary = best.get("inputs", {})
	if ins.is_empty():
		return ""
	var parts: Array[String] = []
	for g in ins:
		parts.append("%s %s" % [amount_text(float(ins[g])), good_name(str(g)).to_lower()])
	return tr_static(" from %s") % tr_static(" and ").join(parts)


## Sources or uses of a good, biggest first.
static func _parts(d: Dictionary, total: float, counts: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for why in d:
		var v := float(d[why])
		if v < 0.05:
			continue
		var key := str(why)
		var label := reason_name(key)
		var icon := str(REASON_ICONS.get(key, "info"))
		if key.begins_with("make:") or key.begins_with("use:"):
			var type := key.get_slice(":", 1)
			icon = type
			label = _counted(type, int((counts.get(type, {}) as Dictionary).get("n", 0)))
			if key.begins_with("use:"):
				var makes := str(SimCatalog.building(type).get("produces", ""))
				if not makes.is_empty():
					label += " · " + tr_static("makes %s") % good_name(makes).to_lower()
		out.append({"why": key, "label": label, "icon": icon, "amount": v, "share": v / maxf(0.001, total)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["amount"]) > float(b["amount"]) or (float(a["amount"]) == float(b["amount"]) and str(a["why"]) < str(b["why"])))
	return out


static func _shown(w: World, town: Town, good: String, sum: Dictionary, counts: Dictionary) -> bool:
	if good in ["food", "wood", "stone", "tools"]:
		return true
	if SimTowns.stock(town, good) > 0 or (sum["goods"] as Dictionary).has(good):
		return true
	for type in counts:
		var b := SimCatalog.building(str(type))
		if str(b.get("produces", "")) == good or _inputs_of(str(type)).has(good):
			return true
	var from := {"goods": Town.Tier.MARKET_TOWN, "bricks": Town.Tier.TOWN, "steel": Town.Tier.INDUSTRIAL_CITY,
		"concrete": Town.Tier.METROPOLIS}
	return from.has(good) and town.tier >= int(from[good]) and w != null


static func reason_name(why: String) -> String:
	if why.begins_with("make:") or why.begins_with("use:"):
		return building_name(why.get_slice(":", 1))
	return tr_static(str(REASON_NAMES.get(why, why.capitalize())))


static func building_name(type: String) -> String:
	return tr_static(str(SimCatalog.building(type).get("name", type.capitalize())))


static func good_name(good: String) -> String:
	return tr_static(str(GameUiData.GOOD_NAMES.get(good, good.capitalize())))


## "Steel mill" or "Steel mill (3)".
static func _counted(type: String, n: int) -> String:
	return building_name(type) if n <= 1 else "%s (%d)" % [building_name(type), n]


## 0.4 -> "0.4", 12.6 -> "13".
static func amount_text(v: float) -> String:
	var a := absf(v)
	if a < 0.05:
		return "0"
	if a < 9.95:
		var s := "%.1f" % a
		return s.trim_suffix(".0")
	return str(roundi(a))


static func signed_text(v: float) -> String:
	if absf(v) < 0.05:
		return "±0"
	return ("+" if v > 0.0 else "−") + amount_text(v)


static func status_color(status: String) -> Color:
	match status:
		"short":
			return GameUiStyle.BERRY
		"low":
			return GameUiStyle.AMBER
		"falling":
			return GameUiStyle.GOLD_DEEP
		"piling":
			return GameUiStyle.SKY
		"idle":
			return GameUiStyle.INK_FAINT
	return GameUiStyle.LEAF


static func tr_static(s: String) -> String:
	return TranslationServer.translate(s)


# --- Drawing --------------------------------------------------------------------

const COL_NAME := 190.0
const COL_NUM := 92.0


func _header() -> Control:
	var h := GameUiStyle.hbox(8)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(28, 0)
	h.add_child(pad)
	h.add_child(_cell(tr("Good"), "SmallMuted", COL_NAME, HORIZONTAL_ALIGNMENT_LEFT))
	for t in [tr("In stock"), tr("Made"), tr("Used"), tr("Balance")]:
		h.add_child(_cell(t, "SmallMuted", COL_NUM, HORIZONTAL_ALIGNMENT_RIGHT))
	var st := _cell(tr("Status"), "SmallMuted", 0.0, HORIZONTAL_ALIGNMENT_LEFT)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(st)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_child(h)
	return m


func _cell(text: String, variation: String, width: float, align: HorizontalAlignment) -> Label:
	var l := GameUiStyle.label(text, variation)
	l.custom_minimum_size = Vector2(width, 0)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _good_row(w: World, t: Town, row: Dictionary) -> Control:
	var good := str(row["good"])
	var open := good == selected
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	p.name = "Good_" + good
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = tr("Click to see where %s comes from and goes") % good_name(good).to_lower() if not open else ""
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
				and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			pick(good))
	var color := status_color(str(row["status"]))
	if open:
		p.add_theme_stylebox_override("panel", GameUiStyle.flat(Color(GameUiStyle.PARCHMENT_LIGHT, 0.85), Color(color, 0.7), 2, 10,
			Vector4(14, 10, 14, 12)))
	var v := GameUiStyle.vbox(8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := GameUiStyle.hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := TextureRect.new()
	ic.texture = UiIcons.icon(good, 64)
	ic.custom_minimum_size = Vector2(28, 28)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(ic)
	h.add_child(_cell(good_name(good), "Value", COL_NAME, HORIZONTAL_ALIGNMENT_LEFT))
	h.add_child(_cell(str(int(row["stock"])), "Value", COL_NUM, HORIZONTAL_ALIGNMENT_RIGHT))
	var made := _cell("+" + amount_text(float(row["made"])) if float(row["made"]) >= 0.05 else "–", "Small", COL_NUM, HORIZONTAL_ALIGNMENT_RIGHT)
	made.add_theme_color_override("font_color", GameUiStyle.LEAF)
	h.add_child(made)
	var used := _cell("−" + amount_text(float(row["used"])) if float(row["used"]) >= 0.05 else "–", "Small", COL_NUM, HORIZONTAL_ALIGNMENT_RIGHT)
	used.add_theme_color_override("font_color", GameUiStyle.BERRY)
	h.add_child(used)
	var net := float(row["net"])
	var bal := _cell(signed_text(net), "Value", COL_NUM, HORIZONTAL_ALIGNMENT_RIGHT)
	bal.add_theme_color_override("font_color", GameUiStyle.LEAF if net > 0.05 else (GameUiStyle.BERRY if net < -0.05 else GameUiStyle.INK_SOFT))
	h.add_child(bal)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(6, 0)
	h.add_child(gap)
	h.add_child(_status_pill(str(row["status_text"]), color))
	v.add_child(h)
	if open:
		v.add_child(_detail(w, t, row))
	p.add_child(v)
	return p


func _status_pill(text: String, color: Color) -> Control:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", GameUiStyle.flat(Color(color, 0.14), Color(color, 0.55), 1, 9, Vector4(10, 2, 10, 2)))
	pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := GameUiStyle.label(text, "Small")
	l.add_theme_color_override("font_color", color.darkened(0.15))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(l)
	var wrap := HBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(pill)
	return wrap


func _detail(_w: World, _t: Town, row: Dictionary) -> Control:
	var d := GameUiStyle.vbox(10)
	d.name = "Detail"
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cols := GameUiStyle.hbox(18)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cols.add_child(_flow_list(tr("Comes from"), row["sources"], GameUiStyle.LEAF, "+",
		tr("Nothing came in.")))
	cols.add_child(_flow_list(tr("Goes to"), row["uses"], GameUiStyle.BERRY, "−",
		tr("Nothing went out.")))
	d.add_child(cols)
	var notes: Array[String] = []
	for wt: Dictionary in row["waits"]:
		notes.append(tr("%s waits about %s h a day for it") % [_counted(str(wt["type"]), int(wt["n"])), amount_text(float(wt["hours"]))])
	for ms: Dictionary in row["missed"]:
		notes.append(tr("%s wanted %s more a day than there was") % [str(ms["label"]), amount_text(float(ms["amount"]))])
	for n in notes:
		var l := GameUiStyle.label("• " + n, "Small", true)
		l.add_theme_color_override("font_color", GameUiStyle.BERRY)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d.add_child(l)
	var tip := str(row["tip"])
	if not tip.is_empty():
		var box := PanelContainer.new()
		box.name = "Tip"
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_stylebox_override("panel", GameUiStyle.flat(Color(GameUiStyle.GOLD, 0.13), Color(GameUiStyle.GOLD_DEEP, 0.45), 1, 8,
			Vector4(12, 8, 12, 8)))
		var th := GameUiStyle.hbox(10)
		th.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := TextureRect.new()
		ic.texture = UiIcons.glyph("info", 48)
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		th.add_child(ic)
		var tl := GameUiStyle.label(tip, "Small", true)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		th.add_child(tl)
		box.add_child(th)
		d.add_child(box)
	return d


func _flow_list(title: String, parts: Array, color: Color, prefix: String, empty_text: String) -> Control:
	var v := GameUiStyle.vbox(5)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap := GameUiStyle.label(title, "SectionTitle")
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cap)
	if parts.is_empty():
		var l := GameUiStyle.label(empty_text, "SmallMuted", true)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
		return v
	for part: Dictionary in parts:
		var h := GameUiStyle.hbox(8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon_name := str(part["icon"])
		var ic := TextureRect.new()
		ic.texture = UiIcons.icon(icon_name, 48) if SimCatalog.has_building(icon_name) else UiIcons.glyph(icon_name, 48)
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(ic)
		var right := GameUiStyle.vbox(1)
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var top := GameUiStyle.hbox(6)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_l := GameUiStyle.label(str(part["label"]), "Small")
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_l.tooltip_text = str(part["label"])
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		top.add_child(name_l)
		var amt := GameUiStyle.label(prefix + amount_text(float(part["amount"])), "Small")
		amt.add_theme_color_override("font_color", color.darkened(0.1))
		amt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(amt)
		right.add_child(top)
		var bar := GameUiStyle.need_bar(clampf(float(part["share"]), 0.0, 1.0) * 100.0, 6, color)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(bar)
		h.add_child(right)
		v.add_child(h)
	return v
