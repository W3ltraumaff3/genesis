class_name MainMenu
extends ShellScreen
## Title screen: painted valley art drifting behind a dark column with the
## GENESIS title and the menu (Continue, New world, Tutorial, Load world, Join game,
## Settings, Support GENESIS, Quit). Emits `action(id)`; the app opens the matching screen.

signal action(id: String)

const ITEMS := [
	["continue", "Continue"],
	["new", "New world"],
	["tutorial", "Tutorial"],
	["load", "Load world"],
	["join", "Join game"],
	["settings", "Settings"],
	["support", "Support GENESIS"],
	["quit", "Quit"],
]
## The voluntary Support item is quieter than the others (ui.md §2.2, §2.10).
const SUPPORT_FONT_SIZE := 23
const SUPPORT_HEIGHT := 44

var buttons: Dictionary = {}   ## id -> Button
var backdrop: ArtBackdrop
var _continue_caption: Label
var _player_label: Label
var _items_box: VBoxContainer
var _last: Dictionary = {}


func build() -> void:
	backdrop = ArtBackdrop.new()
	backdrop.art = "menu"
	backdrop.left_shade = 0.88
	add_child(backdrop)

	var column := MarginContainer.new()
	column.anchor_left = 0.0
	column.anchor_right = 0.0
	column.anchor_top = 0.0
	column.anchor_bottom = 1.0
	column.offset_right = 760
	column.add_theme_constant_override("margin_left", 120)
	column.add_theme_constant_override("margin_top", 96)
	column.add_theme_constant_override("margin_bottom", 64)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	var v := UiKit.vbox(0)
	column.add_child(v)

	var title := UiKit.label("GENESIS", "TitleLabel")
	title.add_theme_color_override("font_color", UiTokens.GOLD_BRIGHT)
	v.add_child(title)
	var tagline := UiKit.label(tr("A settlement builder with a life-sim heart"), "HeaderSmall")
	tagline.add_theme_color_override("font_color", UiTokens.CREAM_SOFT)
	tagline.add_theme_font_override("font", GenesisTheme.font("serif"))
	tagline.add_theme_font_size_override("font_size", 26)
	v.add_child(UiKit.margin(tagline, 6, 0, 0, 0))
	var orn := UiKit.separator(true)
	orn.custom_minimum_size = Vector2(440, 0)
	orn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(UiKit.margin(orn, 0, 18, 0, 26))

	_items_box = UiKit.vbox(4)
	v.add_child(_items_box)
	for it in ITEMS:
		var id: String = it[0]
		var b := Button.new()
		b.text = tr(it[1])
		b.theme_type_variation = "MenuItem"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(460, 58)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(_on_item.bind(id))
		b.mouse_entered.connect(b.grab_focus)
		buttons[id] = b
		if id == "support":
			b.add_theme_font_size_override("font_size", SUPPORT_FONT_SIZE)
			b.custom_minimum_size = Vector2(460, SUPPORT_HEIGHT)
			b.icon = UiIcons.glyph("kofi", 26)
			b.tooltip_text = tr("A voluntary tip on Ko-fi; nothing in the game changes")
		if id == "continue":
			var box := UiKit.vbox(0)
			box.add_child(b)
			_continue_caption = UiKit.label("", "CaptionOnWood")
			_continue_caption.add_theme_font_size_override("font_size", 17)
			box.add_child(UiKit.margin(_continue_caption, UiTokens.SPACE_XL + 2, 0, 0, 8))
			_items_box.add_child(box)
		else:
			_items_box.add_child(b)

	v.add_child(UiKit.spacer(false))
	var foot := UiKit.hbox(UiTokens.SPACE_L)
	_player_label = UiKit.label("", "CaptionOnWood")
	foot.add_child(_player_label)
	v.add_child(foot)
	var version := UiKit.label(_version_text(), "CaptionOnWood")
	version.modulate.a = 0.7
	v.add_child(version)

	# Keyboard hints, bottom right.
	var hints := UiKit.hbox(UiTokens.SPACE_S)
	hints.anchor_left = 1.0
	hints.anchor_right = 1.0
	hints.anchor_top = 1.0
	hints.anchor_bottom = 1.0
	hints.offset_left = -520
	hints.offset_right = -48
	hints.offset_top = -64
	hints.offset_bottom = -32
	hints.alignment = BoxContainer.ALIGNMENT_END
	hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for h in [["Up/Down", tr("choose")], ["Enter", tr("select")], ["Esc", tr("back")]]:
		var k := UiKit.label(h[0], "KeyHint")
		k.add_theme_color_override("font_color", UiTokens.CREAM)
		k.add_theme_stylebox_override("normal", GenesisTheme.flat(Color(0, 0, 0, 0.35), Color(UiTokens.CREAM, 0.35), 1, 5, Vector4(7, 1, 7, 2)))
		hints.add_child(k)
		hints.add_child(UiKit.label(h[1], "CaptionOnWood"))
	add_child(hints)
	refresh()


func _version_text() -> String:
	var v := str(ProjectSettings.get_setting("application/config/version", ""))
	return "GENESIS %s" % v if v != "" else "GENESIS"


## Updates Continue (newest save) and the player line. Call after saves change.
func refresh() -> void:
	_last = ShellSaves.newest()
	var cont: Button = buttons.get("continue")
	if cont != null:
		var has_save := not _last.is_empty()
		cont.get_parent().visible = has_save
		if has_save:
			var when := UiKit.relative_date(int(_last.get("modified", 0)))
			_continue_caption.text = str(_last.get("title", _last.get("name", ""))) + ("   ·   " + when if when != "" else "")
	var support: Button = buttons.get("support")
	if support != null:
		support.visible = ShellLinks.has_kofi()
	var name := ShellApi.player_name()
	_player_label.text = tr("Playing as %s") % name if name != "" else tr("Choose your name in Settings > Player")
	UiKit.chain_focus(_focus_list())


func last_save() -> Dictionary:
	return _last


func _focus_list() -> Array:
	var out: Array = []
	for it in ITEMS:
		var b: Button = buttons[it[0]]
		if b.get_parent().visible and b.visible:
			out.append(b)
	return out


func focus_default() -> void:
	if not is_inside_tree():
		return
	var list := _focus_list()
	if not list.is_empty():
		(list[0] as Button).grab_focus()


func animate_in() -> void:
	modulate.a = 0.0
	var t := create_tween()
	t.tween_property(self, "modulate:a", 1.0, UiTokens.FADE)
	var i := 0
	for it in ITEMS:
		var b: Button = buttons[it[0]]
		b.modulate.a = 0.0
		var bt := create_tween()
		bt.tween_property(b, "modulate:a", 1.0, UiTokens.SLOW).set_delay(0.25 + 0.06 * i)
		i += 1


## Esc on the title screen does nothing (Quit is an explicit choice).
func back() -> bool:
	return true


func _on_item(id: String) -> void:
	action.emit(id)
