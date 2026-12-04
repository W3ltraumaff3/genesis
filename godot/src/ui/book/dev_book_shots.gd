extends SceneTree
## Screenshots of the finale for review (docs/specs/ui.md §12). Two steps so
## the GPU lock is held only for the windowed part:
##   1. headless, no lock: simulate a valley and save it
##      godot --headless --path godot -s res://src/ui/book/dev_book_shots.gd -- prepare=<dir> [days=30]
##   2. windowed, GPU lock (docs/specs/README.md §5): load it, complete the
##      valley, capture the victory screen and book pages
##      godot --path godot --resolution 1920x1080 -s res://src/ui/book/dev_book_shots.gd -- world=<dir> [out=<dir>] [size=1600x900]
## Writes finale_*.jpg to docs/screenshots/ui/ (or out=). Also prints the
## buttons that lie outside the screen ("OFFSCREEN").

var game: Node
var ui: GameUi
var out_dir := ""
var offscreen := 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name + "="):
			return a.trim_prefix(name + "=")
	return fallback


func _run() -> void:
	var prep := _arg("prepare", "")
	if prep != "":
		_prepare(prep, int(_arg("days", "30")))
		quit(0)
		return
	var dir := _arg("world", "")
	out_dir = _arg("out", ProjectSettings.globalize_path("res://docs/screenshots/ui"))
	DirAccess.make_dir_recursive_absolute(out_dir)
	var res := Vector2i(1920, 1080)
	var size_arg := _arg("size", "")
	if size_arg != "":
		var parts := size_arg.split("x")
		res = Vector2i(parts[0].to_int(), parts[1].to_int())
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)
	root.size = res
	ShellPrefs.configure(false)
	ShellPrefs.apply_ui_scale(root)
	await _frames(3)
	for n in ["Settings", "Save"]:
		if root.get_node_or_null(n) == null:
			var node: Node = load("res://src/autoload/%s.gd" % n.to_lower()).new()
			node.name = n
			root.add_child(node)
	for which in ["solo", "coop"]:
		var path := dir.path_join("finale_%s.bin" % which)
		if not FileAccess.file_exists(path):
			print("missing ", path, " (run prepare= first)")
			continue
		await _shots(which, SimCodec.decode(FileAccess.get_file_as_bytes(path)))
	print("offscreen controls: ", offscreen)
	ShellPrefs.shutdown()
	quit(0)


## Headless: a solo valley played by the auto player (with miracles) and a
## small co-op valley of two towns, saved for the windowed run.
func _prepare(dir: String, days: int) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var solo := SimSetup.start_new_world(192, 410, "big_valley", [{"id": 1, "name": "Ada"}])
	(solo.towns[World.sorted_ids(solo.towns)[0]] as Town).name = "Willowvale"
	_play(solo, days)
	_save(solo, dir.path_join("finale_solo.bin"))
	var coop := SimSetup.start_new_world(192, 96, "coop", [{"id": 1, "name": "Ada"}, {"id": 2, "name": "Ben"}], "big_valley",
		"normal", true, 2)
	SimSetup.join_player(coop, 2, "Ben")
	_play(coop, maxi(4, days / 4))
	_save(coop, dir.path_join("finale_coop.bin"))


func _play(w: World, days: int) -> void:
	for day in days:
		for tid in World.sorted_ids(w.towns):
			var t: Town = w.towns[tid]
			for cmd in SimAutoPlayer.think(w, t, "greedy"):
				SimCommands.execute(w, t.founder_player if t.founder_player != 0 else 1, cmd)
		for h in 24:
			if h % 4 == 0:
				for tid in World.sorted_ids(w.towns):
					var t2: Town = w.towns[tid]
					for cmd in SimAutoPlayer.use_powers(w, t2):
						SimCommands.execute(w, t2.founder_player if t2.founder_player != 0 else 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
		print("day ", day + 1, " people ", w.people.size())


func _save(w: World, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(SimCodec.encode(w))
	f.close()
	print("saved ", path, " history ", var_to_bytes(w.history).size(), " bytes")


func _shots(which: String, w: World) -> void:
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	root.add_child(game)
	game.call("set_world", w, true)
	game.set("world_name", "Willowvale" if which == "solo" else "Two Rivers")
	game.call("set_speed", 0)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#5a6a48")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	root.add_child(ui)
	ui.tutorial.persist = false
	ui.book.export_dir = OS.get_temp_dir().path_join("genesis_book_shots")
	await _frames(10)
	ui.book.poll()
	SimHistory.valley_complete(w, ui.town_id, 1)
	ui.book.poll()
	await _frames(90)   # the screen's fade and rise
	await _shot("finale_%s_victory" % which)
	if which == "coop":
		_cleanup(backdrop)
		return
	ui.book.victory.read_requested.emit()
	var r := ui.book.reader
	await _frames(30)
	await _shot("finale_book_contents")
	var picks := {"founding": 1}
	for i in r.chapters().size():
		var ch: Dictionary = r.chapters()[i]
		if str(ch["kind"]) == "family" and not picks.has("family"):
			picks["family"] = i + 1
		elif str(ch["kind"]) == "lives":
			picks["lives"] = i + 1
		elif str(ch["kind"]) == "epilogue":
			picks["epilogue"] = i + 1
		elif str(ch["kind"]) == "era" and int(ch["key"].split(":")[2]) == 0:
			picks["founding"] = i + 1
	for k in ["founding", "family", "lives", "epilogue"]:
		if picks.has(k):
			r.show_spread(int(picks[k]))
			await _frames(20)
			await _shot("finale_book_" + k)
	r.close()
	ui.book.victory.back()
	await _frames(20)
	ui.toggle_register()
	await _frames(20)
	await _shot("finale_register_story")
	_cleanup(backdrop)


func _cleanup(backdrop: Node) -> void:
	ui.queue_free()
	backdrop.queue_free()
	game.queue_free()
	ui = null


func _shot(name: String) -> void:
	await _frames(4)
	_check_onscreen(name)
	var path := out_dir.path_join(name + ".jpg")
	if DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_jpg(path, 0.88)
	print("shot ", path)


## Buttons of the finale's own screens outside the window (the HUD has
## dev_ui_shots.gd for its layout).
func _check_onscreen(shot: String) -> void:
	var vp := root.get_visible_rect()
	var screen: Node = null
	for s in [ui.book.reader, ui.book.victory]:
		if s != null and is_instance_valid(s) and s.is_inside_tree() and not s.is_closing():
			screen = s
	if screen == null:
		return
	for n in screen.find_children("*", "BaseButton", true, false):
		var b := n as Control
		if not b.is_visible_in_tree() or b.size.x <= 0.0:
			continue
		var p := b.get_parent()
		var clipped := false
		while p != null:
			if p is ScrollContainer:
				clipped = true
				break
			p = p.get_parent()
		if clipped:
			continue
		if not vp.grow(1.0).encloses(b.get_global_rect()):
			print("OFFSCREEN ", shot, " '", b.get("text"), "' ", b.get_global_rect())
			offscreen += 1
