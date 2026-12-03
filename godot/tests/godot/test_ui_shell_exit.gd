extends TestCase
## Clean exit (docs/specs/ui.md §9): the real game boots headless in a child
## process (to the main menu, and with --quickstart into a solo world with the
## valley view, HUD and audio), quits through --quit-after and must not print
## Godot's shutdown leak report or any script error.

const AREAS := ["ui"]
const LEAK_MARKERS := ["were leaked at exit", "ObjectDB instances were leaked", "resources still in use at exit",
		"SCRIPT ERROR", "Parse Error"]


## Environment variables that hold Godot's user data root (Windows, Linux).
const DATA_VARS := ["APPDATA", "XDG_DATA_HOME"]

## The child's own user data root: the worlds it saves (quickstart) never
## land in the developer's real profile.
var data_dir := ""


func _boot(frames: int, extra: PackedStringArray) -> String:
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--quit-after", str(frames)])
	if not extra.is_empty():
		args.append("--")
		args.append_array(extra)
	data_dir = OS.get_temp_dir().path_join("genesis-test-exit-%d" % OS.get_process_id())
	_remove_tree(data_dir)
	DirAccess.make_dir_recursive_absolute(data_dir)
	var saved := {}
	for v: String in DATA_VARS:
		saved[v] = OS.get_environment(v) if OS.has_environment(v) else null
		OS.set_environment(v, data_dir)
	var out: Array = []
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	for v: String in DATA_VARS:
		if saved[v] == null:
			OS.unset_environment(v)
		else:
			OS.set_environment(v, str(saved[v]))
	assert_eq(code, 0, "exit code")
	return "
".join(PackedStringArray(out))


static func _files(dir: String, suffix: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(suffix):
			out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir.path_join(sub), suffix))
	return out


static func _remove_tree(dir: String) -> void:
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		_remove_tree(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


func _assert_clean(log: String, what: String) -> void:
	for m in LEAK_MARKERS:
		if log.contains(m):
			var line := ""
			for l in log.split("\n"):
				if l.contains(m):
					line = l.strip_edges()
					break
			fail("%s: '%s' at exit (%s)" % [what, m, line])


func test_menu_boot_quits_cleanly() -> void:
	_assert_clean(_boot(120, PackedStringArray()), "main menu")
	_remove_tree(data_dir)


func test_quickstart_game_quits_cleanly() -> void:
	var real_worlds := _files(ProjectSettings.globalize_path("user://worlds"), ".genesis")
	_assert_clean(_boot(900, PackedStringArray(["--quickstart"])), "quickstart world")
	# QA: every test run used to add a quickstart_N world to the real profile.
	assert_true(not _files(data_dir, ".genesis").is_empty(), "the child saved into its own user data dir")
	assert_eq(_files(ProjectSettings.globalize_path("user://worlds"), ".genesis"), real_worlds, "real worlds untouched")
	_remove_tree(data_dir)


func test_cleanup_resets_statics() -> void:
	var th := GenesisTheme.get_theme()
	assert_true(th != null)
	var script := load("res://src/ui/theme/genesis_theme.gd") as Script
	assert_true(AppCleanup.reset_static(script, "_cached"), "theme cache reset")
	assert_true(script.get("_cached") == null, "cache empty")
	assert_true(GenesisTheme.get_theme() != null, "rebuilt on demand")
	for path in AppCleanup.STATICS:
		if ResourceLoader.exists(path):
			var s := load(path) as Script
			for v in AppCleanup.STATICS[path]:
				assert_true(str(v) in _static_names(s), "%s declares static %s" % [path, v])


static func _static_names(s: Script) -> PackedStringArray:
	var out := PackedStringArray()
	var src := (s as GDScript).source_code if s is GDScript else ""
	for line in src.split("\n"):
		if line.begins_with("static var "):
			out.append(line.trim_prefix("static var ").get_slice(":", 0).get_slice("=", 0).strip_edges())
	return out
