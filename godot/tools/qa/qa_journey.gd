class_name QaJourney
extends RefCounted
## QA scenario: the new player's journey (plan §3 "first 20 minutes", ui.md §2)
## and the quick preset runs. Driven by QaDriver (tools/qa/qa_driver.gd).

var d: QaDriver


func _init(driver: QaDriver) -> void:
	d = driver


# --- the first 20 minutes ------------------------------------------------------------------

func run() -> void:
	if not await d.to_menu():
		return
	await d.shot("main_menu")
	if not await d.new_world("solo", 192, "wagon", d.opt("difficulty", "normal")):
		return
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	d.set_stage("first look")
	d.note("town %s, %d people, stock %s, tick %d" % [t.name, t.population, t.stock, w.tick])
	_check_hud()
	await d.seconds(1.0)
	await d.shot("game_start_tutorial")
	await d.measure("camp 1x", 8.0)
	if not u.tutorial.active:
		d.issue("tutorial is not running on a fresh wagon start")
	else:
		await d.click_text("Let's begin", u.tutorial)
		if u.tutorial.step != 1:
			d.issue("tutorial did not advance after 'Let's begin' (step %d)" % u.tutorial.step)

	# Two cottages near the wagon (tutorial step "roof").
	d.set_stage("place cottages")
	var homes_before: int = (SimTowns.index(w, t.id)["homes"] as Array).size()
	var c1 := await d.place("cottage", t.center + Vector2i(5, -4))
	var c2 := await d.place("cottage", t.center + Vector2i(-5, -4))
	await d.frames(10)
	d.ui().refresh_all()
	await d.frames(4)
	await d.shot("two_cottages_planned")
	if c1 == 0 or c2 == 0:
		d.issue("cottages not placed (%d, %d)" % [c1, c2])
	if u.tutorial.active and u.tutorial.step < 2:
		d.issue("tutorial still on step %d after two cottages" % u.tutorial.step)

	# The construction site in the inspector, the construction queue.
	if c1 != 0:
		u.select_structure(c1, true)
		await d.frames(20)
		await d.shot("inspector_site")
		await d.key(KEY_ESCAPE)
		await d.frames(3)
		if u.selection["kind"] != "":
			d.issue("Esc did not close the inspector")
		if d.top_screen() is PauseMenu:
			d.issue("Esc with an inspector open opened the pause menu")
			await d.key(KEY_ESCAPE)

	# Farm field and woodcutter (tutorial step "food").
	d.set_stage("place food and wood")
	var farm := await d.place("farm_field", t.center + Vector2i(-8, 8), 24)
	var wood_spot := _near_forest(w, t)
	var wc := await d.place("woodcutter", wood_spot, 14)
	if farm == 0 or wc == 0:
		d.issue("farm (%d) or woodcutter (%d) not placed" % [farm, wc])
	await d.shot("food_planned")

	# Speed up (key 3 = 5x) and watch the first cottage rise.
	d.set_stage("construction")
	await d.key(KEY_3)
	if int(d.game().get("speed")) != 5:
		d.issue("key 3 did not set 5x (speed %d)" % int(d.game().get("speed")))
	if c1 != 0:
		var mid := await d.until(func() -> bool:
			var s: Structure = d.world().structures.get(c1)
			return s == null or s.stage >= 1, 240.0, "cottage foundation")
		if mid:
			u.select_structure(c1, true)
			await d.frames(30)
			await d.shot("cottage_under_construction")
			u.select("", 0)
		var done := await d.until(func() -> bool:
			var s: Structure = d.world().structures.get(c1)
			return s == null or s.state == Structure.State.DONE, 420.0, "first cottage done")
		if done:
			d.note("first cottage done on day %.2f" % (float(d.world().tick) / World.TICKS_PER_DAY))
			u.select_structure(c1, true)
			await d.frames(30)
			await d.shot("cottage_done")
			u.select("", 0)
	_check_hud()

	# First harvest, first settlers, first prayer: play at 20x and react.
	d.set_stage("first settlers")
	await d.key(KEY_4)
	var settled := await _answer_settlers(true, 900.0)
	if not settled:
		d.issue("no settler card appeared")
	d.set_stage("first prayer")
	var prayed := await _answer_prayer(900.0)
	if not prayed:
		d.issue("could not answer a prayer")
	if d.opt("until", "") == "prayer":
		return
	d.set_stage("hamlet")
	set_hamlet_bot()
	var hamlet := await d.until(func() -> bool: return d.my_town().tier >= Town.Tier.HAMLET, 900.0, "hamlet tier")
	if hamlet:
		d.note("hamlet on day %.1f, pop %d" % [float(d.world().tick) / World.TICKS_PER_DAY, d.my_town().population])
		await d.frames(20)
		await d.shot("hamlet_reached")
		await d.key(KEY_3)
		await d.key(KEY_HOME)
		await d.measure("hamlet 5x", 8.0)
	await _tour("hamlet")

	# Autoplay to the village and the market town (the bot plays through Net like the UI).
	d.set_stage("to village")
	d.set_bot("greedy")
	d._turbo_ms = float(d.opt("turbo_ms", "18"))
	var village := await d.until(func() -> bool: return d.my_town().tier >= Town.Tier.VILLAGE, 1200.0, "village tier")
	if village:
		d.note("village on day %.1f, pop %d" % [float(d.world().tick) / World.TICKS_PER_DAY, d.my_town().population])
	d._turbo_ms = 0.0
	await d.frames(20)
	await d.key(KEY_HOME)
	await d.measure("village 20x", 10.0)
	await _tour("village")
	await _found_town()
	await _miracles()
	await _save_load_cycle()
	d.set_stage("to town")
	d.set_bot("greedy")
	d._turbo_ms = float(d.opt("turbo_ms", "18"))
	# Ten stages (plans/PROGRESSION_PLAN.md): the journey plays on to the market town (stage 4).
	var town := await d.until(func() -> bool: return d.my_town().tier >= Town.Tier.MARKET_TOWN, float(d.opt("town_timeout", "1500")), "market town stage")
	if town:
		d.note("market town on day %.1f, pop %d" % [float(d.world().tick) / World.TICKS_PER_DAY, d.my_town().population])
	d._turbo_ms = 0.0
	await d.frames(20)
	await _perf_town()
	await _tour("town")
	d.set_bot("")
	await _times_of_day("final")


## Frame times in the grown town: High and Medium, 1x and 20x, close and wide.
func _perf_town() -> void:
	var settings := d.get_node("/root/Settings")
	var start := str(settings.get("graphics_preset"))
	for preset: String in ["high", "medium"]:
		settings.call("set_graphics_preset", preset)
		d.app.call("apply_graphics")
		await d.key(KEY_HOME)
		await d.seconds(2.0)
		await d.key(KEY_1)
		await d.measure("town %s 1x" % preset, 8.0)
		await d.key(KEY_4)
		await d.measure("town %s 20x" % preset, 10.0)
		var rig := d.ui().camera_rig()
		if rig != null and "distance" in rig:
			rig.set("distance", 200.0)
			await d.seconds(1.5)
			await d.measure("town %s 20x wide" % preset, 8.0)
			await d.shot("town_wide_" + preset)
			rig.set("distance", 60.0)
	settings.call("set_graphics_preset", start)
	d.app.call("apply_graphics")


func set_hamlet_bot() -> void:
	# Until the hamlet the player keeps building homes and food; the bot does
	# what a player would, through Net.
	d.set_bot("greedy")


## A forest edge tile near the town (for the woodcutter).
func _near_forest(w: World, t: Town) -> Vector2i:
	var trees := w.tree_mask()
	var best := t.center + Vector2i(8, 0)
	var best_d := INF
	for dy in range(-t.radius, t.radius + 1):
		for dx in range(-t.radius, t.radius + 1):
			var p := t.center + Vector2i(dx, dy)
			if not w.in_bounds(p.x, p.y) or trees[w.index(p.x, p.y)] == 0:
				continue
			var dd := Vector2(dx, dy).length()
			if dd > 6.0 and dd < best_d:
				best_d = dd
				best = p
	# A step towards town, so the lodge stands at the edge.
	var dir := Vector2(t.center - best).normalized() * 4.0
	return best + Vector2i(roundi(dir.x), roundi(dir.y))


## Waits for an actionable settler card and clicks Welcome them / Decline.
func _answer_settlers(accept: bool, timeout_s: float) -> bool:
	var u := d.ui()
	var got := await d.until(func() -> bool:
		for c in d.ui().cards.shown:
			if str(c.get("kind", "")) == "settlers" and bool(c.get("actionable", false)):
				return true
		return false, timeout_s, "settler card")
	if not got:
		return false
	await d.key(KEY_SPACE)   # pause while reading, like a player
	await d.seconds(1.5)
	await d.shot("settler_card")
	var col := u.right_column
	var mins := PackedStringArray()
	for c in col.get_children():
		mins.append("%s=%d%s" % [c.name, int((c as Control).get_combined_minimum_size().y), "" if (c as Control).visible else "(hidden)"])
	d.note("card layout: overflow %.0f, column offsets %.0f..%.0f size %s, ui size %s, mins %s, shown %d, goals folded %s" % [
			u.cards.overflow(), col.offset_top, col.offset_bottom, col.size, u.size, ", ".join(mins), u.cards.shown.size(),
			u.goals_panel.collapsed])
	var pop := d.my_town().population
	var ok := await d.click_text("Welcome them" if accept else "Decline", u.cards)
	await d.key(KEY_SPACE)
	if accept:
		await d.until(func() -> bool: return d.my_town().population > pop, 120.0, "settlers moving in")
	d.note("settlers answered (accept=%s) on day %.2f, pop %d" % [accept, float(d.world().tick) / World.TICKS_PER_DAY, d.my_town().population])
	return ok


## Opens Miracles (F), the Prayers tab, and answers the first real petition
## a miracle can answer (prayers for a home are answered by building).
func _answer_prayer(timeout_s: float) -> bool:
	var u := d.ui()
	var got := await d.until(func() -> bool:
		var w := d.world()
		for pt in d.ui().powers.petitions(w):
			if bool(pt["derived"]):
				continue
			var plan := MiracleTargets.petition_plan(w, d.local_player(), d.ui().town_id, d.ui().powers._sim_petition(w, pt))
			if not bool(plan["deed"]):
				return true
		return false, timeout_s, "a prayer a miracle can answer")
	if not got:
		return false
	await d.key(KEY_SPACE)
	if not u.powers.visible:
		await d.key(KEY_F)
	if not u.powers.visible:
		d.issue("F did not open the miracles panel")
		u.powers.toggle()
	await d.click(u.powers._tab_prayers, "Prayers tab")
	u.powers.refresh()
	await d.frames(20)
	await d.shot("prayers")
	var btn: BaseButton = null
	var stack: Array[Node] = [u.powers]
	while not stack.is_empty() and btn == null:
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).text.begins_with(tr("Answer")) and (n as Button).is_visible_in_tree():
			btn = n as BaseButton
		for c in n.get_children():
			stack.append(c)
	var faith_before := float(u.summary().get("faith", 0.0))
	var ok := false
	if btn == null:
		d.issue("no Answer button in the prayers tab")
	else:
		ok = await d.click(btn, "Answer prayer")
		await QaTutorial.pick_first_choice(d, u.powers)
		await d.frames(10)
		d.note("prayer answered: faith %.0f -> %.0f" % [faith_before, float(d.ui().summary().get("faith", 0.0))])
	await d.key(KEY_F)
	if u.powers.visible:
		await d.key(KEY_ESCAPE)
	await d.key(KEY_SPACE)
	return ok


## HUD numbers agree with the world.
func _check_hud() -> void:
	var u := d.ui()
	var t := d.my_town()
	var s := u.summary()
	var w := d.world()
	if int(s.get("people", -1)) != SimTowns.residents(w, t.id).size():
		d.issue("HUD people %s vs residents %d" % [s.get("people"), SimTowns.residents(w, t.id).size()])
	for k in ["food", "wood", "stone", "tools"]:
		if s.has(k) and int(s[k]) != SimTowns.stock(t, k):
			d.issue("HUD %s %s vs stock %d" % [k, s[k], SimTowns.stock(t, k)])
	for key_name in u.hud_top._chips:
		var chip: Dictionary = u.hud_top._chips[key_name]
		var lab := chip.get("value") as Label
		if lab != null and lab.is_visible_in_tree() and (lab.text.contains("%") and lab.text.contains("%d") or lab.text.contains("nan") or lab.text.contains("inf")):
			d.issue("HUD chip %s shows '%s'" % [key_name, lab.text])


## Every panel once: register (3 tabs), family tree, inspector (person with
## chat fallback, home, workplace), alerts, goals, overlays, world map, help.
func _tour(tag: String) -> void:
	d.set_stage("tour " + tag)
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	await d.key(KEY_SPACE)
	if int(d.game().get("speed")) != 0:
		d.issue("Space did not pause")
	_check_hud()
	await d.key(KEY_HOME)
	await d.frames(30)
	await d.shot(tag + "_overview")
	# Register.
	await d.key(KEY_P)
	await d.frames(10)
	if not u.register.visible:
		d.issue("P did not open the register")
	else:
		await d.shot(tag + "_register_people")
		u.register.tabs.current_tab = 1
		u.register.refresh()
		await d.frames(6)
		await d.shot(tag + "_register_households")
		u.register.tabs.current_tab = 2
		var fam := ""
		var best := 0
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			var n := SimTowns.members(w, hh).size()
			if n > best:
				best = n
				fam = hh.name
		if fam == "":
			var pid0 := int(SimTowns.residents(w, t.id)[0])
			fam = (w.people[pid0] as Person).family_name
		u.register.show_family(fam)
		await d.frames(6)
		u.register.family.fit()
		await d.frames(4)
		await d.shot(tag + "_family_tree")
		await d.key(KEY_ESCAPE)
		await d.frames(3)
		if u.register.visible:
			d.issue("Esc did not close the register")
	# Inspector: an adult with chat, offline fallback.
	var pid := _pick_adult(w, t)
	if pid != 0:
		u.select_person(pid, true)
		await d.frames(20)
		if u.inspector._chat_input != null and u.inspector._chat_input.is_visible_in_tree():
			u.inspector._chat_input.text = "How are you today?"
			u.inspector._send(pid)
			var answered := await d.until(func() -> bool:
				var h: Array = d.ui().inspector._chat_history.get(pid, [])
				return not h.is_empty() and str(h[-1].get("reply", "")) != "", 30.0, "chat reply")
			if answered:
				var h: Array = u.inspector._chat_history.get(pid, [])
				d.note("chat reply (%s): %s" % [h[-1].get("source", "?"), str(h[-1].get("reply", "")).left(90)])
		await d.frames(10)
		await d.shot(tag + "_inspector_person")
		var p: Person = w.people[pid]
		var hh: Household = w.households.get(p.household_id)
		if hh != null and w.structures.has(hh.home_id):
			u.select_structure(hh.home_id, true)
			await d.frames(20)
			await d.shot(tag + "_inspector_home")
		u.select("", 0)
	# Alerts, goals.
	u.goals_panel.set_collapsed(false)
	u.refresh_all()
	await d.frames(6)
	var al := GameUiData.alerts(w, t, u.summary())
	var al_ids := PackedStringArray()
	for a in al:
		al_ids.append(str(a.get("id", "")))
	d.note("alerts: %s" % ", ".join(al_ids))
	# Overlays: cycle all with O.
	var seen: Array[String] = []
	for i in 12:
		await d.key(KEY_O)
		await d.frames(6)
		var cur := u.overlay_bar.current
		if cur == "" or seen.has(cur):
			break
		seen.append(cur)
		if cur in ["water", "happiness", "faith", "jobs"]:
			await d.shot("%s_overlay_%s" % [tag, cur])
	d.note("overlays cycled: %s" % ", ".join(seen))
	if u.overlay_bar.current != "":
		u.overlay_bar.set_overlay("")
	# World map.
	await d.key(KEY_M)
	await d.frames(10)
	if not u.world_map.visible:
		d.issue("M did not open the world map")
	else:
		await d.shot(tag + "_world_map")
		await d.key(KEY_ESCAPE)
	# Help.
	await d.key(KEY_F1)
	await d.frames(6)
	if not u.help.visible:
		d.issue("F1 did not open help")
	else:
		await d.shot(tag + "_help")
		await d.key(KEY_ESCAPE)
	await d.frames(3)
	if d.top_screen() != null:
		d.issue("a shell screen is open after the tour: %s" % d.top_screen().get_class())
	# Event cards history.
	d.note("cards shown %d, history %d" % [u.cards.shown.size(), u.cards.history.size()])
	await d.key(KEY_4)


func _pick_adult(w: World, t: Town) -> int:
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and p.inside == 0:
			return pid
	var r := SimTowns.residents(w, t.id)
	return int(r[0]) if not r.is_empty() else 0


## World map: click a free site, send founders (ECON send_founders).
func _found_town() -> void:
	d.set_stage("found a town")
	var u := d.ui()
	var w := d.world()
	var towns_before := w.towns.size()
	await d.key(KEY_SPACE)
	await d.key(KEY_M)
	await d.frames(10)
	var site: Dictionary = {}
	for st in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(st["id"]):
				taken = true
		if not taken:
			site = st
			break
	if site.is_empty():
		d.note("no free town site")
		await d.key(KEY_ESCAPE)
		await d.key(KEY_SPACE)
		return
	var canvas: Control = u.world_map._canvas
	var local := u.world_map._to_map(w, Vector2(site["tile"]) + Vector2(0.5, 0.5))
	await d.mouse_click(d.to_window(canvas.get_global_transform_with_canvas() * local))
	await d.frames(10)
	var dlg: ConfirmationDialog = null
	for c in u.get_children():
		if c is ConfirmationDialog and (c as Window).visible:
			dlg = c
	if dlg == null:
		d.issue("clicking a free site on the world map opened no founding dialog")
		await d.key(KEY_ESCAPE)
		await d.key(KEY_SPACE)
		return
	await d.shot("found_town_dialog")
	dlg.get_ok_button().pressed.emit()
	await d.frames(5)
	await d.key(KEY_SPACE)
	await d.key(KEY_4)
	var ok := await d.until(func() -> bool: return d.world().towns.size() > towns_before, 240.0, "the new town founded")
	if ok:
		d.note("a second town was founded: %d towns" % d.world().towns.size())
		await d.key(KEY_BRACKETRIGHT)
		await d.seconds(1.0)
		await d.shot("second_town")
		await d.key(KEY_BRACKETLEFT)
	if u.world_map.visible:
		u.world_map.close()


## Casts every power once through the miracles panel and the 3D target picker.
func _miracles() -> void:
	d.set_stage("miracles")
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	await d.key(KEY_SPACE)
	# Enough faith to try everything once (QA only).
	t.faith = maxf(t.faith, 2000.0)
	w.faith_pools[d.local_player()] = maxf(SimFaith.pool(w, d.local_player()), 2000.0)
	var idx := SimTowns.index(w, t.id)
	for p in PowersPanel.POWERS:
		var id := str(p["id"])
		var targets := _targets_for(w, t, idx, p)
		if targets.is_empty():
			d.note("power %s: no target in this town, skipped" % id)
			continue
		if not u.powers.visible:
			await d.key(KEY_F)
		var btn: Button = u.powers._btns.get(id)
		if btn == null:
			d.issue("power button %s missing" % id)
			continue
		if u.powers._tab_powers != null and not u.powers._powers_box.visible:
			await d.click(u.powers._tab_powers, "Miracles tab")
		await d.click(btn, "power " + id)
		if u.tool != "power":
			d.issue("power %s did not start targeting (tool=%s)" % [id, u.tool])
			continue
		var before := w.command_log.size()
		for tg: Vector2i in targets:
			if u.tool != "power":
				break
			await d.look_at_tile(Vector2(tg), 40.0)
			var sp := d.to_window(u.ghost.tile_to_screen(Vector2(tg)))
			d.mouse_move(sp)
			await d.frames(3)
			if tg == targets[0]:
				await d.shot("power_" + id)
			await d.mouse_click(sp)
			await d.frames(4)
			# Second targets (partner, workplace) come from a list now (ui.md §10).
			if u.powers.choice_menu.visible:
				await QaTutorial.pick_first_choice(d, u.powers)
		await d.key(KEY_SPACE)
		await d.frames(20)
		await d.key(KEY_SPACE)
		if w.command_log.size() == before:
			d.issue("power %s: no command was applied" % id)
		if u.tool == "power":
			u.build_tool.cancel()
	if u.powers.visible:
		await d.key(KEY_F)
	await d.key(KEY_SPACE)


## Target tiles for a power: [first target, second target?].
func _targets_for(w: World, t: Town, idx: Dictionary, p: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := _target_tile(w, t, idx, str(p["target"]), Vector2i(-1, -1))
	if first.x < 0:
		return out
	out.append(first)
	var second := str(p.get("second", ""))
	if second != "":
		var s2 := _target_tile(w, t, idx, second, first)
		if s2.x < 0:
			return []
		out.append(s2)
	return out


func _target_tile(w: World, t: Town, idx: Dictionary, kind: String, not_at: Vector2i) -> Vector2i:
	match kind:
		"person":
			for pid in SimTowns.residents(w, t.id):
				var p: Person = w.people[pid]
				var tile := Vector2i(p.pos.round())
				if p.inside == 0 and p.stage >= Person.Stage.ADULT and tile != not_at:
					return tile
		"site":
			for sid in idx["sites"]:
				var s: Structure = w.structures[sid]
				if not SimCatalog.is_road(SimCatalog.building(s.type)):
					return s.tile
		"field":
			for sid in idx["all"]:
				var s: Structure = w.structures[sid]
				if s.type == "farm_field" and s.state == Structure.State.DONE:
					return s.tile + s.footprint / 2
		"household":
			for sid in idx["homes"]:
				return (w.structures[sid] as Structure).tile
		"structure":
			for sid in idx["all"]:
				var s: Structure = w.structures[sid]
				var b := SimCatalog.building(s.type)
				if s.state == Structure.State.DONE and not SimCatalog.is_road(b) and str(b.get("category", "")) == "decoration":
					return s.tile
			for sid in idx["homes"]:
				return (w.structures[sid] as Structure).tile
		"tile":
			var spot := SimSetup.find_spot(w, t, "cottage", t.center + Vector2i(-10, 10), 20)
			if bool(spot.get("ok", false)):
				return spot["tile"]
	return Vector2i(-1, -1)


## Save from the pause menu, leave to the main menu, Load world, play.
func _save_load_cycle() -> void:
	d.set_stage("save and load")
	var g := d.game()
	var tick_before := d.world().tick
	var pop_before := d.my_town().population
	var hash_before := int(g.call("state_hash"))
	await d.key(KEY_ESCAPE)
	if not await d.until(func() -> bool: return d.top_screen() is PauseMenu, 3.0, "pause menu"):
		return
	await d.shot("pause_menu")
	await d.click_text("Save world")
	await d.frames(10)
	await d.click_text("Leave to main menu")
	await d.frames(5)
	await d.click_text("Leave")
	if not await d.until(func() -> bool: return d.top_screen() is MainMenu and d.world() == null, 10.0, "main menu after leaving"):
		return
	await d.seconds(0.5)
	await d.shot("menu_with_continue")
	if d.find_button("Continue") == null:
		d.issue("no Continue item in the main menu after saving")
	await d.click_text("Load world")
	if not await d.until(func() -> bool: return d.top_screen() is LoadDialog, 3.0, "load dialog"):
		return
	await d.seconds(0.5)
	await d.shot("load_dialog")
	await d.click_text("Play")
	if not await d.until(d.hud_ready, 60.0, "game after loading the save"):
		return
	await d.frames(10)
	var w := d.world()
	if w.tick != tick_before:
		d.note("loaded tick %d, saved at %d" % [w.tick, tick_before])
	if d.my_town().population != pop_before:
		d.issue("population after load %d != %d" % [d.my_town().population, pop_before])
	if w.tick == tick_before and int(g.call("state_hash")) != hash_before:
		d.issue("state hash differs after save/load at the same tick")
	await d.shot("after_load")


## Day, dusk and night shots of the town.
func _times_of_day(tag: String) -> void:
	d.set_stage("times of day " + tag)
	await d.key(KEY_SPACE)
	await d.key(KEY_HOME)
	await d.frames(20)
	for h: Array in [[10.5, "day"], [18.6, "dusk"], [22.5, "night"]]:
		d.set_hour(float(h[0]))
		await d.seconds(1.5)
		await d.shot("%s_%s" % [tag, h[1]])
	d.set_hour(-1.0)
	await d.key(KEY_SPACE)


# --- quick preset runs ----------------------------------------------------------------------

func quick() -> void:
	if not await d.to_menu():
		return
	var preset := d.opt("preset", "big_valley")
	var size := int(d.opt("size", "192"))
	var diff := d.opt("difficulty", "normal")
	var tag := "%s_%d_%s" % [preset, size, diff]
	if not await d.new_world("solo", size, preset, diff, false):
		return
	d.set_stage("quick " + tag)
	var u := d.ui()
	if u.tutorial.active:
		await d.click_text("Skip tutorial", u.tutorial)
	await d.key(KEY_4)
	d.set_bot("greedy")
	await d.shot(tag + "_start")
	var days := int(d.opt("days", "20"))
	d._turbo_ms = float(d.opt("turbo_ms", "18"))
	var w := d.world()
	var start_day := w.tick / World.TICKS_PER_DAY
	var last_day := start_day
	var line := PackedStringArray()
	while d.world() != null and d.world().tick / World.TICKS_PER_DAY < start_day + days:
		await d.frames(1)
		var day := d.world().tick / World.TICKS_PER_DAY
		if day != last_day:
			last_day = day
			var t := d.my_town()
			var s := u.summary()
			line.append("d%d pop%d t%d food%.1f h%.0f faith%.0f" % [day, t.population, t.tier, t.food_days,
					float(s.get("happiness", 0.0)), float(s.get("faith", 0.0))])
			if t.population == 0:
				d.issue("the town died out on day %d" % day)
				break
			if day % 5 == 0:
				d._turbo_ms = 0.0
				await d.frames(10)
				await d.shot("%s_day%d" % [tag, day])
				d._turbo_ms = float(d.opt("turbo_ms", "18"))
	d._turbo_ms = 0.0
	d.note("balance %s: %s" % [tag, " | ".join(line)])
	var tt := d.my_town()
	if tt.food_days < 0.5:
		d.issue("%s ends with %.1f food days" % [tag, tt.food_days])
	await _tour(tag)
	await _times_of_day(tag)
