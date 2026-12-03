extends TestCase
## Clean exit (docs/specs/ui.md §9): the real game boots headless in a child
## process (to the main menu, and with --quickstart into a solo world with the
## valley view, HUD and audio), quits through --quit-after and must not print
## Godot's shutdown leak report or any script error.

const AREAS := ["ui"]
const LEAK_MARKERS := ["were leaked at exit", "ObjectDB instances were leaked", "resources still in use at exit",
		"SCRIPT ERROR", "Parse Error"]


func _boot(frames: int, extra: PackedStringArray) -> String:
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--quit-after", str(frames)])
	if not extra.is_empty():
		args.append("--")
		args.append_array(extra)
	var out: Array = []
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	assert_eq(code, 0, "exit code")
	return "\n".join(PackedStringArray(out))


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


func test_quickstart_game_quits_cleanly() -> void:
	_assert_clean(_boot(900, PackedStringArray(["--quickstart"])), "quickstart world")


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
