extends SceneTree
## Screenshots of the in-game UI panels for review (needs the GPU lock,
## docs/specs/README.md §5):
##   godot --path godot --resolution 1920x1080 -s res://src/ui/hud/dev_ui_shots.gd [-- out=<dir>] [size=1280x720] [scale=1.5] [only=01,10,20]
## The window gets the game's canvas_items stretch and interface size
## (ShellPrefs.apply_ui_scale with scale= as the Settings interface size,
## prefs in memory only). Every shot also lists visible buttons that lie
## outside the screen, a build bar under a corner bar or side column, and a
## top bar wider than the screen ("OFFSCREEN"); headless runs (--headless)
## only print that layout check.
## Uses VIEW's valley (res://src/view/valley.tscn) as the backdrop when it is
## in the project, else a simple shaded terrain. Writes JPEGs to
## docs/screenshots/ui/ (or out=).

const VALLEY := "res://src/view/valley.tscn"

var game: Node
var ui: GameUi
var out_dir := ""
var suffix := ""
var rig: Node3D
var only: Array[String] = []
var offscreen := 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if not only.is_empty() and not only.has(name.left(2)):
		return
	# About a second of play: the HUD refreshes at 4 Hz and cards settle over
	# a few refreshes.
	for i in 4:
		ui._refresh(true)
		await _frames(2)
	await _frames(6)
	_check_onscreen(name)
	var path := out_dir.path_join("game_" + name + suffix + ".jpg")
	if DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_jpg(path, 0.88)
	else:
		var sizes := ""
		for c in ui.right_column.get_children():
			sizes += " %s=%s%s" % [c.name, (c as Control).size, "" if (c as Control).visible else "(hidden)"]
		print("layout ", name, sizes, " tool=", ui.tool, " hover=", ui.build_tool.hover, " tip=", ui.build_tool._tip.visible, ui.build_tool._tip.position, " ghost=", ui.ghost._ghost.visible, " screen=", ui.ghost.tile_to_screen(Vector2(ui.build_tool.hover)))
		if name.begins_with("02"):
			_dump(ui.goals_panel, 0)
	var cam := root.get_viewport().get_camera_3d()
	print("shot ", path, " cam ", cam.global_position if cam != null else Vector3.ZERO,
		" target ", rig.get("target") if rig != null else null, " dist ", rig.get("distance") if rig != null else null)


func _run() -> void:
	out_dir = ProjectSettings.globalize_path("res://docs/screenshots/ui")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.trim_prefix("out=")
		elif a.begins_with("suffix="):
			suffix = a.trim_prefix("suffix=")
		elif a.begins_with("only="):
			for o in a.trim_prefix("only=").split(",", false):
				only.append(o.left(2))
	DirAccess.make_dir_recursive_absolute(out_dir)
	var res := Vector2i(1920, 1080)
	var ui_scale := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("size="):
			var parts := a.trim_prefix("size=").split("x")
			res = Vector2i(parts[0].to_int(), parts[1].to_int())
		elif a.begins_with("scale="):
			ui_scale = a.trim_prefix("scale=").to_float()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)
	root.size = res
	ShellPrefs.configure(false)
	ShellPrefs.set_value("gameplay", "ui_scale", ui_scale, false)
	ShellPrefs.apply_ui_scale(root)
	await _frames(3)
	print("window ", root.size, " interface ", ui_scale, " content scale ", root.content_scale_factor, " logical ", root.get_visible_rect().size,
			" ", ShellPrefs.ui_scale_note(res, ui_scale))
	for n in ["Settings", "Save"]:
		if root.get_node_or_null(n) == null:
			var node: Node = load("res://src/autoload/%s.gd" % n.to_lower()).new()
			node.name = n
			root.add_child(node)
	game = root.get_node_or_null("Game")
	if game == null:
		game = load("res://src/autoload/game.gd").new()
		game.name = "Game"
		root.add_child(game)
	var w: World = game.call("start_new_world", 192, 11, "solo", [1], "big_valley")
	game.call("set_speed", 0)
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	t.name = "Meadowbrook"
	_stage_world(w, t)
	if ResourceLoader.exists(VALLEY):
		var valley: Node = (load(VALLEY) as PackedScene).instantiate()
		root.add_child(valley)
		if "time_override" in valley:
			valley.set("time_override", 10.5)
		rig = valley.get("camera_rig")
		if rig != null:
			if "edge_pan" in rig:
				rig.set("edge_pan", false)
			if "input_enabled" in rig:
				rig.set("input_enabled", false)
	else:
		rig = _fallback_backdrop(w)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	# Like main.gd: the HUD sits on its own canvas layer above the valley's
	# speech bubbles (layer 1).
	var hud_layer := CanvasLayer.new()
	hud_layer.name = "HudRoot"
	hud_layer.layer = 10
	root.add_child(hud_layer)
	hud_layer.add_child(ui)
	ui.tutorial.persist = false
	_look_at(Vector2(t.center) + Vector2(0, 4), 80.0)
	await _frames(40)
	await _scenes(w, t)
	print("offscreen controls: ", offscreen)
	var row := ui.hud_top.get_child(0) as Control
	var parts := ""
	for c in row.get_children():
		if c is Control and (c as Control).visible:
			parts += " %s=%d" % [c.name.left(14), int((c as Control).get_combined_minimum_size().x)]
	print("top bar fold ", ui.top_fit.fold, " width ", int(row.get_combined_minimum_size().x), ":", parts)
	ShellPrefs.shutdown()
	quit(0)


## Lists visible buttons (and popup windows) outside the screen or outside
## the scroll area that should show them.
func _check_onscreen(shot: String) -> void:
	var vp := ui.get_viewport_rect()
	for n in ui.find_children("*", "BaseButton", true, false):
		var b := n as Control
		if not b.is_visible_in_tree() or b.size.x <= 0.0:
			continue
		var r := b.get_global_rect()
		var clip: Control = null
		var p := b.get_parent()
		while p != null and p != ui:
			if p is Control and (p as Control).clip_contents:
				clip = p
				break
			p = p.get_parent()
		var area := vp
		if clip != null:
			# Inside a scroll area: the area must be on screen, the button may scroll.
			area = clip.get_global_rect()
			if not vp.grow(1.0).encloses(area):
				print("OFFSCREEN ", shot, " scroll area of ", b.name, " ", _path(b), " ", area)
				offscreen += 1
			continue
		if not vp.grow(1.0).encloses(r):
			print("OFFSCREEN ", shot, " ", b.get_class(), " '", (b as BaseButton).get("text") if "text" in b else "", "' ", _path(b), " ", r)
			offscreen += 1
	# The build bar sits between the overlay strip and the quick bar.
	if ui.build_bar.is_visible_in_tree():
		var br := ui.build_bar.get_global_rect()
		var qp := ui.powers.quick_panel.get_global_rect()
		if br.position.x / ui.scale.x < ui.overlay_bar.strip_right() - 1.0 or (qp.size.x > 0.0 and br.end.x > qp.position.x + 1.0):
			print("OFFSCREEN ", shot, " build bar overlaps a corner bar ", br, " strip ", ui.overlay_bar.strip_right(), " quick ", qp)
			offscreen += 1
		# Cards and the inspector end above the bar where they reach over it.
		for col: Control in [ui.right_column, ui.left_column]:
			var used := Rect2()
			for c in col.get_children():
				if c is Control and (c as Control).is_visible_in_tree() and (c as Control).size.y > 0.0:
					var cr := (c as Control).get_global_rect()
					used = cr if used.size == Vector2.ZERO else used.merge(cr)
			if used.size != Vector2.ZERO and used.grow(-1.0).intersects(br):
				print("OFFSCREEN ", shot, " ", col.name, " overlaps the build bar ", used, " bar ", br)
				offscreen += 1
	# The top bar row fits the screen (HudTopFit folds it first).
	var row := ui.hud_top.get_child(0) as Control
	if row.get_global_rect().end.x > vp.end.x + 1.0 or row.get_global_rect().position.x < -1.0:
		print("OFFSCREEN ", shot, " top bar ", row.get_global_rect(), " fold ", ui.top_fit.fold)
		offscreen += 1
	for n in ui.find_children("*", "Window", true, false):
		var win := n as Window
		if win.visible:
			var wr := Rect2(Vector2(win.position), Vector2(win.size))
			if not root.get_visible_rect().grow(1.0).encloses(wr):
				print("OFFSCREEN ", shot, " window ", win.title, " ", wr)
				offscreen += 1


func _path(n: Node) -> String:
	var parts: Array[String] = []
	var p := n
	while p != null and p != ui and parts.size() < 5:
		parts.push_front(str(p.name))
		p = p.get_parent()
	return "/".join(parts)


## Makes the town lively and complete enough to show every panel.
func _stage_world(w: World, t: Town) -> void:
	game.call("advance", 60 * 10)
	var spot := SimSetup.find_spot(w, t, "cottage", t.center + Vector2i(6, -6), 18)
	if not spot.is_empty():
		game.call("submit_command", 1, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": t.id})
	var spot2 := SimSetup.find_spot(w, t, "farm_field", t.center + Vector2i(-10, -8), 20)
	if not spot2.is_empty():
		game.call("submit_command", 1, {"type": "place_blueprint", "building": "farm_field", "tile": spot2["tile"], "rotation": spot2["rotation"], "town": t.id})
	game.call("advance", 90)
	# A grandparent generation for the family tree (remembered, not alive).
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		var members := SimTowns.members(w, hh)
		var kids := 0
		for m in members:
			if not m.parent_ids.is_empty():
				kids += 1
		if kids >= 2:
			var parent: Person = null
			for m in members:
				if m.parent_ids.is_empty() and m.stage >= Person.Stage.ADULT:
					parent = m
					break
			if parent == null:
				continue
			var gp: Array[int] = []
			for sex in [Person.Sex.MALE, Person.Sex.FEMALE]:
				var g := Person.new()
				g.id = w.new_id()
				g.first_name = "Aldric" if sex == Person.Sex.MALE else "Mathilde"
				g.family_name = parent.family_name
				g.sex = sex
				g.birth_tick = parent.birth_tick - World.TICKS_PER_DAY * World.DAYS_PER_YEAR * 28
				g.stage = Person.Stage.ELDER
				g.alive = false
				g.appearance_seed = 4242 + sex
				g.town_id = t.id
				w.people[g.id] = g
				gp.append(g.id)
			(w.people[gp[0]] as Person).partner_id = gp[1]
			(w.people[gp[1]] as Person).partner_id = gp[0]
			parent.parent_ids = PackedInt32Array(gp)
			w.mark_people_changed()
			break


func _look_at(tile: Vector2, dist: float) -> void:
	var w: World = game.get("world")
	var pos := Vector3((tile.x + 0.5) * World.TILE_SIZE, 0.0, (tile.y + 0.5) * World.TILE_SIZE)
	pos.y = ui.ghost.height_at(pos.x, pos.z) if ui != null else w.tile_to_world(tile).y
	# Look down steeply (the towns sit in valleys), then pick the yaw with the
	# clearest view: the camera over low ground, no hill or tree in between.
	if rig != null and "pitch_offset" in rig:
		rig.set("pitch_offset", deg_to_rad(24.0))
		rig.set("distance", dist)
		if rig.has_method("snap"):
			rig.call("snap")
	var best_yaw := 0.0
	var best := INF
	for k in 12:
		var yaw := deg_to_rad(30.0 * k)
		var pitch := deg_to_rad(42.0)
		if rig != null and rig.has_method("pitch_for"):
			pitch = float(rig.call("pitch_for", dist))
		var worst := -INF
		var trees := w.tree_mask()
		for i in range(1, 11):
			var f := float(i) / 10.0
			var p := pos + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist * f
			var tx := clampi(int(p.x / World.TILE_SIZE), 0, w.size - 1)
			var tz := clampi(int(p.z / World.TILE_SIZE), 0, w.size - 1)
			var ground := ui.ghost.height_at(p.x, p.z) if ui != null else w.height_at(tx, tz)
			var top := ground + (14.0 if trees[w.index(tx, tz)] != 0 else 0.0)
			worst = maxf(worst, top - p.y)
		if worst < best:
			best = worst
			best_yaw = yaw
	if rig != null and "target" in rig:
		rig.set("target", pos)
		if "distance" in rig:
			rig.set("distance", dist)
		if "yaw" in rig:
			rig.set("yaw", best_yaw)
		if rig.has_method("snap"):
			rig.call("snap")


func _screen_of(tile: Vector2i) -> Vector2:
	return ui.ghost.tile_to_screen(Vector2(tile))


func _move_mouse(tile: Vector2i) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _screen_of(tile)
	ui.build_tool.handle_input(e)


func _scenes(w: World, t: Town) -> void:
	ui.goals_panel.set_collapsed(false)
	ui.refresh_all()
	# 1. Overview with the tutorial card.
	ui.tutorial.active = true
	ui.tutorial.step = 1
	ui.tutorial._show()
	await _shot("01_hud_overview")
	ui.tutorial.active = false
	ui.tutorial.visible = false
	# 2. Alerts with a cause chain.
	t.stock["food"] = 12
	SimTowns.update_stats(w, t)
	ui.refresh_all()
	game.call("advance", 61)
	var al := GameUiData.alerts(w, t, GameUiData.summary(w, t))
	ui.alerts._open_id = str(al[0]["id"]) if not al.is_empty() else "food"
	for a in al:
		if str(a["id"]).begins_with("food"):
			ui.alerts._open_id = str(a["id"])
	ui.alerts._sig = ""
	ui.alerts.refresh()
	await _shot("02_alerts_cause_chain")
	t.stock["food"] = 220
	SimTowns.update_stats(w, t)
	ui.alerts._open_id = ""
	ui.refresh_all()
	# 3. Placement ghost: valid and invalid.
	ui.build_bar.set_category("homes")
	var spot := SimSetup.find_spot(w, t, "cottage", t.center + Vector2i(-4, 8), 18)
	ui.build_tool.start_place("cottage")
	var anchor: Vector2i = spot.get("tile", t.center) + Vector2i(0, 0)
	_look_at(Vector2(anchor), 56.0)
	await _frames(10)
	_move_mouse(anchor)
	await _shot("03_build_ghost_valid")
	var bad := _find_bad_tile(w, t)
	_look_at(Vector2(bad), 56.0)
	await _frames(10)
	_move_mouse(bad)
	await _shot("04_build_ghost_blocked")
	# 4. Road drag.
	ui.build_tool.start_place("road_dirt")
	var a := t.center + Vector2i(-6, 12)
	_look_at(Vector2(a + Vector2i(4, 0)), 60.0)
	await _frames(10)
	_move_mouse(a)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = _screen_of(a)
	ui.build_tool.handle_input(press)
	_move_mouse(a + Vector2i(9, 5))
	await _shot("05_road_drag")
	ui.build_tool.cancel()
	_look_at(Vector2(t.center) + Vector2(0, 4), 80.0)
	await _frames(10)
	# 5. Construction queue.
	ui.build_bar._toggle_sites()
	await _shot("06_construction_queue")
	ui.build_bar._toggle_sites()
	# 6. Inspector: person with chat.
	var pid := _pick_adult(w, t)
	ui.inspector._chat_history[pid] = [{"god": "How is the harvest coming along?", "reply": "Slow, if I'm honest. The new field is staked out but we're short of hands. Give us a few more days and the barley will turn.", "source": "ai"}]
	ui.select_person(pid, true)
	await _frames(20)
	ui.refresh_all()
	await _shot("07_inspector_person")
	# 7. Inspector: construction site and building.
	var site := 0
	for sid in SimTowns.index(w, t.id)["sites"]:
		if not SimCatalog.is_road(SimCatalog.building((w.structures[sid] as Structure).type)):
			site = sid
			break
	if site != 0:
		ui.select_structure(site, true)
		await _frames(20)
		ui.refresh_all()
		await _shot("08_inspector_site")
	var home := int(SimTowns.index(w, t.id)["homes"][0])
	ui.select_structure(home, true)
	await _frames(20)
	ui.refresh_all()
	await _shot("09_inspector_home")
	ui.select("", 0)
	# 8. Register tabs.
	ui.toggle_register(0)
	ui.register.people.rebuild()
	await _shot("10_register_people")
	ui.register.tabs.current_tab = 1
	ui.register.refresh()
	await _shot("11_register_households")
	var fam := ""
	for pid2 in w.people:
		if not (w.people[pid2] as Person).alive:
			fam = (w.people[pid2] as Person).family_name
	ui.register.show_family(fam if fam != "" else (w.people[pid] as Person).family_name)
	await _frames(4)
	ui.register.family.fit()
	await _shot("12_register_family_tree")
	ui.register.close()
	# 9. Event cards.
	var kids: Array = []
	for p2 in w.person_ids():
		if (w.people[p2] as Person).stage == Person.Stage.CHILD:
			kids.append(p2)
	if not kids.is_empty():
		ui.cards.push(EventFeed.make("birth", w.tick - 30, t.id, "%s is born" % GameUiData.display_name(w.people[kids[0]]),
			"The whole lane came by with soup and blankets.", [kids[0]]))
	ui.cards.push(EventFeed.make("tierup", w.tick, t.id, "%s is now a hamlet!" % t.name, "New buildings are unlocked and more settlers will come.", []))
	ui.goals_panel.set_collapsed(true)
	if GameUiData.has_sim("SimMigration", "make_group"):
		GameUiData.sim_call("SimMigration", "make_group", [w, t, w.rng.stream("migration")])
		ui.feed.poll(w)
	ui.refresh_all()
	await _frames(30)
	await _shot("13_event_cards")
	ui.cards.clear_all()
	ui.goals_panel.set_collapsed(false)
	# 10. Overlays.
	ui.overlay_bar.set_overlay("water")
	await _frames(6)
	await _shot("14_overlay_water")
	ui.overlay_bar.set_overlay("happiness")
	await _frames(6)
	await _shot("15_overlay_happiness")
	ui.overlay_bar.set_overlay("")
	# 11. Miracles and prayers.
	ui.powers.toggle()
	await _shot("16_miracles")
	ui.powers._tab_prayers.emit_signal("pressed")
	ui.powers._tab_prayers.button_pressed = true
	await _shot("17_prayers")
	ui.powers.visible = false
	# 12. World map and help.
	ui.toggle_world_map()
	await _frames(4)
	await _shot("18_world_map")
	ui.world_map.close()
	ui.help.visible = true
	ui.help.open()
	await _shot("19_help")
	ui.help.visible = false
	# 13. Toasts while the register is open stay below its title bar, tabs and
	# filter pills.
	ui.toggle_register(0)
	ui.toast(tr("Saved Meadowbrook"), "ok")
	ui.toast(tr("Not enough wood: the cart needs 30"), "error")
	await _shot("20_register_toasts")
	ui.register.close()
	# 14. Send founders from the world map: the cart against the stock.
	t.stock["wood"] = 12
	ui.toggle_world_map()
	await _frames(4)
	var free_site := -1
	for ts in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(ts["id"]):
				taken = true
		if not taken and not w.reserved_sites.has(int(ts["id"])):
			free_site = int(ts["id"])
			break
	if free_site >= 0:
		ui.world_map.site_clicked(w, free_site)
		await _shot("21_send_founders_short")
		for c in ui.get_children():
			if c is ConfirmationDialog:
				c.queue_free()
	ui.world_map.close()
	# 15. Miracles on a person picked in the register, and the partner chooser.
	await _miracle_target_shots(w, t)
	# 16. Living villagers: a prayer answered from the Prayers tab, dreams, bubbles.
	await _living_shots(w, t)
	# 17. Every build bar category, scrolled end to end (cropped to the bar).
	await _build_bar_shots(t)


func _miracle_target_shots(w: World, t: Town) -> void:
	if not only.is_empty() and not only.has("22") and not only.has("23") and not only.has("24"):
		return
	var single := 0
	for pid in SimTowns.residents(w, t.id):
		if SimSocial.can_court(w, w.people[pid]) and MiracleTargets.nudge_partners(w, w.people[pid]).size() >= 2:
			single = pid
			break
	if single == 0:
		# Newcomers looking for love, so the chooser has choices.
		var hh := SimPeople.create_household(w, t, "Ashdown")
		single = SimPeople.create(w, t, hh, Person.Sex.FEMALE, 24.0, t.center).id
		for k in 3:
			var hk := SimPeople.create_household(w, t, ["Brook", "Cole", "Marsh"][k])
			var q := SimPeople.create(w, t, hk, Person.Sex.MALE, 22.0 + k * 5.0, t.center)
			SimEcon.add_affection(w, w.people[single], q, 10.0 + 20.0 * k)
		w.mark_people_changed()
	w.faith_pools[ui.player_id()] = maxf(200.0, SimFaith.pool(w, ui.player_id()))
	ui.powers.open_for(single)
	await _shot("22_miracles_target")
	ui.powers.use("nudge")
	await _frames(4)
	await _shot("23_miracles_choice")
	ui.powers.choice_menu.hide()
	ui.powers.visible = false
	# The register: Single filter, a faith button on every row.
	ui.toggle_register(0)
	ui.register.people.filter = "single"
	(ui.register.people._filter_btns["single"] as Button).button_pressed = true
	ui.register.people.rebuild()
	await _shot("24_register_single")
	ui.register.people.filter = "all"
	ui.register.close()


func _living_shots(w: World, t: Town) -> void:
	if not only.is_empty() and not only.has("25") and not only.has("26") and not only.has("27") and not only.has("28") \
			and not only.has("29") and not only.has("30"):
		return
	w.faith_pools[ui.player_id()] = maxf(300.0, SimFaith.pool(w, ui.player_id()))
	# A lonely single prays for a partner; a feuding elder and a sick child's mother pray too.
	var hh := SimPeople.create_household(w, t, "Larkin")
	var lonely := SimPeople.create(w, t, hh, Person.Sex.FEMALE, 27.0, t.center)
	lonely.needs["social"] = 25.0
	for k in 2:
		var hk := SimPeople.create_household(w, t, ["Wrenley", "Finchley"][k])
		var q := SimPeople.create(w, t, hk, Person.Sex.MALE, 26.0 + k * 4.0, t.center)
		SimEcon.add_affection(w, lonely, q, 35.0 - 15.0 * k)
	w.mark_people_changed()
	for c: Array in SimFaith.candidates(w, t):
		if str(c[0]) == "partner" and int(c[1]) == lonely.id:
			SimFaith.add_petition(w, t, "partner", lonely.id, lonely.household_id, str(c[3]), c[4])
	var added := 0
	for c: Array in SimFaith.candidates(w, t):
		if added < 2 and str(c[0]) in ["heal", "work", "feud", "grief", "child", "inspire"] and not SimPetitions.has_open(t, c):
			SimFaith.add_petition(w, t, str(c[0]), int(c[1]), int(c[2]), str(c[3]), c[4])
			added += 1
	# Dreams for a few people so the register column has something to show.
	var shown := 0
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if shown < 12 and p.stage >= Person.Stage.ADULT and not SimLifeGoals.has_goal(p):
			if not SimLifeGoals.offer(w, p).is_empty():
				SimLifeGoals.choose(w, p, SimLifeGoals.utility_pick(p), "sim")
				shown += 1
	SimLifeGoals.offer(w, lonely)
	SimLifeGoals.choose(w, lonely, "marry", "ai")
	# 25: the Prayers tab.
	ui.powers.visible = true
	ui.powers._tab_prayers.button_pressed = true
	ui.powers._tab_prayers.pressed.emit()
	ui.powers._sig = ""
	await _shot("25_prayers_answer")
	# 26: Answer opens Nudge hearts with the suggested partner first.
	for pe in t.petitions:
		if str(pe["kind"]) == "partner" and str(pe["state"]) == "open":
			ui.powers.answer_prayer(int(pe["id"]))
	await _frames(4)
	await _shot("26_prayer_answer_choice")
	if ui.powers.choice_menu.visible:
		ui.powers.choose(0)
		game.call("apply_pending")
	ui.powers._tab_prayers.button_pressed = true
	ui.powers._tab_prayers.pressed.emit()
	ui.powers._sig = ""
	await _frames(4)
	var sc := ui.powers._prayers_box.get_parent() as ScrollContainer
	if sc != null:
		sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)
	await _shot("27_prayer_thanks")
	ui.powers.visible = false
	# 28: dreams in the register and the inspector.
	ui.toggle_register(0)
	ui.register.people.rebuild()
	await _shot("28_register_dreams")
	ui.register.close()
	ui.select_person(lonely.id, false)
	ui.inspector.refresh()
	await _shot("29_inspector_dream")
	# 30: bubbles: a little crowd chatting near the centre, close up.
	var spot := Vector2(t.center) + Vector2(3, 6)
	var crowd: Array[Person] = []
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if crowd.size() < 6 and p.stage >= Person.Stage.TEEN and p.alive:
			crowd.append(p)
	for k in crowd.size():
		var p := crowd[k]
		p.steps.clear()
		p.inside = 0
		p.action = "socialize"
		p.anim = "talk"
		p.activity = "Chatting"
		p.pos = spot + Vector2(float(k % 3) * 1.6, float(k / 3) * 1.8)
		p.prev_pos = p.pos
	if crowd.size() >= 2:
		SimEcon.add_affection(w, crowd[0], crowd[1], 45.0)
	if crowd.size() >= 5:
		SimEvents.add(w, "petition_answered", t.id, "%s thanks the god: \"You heard me! Thank you, holy one.\"" % SimEvents.full_name(crowd[4]),
			[crowd[4].id], [], {"thanks": "You heard me! Thank you, holy one.", "kind": "inspire", "state": "answered"})
	ui.inspector.visible = false
	_look_at(spot + Vector2(1.5, 1), 26.0)
	await _frames(60)
	var vb: ValleyBubbles = null
	for n in root.find_children("Bubbles", "ValleyBubbles", true, false):
		vb = n
	# Bubbles live 5-7 s and a person waits 25 s to speak again: on a slow
	# machine a fixed frame count can land in a gap, so wait for them.
	for i in 40:
		if vb == null or vb.shown() >= 2:
			break
		await _frames(15)
	if vb != null:
		var vis := (vb.people.visible_people(ValleyBubbles.MAX_DIST, root.get_camera_3d()) as Dictionary) if vb.people != null else {}
		print("bubbles: shown %d, active %d, visible people %d, enabled %s" % [vb.shown(), vb.picker.active.size(), vis.size(), vb.enabled])
	await _shot("30_bubbles")


## 31_build_<category>_<n>: the build bar of every category, page by page,
## at a mid-game stage (some cards open, later ones locked), cropped to the
## bar so all cards of all stages can be reviewed at once.
func _build_bar_shots(t: Town) -> void:
	if not only.is_empty() and not only.has("31"):
		return
	var keep := t.tier
	t.tier = Town.Tier.CITY
	for cat in BuildBar.CATEGORIES:
		ui.build_bar.set_category(cat)
		ui.build_bar.refresh()
		await _frames(4)
		var sc: ScrollContainer = ui.build_bar._scroll
		var page := maxf(sc.size.x - 60.0, 200.0)
		var total := float(ui.build_bar._items.get_combined_minimum_size().x)
		var k := 0
		var pos := 0.0
		while true:
			sc.scroll_horizontal = int(pos)
			await _frames(4)
			var name := "31_build_%s_%d" % [cat, k]
			_check_onscreen(name)
			_check_cards(name)
			if DisplayServer.get_name() != "headless":
				var img := root.get_texture().get_image()
				var r := Rect2i(ui.build_bar.get_global_rect().grow(8.0)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
				img.get_region(r).save_jpg(out_dir.path_join("game_" + name + suffix + ".jpg"), 0.9)
			print("shot ", name)
			k += 1
			pos += page
			if pos >= total - sc.size.x + page or k > 12:
				break
	t.tier = keep
	ui.build_bar.set_category("homes")


## Card contents that do not fit their card (names may trim, costs must not).
func _check_cards(shot: String) -> void:
	for id in ui.build_bar._item_btns:
		var btn: Button = ui.build_bar._item_btns[id]["button"]
		var v := btn.get_child(0) as Control
		var need := v.get_combined_minimum_size()
		if need.x > btn.size.x - 11.0 or need.y > btn.size.y - 11.0:
			print("OFFSCREEN ", shot, " card ", id, " content ", need, " card ", btn.size)
			offscreen += 1
	for g in ui.build_bar._items.get_children():
		var head := (g as Control).find_children("*", "Label", true, false)
		if not head.is_empty() and (head[0] as Label).get_line_count() > 1:
			print("OFFSCREEN ", shot, " stage header wraps ", (head[0] as Label).text)
			offscreen += 1


func _pick_adult(w: World, t: Town) -> int:
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and not GameUiData.children_of(w, pid).is_empty() and p.inside == 0:
			return pid
	return int(SimTowns.residents(w, t.id)[0])


## A tile near town where a cottage can't go (water, slope or occupied).
func _find_bad_tile(w: World, t: Town) -> Vector2i:
	for r in range(4, t.radius):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var tile := t.center + Vector2i(dx, dy)
				if not w.in_bounds(tile.x, tile.y):
					continue
				if w.ground[w.index(tile.x, tile.y)] == World.Ground.WATER:
					return tile
	var s: Structure = w.structures[int(SimTowns.index(w, t.id)["homes"][0])]
	return s.tile


# --- fallback backdrop (no VIEW in the project) ---------------------------------

func _fallback_backdrop(w: World) -> Node3D:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color("#6a9ad0")
	mat.sky_horizon_color = Color("#e8d8b8")
	mat.ground_horizon_color = Color("#c8b898")
	sky.sky_material = mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	sun.light_color = Color("#fff1d8")
	root.add_child(sun)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := w.size
	var cols := {World.Ground.WATER: Color("#4f8fc4"), World.Ground.ROCK: Color("#9a948a"), World.Ground.FIELD: Color("#d8b860"),
		World.Ground.FOREST_FLOOR: Color("#4f6f2a"), World.Ground.ROAD_DIRT: Color("#9a7a52"), World.Ground.ROAD_PAVED: Color("#b0a690"),
		World.Ground.SAND: Color("#d8c690"), World.Ground.DIRT: Color("#a89062"), World.Ground.MEADOW: Color("#9cba5a")}
	for y in n - 1:
		for x in n - 1:
			var c: Color = cols.get(int(w.ground[w.index(x, y)]), Color("#7fa64a"))
			var p00 := Vector3(x * 2 + 1, w.height_at(x, y), y * 2 + 1)
			var p10 := Vector3(x * 2 + 3, w.height_at(x + 1, y), y * 2 + 1)
			var p01 := Vector3(x * 2 + 1, w.height_at(x, y + 1), y * 2 + 3)
			var p11 := Vector3(x * 2 + 3, w.height_at(x + 1, y + 1), y * 2 + 3)
			for v in [p00, p10, p11, p00, p11, p01]:
				st.set_color(c)
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	mi.material_override = m
	root.add_child(mi)
	for sid in w.structures:
		var s: Structure = w.structures[sid]
		var b := SimCatalog.building(s.type)
		if SimCatalog.is_road(b) or SimCatalog.is_field(b):
			continue
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var hgt := 4.0 if s.state == Structure.State.DONE else 0.6
		bm.size = Vector3(s.footprint.x * 2 - 0.6, hgt, s.footprint.y * 2 - 0.6)
		box.mesh = bm
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color("#e8dcc0") if s.state == Structure.State.DONE else Color("#b89a6a")
		box.material_override = bmat
		var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5
		box.position = Vector3(c.x * 2, w.height_at(int(c.x), int(c.y)) + hgt * 0.5, c.y * 2)
		root.add_child(box)
	var r := Node3D.new()
	r.set_script(_rig_script())
	root.add_child(r)
	return r


func _rig_script() -> GDScript:
	var s := GDScript.new()
	s.source_code = "extends Node3D\nvar target := Vector3.ZERO\nvar distance := 60.0\nvar yaw := 0.0\nvar cam: Camera3D\n" + \
		"func _ready() -> void:\n\tcam = Camera3D.new()\n\tcam.fov = 42.0\n\tcam.far = 3000.0\n\tadd_child(cam)\n\tcam.make_current()\n\tsnap()\n" + \
		"func snap() -> void:\n\tvar pitch := deg_to_rad(48.0)\n\tvar off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance\n" + \
		"\tcam.global_position = target + off\n\tcam.look_at(target, Vector3.UP)\n" + \
		"func _process(_d: float) -> void:\n\tsnap()\n"
	s.reload()
	return s


func _dump(n: Node, d: int) -> void:
	if n is Control and (n as Control).visible and (n as Control).get_combined_minimum_size().y > 120:
		print("  ".repeat(d), n.get_class(), " ", n.name, " size ", (n as Control).size, " min ", (n as Control).get_combined_minimum_size(), " ", (n as Label).text.left(30) if n is Label else "")
	for c in n.get_children():
		_dump(c, d + 1)
