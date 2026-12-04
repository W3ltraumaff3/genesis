class_name ShellPrefs
extends RefCounted
## Player preferences the shell owns (docs/specs/ui.md §6): audio volumes,
## gameplay and display options, player colour, last host/join settings.
## Stored in user://settings.cfg next to the sections `Settings` writes
## (graphics, ai, player/name); each side keeps the other's keys.
##
##   ShellPrefs.get_value("audio", "music")       -> 0.7
##   ShellPrefs.set_value("gameplay", "edge_pan", false)   (saves, notifies, applies)
##   ShellPrefs.notifier.changed.connect(func(section, key, value): ...)
##
## AUDIO reads the "audio" section (linear 0..1 per bus); HUD/VIEW read
## "gameplay" (auto_accept_settlers, edge_pan, ui_scale).

class Notifier extends RefCounted:
	signal changed(section: String, key: String, value: Variant)

const PATH := "user://settings.cfg"
## The file in use; change it with configure() (tests point it elsewhere).
static var file_path: String = "user://settings.cfg"

const DEFAULTS := {
	"audio": {"master": 0.5, "music": 0.5, "ambience": 0.8, "sfx": 0.8, "ui": 0.8, "mute_unfocused": true,
			"music_style": "medieval"},
	"gameplay": {"ui_scale": 1.0, "edge_pan": true, "auto_accept_settlers": false, "autosave_minutes": 5,
			"tutorial": true, "tips": true, "bubbles": true},
	"display": {"window_mode": "windowed", "vsync": true, "fps_cap": 60,
			"screen": -1, "window_position": Vector2i.ZERO, "window_size": Vector2i.ZERO, "window_maximized": true},
	"player": {"color": 0},
	"host": {"port": 24713, "max_players": 8, "upnp": true, "lan": true},
	"join": {"last_address": ""},
}

## Audio bus names (created by the AUDIO stream; missing buses are skipped).
const BUSES := {"master": "Master", "music": "Music", "ambience": "Ambience", "sfx": "SFX", "ui": "UI"}
## The game never needs more than 60 fps (owner decision); older saved values are clamped.
const FPS_CAPS: Array[int] = [30, 60]
const MAX_FPS := 60
const WINDOW_MODES: Array[String] = ["windowed", "borderless", "fullscreen"]

## false in tests: nothing is read from or written to disk. Set it with
## configure(): assigning a static var before the class has run any static
## code can be undone by its static initialisation.
static var persist: bool = true
static var notifier := Notifier.new()
static var _data: Dictionary = {}
static var _loaded: bool = false


## Chooses where prefs live: `persist` false keeps them in memory only.
## Forgets cached values.
static func configure(persist_on_disk: bool, path: String = PATH) -> void:
	persist = persist_on_disk
	file_path = path
	reload_prefs()


## App exit: drops listeners and the notifier so nothing outlives the tree
## (AppCleanup). Values stay readable.
static func shutdown() -> void:
	remember_window()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null and tree.root.size_changed.is_connected(_refit_callable()):
		tree.root.size_changed.disconnect(_refit_callable())
	if notifier != null:
		for c in notifier.changed.get_connections():
			notifier.changed.disconnect(c["callable"])
	notifier = null


static func reset_to_defaults() -> void:
	_data = DEFAULTS.duplicate(true)
	_loaded = true


## Forgets the cached values; the next read loads the file again. (Not named
## `reload`: ShellPrefs.reload() would call Script.reload() and reset the class.)
static func reload_prefs() -> void:
	_loaded = false
	_data = {}


static func ensure_loaded() -> void:
	if _loaded:
		return
	_data = DEFAULTS.duplicate(true)
	_loaded = true
	if not persist:
		return
	var cfg := ConfigFile.new()
	if cfg.load(file_path) != OK:
		return
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if cfg.has_section_key(section, key):
				var v: Variant = cfg.get_value(section, key)
				if typeof(v) == typeof(DEFAULTS[section][key]) or (_is_num(v) and _is_num(DEFAULTS[section][key])):
					_data[section][key] = v


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func get_value(section: String, key: String) -> Variant:
	ensure_loaded()
	if _data.has(section) and (_data[section] as Dictionary).has(key):
		return _data[section][key]
	return DEFAULTS.get(section, {}).get(key)


static func set_value(section: String, key: String, value: Variant, save_now: bool = true) -> void:
	ensure_loaded()
	if not _data.has(section):
		_data[section] = {}
	var old: Variant = _data[section].get(key)
	if typeof(old) == typeof(value) and old == value:
		return
	_data[section][key] = value
	if save_now:
		save()
	if notifier != null:
		notifier.changed.emit(section, key, value)


static func save() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.load(file_path)   # keep sections written by Settings and others
	for section in _data:
		for key in _data[section]:
			cfg.set_value(section, key, _data[section][key])
	cfg.save(file_path)


static func snapshot() -> Dictionary:
	ensure_loaded()
	return _data.duplicate(true)


# --- applying ---------------------------------------------------------------------

## Linear volume (0..1) -> bus dB; 0 mutes.
static func linear_to_bus_db(v: float) -> float:
	return -80.0 if v <= 0.001 else linear_to_db(v)


## Applies the volumes. The Audio autoload (when present) owns the buses and
## reads this section with the same mapping, so it is asked to re-apply.
static func apply_audio() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var audio: Node = tree.root.get_node_or_null("Audio") if tree != null and tree.root != null else null
	if audio != null and audio.has_method("apply_settings"):
		audio.call("apply_settings")
		return
	for key in BUSES:
		var idx := AudioServer.get_bus_index(BUSES[key])
		if idx < 0:
			continue
		var v := float(get_value("audio", key))
		AudioServer.set_bus_volume_db(idx, linear_to_bus_db(v))
		AudioServer.set_bus_mute(idx, v <= 0.001)


## Window mode, vsync and fps cap. Skipped in headless runs.
static func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		Engine.max_fps = fps_cap()
		return
	match str(get_value("display", "window_mode")):
		"fullscreen":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(get_value("display", "vsync"))
			else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap()


## The frame cap in use: the saved choice, clamped to 1..MAX_FPS (0 or above 60 means 60).
static func fps_cap() -> int:
	var cap := int(get_value("display", "fps_cap"))
	return MAX_FPS if cap <= 0 or cap > MAX_FPS else cap


## UI scale on top of the 1080p reference (canvas_items stretch), kept
## readable on small windows (content_scale_for) and refitted whenever the
## window changes size.
static func apply_ui_scale(root: Window) -> void:
	if root == null:
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = UiTokens.REFERENCE_SIZE
	var f := content_scale_for(root.size, float(get_value("gameplay", "ui_scale")))
	if absf(root.content_scale_factor - f) > 0.0005:
		root.content_scale_factor = f
	var refit := _refit_callable()
	if not root.size_changed.is_connected(refit):
		root.size_changed.connect(refit)


## Content scale factor for a window of `window` pixels and the player's
## interface size: the player's factor, raised on windows smaller than the
## reference so the stretch times the factor never drops below
## UiTokens.MIN_EFFECTIVE_SCALE times the player's factor (1280x720 at 100 %
## draws like 0.93 of 1080p: 1376x774 logical, captions 14 px), and limited
## so the HUD keeps at least UiTokens.MIN_LOGICAL_SIZE canvas units (a big
## interface size on a small window: 1280x720 at 150 % draws as 100 %).
static func content_scale_for(window: Vector2i, user_scale: float) -> float:
	var user := clampf(user_scale, UiTokens.UI_SCALE_MIN, UiTokens.UI_SCALE_MAX)
	if window.x <= 0 or window.y <= 0:
		return user
	var stretch := minf(float(window.x) / UiTokens.REFERENCE_SIZE.x, float(window.y) / UiTokens.REFERENCE_SIZE.y)
	var f := user
	if stretch < UiTokens.MIN_EFFECTIVE_SCALE:
		f = user * UiTokens.MIN_EFFECTIVE_SCALE / stretch
	var cap := minf(float(window.x) / (stretch * UiTokens.MIN_LOGICAL_SIZE.x),
			float(window.y) / (stretch * UiTokens.MIN_LOGICAL_SIZE.y))
	# Never below the readability floor of 100 % because of the cap.
	var floor_f := minf(user, 1.0) * maxf(1.0, UiTokens.MIN_EFFECTIVE_SCALE / stretch)
	var limit := maxf(cap, floor_f)
	if f > limit:
		# Rounded down, so the layout keeps the full minimum size.
		return floorf(limit * 1000.0) / 1000.0
	return snappedf(f, 0.001)


## The interface size the player actually gets on this window (the slider's
## value unless the window is too small for it), for Settings.
static func effective_ui_scale(window: Vector2i, user_scale: float) -> float:
	var user := clampf(user_scale, UiTokens.UI_SCALE_MIN, UiTokens.UI_SCALE_MAX)
	if window.x <= 0 or window.y <= 0:
		return user
	var stretch := minf(float(window.x) / UiTokens.REFERENCE_SIZE.x, float(window.y) / UiTokens.REFERENCE_SIZE.y)
	var boost := maxf(1.0, UiTokens.MIN_EFFECTIVE_SCALE / stretch)
	return minf(user, content_scale_for(window, user) / boost)


## "Interface size limited to 100 % at this window size", or "".
static func ui_scale_note(window: Vector2i, user_scale: float) -> String:
	var eff := effective_ui_scale(window, user_scale)
	if eff >= clampf(user_scale, UiTokens.UI_SCALE_MIN, UiTokens.UI_SCALE_MAX) - 0.004:
		return ""
	# In the slider's 5 % steps, rounded down.
	return TranslationServer.translate("Interface size limited to %d %% at this window size") % (int(floor(eff * 20.0 + 0.001)) * 5)


## Logical (canvas) size of the interface for a window and interface size.
static func logical_size_for(window: Vector2i, user_scale: float) -> Vector2:
	var stretch := minf(float(window.x) / UiTokens.REFERENCE_SIZE.x, float(window.y) / UiTokens.REFERENCE_SIZE.y)
	return Vector2(window) / maxf(0.001, stretch * content_scale_for(window, user_scale))


## The window-resize hook as a Callable built at run time, so the script
## never references itself (self-references keep scripts alive at exit, ui.md §4).
static func _refit_callable() -> Callable:
	return Callable(load("res://src/ui/shell/shell_prefs.gd"), "_on_root_resized")


static func _on_root_resized() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		apply_ui_scale(tree.root)


static func apply_all(root: Window) -> void:
	apply_audio()
	restore_window()
	apply_display()
	apply_ui_scale(root)


# --- window placement: the monitor, size and position the player last used ---------

## Smallest windowed size restored (a tiny saved window is not useful).
const MIN_WINDOW := Vector2i(960, 540)


## The screen to open on: the saved one when it still exists, else the primary.
static func pick_screen(saved: int, screen_count: int, primary: int) -> int:
	if saved >= 0 and saved < screen_count:
		return saved
	return clampi(primary, 0, maxi(0, screen_count - 1))


## A saved windowed rect fitted onto a screen's usable area: the size at most
## the usable area (at least MIN_WINDOW when it fits), the window moved so
## it lies fully on that screen. Rect2i() when nothing was saved.
static func fit_window_rect(pos: Vector2i, size: Vector2i, usable: Rect2i) -> Rect2i:
	if size.x <= 0 or size.y <= 0 or usable.size.x <= 0 or usable.size.y <= 0:
		return Rect2i()
	var s := Vector2i(clampi(size.x, mini(MIN_WINDOW.x, usable.size.x), usable.size.x),
			clampi(size.y, mini(MIN_WINDOW.y, usable.size.y), usable.size.y))
	var p := Vector2i(clampi(pos.x, usable.position.x, usable.end.x - s.x),
			clampi(pos.y, usable.position.y, usable.end.y - s.y))
	return Rect2i(p, s)


## Startup: puts the window back on the monitor the player last used, with its
## last windowed size and position (or maximized). apply_display() then
## switches to borderless/fullscreen on that monitor. Skipped headless.
static func restore_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var screen := pick_screen(int(get_value("display", "screen")), DisplayServer.get_screen_count(),
			DisplayServer.get_primary_screen())
	if DisplayServer.window_get_current_screen() != screen:
		DisplayServer.window_set_current_screen(screen)
	if str(get_value("display", "window_mode")) != "windowed":
		return
	if bool(get_value("display", "window_maximized")):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		return
	var r := fit_window_rect(_vec(get_value("display", "window_position")), _vec(get_value("display", "window_size")),
			DisplayServer.screen_get_usable_rect(screen))
	if r.size == Vector2i.ZERO:
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(r.size)
	DisplayServer.window_set_position(r.position)


## Exit: remembers the monitor and, for a normal window, its size and
## position (AppCleanup calls it through shutdown()). Skipped headless.
static func remember_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	set_value("display", "screen", DisplayServer.window_get_current_screen(), false)
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_MAXIMIZED:
		set_value("display", "window_maximized", true, false)
	elif mode == DisplayServer.WINDOW_MODE_WINDOWED:
		set_value("display", "window_maximized", false, false)
		set_value("display", "window_position", DisplayServer.window_get_position(), false)
		set_value("display", "window_size", DisplayServer.window_get_size(), false)
	save()


## Settings > Monitor: moves the window to `screen` and keeps the window mode
## (fullscreen modes leave and re-enter on the new monitor).
static func move_to_screen(screen: int) -> void:
	set_value("display", "screen", screen)
	if DisplayServer.get_name() == "headless" or screen < 0 or screen >= DisplayServer.get_screen_count():
		return
	var mode := DisplayServer.window_get_mode()
	var full := mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(screen)
	if full or mode == DisplayServer.WINDOW_MODE_MAXIMIZED:
		DisplayServer.window_set_mode(mode)


## Screen names for the Monitor option: "Screen 2 · 2560×1440 (main)".
static func screen_names() -> Array[String]:
	var out: Array[String] = []
	if DisplayServer.get_name() == "headless":
		return out
	var primary := DisplayServer.get_primary_screen()
	for i in DisplayServer.get_screen_count():
		var s := DisplayServer.screen_get_size(i)
		var name := TranslationServer.translate("Screen %d · %d×%d") % [i + 1, s.x, s.y]
		if i == primary:
			name += " " + TranslationServer.translate("(main)")
		out.append(name)
	return out


static func _vec(v: Variant) -> Vector2i:
	if v is Vector2i:
		return v
	if v is Vector2:
		return Vector2i(v)
	return Vector2i.ZERO
