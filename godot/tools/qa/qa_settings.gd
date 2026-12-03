class_name QaSettings
extends RefCounted
## QA scenario: every option of every Settings tab applies live and persists
## (ui.md §2.6, §6); graphics presets Low..Ultra in a running valley with
## frame times; the interface size with the placement ghost. Run on a fresh
## profile ("settings"), then again on the same profile ("settings_verify")
## to check what was saved is applied at boot.

const FRESH_MASTER := 0.5

var d: QaDriver


func _init(driver: QaDriver) -> void:
	d = driver


func run(which: String = "") -> void:
	if which == "settings_verify":
		await verify()
		return
	d.set_stage("fresh profile")
	_check_bus("master", FRESH_MASTER, "fresh profile master volume")
	# Owner-approved defaults: music 0.5, ambience / effects / interface 0.8.
	for pair: Array in [["music", 0.5], ["ambience", 0.8], ["sfx", 0.8], ["ui", 0.8]]:
		_check_bus(str(pair[0]), float(pair[1]), "fresh profile %s volume" % pair[0])
	if absf(float(ShellPrefs.get_value("audio", "master")) - FRESH_MASTER) > 0.001:
		d.issue("fresh profile master is %s, not 50 %%" % ShellPrefs.get_value("audio", "master"))
	if not await d.to_menu():
		return
	await d.click_text("Settings")
	if not await d.until(func() -> bool: return d.top_screen() is SettingsDialog, 3.0, "settings dialog"):
		return
	var dlg := d.top_screen() as SettingsDialog
	await d.seconds(0.4)
	await _graphics(dlg)
	await _audio(dlg)
	await _gameplay(dlg)
	await _ai(dlg)
	await _player(dlg)
	d.set_stage("close settings")
	await d.click_text("Done", dlg)
	await d.frames(10)
	if d.top_screen() is SettingsDialog:
		d.issue("Done did not close the settings")
	_check_saved()
	await _in_game()


func _tab(dlg: SettingsDialog, id: String) -> void:
	d.set_stage("settings " + id)
	await d.click(dlg.tabs.button(id), "tab " + id)
	await d.frames(4)
	if not (dlg.pages[id] as Control).visible:
		d.issue("tab %s did not show its page" % id)
	await d.shot("settings_" + id)


func _check_bus(key: String, linear: float, what: String) -> void:
	var idx := AudioServer.get_bus_index(str(ShellPrefs.BUSES[key]))
	if idx < 0:
		d.issue("no audio bus for %s" % key)
		return
	var want := ShellPrefs.linear_to_bus_db(linear)
	var have := AudioServer.get_bus_volume_db(idx)
	if absf(have - want) > 0.2 and not (linear <= 0.0 and AudioServer.is_bus_mute(idx)):
		d.issue("%s: bus %s at %.1f dB, expected %.1f dB" % [what, key, have, want])


func _graphics(dlg: SettingsDialog) -> void:
	await _tab(dlg, "graphics")
	var s := d.get_node("/root/Settings")
	for p: String in ["low", "medium", "high", "ultra"]:
		await d.click(dlg.preset_seg.button(p), "preset " + p)
		if str(s.get("graphics_preset")) != p:
			d.issue("preset %s not applied (Settings has %s)" % [p, s.get("graphics_preset")])
		if dlg.preset_caption.text == "":
			d.issue("preset %s has no caption" % p)
	await d.click(dlg.preset_seg.button("high"), "preset high")
	for k in dlg.toggles:
		var c: BaseButton = dlg.toggles[k]
		var before := c.button_pressed
		await d.click(c, "toggle " + str(k))
		var o: Dictionary = s.get("graphics_overrides")
		if not o.has(k) or bool(o[k]) == before:
			d.issue("graphics toggle %s did not reach Settings.graphics_overrides (%s)" % [k, o])
	dlg.render_scale.slider.value = 0.75
	dlg.foliage.slider.value = 0.5
	await d.frames(2)
	var o2: Dictionary = s.get("graphics_overrides")
	if absf(float(o2.get("render_scale", 0.0)) - 0.75) > 0.01 or absf(float(o2.get("foliage_density", 0.0)) - 0.5) > 0.01:
		d.issue("sliders did not reach the overrides: %s" % o2)
	await d.shot("settings_graphics_custom")
	await d.click_text("Reset to preset", dlg)
	if not (s.get("graphics_overrides") as Dictionary).is_empty():
		d.issue("Reset to preset kept overrides: %s" % s.get("graphics_overrides"))
	# Frame rate cap and vsync.
	for i in ShellPrefs.FPS_CAPS.size():
		dlg.fps_option.select(i)
		dlg.fps_option.item_selected.emit(i)
		await d.frames(1)
		if Engine.max_fps <= 0 or Engine.max_fps > 60:
			d.issue("frame cap above 60 fps (Engine.max_fps %d)" % Engine.max_fps)
		if Engine.max_fps != ShellPrefs.FPS_CAPS[i]:
			d.issue("fps cap %d not applied (Engine.max_fps %d)" % [ShellPrefs.FPS_CAPS[i], Engine.max_fps])
	var vs := dlg.vsync_check.button_pressed
	await d.click(dlg.vsync_check, "vsync")
	await d.frames(2)
	var mode := DisplayServer.window_get_vsync_mode()
	if (mode != DisplayServer.VSYNC_DISABLED) == vs:
		d.issue("vsync toggle not applied (mode %d)" % mode)
	await d.click(dlg.vsync_check, "vsync back")
	# Window modes (the desktop flickers for a moment).
	# Off by default: exclusive fullscreen takes over the screen of whoever
	# uses this PC meanwhile (window_modes=1 to run it).
	if d.opt("window_modes", "0") == "1":
		for m: Array in [["borderless", DisplayServer.WINDOW_MODE_FULLSCREEN], ["fullscreen", DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN],
				["windowed", -1]]:
			await d.click(dlg.window_seg.button(str(m[0])), "window " + str(m[0]))
			await d.seconds(1.5)
			var wm := DisplayServer.window_get_mode()
			if int(m[1]) >= 0 and wm != int(m[1]):
				d.issue("window mode %s not applied (mode %d)" % [m[0], wm])
			if int(m[1]) < 0 and wm in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
				d.issue("back to windowed failed (mode %d)" % wm)
			if str(m[0]) == "fullscreen":
				await d.shot("settings_fullscreen")
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await d.seconds(1.0)
		# F11 toggles too.
		await d.key(KEY_F11)
		await d.seconds(1.0)
		if not DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
			d.issue("F11 did not go fullscreen")
		await d.key(KEY_F11)
		await d.seconds(1.0)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		await d.seconds(0.5)
	dlg.fps_option.select(ShellPrefs.FPS_CAPS.find(60))
	dlg.fps_option.item_selected.emit(ShellPrefs.FPS_CAPS.find(60))


func _audio(dlg: SettingsDialog) -> void:
	await _tab(dlg, "audio")
	var values := {"master": 0.4, "music": 0.3, "ambience": 0.6, "sfx": 0.7, "ui": 0.2}
	for k in values:
		var r: UiSliderRow = dlg.volume_rows[k]
		r.slider.value = float(values[k])
		await d.frames(2)
		_check_bus(str(k), float(values[k]), "slider %s" % k)
	var r0: UiSliderRow = dlg.volume_rows["music"]
	r0.slider.value = 0.0
	await d.frames(2)
	_check_bus("music", 0.0, "music slider at 0")
	r0.slider.value = 0.3
	var m := dlg.mute_check.button_pressed
	await d.click(dlg.mute_check, "mute in background")
	if bool(ShellPrefs.get_value("audio", "mute_unfocused")) == m:
		d.issue("mute in background not saved")
	await d.click(dlg.mute_check, "mute in background back")
	var audio := d.get_node_or_null("/root/Audio")
	var styles: Array = dlg.music_styles()
	d.note("music styles: %s" % str(styles))
	for st in styles:
		if not bool(st.get("available", true)):
			d.issue("music style %s not available (licensed pack missing?)" % st["id"])
			continue
		await d.click(dlg.music_seg.button(str(st["id"])), "music " + str(st["id"]))
		await d.seconds(1.0)
		if audio != null and str(audio.get("music_style")) != str(st["id"]):
			d.issue("music style %s not applied (Audio has %s)" % [st["id"], audio.get("music_style")])
		if str(ShellPrefs.get_value("audio", "music_style")) != str(st["id"]):
			d.issue("music style %s not saved" % st["id"])
	await d.click(dlg.music_seg.button("medieval"), "music medieval")
	await d.shot("settings_audio_set")


func _gameplay(dlg: SettingsDialog) -> void:
	await _tab(dlg, "gameplay")
	dlg.ui_scale.slider.value = 1.25
	await d.seconds(1.0)
	if absf(d.get_tree().root.content_scale_factor - 1.25) > 0.01:
		d.issue("interface size 125 %% not applied (factor %.2f)" % d.get_tree().root.content_scale_factor)
	await d.shot("settings_ui_125")
	dlg.ui_scale.slider.value = 0.75
	await d.seconds(1.0)
	await d.shot("settings_ui_75")
	dlg.ui_scale.slider.value = 1.0
	await d.seconds(1.0)
	for pair: Array in [[dlg.edge_pan_check, "edge_pan"], [dlg.auto_accept_check, "auto_accept_settlers"], [dlg.tutorial_check, "tutorial"]]:
		var c: BaseButton = pair[0]
		var before := bool(ShellPrefs.get_value("gameplay", str(pair[1])))
		await d.click(c, str(pair[1]))
		if bool(ShellPrefs.get_value("gameplay", str(pair[1]))) == before:
			d.issue("gameplay %s not saved" % pair[1])
		await d.click(c, str(pair[1]) + " back")
	dlg.autosave_option.select(1)
	dlg.autosave_option.item_selected.emit(1)
	if int(ShellPrefs.get_value("gameplay", "autosave_minutes")) != SettingsDialog.AUTOSAVE[1]:
		d.issue("autosave not saved")


func _ai(dlg: SettingsDialog) -> void:
	await _tab(dlg, "ai")
	var s := d.get_node("/root/Settings")
	await d.click(dlg.provider_seg.button("disabled"), "AI off")
	if str((s.get("ai") as Dictionary).get("provider", "")) != "disabled":
		d.issue("AI provider Off not saved")
	if not dlg.test_button.disabled:
		d.issue("Test connection enabled with AI off")
	await d.shot("settings_ai_off")
	await d.click(dlg.provider_seg.button("openai"), "AI openai")
	if not dlg.api_key_row.visible:
		d.issue("API key row hidden for OpenAI-compatible")
	await d.click(dlg.provider_seg.button("ollama"), "AI ollama")
	await d.click(dlg.refresh_button, "Refresh models")
	await d.until(func() -> bool: return not dlg.refresh_button.disabled, 15.0, "model list")
	d.note("AI models: %s, label '%s'" % [str(dlg.models), dlg.test_label.text])
	if d.opt("ai_test", "0") == "1":
		await d.click(dlg.test_button, "Test connection")
		await d.until(func() -> bool: return not dlg.test_button.disabled, 90.0, "connection test")
		d.note("AI test: %s" % dlg.test_label.text)
	await d.shot("settings_ai")
	# QA runs stay offline unless asked: the rest of the run should not load a model.
	if d.opt("ai_keep", "0") != "1":
		await d.click(dlg.provider_seg.button("disabled"), "AI off again")


func _player(dlg: SettingsDialog) -> void:
	await _tab(dlg, "player")
	dlg.player_name_edit.text = "QA Tester"
	dlg.player_name_edit.text_submitted.emit(dlg.player_name_edit.text)
	await d.frames(2)
	var s := d.get_node("/root/Settings")
	if str(s.get("player_name")) != "QA Tester":
		d.issue("player name not saved (%s)" % s.get("player_name"))
	if dlg.color_buttons.size() > 3:
		await d.click(dlg.color_buttons[3], "colour 4")
		if int(ShellPrefs.get_value("player", "color")) != 3:
			d.issue("player colour not saved (%s)" % ShellPrefs.get_value("player", "color"))
	await d.shot("settings_player_set")


## What the dialog changed is in user://settings.cfg.
func _check_saved() -> void:
	d.set_stage("settings saved")
	var c := ConfigFile.new()
	if c.load("user://settings.cfg") != OK:
		d.issue("no settings.cfg written")
		return
	var want := {"audio/master": 0.4, "audio/music": 0.3, "audio/ui": 0.2, "player/color": 3, "player/name": "QA Tester",
			"display/fps_cap": 60, "gameplay/autosave_minutes": SettingsDialog.AUTOSAVE[1], "graphics/preset": "high"}
	for k: String in want:
		var parts := k.split("/")
		var v: Variant = c.get_value(parts[0], parts[1], null)
		if v == null or str(v) != str(want[k]) and not (v is float and absf(float(v) - float(want[k])) < 0.001):
			d.issue("settings.cfg %s = %s, expected %s" % [k, v, want[k]])
	d.note("settings.cfg sections: %s" % str(c.get_sections()))


## Second boot on the same profile: the saved values are applied.
func verify() -> void:
	d.set_stage("verify saved settings")
	_check_bus("master", 0.4, "saved master")
	_check_bus("music", 0.3, "saved music")
	_check_bus("ui", 0.2, "saved interface sounds")
	if Engine.max_fps != 60:
		d.issue("saved fps cap not applied at boot (%d)" % Engine.max_fps)
	var s := d.get_node("/root/Settings")
	if str(s.get("player_name")) != "QA Tester":
		d.issue("player name not loaded at boot (%s)" % s.get("player_name"))
	if str((s.get("ai") as Dictionary).get("provider", "")) != "disabled":
		d.issue("AI provider not loaded at boot (%s)" % s.get("ai"))
	if not await d.to_menu():
		return
	await d.shot("verify_menu")
	var menu := d.top_screen()
	if d.find_button("Continue") != null:
		d.note("Continue shown on the second boot")
	if menu != null and not _text_in(menu, "QA Tester"):
		d.issue("main menu footer does not name the player 'QA Tester'")


static func _text_in(n: Node, text: String) -> bool:
	if n is Label and (n as Label).text.contains(text):
		return true
	for c in n.get_children():
		if _text_in(c, text):
			return true
	return false


## In a running valley: presets with frame times, interface size with the ghost.
func _in_game() -> void:
	if not await d.new_world("solo", 192, "wagon", "normal", false):
		return
	var u := d.ui()
	if u.tutorial.active:
		await d.click_text("Skip tutorial", u.tutorial)
	await d.key(KEY_2)
	var s := d.get_node("/root/Settings")
	for p: String in ["low", "medium", "high", "ultra"]:
		d.set_stage("preset " + p)
		var dlg: SettingsDialog = d.app.call("open_settings", "graphics")
		await d.frames(5)
		await d.click(dlg.preset_seg.button(p), "preset " + p)
		await d.click_text("Done", dlg)
		await d.frames(5)
		if str(s.get("graphics_preset")) != p:
			d.issue("preset %s not active in game" % p)
		await d.key(KEY_HOME)
		await d.seconds(2.0)
		await d.measure("camp %s 2x" % p, 6.0)
		await d.shot("preset_" + p)
	# Back to Medium for the interface checks.
	var dl2: SettingsDialog = d.app.call("open_settings", "graphics")
	await d.frames(3)
	await d.click(dl2.preset_seg.button("high"), "preset high")
	await d.click_text("Done", dl2)
	for sc: float in [1.25, 0.75, 1.5]:
		d.set_stage("interface %d%%" % int(sc * 100))
		ShellPrefs.set_value("gameplay", "ui_scale", sc)
		ShellPrefs.apply_ui_scale(d.get_tree().root)
		await d.frames(10)
		var t := d.my_town()
		var sid := await d.place("cottage", t.center + Vector2i(randi_range(-8, 8), randi_range(6, 12)))
		if sid == 0:
			d.issue("could not place a cottage at interface size %d %%" % int(sc * 100))
		await d.shot("ui_scale_%d" % int(sc * 100))
	ShellPrefs.set_value("gameplay", "ui_scale", 1.0)
	ShellPrefs.apply_ui_scale(d.get_tree().root)
