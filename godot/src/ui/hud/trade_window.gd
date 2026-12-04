class_name TradeWindow
extends UiWindow
## Trade window (K, ui.md §11c): offers between towns, standing contracts,
## caravans on the road, the towns of the valley (deposits, links, merging)
## and the valley's progress with the Great Work. Reads the replica through
## pure SIM helpers and sends commands through GameUi.submit, so it works the
## same on hosts and clients.

const TABS: Array[String] = ["Offers", "Contracts", "Caravans", "Towns", "Valley"]
const AMOUNTS: Array[int] = [1, 5, 10, 20, 30, 40, 50, 75, 100, 150, 200, 300, 500]

var tab := 0
var _tab_row: HBoxContainer
var _tab_buttons: Array[Button] = []
var _scroll: ScrollContainer
var _content: VBoxContainer
## Composer state (kept across refreshes).
var offer_from := 0
var offer_to := 0
var offer_give := "wood"
var offer_give_n := 20
var offer_want := "coins"
var offer_want_n := 10
var contract_from := 0
var contract_to := 0
var contract_good := "food"
var contract_n := 20
var contract_coins := 30
var contract_every := 5
var contract_count := 0
## Last composer check, for tests: {ok, code, reason}.
var last_check: Dictionary = {}
var _sig := ""


func _ready() -> void:
	name = "Trade"
	_setup_window(tr("Trade and the valley"), UiIcons.icon("trade_offer", 64), "K")
	_tab_row = GameUiStyle.hbox(6)
	for k in TABS.size():
		var b := GameUiStyle.button(tr(TABS[k]), "CategoryTab", func() -> void: show_tab(k))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		_tab_buttons.append(b)
		_tab_row.add_child(b)
	body.add_child(_tab_row)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content = GameUiStyle.vbox(8)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_content)
	body.add_child(_scroll)


func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(1080.0, vp.x - 470.0)
	var top := float(GameUiStyle.HUD_HEIGHT) + 16.0
	return Rect2(vp.x - w - 16.0, top, w, vp.y - top - 90.0)


func open(t: int = -1) -> void:
	if t >= 0:
		tab = clampi(t, 0, TABS.size() - 1)
	_sig = ""
	super.open()


func show_tab(t: int) -> void:
	tab = clampi(t, 0, TABS.size() - 1)
	_sig = ""
	refresh()


func refresh() -> void:
	if not visible or ui == null or ui.world() == null:
		return
	for k in _tab_buttons.size():
		_tab_buttons[k].button_pressed = k == tab
	var w := ui.world()
	# Rebuild only when something the tab shows changed (keeps focus and edits).
	var sig := _signature(w)
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(_content)
	match tab:
		0:
			_fill_offers(w)
		1:
			_fill_contracts(w)
		2:
			_fill_caravans(w)
		3:
			_fill_towns(w)
		4:
			_fill_valley(w)


func _signature(w: World) -> String:
	var hours := w.tick / World.TICKS_PER_HOUR
	return "%d|%d|%s|%s|%s|%s|%d|%d|%s" % [tab, hours if tab != 2 else w.tick / 10, var_to_str(w.deals).hash(),
		var_to_str(w.contracts).hash(), var_to_str(w.merges).hash(), w.caravans.size(), w.towns.size(),
		w.structures_revision if tab >= 3 else 0, _composer_sig()]


func _composer_sig() -> String:
	return "%d %d %s %d %s %d %d %d %s %d %d %d %d" % [offer_from, offer_to, offer_give, offer_give_n, offer_want, offer_want_n,
		contract_from, contract_to, contract_good, contract_n, contract_coins, contract_every, contract_count]


# --- Helpers -------------------------------------------------------------------------

func _me() -> int:
	return ui.player_id() if ui != null else 1


## Towns the local god decides for (SimDeals.may_deal), ascending.
func my_towns(w: World) -> Array[int]:
	var out: Array[int] = []
	for tid in World.sorted_ids(w.towns):
		if SimDeals.may_deal(w, _me(), w.towns[tid]):
			out.append(tid)
	return out


func _town_name(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	return t.name if t != null else tr("a town that is gone")


func _gods_text(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	if t == null:
		return ""
	var names: Array[String] = []
	for g in SimDeals.gods_of(t):
		names.append(tr("you") if g == _me() else ui.player_name(g))
	return ", ".join(names) if not names.is_empty() else tr("no god")


static func good_name(good: String) -> String:
	return GameUiData.t(str(GameUiData.GOOD_NAMES.get(good, good.capitalize())))


static func amount_text(good: String, n: int) -> String:
	return "%d %s" % [n, good_name(good).to_lower()]


func _row() -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	return p


func _icon(name: String, size: int = 28) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = UiIcons.icon(name, 64)
	ic.custom_minimum_size = Vector2(size, size)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return ic


func _section(text: String) -> void:
	_content.add_child(GameUiStyle.label(text, "SectionTitle"))


func _caption(text: String) -> void:
	_content.add_child(GameUiStyle.label(text, "Caption", true))


func _option(items: Array, selected: Variant, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_ALL
	for k in items.size():
		var it: Array = items[k]
		o.add_item(str(it[0]))
		o.set_item_metadata(k, it[1])
		if it[1] == selected:
			o.select(k)
	o.item_selected.connect(func(i: int) -> void: on_pick.call(o.get_item_metadata(i)))
	return o


func _spin(value: int, lo: int, hi: int, on_change: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = value
	s.step = 1
	s.custom_minimum_size = Vector2(110, 0)
	s.value_changed.connect(func(v: float) -> void: on_change.call(int(v)))
	return s


func _goods_items(with_coins: bool, with_nothing: bool = false) -> Array:
	var out: Array = []
	for g in SimDeals.goods():
		out.append([good_name(g), g])
	if with_coins:
		out.append([good_name("coins"), "coins"])
	if with_nothing:
		out.append([tr("nothing (a gift)"), ""])
	return out


func _town_items(w: World, ids: Array) -> Array:
	var out: Array = []
	for tid in ids:
		out.append(["%s (%s)" % [_town_name(w, int(tid)), _gods_text(w, int(tid))], int(tid)])
	return out


## Spend permission for clients (NET), "" when allowed.
func _perm_reason() -> String:
	if ui == null or ui.session == null or not ui.session.has_method("check_command"):
		return ""
	if not (ui.is_client() or (ui.net != null and ui.net.has_method("is_host") and bool(ui.net.call("is_host")))):
		return ""
	var code := str(ui.session.call("check_command", _me(), {"type": "offer_trade"}))
	return tr("The host has not allowed you to spend") if code.begins_with("PERM_") else ""


func _submit(cmd: Dictionary, ok_text: String) -> void:
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(ok_text, "ok")
			_sig = ""
			refresh())


# --- Offers ----------------------------------------------------------------------------

## The composer's command (also used by tests).
func offer_command() -> Dictionary:
	return {"type": "offer_trade", "town": offer_from, "to": offer_to, "give": offer_give, "give_amount": offer_give_n,
		"want": offer_want, "want_amount": offer_want_n if offer_want != "" else 0}


## Validates the composer against the replica: {ok, code, reason}.
func check_offer(w: World) -> Dictionary:
	var r := SimCommands.validate(w, _me(), offer_command())
	var perm := _perm_reason()
	if bool(r.get("ok", false)) and not perm.is_empty():
		r = {"ok": false, "code": "PERM_SPEND", "reason": perm}
	last_check = r
	return r


func _fill_offers(w: World) -> void:
	var mine := my_towns(w)
	_section(tr("Make an offer"))
	if mine.is_empty():
		_caption(tr("You don't lead a town here, so you can't offer anything. Watch what the others trade."))
	else:
		if not mine.has(offer_from):
			offer_from = mine[0]
		var others: Array = []
		for tid in World.sorted_ids(w.towns):
			if tid != offer_from:
				others.append(tid)
		if others.is_empty():
			_caption(tr("There is no other town yet. Found one from the world map, or wait for another god."))
		else:
			if not others.has(offer_to):
				offer_to = int(others[0])
			var row1 := GameUiStyle.hbox(8)
			row1.add_child(GameUiStyle.label(tr("From"), "Small"))
			row1.add_child(_option(_town_items(w, mine), offer_from, func(v: Variant) -> void:
				offer_from = int(v)
				refresh()))
			row1.add_child(GameUiStyle.label(tr("to"), "Small"))
			row1.add_child(_option(_town_items(w, others), offer_to, func(v: Variant) -> void:
				offer_to = int(v)
				refresh()))
			_content.add_child(row1)
			var row2 := GameUiStyle.hbox(8)
			row2.add_child(GameUiStyle.label(tr("Give"), "Small"))
			row2.add_child(_spin(offer_give_n, 1, 9999, func(v: int) -> void:
				offer_give_n = v
				refresh()))
			row2.add_child(_option(_goods_items(true), offer_give, func(v: Variant) -> void:
				offer_give = str(v)
				refresh()))
			row2.add_child(GameUiStyle.label(tr("for"), "Small"))
			row2.add_child(_spin(offer_want_n, 0, 9999, func(v: int) -> void:
				offer_want_n = v
				refresh()))
			row2.add_child(_option(_goods_items(true, true), offer_want, func(v: Variant) -> void:
				offer_want = str(v)
				refresh()))
			_content.add_child(row2)
			var chk := check_offer(w)
			var gift := offer_want == "" or offer_want_n == 0
			var hint := tr("A gift: it leaves at once.") if gift else tr("The other town's god answers; goods and coins travel by caravan once they agree.")
			if SimDeals.one_side(w, _me(), w.towns.get(offer_from), w.towns.get(offer_to)):
				hint = tr("Both towns are yours: it ships at once.")
			var row3 := GameUiStyle.hbox(8)
			var status := GameUiStyle.label(hint if bool(chk["ok"]) else GameUiData.t(str(chk.get("reason", ""))),
				"Caption" if bool(chk["ok"]) else "ErrorLabel", true)
			status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row3.add_child(status)
			var send := GameUiStyle.button(tr("Send gift") if gift else tr("Offer"), "PrimaryButton", func() -> void:
				_submit(offer_command(), tr("Sent")))
			send.disabled = not bool(chk["ok"])
			send.tooltip_text = "" if bool(chk["ok"]) else GameUiData.t(str(chk.get("reason", "")))
			row3.add_child(send)
			_content.add_child(row3)
			var t: Town = w.towns.get(offer_from)
			if t != null:
				_caption(tr("In store at %s: %s") % [t.name, _stock_line(t)])
	var incoming: Array[Dictionary] = []
	var outgoing: Array[Dictionary] = []
	var others_list: Array[Dictionary] = []
	for d in w.deals:
		if mine.has(int(d["to"])):
			incoming.append(d)
		elif mine.has(int(d["from"])):
			outgoing.append(d)
		else:
			others_list.append(d)
	_section(tr("Offers to your towns"))
	if incoming.is_empty():
		_caption(tr("No offers waiting."))
	for d in incoming:
		_content.add_child(_offer_row(w, d, "incoming"))
	_section(tr("Your offers"))
	if outgoing.is_empty():
		_caption(tr("You have no open offers."))
	for d in outgoing:
		_content.add_child(_offer_row(w, d, "outgoing"))
	if not others_list.is_empty():
		_section(tr("Between other towns"))
		for d in others_list:
			_content.add_child(_offer_row(w, d, "other"))


func _stock_line(t: Town) -> String:
	var parts: Array[String] = []
	for g in SimDeals.goods():
		var n := SimTowns.stock(t, g)
		if n > 0:
			parts.append(amount_text(g, n))
	parts.append(tr("%d coins") % t.treasury)
	return ", ".join(parts)


## "40 wood for 10 coins", "25 food as a gift".
static func deal_text(d: Dictionary) -> String:
	if int(d.get("want_amount", 0)) <= 0:
		return TranslationServer.translate("%s as a gift") % amount_text(str(d["give"]), int(d["give_amount"]))
	return TranslationServer.translate("%s for %s") % [amount_text(str(d["give"]), int(d["give_amount"])),
		amount_text(str(d["want"]), int(d["want_amount"]))]


func _offer_row(w: World, d: Dictionary, side: String) -> Control:
	var p := _row()
	var h := GameUiStyle.hbox(10)
	h.add_child(_icon("trade_offer"))
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := GameUiStyle.label("%s → %s: %s" % [_town_name(w, int(d["from"])), _town_name(w, int(d["to"])), deal_text(d)], "Value", true)
	head.add_theme_color_override("font_color", ui.player_color(int(d.get("by", 0))).darkened(0.35))
	v.add_child(head)
	var left := int(d["expires"]) - w.tick
	v.add_child(GameUiStyle.label(tr("Offered by %s · %s") % [ui.player_name(int(d.get("by", 0))) if int(d.get("by", 0)) != _me() else tr("you"),
		GameUiData.time_left_text(left)], "SmallMuted"))
	h.add_child(v)
	match side:
		"incoming":
			var chk := SimCommands.validate(w, _me(), {"type": "accept_trade", "offer": int(d["id"])})
			var acc := GameUiStyle.button(tr("Accept"), "PrimaryButton", func() -> void:
				_submit({"type": "accept_trade", "offer": int(d["id"])}, tr("Deal! The caravans set out")))
			acc.disabled = not bool(chk.get("ok", false)) or not _perm_reason().is_empty()
			acc.tooltip_text = GameUiData.t(str(chk.get("reason", ""))) if not bool(chk.get("ok", false)) else tr("Goods and coins leave at once and arrive by caravan")
			var dec := GameUiStyle.button(tr("Decline"), "SecondaryButton", func() -> void:
				_submit({"type": "decline_trade", "offer": int(d["id"])}, tr("Declined")))
			dec.disabled = not _perm_reason().is_empty()
			h.add_child(dec)
			h.add_child(acc)
		"outgoing":
			var c := GameUiStyle.button(tr("Withdraw"), "SecondaryButton", func() -> void:
				_submit({"type": "cancel_trade", "offer": int(d["id"])}, tr("Offer withdrawn")))
			c.disabled = not _perm_reason().is_empty()
			h.add_child(c)
	p.add_child(h)
	return p


# --- Contracts ------------------------------------------------------------------------------

func contract_command() -> Dictionary:
	var mine := my_towns(ui.world()) if ui != null and ui.world() != null else ([] as Array[int])
	var side := contract_from if mine.has(contract_from) else contract_to
	return {"type": "propose_contract", "town": side, "from": contract_from, "to": contract_to, "good": contract_good,
		"amount": contract_n, "coins": contract_coins, "every": contract_every, "deliveries": contract_count}


func _fill_contracts(w: World) -> void:
	var mine := my_towns(w)
	var all := World.sorted_ids(w.towns)
	_section(tr("Propose a standing contract"))
	if mine.is_empty() or all.size() < 2:
		_caption(tr("A contract needs a town of yours and another town."))
	else:
		if not all.has(contract_from):
			contract_from = mine[0]
		if not all.has(contract_to) or contract_to == contract_from:
			for tid in all:
				if tid != contract_from:
					contract_to = tid
					break
		var row1 := GameUiStyle.hbox(8)
		row1.add_child(_option(_town_items(w, all), contract_from, func(v: Variant) -> void:
			contract_from = int(v)
			refresh()))
		row1.add_child(GameUiStyle.label(tr("sends"), "Small"))
		row1.add_child(_spin(contract_n, 1, 999, func(v: int) -> void:
			contract_n = v
			refresh()))
		row1.add_child(_option(_goods_items(false), contract_good, func(v: Variant) -> void:
			contract_good = str(v)
			refresh()))
		row1.add_child(GameUiStyle.label(tr("to"), "Small"))
		row1.add_child(_option(_town_items(w, all), contract_to, func(v: Variant) -> void:
			contract_to = int(v)
			refresh()))
		_content.add_child(row1)
		var row2 := GameUiStyle.hbox(8)
		row2.add_child(GameUiStyle.label(tr("every"), "Small"))
		row2.add_child(_spin(contract_every, 1, 30, func(v: int) -> void:
			contract_every = v
			refresh()))
		row2.add_child(GameUiStyle.label(tr("days for"), "Small"))
		row2.add_child(_spin(contract_coins, 0, 9999, func(v: int) -> void:
			contract_coins = v
			refresh()))
		row2.add_child(GameUiStyle.label(tr("coins · deliveries (0 = until cancelled)"), "Small"))
		row2.add_child(_spin(contract_count, 0, 100, func(v: int) -> void:
			contract_count = v
			refresh()))
		_content.add_child(row2)
		var chk := SimCommands.validate(w, _me(), contract_command())
		var perm := _perm_reason()
		if bool(chk.get("ok", false)) and not perm.is_empty():
			chk = {"ok": false, "reason": perm}
		last_check = chk
		var row3 := GameUiStyle.hbox(8)
		var status := GameUiStyle.label(tr("The other town's god must agree. Deliveries leave at 09:00.") if bool(chk["ok"])
			else GameUiData.t(str(chk.get("reason", ""))), "Caption" if bool(chk["ok"]) else "ErrorLabel", true)
		status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row3.add_child(status)
		var b := GameUiStyle.button(tr("Propose"), "PrimaryButton", func() -> void: _submit(contract_command(), tr("Contract proposed")))
		b.disabled = not bool(chk["ok"])
		row3.add_child(b)
		_content.add_child(row3)
	_section(tr("Contracts"))
	if w.contracts.is_empty():
		_caption(tr("No contracts yet. A contract sends goods on a schedule, for example food every few days for coins."))
	for k in w.contracts:
		_content.add_child(_contract_row(w, k, mine))


static func contract_text(k: Dictionary, from_name: String, to_name: String) -> String:
	var t := TranslationServer.translate("%s sends %s %s every %d days") % [from_name, to_name, amount_text(str(k["good"]), int(k["amount"])),
		int(k["every"])]
	if int(k["coins"]) > 0:
		t += TranslationServer.translate(" for %d coins") % int(k["coins"])
	return t


func _contract_row(w: World, k: Dictionary, mine: Array[int]) -> Control:
	var p := _row()
	var h := GameUiStyle.hbox(10)
	h.add_child(_icon("contract"))
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(GameUiStyle.label(contract_text(k, _town_name(w, int(k["from"])), _town_name(w, int(k["to"]))), "Value", true))
	var info := ""
	if str(k["state"]) == "proposed":
		info = tr("Proposed by %s · waiting for an answer · %s") % [_town_name(w, int(k.get("side", 0))),
			GameUiData.time_left_text(int(k["expires"]) - w.tick)]
	else:
		info = tr("Next delivery in %s · %d delivered · %d missed") % [GameUiData.duration_text(maxi(0, int(k["next"]) - w.tick)),
			int(k["done"]), int(k["missed"])]
		if int(k["deliveries"]) > 0:
			info += tr(" · %d of %d") % [int(k["done"]), int(k["deliveries"])]
	v.add_child(GameUiStyle.label(info, "SmallMuted", true))
	h.add_child(v)
	var decides := mine.has(int(k["from"])) or mine.has(int(k["to"]))
	if str(k["state"]) == "proposed" and decides:
		var chk := SimCommands.validate(w, _me(), {"type": "accept_contract", "contract": int(k["id"])})
		if bool(chk.get("ok", false)):
			var acc := GameUiStyle.button(tr("Agree"), "PrimaryButton", func() -> void:
				_submit({"type": "accept_contract", "contract": int(k["id"])}, tr("Contract agreed")))
			acc.disabled = not _perm_reason().is_empty()
			h.add_child(acc)
	if decides:
		var c := GameUiStyle.button(tr("Cancel") if str(k["state"]) == "active" else tr("Decline"), "SecondaryButton", func() -> void:
			_submit({"type": "cancel_contract", "contract": int(k["id"])}, tr("Contract ended")))
		c.disabled = not _perm_reason().is_empty()
		h.add_child(c)
	p.add_child(h)
	return p


# --- Caravans -------------------------------------------------------------------------------

static func caravan_text(c: Dictionary, from_name: String, to_name: String) -> String:
	var what: Array[String] = []
	if not str(c["good"]).is_empty() and int(c["amount"]) > 0:
		what.append(amount_text(str(c["good"]), int(c["amount"])))
	if int(c.get("coins", 0)) > 0:
		what.append(TranslationServer.translate("%d coins") % int(c["coins"]))
	var kind := str(c.get("kind", "auto"))
	var label := {"auto": "Trader", "deal": "Deal", "contract": "Contract", "contribution": "Help for a site"}
	return "%s: %s → %s, %s" % [TranslationServer.translate(str(label.get(kind, "Caravan"))), from_name, to_name,
		", ".join(what) if not what.is_empty() else TranslationServer.translate("empty")]


func _fill_caravans(w: World) -> void:
	_section(tr("On the road"))
	if w.caravans.is_empty():
		_caption(tr("No caravans on the road right now."))
	for c in w.caravans:
		var p := _row()
		var h := GameUiStyle.hbox(10)
		h.add_child(_icon("trade_caravan"))
		var v := GameUiStyle.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(GameUiStyle.label(caravan_text(c, _town_name(w, int(c["from"])), _town_name(w, int(c["to"]))), "Value", true))
		v.add_child(GameUiStyle.label(tr("Arrives in %s") % GameUiData.duration_text(maxi(0, int(c["arrive"]) - w.tick)), "SmallMuted"))
		h.add_child(v)
		var cc := c
		h.add_child(GameUiStyle.button(tr("Show"), "SecondaryButton", func() -> void:
			ui.focus_tile(SimTrade.caravan_pos(ui.world(), cc))))
		p.add_child(h)
		_content.add_child(p)


# --- Towns -----------------------------------------------------------------------------------

func _fill_towns(w: World) -> void:
	var mine := my_towns(w)
	_section(tr("Towns of the valley"))
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		var p := _row()
		var v := GameUiStyle.vbox(4)
		var h := GameUiStyle.hbox(10)
		var head := GameUiStyle.label("%s · %s · %d %s" % [t.name, GameUiData.tier_name(t.tier), t.population, tr("people")], "Value")
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(head)
		h.add_child(GameUiStyle.label(tr("God: %s") % _gods_text(w, tid), "SmallMuted"))
		var go := GameUiStyle.button(tr("Go there"), "SecondaryButton", func() -> void:
			ui.set_town(tid)
			ui.focus_tile(Vector2(t.center)))
		h.add_child(go)
		v.add_child(h)
		v.add_child(GameUiStyle.label(tr("Deposits: %s") % GameUiData.t(SimDeposits.describe(SimDeposits.of_town(w, t))), "Small", true))
		var links: Array[String] = []
		for oid in World.sorted_ids(w.towns):
			if oid == tid:
				continue
			var o: Town = w.towns[oid]
			var r := SimTrade.route(w, t, o)
			if bool(r["ok"]):
				links.append(tr("%s %d tiles by road") % [o.name, int(r["length"])])
		v.add_child(GameUiStyle.label(tr("Roads: %s") % (", ".join(links) if not links.is_empty() else tr("no road to another town yet")),
			"SmallMuted", true))
		if not t.merged_from.is_empty():
			var names: Array[String] = []
			for m in t.merged_from:
				names.append(str(m.get("name", "")))
			v.add_child(GameUiStyle.label(tr("Grew together with %s") % ", ".join(names), "SmallMuted", true))
		# Merging: with every touching, linked town.
		for oid in World.sorted_ids(w.towns):
			if oid == tid or not mine.has(tid):
				continue
			var o: Town = w.towns[oid]
			if not SimMerge.merge_code(w, t, o).is_empty():
				continue
			var pend := SimMerge.pending(w, tid, oid)
			var mh := GameUiStyle.hbox(8)
			var cap := GameUiStyle.label(tr("%s and %s touch: they could grow together into one town.") % [t.name, o.name], "Caption", true)
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mh.add_child(cap)
			if pend.is_empty():
				mh.add_child(GameUiStyle.button(tr("Merge…"), "PrimaryButton", func() -> void: merge_dialog(tid, oid)))
			elif SimDeals.may_deal(w, _me(), w.towns.get(int(pend["other"]))):
				var mid := int(pend["id"])
				mh.add_child(GameUiStyle.button(tr("Decline"), "SecondaryButton", func() -> void:
					_submit({"type": "cancel_merge", "merge": mid}, tr("They stay apart"))))
				mh.add_child(GameUiStyle.button(tr("Agree") + (" (%s)" % str(pend["name"]) if not str(pend["name"]).is_empty() else ""),
					"PrimaryButton", func() -> void: _submit({"type": "accept_merge", "merge": mid}, tr("The towns grow together"))))
			else:
				var mid2 := int(pend["id"])
				mh.add_child(GameUiStyle.label(tr("Waiting for an answer"), "SmallMuted"))
				mh.add_child(GameUiStyle.button(tr("Withdraw"), "SecondaryButton", func() -> void:
					_submit({"type": "cancel_merge", "merge": mid2}, tr("Proposal withdrawn"))))
			v.add_child(mh)
		p.add_child(v)
		_content.add_child(p)
	_caption(tr("Towns grow with every stage. When their land touches and a road links them, their gods may join them into one."))


## Asks for the merged town's name, then proposes (or merges own towns at once).
func merge_dialog(tid: int, oid: int) -> void:
	var w := ui.world()
	var dlg := ConfirmationDialog.new()
	dlg.title = tr("Grow together")
	dlg.ok_button_text = tr("Propose")
	var v := GameUiStyle.vbox(8)
	var both := SimDeals.one_side(w, _me(), w.towns.get(tid), w.towns.get(oid))
	v.add_child(GameUiStyle.label(tr("%s and %s become one town with one register, one treasury and one store. The town with the higher stage stays; both gods keep their followers.") % [
		_town_name(w, tid), _town_name(w, oid)] + ("" if both else " " + tr("The other god must agree.")), "Small", true))
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = tr("Name of the joined town (optional)")
	name_edit.max_length = SimCommands.MAX_NAME
	v.add_child(name_edit)
	v.custom_minimum_size = Vector2(520, 0)
	dlg.add_child(v)
	dlg.confirmed.connect(func() -> void:
		_submit({"type": "propose_merge", "town": tid, "other": oid, "name": name_edit.text.strip_edges()},
			tr("The towns grow together") if both else tr("Proposal sent"))
		dlg.queue_free())
	dlg.canceled.connect(func() -> void: dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


# --- Valley -------------------------------------------------------------------------------------

func _fill_valley(w: World) -> void:
	var v := SimContrib.valley(w)
	_section(tr("The valley: %s") % GameUiData.tier_name(int(v["stage"])))
	_caption(tr("The valley stage is the lowest stage of its towns: help the others grow."))
	for t: Dictionary in v["towns"]:
		var h := GameUiStyle.hbox(8)
		var l := GameUiStyle.label("%s · %s · %d %s" % [str(t["name"]), GameUiData.tier_name(int(t["tier"])), int(t["population"]), tr("people")], "Value")
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		var bar := GameUiStyle.need_bar(clampf(float(int(t["tier"]) + 1) / float(SimCatalog.TIER_IDS.size()) * 100.0, 0.0, 100.0), 10)
		bar.custom_minimum_size = Vector2(220, 10)
		h.add_child(bar)
		_content.add_child(h)
	_section(tr("The Great Work"))
	var gw: Dictionary = v["great_work"]
	if gw.is_empty():
		_caption(tr("The Great Work rises at the last stage. In co-op every town must send a part of its materials before it can be finished."))
		return
	var host := _town_name(w, int(gw["town"]))
	_content.add_child(GameUiStyle.label(tr("Being built in %s: %d%%") % [host, int(float(gw["progress"]) * 100.0)] if not bool(gw["done"])
		else tr("Finished in %s") % host, "Value"))
	var parts: Dictionary = gw["parts"]
	for tid in World.sorted_ids(parts):
		var n := int(parts[tid])
		var need := int(gw["part_size"])
		_content.add_child(GameUiStyle.label("%s: %d / %d %s" % [_town_name(w, int(tid)), mini(n, need), need,
			tr("sent") if n >= need else tr("still to send")], "Small"))
	if SimContrib.needs_parts(w) and not (gw["missing"] as Array).is_empty():
		_caption(tr("Send materials from the inspector of the Great Work's site (\"Send materials…\")."))
