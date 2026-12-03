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
			"tutorial": true},
	"display": {"window_mode": "windowed", "vsync": true, "fps_cap": 60},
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
## draws like 0.93 of 1080p: 1376x774 logical, captions 14 px).
static func content_scale_for(window: Vector2i, user_scale: float) -> float:
	var user := clampf(user_scale, UiTokens.UI_SCALE_MIN, UiTokens.UI_SCALE_MAX)
	if window.x <= 0 or window.y <= 0:
		return user
	var stretch := minf(float(window.x) / UiTokens.REFERENCE_SIZE.x, float(window.y) / UiTokens.REFERENCE_SIZE.y)
	if stretch >= UiTokens.MIN_EFFECTIVE_SCALE:
		return user
	return snappedf(user * UiTokens.MIN_EFFECTIVE_SCALE / stretch, 0.001)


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
	apply_display()
	apply_ui_scale(root)

