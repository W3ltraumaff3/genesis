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


func graphics_params() -> Dictionary:
	var p := GraphicsPresets.params(graphics_preset)
	for k in graphics_overrides:
		p[k] = graphics_overrides[k]
	return p


func set_graphics_preset(preset: String) -> void:
	if not GraphicsPresets.PRESETS.has(preset.to_lower()):
		return
	graphics_preset = preset.to_lower()
	save_settings()
	graphics_changed.emit()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	var p: Variant = cfg.get_value("graphics", "preset", graphics_preset)
	if p is String and GraphicsPresets.PRESETS.has(p):
		graphics_preset = p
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
	cfg.set_value("ai", "config", ai)
	cfg.set_value("player", "name", player_name)
	cfg.save(PATH)


## Compatibility aliases.
func load_graphics() -> void:
	load_settings()


func save_graphics() -> void:
	save_settings()
