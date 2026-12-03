extends TestCase
## Owner rule: GENESIS never renders above 60 fps — menu, game, tools and
## benchmarks alike (the GPU is shared with local AI and image generation).

const AREAS := ["foundation", "ui", "view"]
const SCAN_DIRS := ["res://src", "res://tools"]
const RX := "Engine\\.max_fps\\s*=\\s*(\\d+)"


func test_project_caps_at_60() -> void:
	assert_eq(int(ProjectSettings.get_setting("application/run/max_fps")), 60, "project max_fps")


func test_settings_never_offer_more_than_60() -> void:
	for cap in ShellPrefs.FPS_CAPS:
		assert_true(cap > 0 and cap <= 60, "fps choice %d within 1..60" % cap)
	assert_eq(ShellPrefs.MAX_FPS, 60)


func test_saved_values_are_clamped() -> void:
	# In memory only: never touch the player's real settings file.
	ShellPrefs.configure(false)
	for saved in [0, 144, 240]:
		ShellPrefs.set_value("display", "fps_cap", saved)
		assert_eq(ShellPrefs.fps_cap(), 60, "saved %d clamps to 60" % saved)
	ShellPrefs.set_value("display", "fps_cap", 30)
	assert_eq(ShellPrefs.fps_cap(), 30)
	ShellPrefs.configure(false)


func test_no_script_uncaps_frames() -> void:
	var rx := RegEx.create_from_string(RX)
	for path in _scripts(SCAN_DIRS):
		var text := FileAccess.get_file_as_string(path)
		for m in rx.search_all(text):
			var value := int(m.get_string(1))
			assert_true(value > 0 and value <= 60, "%s sets Engine.max_fps = %d" % [path, value])


static func _scripts(dirs: Array) -> Array[String]:
	var out: Array[String] = []
	for d in dirs:
		if not DirAccess.dir_exists_absolute(str(d)):
			continue
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				out.append(str(d).path_join(f))
		for sub in DirAccess.get_directories_at(d):
			out.append_array(_scripts([str(d).path_join(sub)]))
	return out
