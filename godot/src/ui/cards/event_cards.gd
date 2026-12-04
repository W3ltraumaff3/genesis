class_name EventCards
extends VBoxContainer
## Event cards (right side): settler arrivals with accept/decline (names,
## ages, skills, a backstory from Ai.backstory or the procedural fallback),
## births, weddings, deaths, feuds (mediate), emigration warnings and
## tier-ups, illustrated from assets/art/cards. Read cards drift into the
## history (the chronicle).
##
## Pacing (ui.md §2.9; owner: "a lot of stuff plopped up"): cards wait in a
## queue sorted by priority (decisions, then danger, then prayers, then big
## news, then the rest) and come out one at a time: at most one news card on
## screen (decisions beside it, MAX_VISIBLE in all), at least MIN_GAP seconds
## apart. News of the same kind that wait together merge into one card
## ("3 children were born"). Nothing is lost: what cannot wait goes to the
## chronicle.

const MAX_VISIBLE := 3
## News cards (not decisions) on screen at once.
const MAX_NEWS_VISIBLE := 1
## Seconds between two cards appearing.
const MIN_GAP := 2.5
const INFO_LIFETIME := 24.0
## A news card retires this much sooner while others wait behind it.
const BUSY_LIFETIME := 9.0
const HISTORY_MAX := 120
## Waiting cards beyond this go straight to the chronicle (least important,
## oldest first; decisions always wait). QA: a busy town queued 238 cards
## ("238 more").
const MAX_QUEUE := 6
## Lines a merged card lists (the rest: "... and n more").
const BATCH_LINES := 5
## Titles of merged news cards, by kind (kinds not listed never merge).
const BATCH_TITLES := {
	"birth": "%d children were born", "death": "%d villagers died", "wedding": "%d couples were married",
	"petition": "%d new prayers", "petition_expired": "%d prayers went unanswered",
	"petition_answered": "%d prayers were answered", "settlers_arrived": "%d settler groups arrived",
	"goal": "%d goals reached", "first_built": "%d new kinds of buildings stand", "left_town": "%d families left",
	"feud_ended": "%d feuds ended", "upgraded": "%d buildings were upgraded", "upgrade_started": "%d upgrades began",
	"caravan": "%d caravans set out", "miracle": "%d miracles", "crime": "%d thefts", "trader": "%d traders arrived",
	"arrival": "%d families arrived", "goal_fulfilled": "%d dreams came true", "moved_home": "%d families moved house", "moved_town": "%d families moved here",
}
## Card priority by kind (lower comes first); decisions are always 0.
const PRIORITY := {
	"death": 1, "emigration_warning": 1, "left_town": 1, "crime": 1, "feud_started": 1, "petition_expired": 1,
	"scenario_lost": 1, "fire": 1, "disaster": 1, "outbreak": 1, "leaving": 1,
	"petition": 2, "petition_answered": 2, "player_arrived": 2, "player_joined_town": 2, "goal_fulfilled": 3,
	"tierup": 3, "tier_up": 3, "scenario_won": 3, "rivals_won": 3, "wedding": 3, "birth": 3, "goal": 3, "valley_complete": 3,
}
const DEFAULT_PRIORITY := 4
## The finale's card (ui.md §12): ahead of everything, never held back.
const VALLEY_COMPLETE := "valley_complete"

var ui: GameUi
var queue: Array[Dictionary] = []      ## waiting to be shown
var shown: Array[Dictionary] = []      ## on screen
var history: Array[Dictionary] = []    ## newest last
var _keys: Dictionary = {}
var _widgets: Dictionary = {}          ## key -> Control
var _more: Button
var _hist_btn: Button
var _hist_pop: PanelContainer
var _hist_list: VBoxContainer
var _stories: Dictionary = {}
var _over := 0
var _folded_goals := false   ## goals folded to make room for a decision card
var _hid_tutorial := false
var _last_shown_ms := -1000000
## Tests set the clock (msec); -1 = the real one.
var now_ms := -1


func _ready() -> void:
	name = "EventCards"
	add_theme_constant_override("separation", 10)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := GameUiStyle.hbox(6)
	bar.alignment = BoxContainer.ALIGNMENT_END
	_more = GameUiStyle.button("", "FloatToggle", _show_next, tr("Show the next waiting card"))
	_more.visible = false
	bar.add_child(_more)
	_hist_btn = GameUiStyle.button(tr("Chronicle"), "FloatToggle", _toggle_history, tr("Everything that happened, newest first"))
	_hist_btn.icon = UiIcons.glyph("scroll", 32)
	_hist_btn.add_theme_constant_override("icon_max_width", 18)
	bar.add_child(_hist_btn)
	add_child(bar)
	_hist_pop = PanelContainer.new()
	_hist_pop.theme_type_variation = "GamePanel"
	_hist_pop.visible = false
	var v := GameUiStyle.vbox(6)
	v.add_child(GameUiStyle.label(tr("Chronicle"), "PanelTitle"))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 300)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_hist_list = GameUiStyle.vbox(4)
	_hist_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_hist_list)
	v.add_child(sc)
	_hist_pop.add_child(v)
	add_child(_hist_pop)


func clear_all() -> void:
	_last_shown_ms = -1000000
	queue.clear()
	shown.clear()
	history.clear()
	_keys.clear()
	for k in _widgets:
		var c: Control = _widgets[k]
		if is_instance_valid(c):
			c.queue_free()
	_widgets.clear()
	_update_bar()


## Adds an event card (duplicates by key are ignored). It waits in the queue
## and shows as soon as pacing allows (at once when nothing else is on).
func push(card: Dictionary) -> void:
	var key := str(card.get("key", ""))
	if key == "" or _keys.has(key):
		return
	var t := ui.town() if ui != null else null
	# Other towns' small news go straight to the chronicle.
	var quiet := bool(card.get("quiet", false))
	if quiet or (t != null and int(card.get("town", 0)) != 0 and int(card.get("town", 0)) != t.id and not bool(card.get("actionable", false))
			and not bool(card.get("news", false))):
		_keys[key] = true
		_archive(card)
		return
	_keys[key] = true
	if not _merge(card):
		_enqueue(card)
		_trim_queue()
	_pump()
	_update_bar()


func _now() -> int:
	return now_ms if now_ms >= 0 else Time.get_ticks_msec()


## Lower comes first: decisions, danger, prayers, big news, the rest.
static func priority(card: Dictionary) -> int:
	if str(card.get("kind", "")) == VALLEY_COMPLETE:
		return -1
	if bool(card.get("actionable", false)):
		return 0
	return int(PRIORITY.get(str(card.get("kind", "")), DEFAULT_PRIORITY))


## Into the queue behind every card of the same or a higher priority.
func _enqueue(card: Dictionary) -> void:
	var pr := priority(card)
	var at := queue.size()
	for i in queue.size():
		if priority(queue[i]) > pr:
			at = i
			break
	queue.insert(at, card)


## A news card of a kind that already waits (same town) joins that card:
## "3 children were born", the single titles listed in its text.
func _merge(card: Dictionary) -> bool:
	var kind := str(card.get("kind", ""))
	if bool(card.get("actionable", false)) or not BATCH_TITLES.has(kind):
		return false
	for q in queue:
		if str(q.get("kind", "")) != kind or bool(q.get("actionable", false)) or int(q.get("town", 0)) != int(card.get("town", 0)):
			continue
		var titles: Array = q.get("batch", [str(q.get("title", ""))])
		titles.append(str(card.get("title", "")))
		q["batch"] = titles
		q["title"] = tr(str(BATCH_TITLES[kind])) % titles.size()
		var lines: Array[String] = []
		for k in mini(titles.size(), BATCH_LINES):
			lines.append("• " + str(titles[k]))
		if titles.size() > BATCH_LINES:
			lines.append(tr("… and %d more") % (titles.size() - BATCH_LINES))
		q["text"] = "\n".join(lines)
		var people: Array = q.get("people", [])
		for pid in card.get("people", []):
			if people.size() < 8 and not people.has(pid):
				people.append(pid)
		q["people"] = people
		q["tick"] = maxi(int(q.get("tick", 0)), int(card.get("tick", 0)))
		return true
	return false


## Shows the next waiting card when pacing allows: MIN_GAP since the last one
## and room on screen (one news card at a time, decisions up to MAX_VISIBLE).
func _pump() -> void:
	if not queue.is_empty() and priority(queue[0]) < 0:
		# The finale skips the pacing gates.
		var top: Dictionary = queue.pop_front()
		top["born"] = _now()
		_last_shown_ms = _now()
		_sound(top)
		_show(top)
	if queue.is_empty() or shown.size() >= MAX_VISIBLE or _now() - _last_shown_ms < int(MIN_GAP * 1000.0):
		return
	var news := 0
	for c in shown:
		if not bool(c.get("actionable", false)):
			news += 1
	for i in queue.size():
		if bool(queue[i].get("actionable", false)) or news < MAX_NEWS_VISIBLE:
			var card: Dictionary = queue[i]
			queue.remove_at(i)
			card["born"] = _now()
			_last_shown_ms = _now()
			_sound(card)
			_show(card)
			return


## Keeps the waiting line short: the oldest of the least important news move
## to the chronicle, where the player can still read them.
func _trim_queue() -> void:
	while queue.size() > MAX_QUEUE:
		var worst := -1
		for i in queue.size():
			if not bool(queue[i].get("actionable", false)) and (worst < 0 or priority(queue[i]) > priority(queue[worst])):
				worst = i
		if worst < 0:
			return
		_archive(queue[worst])
		queue.remove_at(worst)


func _show(card: Dictionary) -> void:
	shown.append(card)
	if bool(card.get("actionable", false)) and ui != null and ui.goals_panel != null:
		ui.goals_panel.user_unfolded = false   # a new decision may fold the goals once
	var w := _card_widget(card)
	_widgets[str(card["key"])] = w
	add_child(w)
	move_child(w, 1)
	w.modulate.a = 0.0
	var tw := w.create_tween()
	tw.tween_property(w, "modulate:a", 1.0, 0.25)
	if str(card.get("kind", "")) == "settlers":
		_fetch_backstory(card)
	if str(card.get("kind", "")) == VALLEY_COMPLETE and ui != null and ui.book != null:
		ui.book.victory_card_shown(card)


func dismiss(key: String) -> void:
	for i in shown.size():
		if str(shown[i]["key"]) == key:
			var card: Dictionary = shown[i]
			shown.remove_at(i)
			_archive(card)
			break
	var wdg: Control = _widgets.get(key)
	_widgets.erase(key)
	if wdg != null and is_instance_valid(wdg):
		wdg.queue_free()
	_pump()
	_update_bar()


func _archive(card: Dictionary) -> void:
	history.append(card)
	if history.size() > HISTORY_MAX:
		history.remove_at(0)
	if _hist_pop.visible:
		_fill_history()


## "n more": the next card now, without waiting for the gap.
func _show_next() -> void:
	if queue.is_empty():
		return
	_last_shown_ms = -1000000
	var before := shown.size()
	# Make room: retire the oldest news card (dismiss shows the next one).
	var made_room := false
	for c in shown:
		if not bool(c.get("actionable", false)):
			dismiss(str(c["key"]))
			made_room = true
			break
	if not made_room:
		_pump()
	# 0.3.0 playtest: the card the player asked for vanished after 9 s; it
	# now stays until closed or the next one is asked for.
	if not shown.is_empty() and (shown.size() > before - (1 if made_room else 0)):
		shown[shown.size() - 1]["pinned"] = true
	_update_bar()


func _update_bar() -> void:
	if _more == null:
		return
	_more.visible = not queue.is_empty()
	_more.text = tr("%d more") % queue.size()


## A card waiting for the player's answer is on screen.
func _deciding() -> bool:
	for c in shown:
		if bool(c.get("actionable", false)):
			return true
	return false


## Pixels the cards stick out below the right column (0 = fits). The room
## comes from the column's anchors and offsets: a container grows to fit its
## children, so its own size never shows the overflow (QA: a settler card
## hung below the screen although this check existed).
func overflow() -> float:
	var col := get_parent() as Control
	if col == null:
		return 0.0
	var used := 0.0
	for c in col.get_children():
		if (c as Control).visible:
			used += (c as Control).get_combined_minimum_size().y + 10.0
	var room := col.size.y
	var holder := col.get_parent() as Control
	if holder != null:
		room = holder.size.y * (col.anchor_bottom - col.anchor_top) + col.offset_bottom - col.offset_top
	return maxf(0.0, used - room)


func refresh() -> void:
	# Too tall for the column (twice in a row, so freshly wrapped text has
	# been measured): the oldest small news wait in the queue.
	_over = _over + 1 if overflow() > 0.0 else 0
	if _over >= 2 and shown.size() > 1:
		_over = 0
		for c in shown:
			if not bool(c.get("actionable", false)):
				var key := str(c["key"])
				shown.erase(c)
				var wdg: Control = _widgets.get(key)
				_widgets.erase(key)
				if wdg != null and is_instance_valid(wdg):
					wdg.queue_free()
				queue.push_front(c)
				_update_bar()
				break
	if _over >= 2 and not shown.is_empty():
		# QA: one tall card (a settler offer under the tutorial and goals) ran
		# below the screen, its buttons out of reach. Drop the pictures first;
		# for a decision, fold the goals panel while the card is shown.
		_over = 0
		for k in _widgets:
			var art: Control = (_widgets[k] as Control).get_meta("art", null)
			if art != null and is_instance_valid(art) and art.visible:
				art.visible = false
		# Still too tall without the pictures: fold the goals at once (one step,
		# so the card settles within half a second of showing up).
		if overflow() > 0.0 and _deciding() and ui != null and ui.goals_panel != null and not ui.goals_panel.collapsed and not ui.goals_panel.user_unfolded:
			ui.goals_panel.set_collapsed(true)
			_folded_goals = true
		# Small screens (1280x720): the tutorial card steps aside too until
		# the decision is made.
		if overflow() > 0.0 and _deciding() and ui != null and ui.tutorial != null and ui.tutorial.visible:
			ui.tutorial.visible = false
			_hid_tutorial = true
	if _folded_goals and not _deciding() and ui != null and ui.goals_panel != null:
		_folded_goals = false
		ui.goals_panel.set_collapsed(false)
	if _hid_tutorial and not _deciding() and ui != null and ui.tutorial != null:
		_hid_tutorial = false
		ui.tutorial.visible = ui.tutorial.active
	# Informational cards retire on their own, sooner while others wait.
	var now := _now()
	var life := BUSY_LIFETIME if not queue.is_empty() else INFO_LIFETIME
	for c in shown.duplicate():
		if bool(c.get("actionable", false)) or bool(c.get("pinned", false)):
			continue
		var wdg: Control = _widgets.get(str(c["key"]))
		if wdg != null and is_instance_valid(wdg) and wdg.is_visible_in_tree() and wdg.get_global_rect().has_point(wdg.get_global_mouse_position()):
			c["born"] = now   # read under the mouse: the clock starts again
			continue
		if float(now - int(c.get("born", now))) / 1000.0 > life:
			dismiss(str(c["key"]))
	_pump()
	_update_bar()
	# Offers answered elsewhere (another player, auto-accept) disappear.
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var open: Dictionary = {}
	for o in EventFeed.offers(w):
		open["offer:%s" % str(o.get("id", ""))] = true
	for c in shown.duplicate():
		if str(c.get("kind", "")) == "settlers" and not open.has(str(c["key"])) and bool(c.get("actionable", false)) and EventFeed.has_event_log(w):
			dismiss(str(c["key"]))
	# Waiting ones too (pacing can hold a card back), straight to the chronicle.
	for c in queue.duplicate():
		if str(c.get("kind", "")) == "settlers" and not open.has(str(c["key"])) and bool(c.get("actionable", false)) and EventFeed.has_event_log(w):
			queue.erase(c)
			_archive(c)
			_update_bar()


# --- card widget -----------------------------------------------------------------------------

func _card_widget(card: Dictionary) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "GameCard"
	p.custom_minimum_size = Vector2(340, 0)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := GameUiStyle.vbox(8)
	p.add_child(v)
	var art := _art(card)
	p.set_meta("art", art)
	v.add_child(art)
	var inner := GameUiStyle.vbox(6)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_child(inner)
	v.add_child(m)
	var w := ui.world()
	var when := GameUiStyle.label(GameUiData.date_text(int(card.get("tick", 0))) + " · " + GameUiData.clock_text(int(card.get("tick", 0))), "Hint")
	inner.add_child(when)
	var title := GameUiStyle.label(str(card.get("title", "")), "CardTitle", true)
	inner.add_child(title)
	if str(card.get("text", "")) != "":
		var body := GameUiStyle.label(str(card["text"]), "Small", true)
		body.name = "Body"
		inner.add_child(body)
	if str(card.get("kind", "")) == "settlers":
		var story := GameUiStyle.label(str(card.get("backstory", "")), "Caption", true)
		story.name = "Story"
		story.add_theme_font_override("font", GameUiStyle.font("serif"))
		story.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
		if story.text == "":
			story.text = tr("They tell their story…")
		inner.add_child(story)
	var people: Array = card.get("people", [])
	if not people.is_empty() and w != null:
		var f := HFlowContainer.new()
		f.add_theme_constant_override("h_separation", 4)
		for pid in people:
			var q: Person = w.people.get(int(pid))
			if q == null:
				continue
			var b := Button.new()
			b.theme_type_variation = "RowButton"
			b.focus_mode = Control.FOCUS_NONE
			b.icon = UiIcons.portrait(q, 48)
			b.add_theme_constant_override("icon_max_width", 24)
			b.text = q.first_name
			b.tooltip_text = tr("Inspect %s") % GameUiData.display_name(q)
			var qid := q.id
			b.pressed.connect(func() -> void: ui.select_person(qid))
			f.add_child(b)
		inner.add_child(f)
	if str(card.get("kind", "")) == "settlers" and w != null:
		var exp := int(card.get("expires", 0))
		if exp > w.tick:
			inner.add_child(GameUiStyle.label(tr("They wait until %s, day %d") % [GameUiData.clock_text(exp), exp / World.TICKS_PER_DAY + 1], "Hint"))
		if GameUi.has_command("set_auto_accept"):
			var auto := CheckBox.new()
			auto.text = tr("Always welcome settlers when a home fits")
			auto.focus_mode = Control.FOCUS_NONE
			auto.add_theme_font_size_override("font_size", GameUiStyle.FONT_CAPTION)
			auto.button_pressed = bool(w.get("auto_accept").get(ui.player_id(), false)) if "auto_accept" in w else false
			auto.toggled.connect(func(on: bool) -> void:
				if GameUi.set_pref("gameplay", "auto_accept_settlers", on):
					ui.toast(tr("Settlers are welcomed automatically when a home fits") if on else tr("You decide about every settler group"), "info")
					return
				ui.submit({"type": "set_auto_accept", "enabled": on}, func(r: Dictionary) -> void:
					if bool(r.get("ok", false)):
						ui.toast(tr("Settlers are welcomed automatically when a home fits") if on else tr("You decide about every settler group"), "info")))
			inner.add_child(auto)
	var actions := GameUiStyle.hbox(8)
	actions.alignment = BoxContainer.ALIGNMENT_END
	_add_actions(card, actions)
	inner.add_child(actions)
	return p


func _art(card: Dictionary) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(340, 118)
	holder.clip_contents = true
	var tex := UiIcons.card_art(str(card.get("art", "")))
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(r)
	else:
		var g := _painted(str(card.get("kind", "")))
		g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(g)
		var icon := TextureRect.new()
		icon.texture = UiIcons.glyph(str(card.get("glyph", "info")), 96)
		icon.custom_minimum_size = Vector2(72, 72)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		icon.offset_left = -36
		icon.offset_right = 36
		icon.offset_top = -36
		icon.offset_bottom = 36
		holder.add_child(icon)
	var close := GameUiStyle.button("✕", "HudButton", func() -> void: _close(card), tr("Put it in the chronicle"))
	close.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	close.offset_left = -40
	close.offset_top = 4
	close.offset_right = -6
	close.add_theme_stylebox_override("normal", GameUiStyle.flat(Color(0.1, 0.05, 0.0, 0.45), Color(0, 0, 0, 0), 0, 8, Vector4(8, 2, 8, 2)))
	holder.add_child(close)
	var top := GameUiStyle.flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0)
	top.corner_radius_top_left = 12
	top.corner_radius_top_right = 12
	return holder


## A warm painted backdrop when the card art is not there yet.
func _painted(kind: String) -> Control:
	var cols := {
		"birth": [Color("#f6d9a8"), Color("#e7a77a")], "wedding": [Color("#f7e3c2"), Color("#d9a0a8")],
		"death": [Color("#8a94a8"), Color("#4a5268")], "feud": [Color("#e0a070"), Color("#8a3a2a")],
		"tierup": [Color("#f8dd8a"), Color("#c98a3a")], "settlers": [Color("#f4d79a"), Color("#8fb85e")],
		"arrival": [Color("#f4d79a"), Color("#8fb85e")], "leaving": [Color("#d8c0a0"), Color("#8a6a4a")],
		"festival": [Color("#f8c870"), Color("#a8402e")], "petition": [Color("#f0d8a0"), Color("#7a6aa8")],
	}
	var pair: Array = cols.get(kind, [Color("#f3e5c4"), Color("#c9a86f")])
	var grad := Gradient.new()
	grad.set_color(0, pair[0])
	grad.set_color(1, pair[1])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.35)
	gt.fill_to = Vector2(1.1, 1.1)
	gt.width = 256
	gt.height = 96
	var r := TextureRect.new()
	r.texture = gt
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	return r


func _close(card: Dictionary) -> void:
	if str(card.get("kind", "")) == "settlers" and bool(card.get("actionable", false)):
		# Closing a settler card keeps the offer open: it comes back to the queue.
		dismiss(str(card["key"]))
		_keys.erase(str(card["key"]))
		history.pop_back()
		queue.append(card)
		_update_bar()
		return
	dismiss(str(card["key"]))


func _add_actions(card: Dictionary, row: HBoxContainer) -> void:
	var kind := str(card.get("kind", ""))
	var key := str(card["key"])
	match kind:
		VALLEY_COMPLETE:
			row.add_child(GameUiStyle.button(tr("Read the book"), "SecondaryButton", func() -> void:
				if ui.book != null:
					ui.book.open_book()
				dismiss(key)))
			row.add_child(GameUiStyle.button(tr("Celebrate"), "PrimaryButton", func() -> void:
				if ui.book != null:
					ui.book.open_victory()
				dismiss(key)))
		"landmark_done":
			var lm := str(card.get("landmark", ""))
			var tid := int(card.get("town", ui.town_id))
			if not lm.is_empty() and ui.landmark_choice != null:
				row.add_child(GameUiStyle.button(tr("Choose a bonus"), "PrimaryButton", func() -> void:
					ui.landmark_choice.show_for(tid, lm)))
		"settlers":
			var accept := GameUi.command_type(["accept_settlers", "settlers_accept", "answer_settlers", "settler_answer"])
			var decline := GameUi.command_type(["decline_settlers", "settlers_decline", "answer_settlers", "settler_answer"])
			var b_no := GameUiStyle.button(tr("Decline"), "SecondaryButton", func() -> void: _answer(card, decline, false))
			var b_yes := GameUiStyle.button(tr("Welcome them"), "PrimaryButton", func() -> void: _answer(card, accept, true))
			var free := int(ui.summary().get("free_beds", 0))
			var n := (card.get("members", []) as Array).size()
			b_yes.tooltip_text = tr("They move into a free home, or camp for up to 2 days until one is ready.") if free < n else tr("There are %d free beds.") % free
			if accept == "":
				b_yes.disabled = true
				b_no.disabled = true
				b_yes.tooltip_text = tr("Settler answers arrive with the families update")
			row.add_child(b_no)
			row.add_child(b_yes)
		"trade_offered", "contract_proposed", "merge_proposed":
			var tab := 3 if kind == "merge_proposed" else (1 if kind == "contract_proposed" else 0)
			row.add_child(GameUiStyle.button(tr("Later"), "SecondaryButton", func() -> void: dismiss(key)))
			row.add_child(GameUiStyle.button(tr("Open trade"), "PrimaryButton", func() -> void:
				ui.toggle_trade(tab)
				dismiss(key)))
		"feud":
			var md := PowersPanel.def("mediate")
			var type := PowersPanel.command_for(md)
			# The real price: mediation costs more in bigger towns (powers.json tier_cost).
			var cost := PowersPanel.price(ui.world(), {"type": "power_mediate", "feud": int(card.get("feud", 0)),
				"town": int(card.get("town", ui.town_id))})
			if cost < 0:
				cost = int(md.get("cost", 25))
			var b := GameUiStyle.button(tr("Mediate (%d faith)") % cost, "PrimaryButton", func() -> void:
				var cmd := {"type": type, "feud": card.get("feud", 0), "power": "mediate", "town": int(card.get("town", ui.town_id))}
				var ppl: Array = card.get("people", [])
				if not ppl.is_empty():
					cmd["person"] = int(ppl[0])
					cmd["target"] = int(ppl[0])
				ui.submit(cmd, func(r: Dictionary) -> void:
					if bool(r.get("ok", false)):
						dismiss(key)))
			b.disabled = type == ""
			b.tooltip_text = tr("Ends the feud if both sides trust you enough") if type != "" else tr("Mediation arrives with the faith update")
			row.add_child(GameUiStyle.button(tr("Later"), "SecondaryButton", func() -> void: dismiss(key)))
			row.add_child(b)
		"petition":
			# A prayer card answers like its row in Miracles -> Prayers: the
			# matching miracle opens aimed, nothing is cast before the pick.
			var pet := prayer_of(card)
			if card.has("batch") or pet == 0:
				row.add_child(GameUiStyle.button(tr("Later"), "SecondaryButton", func() -> void: dismiss(key)))
				row.add_child(GameUiStyle.button(tr("See prayers"), "PrimaryButton", func() -> void:
					ui.powers.open_prayers()
					dismiss(key)))
			else:
				var plan := MiracleTargets.petition_plan(ui.world(), ui.player_id(), ui.town_id, SimFaith.find_petition(ui.world(), pet))
				row.add_child(GameUiStyle.button(tr("Later"), "SecondaryButton", func() -> void: dismiss(key)))
				var ab := GameUiStyle.button(tr("Answer"), "PrimaryButton", func() -> void:
					ui.powers.answer_prayer(pet)
					dismiss(key))
				ab.name = "CardAnswer"
				ab.disabled = bool(plan["deed"]) or not bool(plan["ok"])
				ab.tooltip_text = str(plan["reason"]) if ab.disabled else tr("Opens the miracle that answers it, ready to cast")
				row.add_child(ab)
		_:
			var people: Array = card.get("people", [])
			if not people.is_empty():
				var first := int(people[0])
				row.add_child(GameUiStyle.button(tr("Show"), "SecondaryButton", func() -> void:
					ui.select_person(first)
					dismiss(key)))
			row.add_child(GameUiStyle.button(tr("OK"), "PrimaryButton", func() -> void: dismiss(key)))


## The open prayer a petition card is about (its petitioner's newest), 0 if none.
func prayer_of(card: Dictionary) -> int:
	var people: Array = card.get("people", [])
	var w := ui.world() if ui != null else null
	if people.is_empty() or w == null:
		return 0
	var t: Town = w.towns.get(int(card.get("town", ui.town_id)))
	if t == null:
		return 0
	var best := 0
	for pe in SimFaith.open_petitions(t):
		if int(pe["person"]) == int(people[0]) and int(pe["id"]) > best:
			best = int(pe["id"])
	return best


func _answer(card: Dictionary, type: String, yes: bool) -> void:
	if type == "":
		return
	var cmd := {"type": type, "town": int(card.get("town", ui.town_id)), "group": int(card.get("offer", 0)),
		"offer": card.get("offer", 0), "accept": yes}
	var key := str(card["key"])
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(tr("Welcome to the valley!") if yes else tr("They move on down the road."), "ok" if yes else "info")
			card["actionable"] = false
			card["text"] = str(card.get("text", "")) + "\n" + (tr("Accepted") if yes else tr("Declined"))
			dismiss(key))


func _fetch_backstory(card: Dictionary) -> void:
	var key := str(card["key"])
	if str(card.get("backstory", "")) != "":
		return
	if _stories.has(key):
		_set_story(key, str(_stories[key]))
		return
	var w := ui.world()
	var ids: Array = card.get("people", [])
	var text := ""
	var group := _offer_group(w, card)
	if ids.is_empty() and not group.is_empty() and ui.ai != null and ui.ai.has_method("group_backstory"):
		# Pending settler group (ai.md §6): one story for the whole group, by the
		# host's AI or the seeded fallback; clients route through the host.
		var gt: Variant = ui.ai.call("group_backstory", w, int(card.get("town", ui.town_id)), group)
		if gt is AiTicket:
			var gr: Dictionary = await (gt as AiTicket).wait()
			text = str(gr.get("text", ""))
	elif not ids.is_empty() and ui.ai != null and ui.ai.has_method("backstory"):
		var t: Variant = ui.ai.call("backstory", w, int(ids[0]))
		if t is AiTicket:
			var r: Dictionary = await (t as AiTicket).wait()
			text = str(r.get("text", ""))
	elif not ids.is_empty():
		text = AiPrompts.backstory_fallback(w, int(ids[0]))
	if text == "":
		text = procedural_backstory(card)
	_stories[key] = text
	card["backstory"] = text
	_set_story(key, text)


## The SIM settler group behind an offer card (World.pending_settlers), or one
## rebuilt from the card's members when the replica does not carry it.
static func _offer_group(w: World, card: Dictionary) -> Dictionary:
	var town_id := int(card.get("town", 0))
	var offer := int(card.get("offer", 0)) if typeof(card.get("offer", 0)) == TYPE_INT else 0
	if w != null and offer != 0:
		var g := SimMigration.find_group(w, town_id, offer)
		if not g.is_empty():
			return g
	var members: Array = card.get("members", [])
	if members.is_empty():
		return {}
	return {"id": offer, "kind": "family" if members.size() > 2 else ("couple" if members.size() == 2 else "single"),
		"family_name": str((members[0] as Dictionary).get("family_name", "")), "backstory_seed": int(card.get("seed", 0)),
		"members": members}


func _set_story(key: String, text: String) -> void:
	var wdg: Control = _widgets.get(key)
	if wdg == null or not is_instance_valid(wdg):
		return
	var story := wdg.find_child("Story", true, false) as Label
	if story != null:
		story.text = "“%s”" % text


const ORIGINS: Array[String] = ["from the river towns in the south", "over the mountain pass", "from a burnt-out farm in the east",
	"from the coast, following rumours of good soil", "from a crowded city", "after a hard winter in the north"]
const HOPES: Array[String] = ["a quiet place to raise their children", "fields of their own", "a fresh start",
	"a valley where the gods still listen", "neighbours they can trust", "work for willing hands"]


## Backstory without AI or person records (offers given as plain data).
static func procedural_backstory(card: Dictionary) -> String:
	var h := absi(int(card.get("seed", str(card.get("key", "")).hash())))
	var members: Array = card.get("members", [])
	var who := TranslationServer.translate("They")
	if members.size() == 1:
		who = str((members[0] as Dictionary).get("first_name", who))
	return TranslationServer.translate("%s came %s, hoping for %s.") % [who, TranslationServer.translate(ORIGINS[h % ORIGINS.size()]),
		TranslationServer.translate(HOPES[(h / 7) % HOPES.size()])]


# --- history --------------------------------------------------------------------------------

func _toggle_history() -> void:
	_hist_pop.visible = not _hist_pop.visible
	if _hist_pop.visible:
		_fill_history()


func _fill_history() -> void:
	GameUiStyle.clear(_hist_list)
	if history.is_empty():
		_hist_list.add_child(GameUiStyle.label(tr("Nothing yet. The story of your valley is just beginning."), "Caption", true))
		return
	for i in range(history.size() - 1, -1, -1):
		var c: Dictionary = history[i]
		var b := Button.new()
		b.theme_type_variation = "RowButton"
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon = UiIcons.glyph(str(c.get("glyph", "info")), 32)
		b.add_theme_constant_override("icon_max_width", 20)
		b.text = "%s · %s" % [tr("Day %d") % (int(c.get("tick", 0)) / World.TICKS_PER_DAY + 1), str(c.get("title", ""))]
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.clip_text = true
		b.tooltip_text = str(c.get("text", ""))
		var ppl: Array = c.get("people", [])
		if not ppl.is_empty():
			var first := int(ppl[0])
			b.pressed.connect(func() -> void: ui.select_person(first))
		_hist_list.add_child(b)


const SOUND_EVENTS := {
	"birth": "birth", "wedding": "wedding", "death": "death", "festival": "festival", "tierup": "tier_up",
	"settlers_arrived": "settlers_arrived", "feud_started": "feud",
}


## Stingers for big moments (Audio.on_event), a soft chime for decisions.
func _sound(card: Dictionary) -> void:
	var audio := ui.get_node_or_null("/root/Audio") if ui != null and ui.is_inside_tree() else null
	if audio == null:
		return
	var kind := str(card.get("kind", ""))
	if SOUND_EVENTS.has(kind) and audio.has_method("on_event"):
		audio.call("on_event", SOUND_EVENTS[kind], {})
	elif audio.has_method("play_ui"):
		audio.call("play_ui", "notification")
