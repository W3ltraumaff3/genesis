class_name SettingsDialog
extends ShellDialog
## Settings with tabs: Graphics, Audio, Gameplay, AI, Player. Changes apply
## at once and persist (docs/specs/ui.md §2.6):
##   graphics -> Settings.graphics_preset / graphics_overrides (VIEW), display -> ShellPrefs
##   audio, gameplay -> ShellPrefs; AI -> Settings.ai + Ai.configure; player -> Settings.player_name, ShellPrefs

signal settings_changed(section: String)

const TABS := [["graphics", "Graphics"], ["audio", "Audio"], ["gameplay", "Gameplay"], ["ai", "AI"], ["player", "Player"]]
const PRESETS := [["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"]]
const PRESET_TEXT := {
	"low": "For older or integrated graphics. No global illumination, light shadows.",
	"medium": "Smooth on most gaming PCs, even with the AI model loaded.",
	"high": "Global illumination, fog and rich foliage. Recommended.",
	"ultra": "Everything at its finest, for strong graphics cards.",
}
## Graphics overrides the player can toggle: [key, label, tooltip].
const TOGGLES := [
	["sdfgi", "Global illumination", "Light bouncing between hills, houses and trees."],
	["ssil", "Indirect light", "Screen-space bounce light."],
	["ssao", "Ambient occlusion", "Soft contact shadows in corners and under eaves."],
	["volumetric_fog", "Volumetric fog", "Morning mist and light shafts."],
	["glow", "Glow", "Warm bloom around bright light."],
	["taa", "Temporal anti-aliasing", "Smoother edges, slightly softer image."],
	["smoke", "Chimney smoke", "Smoke from chimneys and fires."],
]
## "Leave GPU room for local AI" (VIEW, docs/specs/graphics.md §3).
const GPU_ROOM := [["auto", "Auto"], ["off", "Off"], ["balanced", "Balanced"], ["strong", "Strong"]]
const GPU_ROOM_TEXT := "Auto holds back only while a local AI model on this PC serves your game. Balanced and Strong lower the 3D resolution, then costly effects, so the model stays responsive."
const WINDOW_MODES := [["windowed", "Windowed"], ["borderless", "Borderless"], ["fullscreen", "Fullscreen"]]
const AUTOSAVE := [0, 2, 5, 10, 15]
const PROVIDERS := [["ollama", "Ollama"], ["openai", "OpenAI-compatible"], ["disabled", "Off"]]
const PROFILE_NAMES := {
	"sameMachinePlayerFirst": "Same PC, players first (recommended)",
	"sameMachineBalanced": "Same PC, balanced",
	"sameMachineEco": "Same PC, eco",
	"remoteBalanced": "Separate AI computer",
	"dedicatedIntensive": "Dedicated AI computer, intensive",
}
const PROFILES_PATH := "res://src/data/ai_profiles.json"

var tabs: UiSegmented
var pages: Dictionary = {}   ## id -> Control
var current_tab := "graphics"

# Graphics.
var preset_seg: UiSegmented
var preset_caption: Label
var window_seg: UiSegmented
var vsync_check: BaseButton
var monitor_option: OptionButton
var fps_option: OptionButton
var render_scale: UiSliderRow
var foliage: UiSliderRow
var toggles: Dictionary = {}   ## key -> CheckButton
var recommend_label: Label
var render_option: OptionButton
var _render_heights: Array[int] = []
var gpu_room_seg: UiSegmented
var background_check: BaseButton
# Audio.
var volume_rows: Dictionary = {}   ## bus key -> UiSliderRow
var mute_check: BaseButton
var music_seg: UiSegmented
var music_hint: Label
# Gameplay.
var ui_scale: UiSliderRow
var edge_pan_check: BaseButton
var auto_accept_check: BaseButton
var tutorial_check: BaseButton
var tips_check: BaseButton
var bubbles_check: BaseButton
## "Interface size limited to N % at this window size" (small windows).
var ui_scale_note: Label
## Window size the note is worked out for (tests); zero = the game window.
var note_window := Vector2i.ZERO
var autosave_option: OptionButton
# AI.
var provider_seg: UiSegmented
var endpoint_edit: LineEdit
var api_key_edit: LineEdit
var api_key_row: Control
var model_option: OptionButton
var refresh_button: Button
var profile_option: OptionButton
var test_button: Button
var test_label: Label
var pause_check: BaseButton
var ai_status: Label
var ai_client_note: Label
var models: Array[String] = []
# Player.
var player_name_edit: LineEdit
var color_buttons: Array[Button] = []
var player_preview: Label

var _ui_scale_timer: Timer
var _profile_ids: Array[String] = []


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_L
	title_text = TranslationServer.translate("Settings")
	body_height = 720.0


func build() -> void:
	var tab_items: Array = []
	for t in TABS:
		tab_items.append([t[0], tr(t[1])])
	tabs = UiSegmented.new().setup(tab_items, current_tab)
	tabs.changed.connect(show_tab)
	subheader.add_child(tabs)
	subheader.visible = true
	pages["graphics"] = _graphics_page()
	pages["audio"] = _audio_page()
	pages["gameplay"] = _gameplay_page()
	pages["ai"] = _ai_page()
	pages["player"] = _player_page()
	for id in pages:
		body.add_child(pages[id])
	_ui_scale_timer = Timer.new()
	_ui_scale_timer.one_shot = true
	_ui_scale_timer.wait_time = 0.5
	_ui_scale_timer.timeout.connect(_apply_ui_scale)
	add_child(_ui_scale_timer)
	add_footer_spacer()
	add_footer_button(tr("Done"), "PrimaryButton", back, 160)
	show_tab(current_tab)


func focus_default() -> void:
	if tabs != null and is_inside_tree():
		tabs.button(current_tab).grab_focus()


func show_tab(id: String) -> void:
	current_tab = id
	tabs.select(id)
	for k in pages:
		(pages[k] as Control).visible = k == id
	if id == "ai":
		_refresh_ai_status()
	refit()


func _page() -> VBoxContainer:
	var v := UiKit.vbox(UiTokens.SPACE_L)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


# --- graphics ------------------------------------------------------------------------

func _settings() -> Node:
	return ShellApi.settings()


func graphics_preset() -> String:
	return str(ShellApi.prop("Settings", "graphics_preset", "high"))


func graphics_params() -> Dictionary:
	var s := _settings()
	if ShellApi.has(s, "graphics_params"):
		return s.call("graphics_params")
	return {}


func _graphics_page() -> VBoxContainer:
	var v := _page()
	v.add_child(UiKit.section(tr("Quality")))
	preset_seg = UiSegmented.new().setup(_tr_pairs(PRESETS), graphics_preset())
	preset_seg.changed.connect(set_preset)
	v.add_child(preset_seg)
	preset_caption = UiKit.label("", "Caption", true)
	v.add_child(preset_caption)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", UiTokens.SPACE_XXL)
	for t in TOGGLES:
		var c := UiKit.check(tr(t[1]), false)
		c.tooltip_text = tr(t[2])
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.toggled.connect(set_override.bind(t[0]))
		toggles[t[0]] = c
		grid.add_child(c)
	v.add_child(grid)
	render_scale = UiSliderRow.new().setup(tr("Resolution scale"), 0.5, 1.0, 0.05, 1.0, "%d %%", 100.0, 200)
	render_scale.changed.connect(func(val: float) -> void: set_override(val, "render_scale"))
	v.add_child(render_scale)
	foliage = UiSliderRow.new().setup(tr("Foliage density"), 0.25, 1.5, 0.05, 1.0, "%d %%", 100.0, 200)
	foliage.changed.connect(func(val: float) -> void: set_override(val, "foliage_density"))
	v.add_child(foliage)
	v.add_child(UiKit.hbox(0, [UiKit.spacer(), UiKit.button(tr("Reset to preset"), "GhostButton", reset_overrides)]))
	render_option = UiKit.option([], 0)
	render_option.item_selected.connect(func(i: int) -> void: set_render_height(_render_heights[i]))
	render_option.custom_minimum_size = Vector2(300, 44)
	render_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(UiKit.row(tr("Render resolution"), UiKit.hbox(0, [render_option, UiKit.spacer()]),
			tr("The 3D view renders at this resolution and is upscaled (FSR); the interface stays sharp."), 200))
	recommend_label = UiKit.label("", "Caption", true)
	recommend_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UiKit.hbox(0, [recommend_label, UiKit.button(tr("Use recommended"), "GhostButton", use_recommended)]))
	gpu_room_seg = UiSegmented.new().setup(_tr_pairs(GPU_ROOM), str(ShellApi.prop("Settings", "gpu_room", "auto")))
	gpu_room_seg.changed.connect(set_gpu_room)
	v.add_child(UiKit.row(tr("Leave GPU room for local AI"), UiKit.hbox(0, [gpu_room_seg, UiKit.spacer()]), tr(GPU_ROOM_TEXT), 200))
	background_check = UiKit.check(tr("Lower frame rate in background"), bool(ShellApi.prop("Settings", "background_fps", true)))
	background_check.toggled.connect(set_background_fps)
	v.add_child(background_check)
	v.add_child(UiKit.separator())
	v.add_child(UiKit.section(tr("Display")))
	window_seg = UiSegmented.new().setup(_tr_pairs(WINDOW_MODES), str(ShellPrefs.get_value("display", "window_mode")))
	window_seg.changed.connect(func(id: String) -> void: _set_pref("display", "window_mode", id))
	v.add_child(UiKit.row(tr("Window"), UiKit.hbox(0, [window_seg, UiKit.spacer()]), "", 200))
	var caps: Array = []
	var cap_index := 0
	for i in ShellPrefs.FPS_CAPS.size():
		var cap: int = ShellPrefs.FPS_CAPS[i]
		caps.append(tr("Unlimited") if cap == 0 else tr("%d fps") % cap)
		if cap == ShellPrefs.fps_cap():
			cap_index = i
	fps_option = UiKit.option(caps, cap_index)
	fps_option.item_selected.connect(func(i: int) -> void: _set_pref("display", "fps_cap", ShellPrefs.FPS_CAPS[i]))
	fps_option.custom_minimum_size = Vector2(220, 44)
	fps_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(UiKit.row(tr("Frame rate limit"), UiKit.hbox(0, [fps_option, UiKit.spacer()]),
			tr("Lower it to leave the graphics card room for the AI."), 200))
	vsync_check = UiKit.check(tr("Vertical sync"), bool(ShellPrefs.get_value("display", "vsync")))
	vsync_check.toggled.connect(func(on: bool) -> void: _set_pref("display", "vsync", on))
	v.add_child(vsync_check)
	_add_monitor_row(v)
	_sync_graphics()
	return v


## Display > Monitor (only with more than one screen): the game reopens on
## the chosen screen next time too (ShellPrefs.restore_window).
func _add_monitor_row(v: VBoxContainer) -> void:
	var names := ShellPrefs.screen_names()
	if names.size() < 2:
		return
	var current := DisplayServer.window_get_current_screen()
	monitor_option = UiKit.option(names, clampi(current, 0, names.size() - 1))
	monitor_option.item_selected.connect(func(i: int) -> void: ShellPrefs.move_to_screen(i))
	monitor_option.custom_minimum_size = Vector2(320, 44)
	monitor_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(UiKit.row(tr("Monitor"), UiKit.hbox(0, [monitor_option, UiKit.spacer()]),
			tr("The game opens on this screen next time too."), 200))


## Current value of a graphics key (override, else preset).
func graphics_value(key: String, fallback: Variant) -> Variant:
	var p := graphics_params()
	return p.get(key, fallback)


func _sync_graphics() -> void:
	var preset := graphics_preset()
	preset_seg.select(preset)
	preset_caption.text = tr(PRESET_TEXT.get(preset, ""))
	for k in toggles:
		(toggles[k] as BaseButton).set_pressed_no_signal(bool(graphics_value(k, false)))
	render_scale.set_value_no_signal(float(graphics_value("render_scale", 1.0)))
	var rec := recommendation()
	recommend_label.text = "" if rec.is_empty() else tr("Recommended for your %s: %s") % [str(rec.get("gpu", "")), str(rec.get("label", str(rec.get("preset", "")).capitalize()))]
	_sync_render_option()
	foliage.set_value_no_signal(float(graphics_value("foliage_density", 1.0)))


func set_preset(preset: String) -> void:
	var s := _settings()
	if s == null:
		return
	if "graphics_overrides" in s:
		s.set("graphics_overrides", {})
	if s.has_method("set_graphics_preset"):
		s.call("set_graphics_preset", preset)
	elif "graphics_preset" in s:
		s.set("graphics_preset", preset)
	_sync_graphics()
	_graphics_changed()


func set_override(value: Variant, key: String) -> void:
	var s := _settings()
	if s == null or not ("graphics_overrides" in s):
		return
	var o: Dictionary = (s.get("graphics_overrides") as Dictionary).duplicate()
	o[key] = value
	s.set("graphics_overrides", o)
	if s.has_method("save_settings"):
		s.call("save_settings")
	_graphics_changed()


## {preset, gpu, ...} from Settings.recommendation() ({} without it).
func recommendation() -> Dictionary:
	var s := _settings()
	if ShellApi.has(s, "recommendation"):
		return s.call("recommendation")
	return {}


func use_recommended() -> void:
	var rec := recommendation()
	if not rec.is_empty():
		set_render_height(int(rec.get("render_height", 0)))
		set_preset(str(rec["preset"]))


## Native plus the standard heights below the screen's: "1440p (upscaled to 4K)".
func _sync_render_option() -> void:
	var screen_h := DisplayServer.screen_get_size().y if DisplayServer.get_name() != "headless" else 1080
	var current := int(ShellApi.prop("Settings", "render_height", 0))
	render_option.clear()
	_render_heights.clear()
	for h: int in GraphicsPresets.RENDER_HEIGHTS:
		if h > 0 and h >= screen_h:
			continue
		_render_heights.append(h)
		if h == 0:
			render_option.add_item(tr("Native (%s)") % GraphicsPresets.lines_name(screen_h))
		else:
			render_option.add_item(tr("%s (upscaled to %s)") % [GraphicsPresets.lines_name(h), GraphicsPresets.lines_name(screen_h)])
	var idx := _render_heights.find(current)
	render_option.select(maxi(idx, 0))


func set_render_height(lines: int) -> void:
	var s := _settings()
	if ShellApi.has(s, "set_render_height"):
		s.call("set_render_height", lines)
	app_call("apply_graphics")
	settings_changed.emit("graphics")


func set_gpu_room(room: String) -> void:
	var s := _settings()
	if ShellApi.has(s, "set_gpu_room"):
		s.call("set_gpu_room", room)
	app_call("apply_graphics")
	settings_changed.emit("graphics")


func set_background_fps(on: bool) -> void:
	var s := _settings()
	if ShellApi.has(s, "set_background_fps"):
		s.call("set_background_fps", on)
	settings_changed.emit("graphics")


func reset_overrides() -> void:
	set_preset(graphics_preset())


func _graphics_changed() -> void:
	var s := _settings()
	if s != null and s.has_signal("graphics_changed"):
		s.emit_signal("graphics_changed")
	app_call("apply_graphics")
	settings_changed.emit("graphics")


# --- audio ---------------------------------------------------------------------------

const VOLUMES := [["master", "Master"], ["music", "Music"], ["ambience", "Ambience"], ["sfx", "Effects"],
		["ui", "Interface sounds"]]


func _audio_page() -> VBoxContainer:
	var v := _page()
	v.add_child(UiKit.section(tr("Volume")))
	for row in VOLUMES:
		var r := UiSliderRow.new().setup(tr(row[1]), 0.0, 1.0, 0.01, float(ShellPrefs.get_value("audio", row[0])), "%d %%", 100.0, 200)
		r.changed.connect(func(val: float) -> void:
			ShellPrefs.set_value("audio", row[0], val)
			ShellPrefs.apply_audio()
			settings_changed.emit("audio"))
		r.slider.drag_ended.connect(func(_changed: bool) -> void: preview_volume(row[0]))
		volume_rows[row[0]] = r
		v.add_child(r)
	mute_check = UiKit.check(tr("Mute when the game is in the background"), bool(ShellPrefs.get_value("audio", "mute_unfocused")))
	mute_check.toggled.connect(func(on: bool) -> void: _set_pref("audio", "mute_unfocused", on))
	v.add_child(mute_check)
	v.add_child(UiKit.separator())
	v.add_child(UiKit.section(tr("Music")))
	var styles := music_styles()
	var opts: Array = []
	for st in styles:
		opts.append([str(st["id"]), tr(str(st["name"])),
				"" if bool(st.get("available", true)) else tr("Import the licensed pack to enable")])
	music_seg = UiSegmented.new().setup(opts, current_music_style())
	for st in styles:
		music_seg.set_option_disabled(str(st["id"]), not bool(st.get("available", true)))
	music_seg.changed.connect(set_music_style)
	v.add_child(UiKit.row(tr("Music style"), UiKit.hbox(0, [music_seg, UiKit.spacer()]), "", 200))
	music_hint = UiKit.label("", "Caption", true)
	v.add_child(music_hint)
	_update_music_hint()
	return v


## Audio.music_styles() ([{id, name, available}]), or the two known styles.
func music_styles() -> Array:
	var st: Variant = ShellApi.call_on("Audio", "music_styles", [], null)
	if st is Array and not (st as Array).is_empty():
		return st
	return [{"id": "medieval", "name": "Medieval pack", "available": false},
			{"id": "original", "name": "Original score", "available": true}]


## The style that actually plays: the preference, or the first available one
## when the preferred pack is not installed.
func current_music_style() -> String:
	var s := str(ShellApi.prop("Audio", "music_style", ""))
	if s == "":
		s = str(ShellPrefs.get_value("audio", "music_style"))
	var first := ""
	for st in music_styles():
		if bool(st.get("available", true)):
			if str(st["id"]) == s:
				return s
			if first == "":
				first = str(st["id"])
	return first if first != "" else s


func set_music_style(id: String) -> void:
	ShellApi.call_on("Audio", "set_music_style", [id])
	ShellPrefs.set_value("audio", "music_style", id)
	_update_music_hint()
	settings_changed.emit("audio")


func _update_music_hint() -> void:
	var missing := false
	for st in music_styles():
		if not bool(st.get("available", true)):
			missing = true
	music_hint.text = tr("The Medieval pack is not installed. Import the licensed pack to enable it; the original score plays meanwhile.") if missing else ""
	music_hint.visible = missing


## A short sound on the bus the slider controls, so the level can be heard.
func preview_volume(key: String) -> void:
	if key in ["master", "sfx", "ui"]:
		ShellApi.call_on("Audio", "play_ui", ["ui_confirm"])


# --- gameplay ---------------------------------------------------------------------------

func _gameplay_page() -> VBoxContainer:
	var v := _page()
	v.add_child(UiKit.section(tr("Interface")))
	ui_scale = UiSliderRow.new().setup(tr("Interface size"), UiTokens.UI_SCALE_MIN, UiTokens.UI_SCALE_MAX, 0.05,
			float(ShellPrefs.get_value("gameplay", "ui_scale")), "%d %%", 100.0, 200)
	ui_scale.changed.connect(func(_v: float) -> void:
		if _ui_scale_timer != null and _ui_scale_timer.is_inside_tree():
			_ui_scale_timer.start()
		else:
			_apply_ui_scale())
	v.add_child(ui_scale)
	ui_scale_note = UiKit.label("", "Muted", true)
	ui_scale_note.visible = false
	v.add_child(ui_scale_note)
	_refresh_ui_scale_note()
	tutorial_check = UiKit.check(tr("Show goal cards for new players"), bool(ShellPrefs.get_value("gameplay", "tutorial")))
	tutorial_check.toggled.connect(func(on: bool) -> void: _set_pref("gameplay", "tutorial", on))
	v.add_child(tutorial_check)
	tips_check = UiKit.check(tr("Show tips the first time something happens"), bool(ShellPrefs.get_value("gameplay", "tips")))
	tips_check.toggled.connect(func(on: bool) -> void: _set_pref("gameplay", "tips", on))
	v.add_child(tips_check)
	bubbles_check = UiKit.check(tr("Show speech bubbles above villagers"), bool(ShellPrefs.get_value("gameplay", "bubbles")))
	bubbles_check.tooltip_text = tr("Short lines when villagers chat, flirt, quarrel, pray or see a miracle.")
	bubbles_check.toggled.connect(func(on: bool) -> void: _set_pref("gameplay", "bubbles", on))
	v.add_child(bubbles_check)
	v.add_child(UiKit.section(tr("Camera")))
	edge_pan_check = UiKit.check(tr("Move the camera at the screen edge"), bool(ShellPrefs.get_value("gameplay", "edge_pan")))
	edge_pan_check.toggled.connect(func(on: bool) -> void: _set_pref("gameplay", "edge_pan", on))
	v.add_child(edge_pan_check)
	v.add_child(UiKit.section(tr("Settlers")))
	auto_accept_check = UiKit.check(tr("Welcome settlers automatically when a home is free"),
			bool(ShellPrefs.get_value("gameplay", "auto_accept_settlers")))
	auto_accept_check.tooltip_text = tr("You can still decline from the settler card while it is shown.")
	auto_accept_check.toggled.connect(func(on: bool) -> void: _set_pref("gameplay", "auto_accept_settlers", on))
	v.add_child(auto_accept_check)
	v.add_child(UiKit.section(tr("Saving")))
	var items: Array = []
	var idx := 0
	for i in AUTOSAVE.size():
		items.append(tr("Off") if AUTOSAVE[i] == 0 else tr("Every %d minutes") % AUTOSAVE[i])
		if AUTOSAVE[i] == int(ShellPrefs.get_value("gameplay", "autosave_minutes")):
			idx = i
	autosave_option = UiKit.option(items, idx)
	autosave_option.custom_minimum_size = Vector2(260, 44)
	autosave_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	autosave_option.item_selected.connect(func(i: int) -> void: _set_pref("gameplay", "autosave_minutes", AUTOSAVE[i]))
	v.add_child(UiKit.row(tr("Autosave"), UiKit.hbox(0, [autosave_option, UiKit.spacer()]), "", 200))
	return v


func _apply_ui_scale() -> void:
	ShellPrefs.set_value("gameplay", "ui_scale", snappedf(ui_scale.get_value(), 0.05))
	if is_inside_tree():
		ShellPrefs.apply_ui_scale(get_tree().root)
	_refresh_ui_scale_note()
	settings_changed.emit("gameplay")


## Shows the interface size the window allows when it is below the slider's.
func _refresh_ui_scale_note() -> void:
	if ui_scale_note == null:
		return
	var win := note_window
	if win == Vector2i.ZERO and is_inside_tree():
		win = get_tree().root.size
	ui_scale_note.text = ShellPrefs.ui_scale_note(win, float(ShellPrefs.get_value("gameplay", "ui_scale")))
	ui_scale_note.visible = ui_scale_note.text != ""


func _set_pref(section: String, key: String, value: Variant) -> void:
	ShellPrefs.set_value(section, key, value)
	if section == "display":
		ShellPrefs.apply_display()
		_refresh_ui_scale_note()
	app_call("apply_prefs")
	settings_changed.emit(section)


# --- AI --------------------------------------------------------------------------------

func ai_settings() -> Dictionary:
	var a: Variant = ShellApi.prop("Settings", "ai", {})
	return (a as Dictionary).duplicate() if a is Dictionary else {}


func _profile_list() -> Array[String]:
	var out: Array[String] = []
	if FileAccess.file_exists(PROFILES_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROFILES_PATH))
		if d is Dictionary and (d as Dictionary).get("profiles") is Dictionary:
			for k in (d["profiles"] as Dictionary):
				out.append(str(k))
	if out.is_empty():
		for k in PROFILE_NAMES:
			out.append(str(k))
	return out


func _ai_page() -> VBoxContainer:
	var v := _page()
	var a := ai_settings()
	ai_client_note = UiKit.label(tr("AI runs on the host. These settings apply when you host or play solo."), "Caption", true)
	v.add_child(ai_client_note)
	v.add_child(UiKit.section(tr("Villager AI"), tr("Optional. Villagers talk with a local model; without one they still answer from what they know.")))
	provider_seg = UiSegmented.new().setup(_tr_pairs(PROVIDERS), str(a.get("provider", "ollama")))
	provider_seg.changed.connect(func(id: String) -> void:
		set_ai("provider", id)
		_sync_ai_fields())
	v.add_child(UiKit.row(tr("Provider"), UiKit.hbox(0, [provider_seg, UiKit.spacer()]), "", 170))
	endpoint_edit = UiKit.line_edit(str(a.get("endpoint", "http://127.0.0.1:11434")), "http://127.0.0.1:11434")
	endpoint_edit.text_submitted.connect(func(t: String) -> void: set_ai("endpoint", t.strip_edges()))
	endpoint_edit.focus_exited.connect(func() -> void:
		if endpoint_edit.text.strip_edges() != str(ai_settings().get("endpoint", "")):
			set_ai("endpoint", endpoint_edit.text.strip_edges()))
	v.add_child(UiKit.row(tr("Endpoint"), endpoint_edit, "", 170))
	api_key_edit = UiKit.line_edit(str(a.get("api_key", "")), tr("Only for hosted services"))
	api_key_edit.secret = true
	api_key_edit.focus_exited.connect(func() -> void: set_ai("api_key", api_key_edit.text.strip_edges()))
	api_key_row = UiKit.row(tr("API key"), api_key_edit, "", 170)
	v.add_child(api_key_row)
	model_option = UiKit.option([])
	model_option.item_selected.connect(func(i: int) -> void: set_ai("model", model_option.get_item_text(i)))
	refresh_button = UiKit.button(tr("Refresh"), "SecondaryButton", refresh_models)
	v.add_child(UiKit.row(tr("Model"), UiKit.hbox(UiTokens.SPACE_M, [model_option, refresh_button]), "", 170))
	var initial: Array[String] = [str(a.get("model", ""))]
	_set_models(initial, str(a.get("model", "")))
	_profile_ids = _profile_list()
	var names: Array = []
	var sel := 0
	for i in _profile_ids.size():
		names.append(tr(PROFILE_NAMES.get(_profile_ids[i], _profile_ids[i])))
		if _profile_ids[i] == str(a.get("profile", "sameMachinePlayerFirst")):
			sel = i
	profile_option = UiKit.option(names, sel)
	profile_option.item_selected.connect(func(i: int) -> void: set_ai("profile", _profile_ids[i]))
	v.add_child(UiKit.row(tr("Load profile"), profile_option, "", 170))
	test_button = UiKit.button(tr("Test connection"), "", test_connection, 200)
	test_label = UiKit.label("", "Caption", true)
	test_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UiKit.hbox(UiTokens.SPACE_L, [test_button, test_label]))
	pause_check = UiKit.check(tr("Pause the AI (villagers answer from memory)"), false)
	pause_check.toggled.connect(set_ai_paused)
	v.add_child(pause_check)
	ai_status = UiKit.label("", "Caption", true)
	v.add_child(ai_status)
	_sync_ai_fields()
	return v


func _sync_ai_fields() -> void:
	var p := provider_seg.value
	var on := p != "disabled"
	endpoint_edit.editable = on
	model_option.disabled = not on
	refresh_button.disabled = not on
	test_button.disabled = not on
	api_key_row.visible = p == "openai"
	var client := ShellApi.is_client()
	ai_client_note.visible = client
	refit()


## Writes one AI setting to Settings.ai, saves and reconfigures the Ai autoload.
func set_ai(key: String, value: Variant) -> void:
	var s := _settings()
	var a := ai_settings()
	a[key] = value
	if s != null and "ai" in s:
		s.set("ai", a)
		if s.has_method("save_settings"):
			s.call("save_settings")
	ShellApi.call_on("Ai", "configure", [{key: value}])
	settings_changed.emit("ai")


func _set_models(list: Array[String], selected: String) -> void:
	models = []
	for m in list:
		if m != "":
			models.append(m)
	if selected != "" and not models.has(selected):
		models.push_front(selected)
	model_option.clear()
	var sel := 0
	for i in models.size():
		model_option.add_item(models[i])
		if models[i] == selected:
			sel = i
	if not models.is_empty():
		model_option.select(sel)


func refresh_models() -> void:
	var ai := ShellApi.ai()
	if not ShellApi.has(ai, "list_models"):
		test_label.text = tr("The AI module is not available.")
		return
	refresh_button.disabled = true
	test_label.remove_theme_color_override("font_color")
	test_label.text = tr("Looking for models ...")
	var probe := {"provider": provider_seg.value, "endpoint": endpoint_edit.text.strip_edges(), "api_key": api_key_edit.text.strip_edges()}
	var found: Array = await ai.call("list_models", probe)
	if not is_inside_tree():
		return
	refresh_button.disabled = false
	var list: Array[String] = []
	for m in found:
		list.append(str(m))
	var current := str(ai_settings().get("model", ""))
	_set_models(list, current)
	if list.is_empty():
		_test_result(false, tr("No models found at this endpoint. Is the model server running?"))
	else:
		_test_result(true, tr("Found %d models.") % list.size())


func test_connection() -> void:
	var ai := ShellApi.ai()
	if not ShellApi.has(ai, "check_connection"):
		_test_result(false, tr("The AI module is not available."))
		return
	set_ai("endpoint", endpoint_edit.text.strip_edges())
	test_button.disabled = true
	test_label.remove_theme_color_override("font_color")
	test_label.text = tr("Testing ...")
	var r: Dictionary = await ai.call("check_connection")
	if not is_inside_tree():
		return
	test_button.disabled = false
	_test_result(bool(r.get("ok", false)), describe_check(r))
	var found: Array[String] = []
	for m in r.get("models", []):
		found.append(str(m))
	if not found.is_empty():
		_set_models(found, str(ai_settings().get("model", "")))
	_refresh_ai_status()


## Player-facing text for an Ai.check_connection() result.
static func describe_check(r: Dictionary) -> String:
	if bool(r.get("ok", false)):
		var n := (r.get("models", []) as Array).size()
		var s := TranslationServer.translate("Connected in %d ms.") % int(r.get("latency_ms", 0))
		if n > 0:
			s += " " + TranslationServer.translate("%d models available.") % n
		return s
	var err := str(r.get("error", ""))
	match err:
		"unreachable":
			return TranslationServer.translate("Can't reach the model server. Check the endpoint and that it is running.")
		"":
			return TranslationServer.translate("The model server did not answer.")
	return TranslationServer.translate("Connection failed: %s") % err


func _test_result(ok: bool, text: String) -> void:
	test_label.text = text
	test_label.add_theme_color_override("font_color", UiTokens.LEAF if ok else UiTokens.BERRY)


func set_ai_paused(on: bool) -> void:
	ShellApi.call_on("Ai", "pause" if on else "resume")
	_refresh_ai_status()


func _refresh_ai_status() -> void:
	if ai_status == null:
		return
	var st: Variant = ShellApi.call_on("Ai", "status", [], {})
	if not (st is Dictionary) or (st as Dictionary).is_empty():
		ai_status.text = tr("AI module not loaded.")
		return
	var d: Dictionary = st
	if str(d.get("role", "")) == "client":
		ai_status.text = tr("AI runs on the host.")
		return
	pause_check.set_pressed_no_signal(bool(d.get("paused", false)))
	var parts := PackedStringArray()
	var reach: Variant = d.get("reachable")
	if reach == null:
		parts.append(tr("Not checked yet"))
	elif bool(reach):
		parts.append(tr("Model server reachable"))
	else:
		parts.append(tr("Model server unreachable, villagers answer from memory"))
	if bool(d.get("paused", false)):
		parts.append(tr("Paused"))
	if int(d.get("queue_depth", 0)) > 0:
		parts.append(tr("%d waiting") % int(d["queue_depth"]))
	if d.has("starts_last_hour"):
		parts.append(tr("%d answers in the last hour") % int(d["starts_last_hour"]))
	if d.get("background_blocked") != null:
		parts.append(str(d["background_blocked"]))
	ai_status.text = "  ·  ".join(parts)


# --- player ---------------------------------------------------------------------------

func _player_page() -> VBoxContainer:
	var v := _page()
	v.add_child(UiKit.section(tr("You"), tr("Your name and colour as other gods see them.")))
	player_name_edit = UiKit.line_edit(ShellApi.player_name(), tr("Your name"), 24)
	player_name_edit.text_changed.connect(func(_t: String) -> void: _update_preview())
	player_name_edit.focus_exited.connect(_save_name)
	player_name_edit.text_submitted.connect(func(_t: String) -> void: _save_name())
	v.add_child(UiKit.row(tr("Name"), player_name_edit, "", 170))
	var swatches := UiKit.hbox(UiTokens.SPACE_S)
	var group := ButtonGroup.new()
	var colors := ShellApi.colors()
	var sel := int(ShellPrefs.get_value("player", "color"))
	for i in colors.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(44, 44)
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = tr("Colour %d") % (i + 1)
		var c: Color = colors[i]
		var normal := GenesisTheme.flat(c, UiTokens.WOOD_DARK, 2, 22, Vector4.ZERO)
		var hover := GenesisTheme.flat(c.lightened(0.15), UiTokens.GOLD, 3, 22, Vector4.ZERO)
		var chosen := GenesisTheme.flat(c, UiTokens.CREAM, 4, 22, Vector4.ZERO)
		chosen.shadow_color = UiTokens.GOLD_DEEP
		chosen.shadow_size = 4
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", chosen)
		b.add_theme_stylebox_override("hover_pressed", chosen)
		b.button_pressed = i == sel
		b.pressed.connect(set_color.bind(i))
		swatches.add_child(b)
		color_buttons.append(b)
	v.add_child(UiKit.row(tr("Colour"), swatches, "", 170))
	player_preview = UiKit.label("", "HeaderSmall")
	v.add_child(UiKit.row(tr("Preview"), player_preview, "", 170))
	_update_preview()
	return v


func set_color(i: int) -> void:
	ShellPrefs.set_value("player", "color", i)
	_update_preview()
	settings_changed.emit("player")


func _save_name() -> void:
	var n := player_name_edit.text.strip_edges()
	if n != ShellApi.player_name():
		ShellApi.set_player_name(n)
		app_call("refresh_menu")
		settings_changed.emit("player")


func _update_preview() -> void:
	var colors := ShellApi.colors()
	var i := clampi(int(ShellPrefs.get_value("player", "color")), 0, colors.size() - 1)
	var n := player_name_edit.text.strip_edges()
	player_preview.text = n if n != "" else tr("(no name yet)")
	player_preview.add_theme_color_override("font_color", (colors[i] as Color).darkened(0.25))


func back() -> bool:
	if player_name_edit != null:
		_save_name()
	close()
	return true


func _tr_pairs(list: Array) -> Array:
	var out: Array = []
	for o in list:
		out.append([o[0], tr(o[1])])
	return out
