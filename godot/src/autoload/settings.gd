extends Node
## Settings: graphics quality preset, audio, AI endpoint/model, player name. Persists to user://settings.cfg.
## The graphics part is owned by stream VIEW; other sections by their streams
## (see docs/specs/README.md).

signal graphics_changed

const PATH := "user://settings.cfg"

# --- graphics (stream VIEW) -------------------------------------------------

## One of GraphicsPresets.NAMES: low, medium, high, ultra.
var graphics_preset := "high"
## Optional per-key overrides on top of the preset (e.g. {"foliage_density": 0.5}).
var graphics_overrides: Dictionary = {}
## "Leave GPU room for local AI" (docs/specs/graphics.md §3): auto, off,
## balanced, strong. auto = balanced with a local AI endpoint, else off.
var gpu_room := "auto"
## 3D render resolution in lines (0 = native); the window stays at the
## desktop resolution and FSR upscales (graphics.md §2a).
var render_height := 0
const GPU_ROOM_MODES := ["auto", "off", "balanced", "strong"]
## Lower frame rate while the window is in the background (graphics.md §1).
var background_fps := true
const BACKGROUND_FPS := 12
const MINIMIZED_FPS := 5
## True when the saved settings named a preset (else it was detected).
var preset_saved := false
var _throttled := false
var _fg_cap := 60
var _bg_check := 0.0

# --- AI and player (read by the Ai autoload / UI) -----------------------------

var ai: Dictionary = {
	"provider": "ollama",
	"endpoint": "http://127.0.0.1:11434",
	"model": "qwen3.5:9b-q4_K_M",
	"profile": "sameMachinePlayerFirst",
}
var player_name: String = ""


func _ready() -> void:
	load_settings()
	if not preset_saved and DisplayServer.get_name() != "headless":
		var rec := recommendation()
		graphics_preset = str(rec["preset"])
		render_height = int(rec.get("render_height", 0))


## Recommended preset for this PC: {preset, tier, reason, gpu} (graphics.md §2a).
func recommendation() -> Dictionary:
	var info := GraphicsPresets.adapter_info()
	var r := GraphicsPresets.recommend(info)
	r["gpu"] = str(info.get("name", ""))
	r["label"] = GraphicsPresets.describe(str(r["preset"]), int(r.get("render_height", 0)), int(info.get("height", 0)))
	return r


## The GPU budget mode in effect (graphics.md §3): auto is "balanced" only
## while this instance runs the AI (solo or host, never a network client), the
## AI is enabled and its endpoint is on this PC; otherwise "off".
func gpu_room_mode() -> String:
	var net := get_node_or_null("/root/Net") if is_inside_tree() else null
	var client := net != null and net.has_method("is_client") and bool(net.call("is_client"))
	return resolve_gpu_room(gpu_room, ai, not client, _local_addresses())


static func resolve_gpu_room(room: String, ai_cfg: Dictionary, runs_ai: bool, local_ips: Array = []) -> String:
	if room != "auto":
		return room if GpuBudget.MODES.has(room) else "off"
	if not runs_ai:
		return "off"
	var provider := str(ai_cfg.get("provider", "disabled"))
	if provider in ["disabled", "off", "", "mock"]:
		return "off"
	if is_local_endpoint(str(ai_cfg.get("endpoint", "")), local_ips):
		return "balanced"
	return "off"


## True for an endpoint on this PC: localhost, 127.*, ::1, 0.0.0.0 or one of `local_ips`.
static func is_local_endpoint(endpoint: String, local_ips: Array = []) -> bool:
	var host := endpoint.strip_edges().to_lower()
	var scheme := host.find("://")
	if scheme >= 0:
		host = host.substr(scheme + 3)
	var slash := host.find("/")
	if slash >= 0:
		host = host.substr(0, slash)
	if host.begins_with("["):
		host = host.substr(1, host.find("]") - 1)
	elif host.count(":") == 1:
		host = host.get_slice(":", 0)
	if host in ["localhost", "::1", "0.0.0.0", ""] or host.begins_with("127."):
		return host != ""
	return local_ips.has(host)


var _ips: Array = []


func _local_addresses() -> Array:
	if _ips.is_empty():
		for a in IP.get_local_addresses():
			_ips.append(str(a).to_lower())
	return _ips


func set_gpu_room(room: String) -> void:
	if not GPU_ROOM_MODES.has(room):
		return
	gpu_room = room
	save_settings()
	graphics_changed.emit()


func set_background_fps(on: bool) -> void:
	background_fps = on
	save_settings()
	if not on:
		_restore_cap()


## Frame cap for the window state (0 = leave the cap alone).
static func background_cap(enabled: bool, focused: bool, minimized: bool) -> int:
	if not enabled:
		return 0
	if minimized:
		return MINIMIZED_FPS
	if not focused:
		return BACKGROUND_FPS
	return 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_update_background()


func _process(delta: float) -> void:
	# Minimising does not always send a focus event: check twice a second.
	_bg_check -= delta
	if _bg_check <= 0.0:
		_bg_check = 0.5
		_update_background()


func _update_background() -> void:
	# Headless runs draw nothing; QA and benchmark runs (GENESIS_QA set by
	# tools/qa/run_qa.py and tools/screenshot_bench.py) measure in the background.
	if DisplayServer.get_name() == "headless" or OS.has_environment("GENESIS_QA"):
		return
	var minimized := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED
	var cap := background_cap(background_fps, DisplayServer.window_is_focused(), minimized)
	if cap > 0:
		if not _throttled:
			_fg_cap = Engine.max_fps
			_throttled = true
		if Engine.max_fps != cap:
			Engine.max_fps = clampi(cap, 1, 60)
	else:
		_restore_cap()


func _restore_cap() -> void:
	if not _throttled:
		return
	_throttled = false
	# Back to the cap the game had in front (never above 60).
	Engine.max_fps = clampi(_fg_cap, 1, 60) if _fg_cap > 0 else 60


func graphics_params() -> Dictionary:
	var p := GraphicsPresets.params(graphics_preset)
	for k in graphics_overrides:
		p[k] = graphics_overrides[k]
	if render_height > 0:
		p["render_height"] = render_height
	return p


func set_render_height(lines: int) -> void:
	render_height = maxi(lines, 0)
	save_settings()
	graphics_changed.emit()


func set_graphics_preset(preset: String) -> void:
	if not GraphicsPresets.PRESETS.has(preset.to_lower()):
		return
	graphics_preset = preset.to_lower()
	preset_saved = true
	save_settings()
	graphics_changed.emit()


func load_settings(path: String = PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	var p: Variant = cfg.get_value("graphics", "preset", "") if cfg.has_section_key("graphics", "preset") else null
	if p is String and GraphicsPresets.PRESETS.has(p):
		graphics_preset = p
		preset_saved = true
	var room: Variant = cfg.get_value("graphics", "gpu_room", gpu_room)
	if room is String and GPU_ROOM_MODES.has(room):
		gpu_room = room
	var rh: Variant = cfg.get_value("graphics", "render_height", render_height)
	if rh is int:
		render_height = maxi(rh, 0)
	var bg: Variant = cfg.get_value("graphics", "background_fps", background_fps)
	if bg is bool:
		background_fps = bg
	var o: Variant = cfg.get_value("graphics", "overrides", {})
	if o is Dictionary:
		graphics_overrides = o
	var a: Variant = cfg.get_value("ai", "config", {})
	if a is Dictionary:
		for k in a:
			ai[k] = a[k]
	var n: Variant = cfg.get_value("player", "name", player_name)
	if n is String:
		player_name = n


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)   # keep sections written by others
	cfg.set_value("graphics", "preset", graphics_preset)
	cfg.set_value("graphics", "overrides", graphics_overrides)
	cfg.set_value("graphics", "gpu_room", gpu_room)
	cfg.set_value("graphics", "background_fps", background_fps)
	cfg.set_value("graphics", "render_height", render_height)
	cfg.set_value("ai", "config", ai)
	cfg.set_value("player", "name", player_name)
	cfg.save(PATH)


## Compatibility aliases.
func load_graphics() -> void:
	load_settings()


func save_graphics() -> void:
	save_settings()
