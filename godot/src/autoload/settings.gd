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


func _ready() -> void:
	load_graphics()


func graphics_params() -> Dictionary:
	var p := GraphicsPresets.params(graphics_preset)
	for k in graphics_overrides:
		p[k] = graphics_overrides[k]
	return p


func set_graphics_preset(preset: String) -> void:
	if not GraphicsPresets.PRESETS.has(preset.to_lower()):
		return
	graphics_preset = preset.to_lower()
	save_graphics()
	graphics_changed.emit()


func load_graphics() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	var p: Variant = cfg.get_value("graphics", "preset", graphics_preset)
	if p is String and GraphicsPresets.PRESETS.has(p):
		graphics_preset = p
	var o: Variant = cfg.get_value("graphics", "overrides", {})
	if o is Dictionary:
		graphics_overrides = o


func save_graphics() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)   # keep other sections
	cfg.set_value("graphics", "preset", graphics_preset)
	cfg.set_value("graphics", "overrides", graphics_overrides)
	cfg.save(PATH)
