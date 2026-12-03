extends SceneTree
## Bakes the UI theme (docs/specs/ui.md §3). Two steps, because the theme
## references the textures as imported resources:
##   godot --headless --path godot -s res://src/ui/theme/bake_theme.gd -- textures
##   godot --headless --path godot --import
##   godot --headless --path godot -s res://src/ui/theme/bake_theme.gd -- theme
## Commit the PNGs and genesis_theme.tres.

const DIR := "res://src/ui/theme/textures/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var step := args[0] if args.size() > 0 else "theme"
	if step == "textures":
		_textures()
	else:
		_theme()
	quit(0)


func _save(img: Image, name: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var err := img.save_png(ProjectSettings.globalize_path(DIR + name + ".png"))
	print("%s %s (%dx%d)" % ["ok  " if err == OK else "FAIL", name, img.get_width(), img.get_height()])


func _textures() -> void:
	_save(UiPainter.parchment_panel()["image"], "panel_parchment")
	_save(UiPainter.wood_panel()["image"], "panel_wood")
	for kind in ["wood", "gold", "berry", "paper"]:
		for state in ["normal", "hover", "pressed", "disabled"]:
			_save(UiPainter.plank_button(kind, state)["image"], "btn_%s_%s" % [kind, state])
	for state in ["normal", "hover", "selected", "disabled"]:
		_save(UiPainter.card(state)["image"], "card_" + state)
	for state in ["normal", "hover", "focus", "disabled", "dark"]:
		_save(UiPainter.field(state)["image"], "field_" + state)
	_save(UiPainter.progress_fill()["image"], "progress_fill")
	_save(UiPainter.menu_highlight(), "menu_highlight")
	_save(UiPainter.separator(), "separator")
	_save(UiPainter.check_icon(true), "icon_check_on")
	_save(UiPainter.check_icon(false), "icon_check_off")
	_save(UiPainter.check_icon(true, false, true), "icon_check_on_disabled")
	_save(UiPainter.check_icon(false, false, true), "icon_check_off_disabled")
	_save(UiPainter.check_icon(true, true), "icon_radio_on")
	_save(UiPainter.check_icon(false, true), "icon_radio_off")
	_save(UiPainter.switch_icon(true), "icon_switch_on")
	_save(UiPainter.switch_icon(false), "icon_switch_off")
	_save(UiPainter.arrow_icon("down"), "icon_arrow_down")
	_save(UiPainter.arrow_icon("left", UiTokens.INK_SOFT, 28), "icon_arrow_left")
	_save(UiPainter.arrow_icon("right", UiTokens.INK_SOFT, 28), "icon_arrow_right")
	_save(UiPainter.knob_icon(false), "icon_knob")
	_save(UiPainter.knob_icon(true), "icon_knob_hover")
	_save(UiPainter.close_icon(), "icon_close")
	_save(UiPainter.lock_icon(), "icon_lock")


func _theme() -> void:
	var th := GenesisTheme.build()
	var err := ResourceSaver.save(th, GenesisTheme.PATH)
	print("theme saved: ", error_string(err))
