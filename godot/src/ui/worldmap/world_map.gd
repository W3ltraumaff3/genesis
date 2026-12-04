class_name WorldMapWindow
extends UiWindow
## World map (M): the region from above with towns and their land, roads,
## trade flows between towns (ECON: `World.trade_routes`) and each god's
## believers (devotion of the residents). Click a town to switch to it, or
## anywhere to move the camera there. Co-op (ui.md §11c): deposit markers per
## site and in the wild (rich bigger), a free site's deposits in its label,
## tooltip and the founding dialogs, the valley stage and a Trade button.

var _canvas: Control
var _side: VBoxContainer
var _tex: ImageTexture
var _tex_key := ""
var _t := 0.0
var _hover_town := 0
var _hover_site := -1


func _ready() -> void:
	name = "WorldMap"
	modal = true
	_setup_window(tr("World map"), UiIcons.glyph("map", 64), "M")
	var h := GameUiStyle.hbox(14)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(h)
	var frame := PanelContainer.new()
	frame.theme_type_variation = "GameInset"
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_input_map)
	frame.add_child(_canvas)
	h.add_child(frame)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(300, 0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side = GameUiStyle.vbox(10)
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_side)
	h.add_child(sc)


func _panel_rect(vp: Vector2) -> Rect2:
	var hgt := vp.y - 140.0
	var w := minf(hgt + 360.0, vp.x - 120.0)
	return Rect2((vp.x - w) * 0.5, 74.0, w, hgt)


func _process(delta: float) -> void:
	if visible:
		_t += delta
		_canvas.queue_redraw()


func refresh() -> void:
	if not visible or ui == null:
		return
	var w := ui.world()
	if w == null:
		return
	var key := "%d|%d|%d" % [w.seed, w.terrain_revision, w.size]
	if key != _tex_key:
		_tex_key = key
		_tex = ImageTexture.create_from_image(terrain_image(w))
	_fill_side(w)
	_canvas.queue_redraw()


## Shaded terrain picture, one pixel per tile.
static func terrain_image(w: World) -> Image:
	var n := w.size
	var data := PackedByteArray()
	data.resize(n * n * 3)
	var cols := {
		World.Ground.GRASS: Color("#8fae5a"), World.Ground.MEADOW: Color("#a8bf68"), World.Ground.DIRT: Color("#a89062"),
		World.Ground.ROCK: Color("#9a948a"), World.Ground.SAND: Color("#d8c690"), World.Ground.WATER: Color("#4f8fc4"),
		World.Ground.FIELD: Color("#d8b860"), World.Ground.FOREST_FLOOR: Color("#5f7f3a"), World.Ground.ROAD_DIRT: Color("#8a6a42"),
		World.Ground.ROAD_PAVED: Color("#b0a690"),
	}
	var trees := w.tree_mask()
	var light := Vector2(-1, -1).normalized()
	for y in n:
		for x in n:
			var i := y * n + x
			var g := int(w.ground[i])
			var c: Color = cols.get(g, Color("#8fae5a"))
			if g != World.Ground.WATER:
				var h := w.height[i]
				var dx := w.height_at(x + 1, y) - w.height_at(x - 1, y)
				var dy := w.height_at(x, y + 1) - w.height_at(x, y - 1)
				var shade := clampf(1.0 + (dx * light.x + dy * light.y) * 0.18, 0.6, 1.3)
				c = c.lerp(Color("#e8e0d0"), clampf((h - 22.0) / 30.0, 0.0, 0.5))
				c = Color(c.r * shade, c.g * shade, c.b * shade)
				if trees[i] != 0:
					c = c.lerp(Color("#3f5f2a"), 0.55)
			else:
				var depth := clampf((w.water_surface[i] - w.height[i]) / 3.0, 0.0, 1.0) if w.water_surface.size() == n * n else 0.5
				c = c.lerp(Color("#2f5f8c"), depth * 0.6)
			data[i * 3] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			data[i * 3 + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			data[i * 3 + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
	return Image.create_from_data(n, n, false, Image.FORMAT_RGB8, data)


func _map_rect() -> Rect2:
	var s := minf(_canvas.size.x, _canvas.size.y) - 16.0
	return Rect2((_canvas.size - Vector2(s, s)) * 0.5, Vector2(s, s))


func _to_map(w: World, tile: Vector2) -> Vector2:
	var r := _map_rect()
	return r.position + tile / float(w.size) * r.size.x


func _to_tile(w: World, p: Vector2) -> Vector2:
	var r := _map_rect()
	return (p - r.position) / r.size.x * float(w.size)


## Believers per god in a town: {player id: people}.
static func believers(w: World, town_id: int) -> Dictionary:
	var out: Dictionary = {}
	for pid in SimTowns.residents(w, town_id):
		var dev := GameUiData.devotion(w.people[pid])
		var top := -1
		var best := 0.0
		for god in dev:
			if float(dev[god]) > best:
				best = float(dev[god])
				top = int(god)
		if top >= 0:
			out[top] = int(out.get(top, 0)) + 1
	return out


## Trade routes from ECON: [{from, to, good, amount}].
static func trade_routes(w: World) -> Array:
	for name in ["caravans", "trade_routes", "trades", "trade"]:
		var v: Variant = GameUiData.field(w, name)
		if v is Array:
			return v
	return []


func _draw_map() -> void:
	var w := ui.world() if ui != null else null
	if w == null or _tex == null:
		return
	var r := _map_rect()
	_canvas.draw_rect(r.grow(6), Color(0.3, 0.2, 0.1, 0.35))
	_canvas.draw_texture_rect(_tex, r, false)
	var k := r.size.x / float(w.size)
	# Territories.
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var col := ui.player_color(t.founder_player) if t.founder_player != 0 else GameUiStyle.CREAM
		var c := _to_map(w, Vector2(t.center) + Vector2(0.5, 0.5))
		_canvas.draw_circle(c, float(t.radius) * k, Color(col, 0.12))
		_canvas.draw_arc(c, float(t.radius) * k, 0, TAU, 64, Color(col, 0.85), 2.0, true)
	_draw_deposits(w)
	# Free town sites (none once a world made for N players has its N towns: §11a).
	var spots_full := SimSetup.town_spots_full(w)
	for site in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(site["id"]):
				taken = true
		var kept := w.reserved_sites.has(int(site["id"]))
		if not taken and (kept or not spots_full):
			var c := _to_map(w, Vector2(site["tile"]) + Vector2(0.5, 0.5))
			_canvas.draw_arc(c, 7.0, 0, TAU, 20, Color(GameUiStyle.CREAM, 0.7), 1.5, true)
			var can_found := (GameUi.has_command("send_founders") and SimTrade.daughter_towns()) or (GameUi.has_command("found_town") and own_town(w) == 0)
			var label := tr("free site · click to found a town") if can_found else tr("free site")
			if kept:
				# Kept for a player still to come (simulation.md §11a): its land is shown, nobody may build there.
				_canvas.draw_arc(c, float(int(site["radius"])) * k, 0, TAU, 48, Color(GameUiStyle.CREAM, 0.35), 1.5, true)
				label = tr("kept for a player who has not arrived yet")
			_canvas.draw_string_outline(GameUiStyle.font("sans"), c + Vector2(10, 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0.1, 0.05, 0.0, 0.6))
			_canvas.draw_string(GameUiStyle.font("sans"), c + Vector2(10, 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(GameUiStyle.CREAM, 0.9))
			if not kept and int(site["id"]) == _hover_site:
				var dep := site_text(w, int(site["id"]))
				_canvas.draw_string_outline(GameUiStyle.font("sans"), c + Vector2(10, 21), dep, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0.1, 0.05, 0.0, 0.6))
				_canvas.draw_string(GameUiStyle.font("sans"), c + Vector2(10, 21), dep, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(GameUiStyle.CREAM_SOFT, 0.95))
	# Trade flows.
	var routes := trade_routes(w)
	for rt in routes:
		if not (rt is Dictionary):
			continue
		var a: Town = w.towns.get(int(rt.get("from", 0)))
		var b: Town = w.towns.get(int(rt.get("to", 0)))
		if a == null or b == null:
			continue
		var pa := _to_map(w, Vector2(a.center))
		var pb := _to_map(w, Vector2(b.center))
		_canvas.draw_line(pa, pb, Color(GameUiStyle.GOLD, 0.7), 3.0, true)
		var f := fmod(_t * 0.25, 1.0)
		for i in 4:
			var q := fmod(f + float(i) * 0.25, 1.0)
			_canvas.draw_circle(pa.lerp(pb, q), 3.5, GameUiStyle.GOLD_BRIGHT)
		var mid := pa.lerp(pb, 0.5)
		_canvas.draw_string(GameUiStyle.font("sans_bold"), mid + Vector2(6, -6), "%d %s" % [int(rt.get("amount", 0)), tr(str(rt.get("good", "")))],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GameUiStyle.CREAM)
	# Camera view.
	var rig := ui.camera_rig()
	if rig != null and "target" in rig:
		var tg: Vector3 = rig.get("target")
		var c := _to_map(w, Vector2(tg.x, tg.z) / World.TILE_SIZE)
		var dist := float(rig.get("distance")) if "distance" in rig else 60.0
		var half := dist / World.TILE_SIZE * 0.6 * k
		_canvas.draw_rect(Rect2(c - Vector2(half, half * 0.7), Vector2(half * 2.0, half * 1.4)), Color(1, 1, 1, 0.8), false, 1.5)
	# Towns.
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var c := _to_map(w, Vector2(t.center) + Vector2(0.5, 0.5))
		var col := ui.player_color(t.founder_player) if t.founder_player != 0 else GameUiStyle.GOLD
		var mine: bool = tid == ui.town_id
		var rad := 9.0 + float(t.tier) * 2.0
		_canvas.draw_circle(c, rad + 3.0, Color(0.1, 0.05, 0.0, 0.6))
		_canvas.draw_circle(c, rad, col)
		if mine or tid == _hover_town:
			_canvas.draw_arc(c, rad + 6.0, 0, TAU, 32, GameUiStyle.GOLD_BRIGHT, 2.5, true)
		var crown := UiIcons.glyph("crown", 32)
		_canvas.draw_texture_rect(crown, Rect2(c - Vector2(8, 8), Vector2(16, 16)), false)
		var font := GameUiStyle.font("display")
		var label := "%s" % t.name
		var lp := c + Vector2(rad + 8, -2)
		_canvas.draw_string_outline(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color(0.1, 0.05, 0.0, 0.75))
		_canvas.draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, GameUiStyle.CREAM)
		var sub := "%s · %d" % [GameUiData.tier_name(t.tier), t.population]
		_canvas.draw_string_outline(GameUiStyle.font("sans_bold"), lp + Vector2(0, 18), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0.1, 0.05, 0.0, 0.75))
		_canvas.draw_string(GameUiStyle.font("sans_bold"), lp + Vector2(0, 18), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, GameUiStyle.CREAM_SOFT)
		# Believers: a small bar split by god colour.
		var bel := believers(w, tid)
		var total := 0
		for g in bel:
			total += int(bel[g])
		if total > 0:
			var x := lp.x
			var bw := 90.0
			for g in World.sorted_ids(bel):
				var part := bw * float(bel[g]) / float(total)
				_canvas.draw_rect(Rect2(Vector2(x, lp.y + 26), Vector2(part, 6)), ui.player_color(int(g)) if int(g) != 0 else GameUiStyle.GOLD)
				x += part


## Deposit markers: a coloured dot per patch (rich bigger), on town sites
## and in the wild.
func _draw_deposits(w: World) -> void:
	for d in w.deposits:
		var c := _to_map(w, Vector2(d["tile"] as Vector2i) + Vector2(0.5, 0.5))
		var rad := 4.5 if int(d["grade"]) >= 2 else 2.8
		_canvas.draw_circle(c, rad + 1.2, Color(0.1, 0.05, 0.0, 0.7))
		_canvas.draw_circle(c, rad, OverlayGrids.deposit_color(str(d["kind"])))


## A site's deposits in words: "Rich: clay, iron ore · Poor: sand · None: ...".
static func site_text(w: World, site_id: int) -> String:
	return OverlayGrids.deposit_text(SimDeposits.of_site(w, site_id))


## Tooltip of a free site: what founding there means and its deposits.
static func site_tooltip(w: World, site_id: int) -> String:
	return GameUiData.t("Free site") + "\n" + GameUiData.t("Deposits: %s") % site_text(w, site_id)


## Hover over a free site: its tooltip (and the deposit line on the map).
func hover_site(w: World, site: int) -> void:
	if site == _hover_site:
		return
	_hover_site = site
	_canvas.tooltip_text = site_tooltip(w, site) if site >= 0 else ""


func _input_map(e: InputEvent) -> void:
	var w := ui.world()
	if w == null:
		return
	if e is InputEventMouseMotion:
		var t := _town_at(w, (e as InputEventMouseMotion).position)
		if t != _hover_town:
			_hover_town = t
			_canvas.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if t != 0 else Control.CURSOR_CROSS
		hover_site(w, _site_at(w, (e as InputEventMouseMotion).position) if t == 0 else -1)
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var pos := (e as InputEventMouseButton).position
		var t := _town_at(w, pos)
		if t != 0:
			ui.set_town(t)
			ui.focus_tile(Vector2((w.towns[t] as Town).center))
			close()
			return
		var site := _site_at(w, pos)
		if site >= 0 and site_clicked(w, site):
			return
		var tile := _to_tile(w, pos)
		if tile.x >= 0 and tile.y >= 0 and tile.x < w.size and tile.y < w.size:
			ui.focus_tile(tile)
			close()


func _town_at(w: World, pos: Vector2) -> int:
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		if _to_map(w, Vector2(t.center) + Vector2(0.5, 0.5)).distance_to(pos) < 18.0:
			return int(tid)
	return 0


func _fill_side(w: World) -> void:
	GameUiStyle.clear(_side)
	_side.add_child(GameUiStyle.label(tr("Towns"), "SectionTitle"))
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var b := Button.new()
		b.theme_type_variation = "RowButton"
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon = UiIcons.glyph("crown", 32)
		b.add_theme_constant_override("icon_max_width", 22)
		b.text = "%s\n%s · %d %s" % [t.name, GameUiData.tier_name(t.tier), t.population, tr("people")]
		if t.founder_player != 0 and (w.players.size() > 1 or w.mode != "solo"):
			b.text += " · " + ui.player_name(t.founder_player)
		b.pressed.connect(func() -> void:
			ui.set_town(tid)
			ui.focus_tile(Vector2(t.center))
			close())
		_side.add_child(b)
	_valley_rows(w)
	var gods: Dictionary = {}
	for tid in w.towns:
		var bel := believers(w, tid)
		for g in bel:
			gods[g] = int(gods.get(g, 0)) + int(bel[g])
	_side.add_child(HSeparator.new())
	_side.add_child(GameUiStyle.label(tr("Believers"), "SectionTitle"))
	if gods.is_empty():
		_side.add_child(GameUiStyle.label(tr("Devotion shows here once villagers start to believe."), "Caption", true))
	for g in World.sorted_ids(gods):
		var row := GameUiStyle.hbox(8)
		var dot := ColorRect.new()
		dot.color = ui.player_color(int(g)) if int(g) != 0 else GameUiStyle.GOLD
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		row.add_child(GameUiStyle.label("%s: %d" % [ui.player_name(int(g)) if int(g) != 0 else tr("The gods"), int(gods[g])], "Small"))
		_side.add_child(row)
	var standings: Variant = GameUiData.sim_call("SimRivals", "standings", [w]) if w.mode == "rivals" else null
	if standings is Array and not (standings as Array).is_empty():
		_side.add_child(HSeparator.new())
		_side.add_child(GameUiStyle.label(tr("Rival gods"), "SectionTitle"))
		var rank := 1
		for st in standings:
			if st is Dictionary:
				_side.add_child(GameUiStyle.label("%d. %s · %d %s · %s" % [rank, str(st.get("name", "")), int(st.get("devotees", 0)), tr("devotees"),
					GameUiData.tier_name(int(st.get("best_tier", 0)))], "Small", true))
				rank += 1
	_side.add_child(HSeparator.new())
	_side.add_child(GameUiStyle.label(tr("Trade"), "SectionTitle"))
	var tb := GameUiStyle.button(tr("Trade…"), "SecondaryButton", func() -> void: ui.toggle_trade(0),
		tr("Open the Trade window: offers, contracts and caravans between towns (T)"))
	tb.name = "TradeButton"
	tb.focus_mode = Control.FOCUS_ALL
	_side.add_child(tb)
	var routes := trade_routes(w)
	if routes.is_empty():
		_side.add_child(GameUiStyle.label(tr("No trade yet. Traders travel along roads between towns with surplus goods."), "Caption", true))
	for rt in routes:
		if rt is Dictionary:
			var a: Town = w.towns.get(int(rt.get("from", 0)))
			var b2: Town = w.towns.get(int(rt.get("to", 0)))
			if a != null and b2 != null:
				_side.add_child(GameUiStyle.label("%s → %s: %d %s" % [a.name, b2.name, int(rt.get("amount", 0)), tr(str(rt.get("good", "")))], "Small", true))
	_side.add_child(HSeparator.new())
	_side.add_child(GameUiStyle.label(tr("Click a town to go there, or anywhere to move the camera."), "Caption", true))


## The valley stage (the lowest stage among active towns) when several towns play.
static func valley_text(w: World) -> String:
	var v := SimContrib.valley(w)
	return GameUiData.t("Valley stage: %s") % GameUiData.tier_name(int(v["stage"]))


func _valley_rows(w: World) -> void:
	if SimContrib.active_towns(w).size() < 2:
		return
	var l := GameUiStyle.label(valley_text(w), "Value", true)
	l.name = "ValleyStage"
	l.tooltip_text = tr("The valley grows as its smallest town grows: the lowest stage among the towns of the gods")
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	_side.add_child(l)


## Free town site under the cursor (-1 = none).
func _site_at(w: World, pos: Vector2) -> int:
	if SimSetup.town_spots_full(w):
		return -1
	for site in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(site["id"]):
				taken = true
		if not taken and not w.reserved_sites.has(int(site["id"])) \
				and _to_map(w, Vector2(site["tile"]) + Vector2(0.5, 0.5)).distance_to(pos) < 14.0:
			return int(site["id"])
	return -1


## A free site was clicked: a god without a home town (one whose start did
## not come, e.g. an old save) founds their first town there (found_town);
## a god with a town sends founders from it.
## Returns true when a dialog opened.
func site_clicked(w: World, site: int) -> bool:
	if own_town(w) == 0 and GameUi.has_command("found_town"):
		_found_first_dialog(site)
		return true
	if GameUi.has_command("send_founders") and SimTrade.daughter_towns():
		_found_dialog(w, site)
		return true
	return false


## The local god's home town (0 = none yet; joiners usually get theirs from
## the host, see SimSetup.join_player).
func own_town(w: World) -> int:
	return GameUiData.home_town(w, ui.player_id())


## QA: rival gods who joined had no way to found their town (found_town had
## no UI), so they could only watch.
func _found_first_dialog(site: int) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = tr("Found your town")
	dlg.ok_button_text = tr("Found it here")
	dlg.cancel_button_text = tr("Not now")
	var v := GameUiStyle.vbox(8)
	v.custom_minimum_size = Vector2(460, 0)
	v.add_child(_wrapped(tr("A wagon with two families, a cart of materials and a small shrine sets out for this site. It becomes your town.")))
	v.add_child(_deposit_label(ui.world(), site))
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = tr("Name of your town (optional)")
	name_edit.max_length = 32
	v.add_child(name_edit)
	dlg.add_child(v)
	dlg.confirmed.connect(func() -> void:
		var cmd := {"type": "found_town", "site": site}
		if name_edit.text.strip_edges() != "":
			cmd["name"] = name_edit.text.strip_edges()
		ui.submit(cmd, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("Your people arrive at their new home"), "ok")
				# Hosts validate first and found at the next tick: no id yet.
				ui.show_town_when_ready(int(r.get("id", -1)))
				close())
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	ui.add_child(dlg)
	_popup(dlg)


## A wrapping text line with a fixed width: measured at zero width, an
## autowrap label made the founding dialogs one word per line, taller than
## the screen, with their buttons out of reach (QA).
static func _wrapped(text: String) -> Label:
	var l := GameUiStyle.label(text, "Small", true)
	l.custom_minimum_size = Vector2(460, 0)
	return l


## "Deposits here: Rich: clay, iron ore · Poor: ..." for the founding dialogs.
static func _deposit_label(w: World, site: int) -> Label:
	var l := _wrapped(GameUiData.t("Deposits here: %s") % site_text(w, site))
	l.name = "Deposits"
	return l


func _popup(dlg: ConfirmationDialog) -> void:
	dlg.content_scale_factor = ui.scale.x
	dlg.reset_size()
	dlg.popup_centered()
	dlg.reset_size()
	dlg.popup_centered()


## Extra supplies the founders take on top of economy.found.min_cart when
## the stores have them (they never block a founding).
const FOUNDERS_EXTRAS := {"stone": 10, "tools": 2}
const FOUNDERS_GOODS: Array[String] = ["food", "wood", "stone", "tools"]


## The cart founders take from `town`: the required minimum
## (`economy.found.min_cart`) plus the extras the stores can spare.
static func founders_cart(town: Town) -> Dictionary:
	var cart := {}
	var need: Dictionary = SimEconData.d("economy.found.min_cart")
	for g in need:
		cart[str(g)] = int(need[g])
	for g in FOUNDERS_EXTRAS:
		var have := SimTowns.stock(town, str(g)) if town != null else 0
		var take := mini(int(FOUNDERS_EXTRAS[g]), maxi(0, have - int(cart.get(g, 0))))
		if take > 0:
			cart[str(g)] = int(cart.get(g, 0)) + take
	return cart


## What sending founders from `town` to `site` with household `hid` costs and
## whether it works right now: {ok, reason, cart, rows: [{good, name, need,
## have, required, short}]}. The reason names every short good with what the
## cart needs and what the town has; other failures use the simulation's text.
static func founders_check(w: World, player: int, town: Town, site: int, hid: int) -> Dictionary:
	if town == null:
		return {"ok": false, "reason": GameUiData.t("Choose a town to send settlers from"), "cart": {}, "rows": []}
	var cart := founders_cart(town)
	var required: Dictionary = SimEconData.d("economy.found.min_cart")
	var rows: Array = []
	var short: Array[String] = []
	for g in FOUNDERS_GOODS:
		var need := int(cart.get(g, 0))
		var req := int(required.get(g, 0))
		var have := SimTowns.stock(town, g)
		if need <= 0 and req <= 0 and not FOUNDERS_EXTRAS.has(g):
			continue
		var name := GameUiData.t(str(GameUiData.GOOD_NAMES.get(g, g.capitalize())))
		var is_short := req > 0 and have < req
		rows.append({"good": g, "name": name, "need": maxi(need, req), "have": have, "required": req > 0,
				"short": is_short})
		if is_short:
			short.append(GameUiData.t("%s (%d needed, %s has %d)") % [name.to_lower(), req, town.name, have])
	var out := {"ok": true, "reason": "", "cart": cart, "rows": rows}
	if hid <= 0:
		out["ok"] = false
		out["reason"] = GameUiData.t("No household can leave %s") % town.name
		return out
	var cmd := {"type": "send_founders", "town": town.id, "site": site, "households": [hid], "cart": cart}
	var v: Dictionary = SimEconCommands.validate(w, player, cmd)
	if bool(v.get("ok", false)):
		return out
	out["ok"] = false
	var code := str(v.get("code", ""))
	if not short.is_empty() and (code == "not_enough_goods" or code == "cart_too_small"):
		out["reason"] = GameUiData.t("Not enough supplies: %s") % ", ".join(short)
	else:
		out["reason"] = GameUiData.t(str(v.get("reason", code)))
	return out


## ECON send_founders: a household and a cart set out from the selected town.
## The dialog shows the cart against the town's stock and keeps "Send them"
## disabled with the reason while something is missing (QA: the shortfall
## only showed as an error toast after clicking).
func _found_dialog(w: World, site: int) -> void:
	var t := ui.town()
	if t == null:
		return
	var dlg := ConfirmationDialog.new()
	dlg.name = "FoundersDialog"
	dlg.title = tr("Found a new town")
	dlg.ok_button_text = tr("Send them")
	dlg.cancel_button_text = tr("Not now")
	var v := GameUiStyle.vbox(8)
	v.custom_minimum_size = Vector2(460, 0)
	v.add_child(_wrapped(tr("Settlers from %s set out with a cart to found a town here. They take their household; the cart comes from the stores.") % t.name))
	v.add_child(_deposit_label(w, site))
	var opt := OptionButton.new()
	opt.name = "Households"
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		var n := SimTowns.members(w, hh).size()
		if hh.town_id == t.id and n > 0:
			opt.add_item(tr("The %s household (%d)") % [hh.name, n], int(hid))
	v.add_child(GameUiStyle.label(tr("Who goes"), "SectionTitle"))
	v.add_child(opt)
	v.add_child(GameUiStyle.label(tr("Cart from the stores of %s") % t.name, "SectionTitle"))
	var grid := GridContainer.new()
	grid.name = "Cart"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 2)
	v.add_child(grid)
	var reason := _wrapped("")
	reason.name = "Reason"
	reason.add_theme_color_override("font_color", GameUiStyle.BERRY)
	v.add_child(reason)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = tr("Name of the new town (optional)")
	v.add_child(name_edit)
	dlg.add_child(v)
	var state := {"check": {}}
	var update := func() -> void:
		if not is_instance_valid(dlg):
			return
		var hid := opt.get_item_id(opt.selected) if opt.item_count > 0 else 0
		var chk := founders_check(ui.world(), ui.player_id(), ui.world().towns.get(t.id), site, hid)
		state["check"] = chk
		_fill_cart_grid(grid, chk["rows"])
		reason.text = str(chk["reason"])
		reason.visible = not bool(chk["ok"])
		dlg.get_ok_button().disabled = not bool(chk["ok"])
		dlg.get_ok_button().tooltip_text = str(chk["reason"])
	update.call()
	opt.item_selected.connect(func(_i: int) -> void: update.call())
	# The stores change while the dialog is open.
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(update)
	dlg.add_child(timer)
	dlg.confirmed.connect(func() -> void:
		update.call()
		var chk: Dictionary = state["check"]
		if opt.item_count == 0 or not bool(chk.get("ok", false)):
			dlg.queue_free()
			return
		var cmd := {"type": "send_founders", "town": t.id, "site": site, "households": [opt.get_item_id(opt.selected)],
				"cart": chk["cart"]}
		if name_edit.text.strip_edges() != "":
			cmd["name"] = name_edit.text.strip_edges()
		ui.submit(cmd, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("The founders are on their way"), "ok")
				close())
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	ui.add_child(dlg)
	_popup(dlg)


## Good | cart | in stock, short goods in berry (rebuilt in place).
static func _fill_cart_grid(grid: GridContainer, rows: Array) -> void:
	var want := (rows.size() + 1) * 3
	if grid.get_child_count() != want:
		for c in grid.get_children():
			grid.remove_child(c)
			c.free()
		for head in [GameUiData.t("Good"), GameUiData.t("Cart"), GameUiData.t("In stock")]:
			grid.add_child(GameUiStyle.label(head, "Caption"))
		for i in rows.size() * 3:
			grid.add_child(GameUiStyle.label("", "Small"))
	for i in rows.size():
		var r: Dictionary = rows[i]
		var cells := [str(r["name"]) + ("" if bool(r["required"]) else " " + GameUiData.t("(if spare)")),
				str(int(r["need"])), str(int(r["have"]))]
		for j in 3:
			var l: Label = grid.get_child((i + 1) * 3 + j)
			l.text = cells[j]
			if bool(r["short"]):
				l.add_theme_color_override("font_color", GameUiStyle.BERRY)
			else:
				l.remove_theme_color_override("font_color")
