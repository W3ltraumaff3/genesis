class_name GenesisTheme
extends RefCounted
## The shared GENESIS UI theme (docs/specs/ui.md §3).
##
##   GenesisTheme.get_theme()   the baked theme (genesis_theme.tres), cached
##   GenesisTheme.build()       builds it from tokens, textures and fonts
##   GenesisTheme.font(name)    "title", "display", "serif", "sans", "sans_medium", "sans_bold"
##
## main.gd installs it on the root window, so every Control inherits it. Type
## variations (set `theme_type_variation`): see VARIATIONS.

const T := preload("res://src/ui/theme/ui_tokens.gd")
const PATH := "res://src/ui/theme/genesis_theme.tres"
const TEX := "res://src/ui/theme/textures/"
const FONTS := "res://src/ui/theme/fonts/"

## Type variations every UI stream may use.
const VARIATIONS := {
	"Button": ["PrimaryButton", "DangerButton", "SecondaryButton", "GhostButton", "MenuItem", "CardButton",
			"TabPill", "IconButton"],
	"Label": ["TitleLabel", "HeaderLarge", "HeaderMedium", "HeaderSmall", "Caption", "Muted", "LabelOnWood",
			"CaptionOnWood", "ErrorLabel", "SuccessLabel", "KeyHint"],
	"PanelContainer": ["WoodPanel", "CardPanel", "InsetPanel", "BannerPanel", "ToastPanel"],
	"ProgressBar": ["LoadingBar"],
	"HSeparator": ["OrnamentSeparator"],
}

static var _cached: Theme = null
static var _fonts: Dictionary = {}


static func get_theme() -> Theme:
	if _cached != null:
		return _cached
	if ResourceLoader.exists(PATH):
		_cached = load(PATH) as Theme
	if _cached == null:
		_cached = build()
	return _cached


## Font by role. Falls back to the engine default font when a file is missing.
static func font(role: String) -> Font:
	if _fonts.has(role):
		return _fonts[role]
	var f: Font = null
	match role:
		"title":
			f = _variation("Cinzel-Variable.ttf", 700, 0.0, 2)
		"display":
			f = _variation("Alegreya-Variable.ttf", 700)
		"serif":
			f = _variation("Alegreya-Variable.ttf", 500)
		"sans":
			f = _file("AlegreyaSans-Regular.ttf")
		"sans_medium":
			f = _file("AlegreyaSans-Medium.ttf")
		"sans_bold":
			f = _file("AlegreyaSans-Bold.ttf")
	if f == null:
		f = ThemeDB.fallback_font
	_fonts[role] = f
	return f


static func _file(file: String) -> FontFile:
	var path := FONTS + file
	if not ResourceLoader.exists(path):
		return null
	var ff := load(path) as FontFile
	if ff != null and ff.fallbacks.is_empty():
		# Names from any language still render (system font as last resort).
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "DejaVu Sans", "Arial"])
		ff.fallbacks = [sys]
	return ff


static func _variation(file: String, weight: int, embolden: float = 0.0, spacing_glyph: int = 0) -> Font:
	var base := _file(file)
	if base == null:
		return null
	var v := FontVariation.new()
	v.base_font = base
	v.variation_opentype = {"wght": weight}
	v.variation_embolden = embolden
	if spacing_glyph != 0:
		v.spacing_glyph = spacing_glyph
	return v


static func tex(name: String) -> Texture2D:
	var path := TEX + name + ".png"
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


# --- style boxes ----------------------------------------------------------------

## Nine-patch from a baked texture. Parchment tiles (its noise is periodic);
## wood grain is not periodic, so planks and wood panels stretch (`stretch_h`).
static func nine(name: String, margin: int, content: Vector4 = Vector4(-1, -1, -1, -1), stretch_v: bool = false,
		fallback: StyleBox = null, stretch_h: bool = false) -> StyleBox:
	var t := tex(name)
	if t == null:
		return fallback if fallback != null else flat(T.PARCHMENT, T.WOOD_DARK, 2, T.RADIUS_M)
	var sb := StyleBoxTexture.new()
	sb.texture = t
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH if stretch_h else StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH if stretch_v else StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	if content.x >= 0:
		sb.content_margin_left = content.x
		sb.content_margin_top = content.y
		sb.content_margin_right = content.z
		sb.content_margin_bottom = content.w
	return sb


static func flat(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = T.RADIUS_S,
		pad: Vector4 = Vector4(T.SPACE_M, T.SPACE_S, T.SPACE_M, T.SPACE_S)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 6
	sb.anti_aliasing = true
	sb.content_margin_left = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_right = pad.z
	sb.content_margin_bottom = pad.w
	return sb


static func empty(pad: Vector4 = Vector4(0, 0, 0, 0)) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_right = pad.z
	sb.content_margin_bottom = pad.w
	return sb


static func focus_ring() -> StyleBoxFlat:
	var sb := flat(Color(0, 0, 0, 0), T.GOLD_BRIGHT, 2, T.RADIUS_M)
	sb.draw_center = false
	sb.expand_margin_left = 3
	sb.expand_margin_right = 3
	sb.expand_margin_top = 3
	sb.expand_margin_bottom = 3
	return sb


static func image_tex(name: String) -> Texture2D:
	return tex(name)


# --- build ------------------------------------------------------------------------

static func build() -> Theme:
	var th := Theme.new()
	th.default_font = font("sans")
	th.default_font_size = T.FONT_BODY
	_panels(th)
	_buttons(th)
	_labels(th)
	_inputs(th)
	_ranges(th)
	_containers(th)
	_lists(th)
	return th


static func _panels(th: Theme) -> void:
	var parchment := nine("panel_parchment", 44, Vector4(40, 34, 40, 36))
	th.set_stylebox("panel", "Panel", parchment)
	th.set_stylebox("panel", "PanelContainer", parchment)
	th.set_stylebox("panel", "PopupPanel", nine("panel_parchment", 44, Vector4(24, 20, 24, 20)))
	th.set_stylebox("panel", "AcceptDialog", nine("panel_parchment", 44, Vector4(24, 20, 24, 20)))
	_var(th, "WoodPanel", "PanelContainer")
	th.set_stylebox("panel", "WoodPanel", nine("panel_wood", 36, Vector4(30, 26, 30, 28),
			true, flat(T.WOOD_DARK, T.WOOD_DEEP, 2, T.RADIUS_L), true))
	_var(th, "CardPanel", "PanelContainer")
	th.set_stylebox("panel", "CardPanel", nine("card_normal", 24, Vector4(18, 14, 18, 16)))
	_var(th, "InsetPanel", "PanelContainer")
	var inset := flat(Color(0.42, 0.29, 0.14, 0.09), Color(0.42, 0.29, 0.14, 0.22), 1, T.RADIUS_M,
			Vector4(T.SPACE_L, T.SPACE_M, T.SPACE_L, T.SPACE_M))
	th.set_stylebox("panel", "InsetPanel", inset)
	_var(th, "BannerPanel", "PanelContainer")
	var banner := flat(Color(0.16, 0.09, 0.04, 0.88), T.GOLD_DEEP, 1, T.RADIUS_M,
			Vector4(T.SPACE_XL, T.SPACE_M, T.SPACE_XL, T.SPACE_M))
	banner.shadow_color = T.SHADOW
	banner.shadow_size = 10
	banner.shadow_offset = Vector2(0, 3)
	th.set_stylebox("panel", "BannerPanel", banner)
	_var(th, "ToastPanel", "PanelContainer")
	th.set_stylebox("panel", "ToastPanel", banner.duplicate())
	th.set_stylebox("panel", "TooltipPanel", flat(Color(0.16, 0.09, 0.04, 0.95), T.GOLD_DEEP, 1, T.RADIUS_S,
			Vector4(T.SPACE_M, T.SPACE_S, T.SPACE_M, T.SPACE_S)))
	th.set_color("font_color", "TooltipLabel", T.CREAM)
	th.set_font("font", "TooltipLabel", font("sans"))
	th.set_font_size("font_size", "TooltipLabel", T.FONT_CAPTION + 1)


static func _button_states(th: Theme, type: String, kind: String, text: Color, text_hover: Color, pad_x: int = 22,
		font_name: String = "sans_bold", size: int = T.FONT_BUTTON) -> void:
	var pad := Vector4(pad_x, 8, pad_x, 12)
	var normal := nine("btn_%s_normal" % kind, 14, pad, true, null, true)
	var hover := nine("btn_%s_hover" % kind, 14, pad, true, null, true)
	var pressed := nine("btn_%s_pressed" % kind, 14, Vector4(pad.x, pad.y + 2, pad.z, pad.w - 2), true, null, true)
	var disabled := nine("btn_%s_disabled" % kind, 14, pad, true, null, true)
	th.set_stylebox("normal", type, normal)
	th.set_stylebox("hover", type, hover)
	th.set_stylebox("pressed", type, pressed)
	th.set_stylebox("hover_pressed", type, pressed)
	th.set_stylebox("disabled", type, disabled)
	th.set_stylebox("focus", type, focus_ring())
	th.set_color("font_color", type, text)
	th.set_color("font_hover_color", type, text_hover)
	th.set_color("font_pressed_color", type, text_hover)
	th.set_color("font_hover_pressed_color", type, text_hover)
	th.set_color("font_focus_color", type, text_hover)
	th.set_color("font_disabled_color", type, Color(text, 0.5))
	th.set_color("icon_normal_color", type, text)
	th.set_color("icon_hover_color", type, text_hover)
	th.set_color("icon_pressed_color", type, text_hover)
	th.set_color("icon_focus_color", type, text_hover)
	th.set_color("font_outline_color", type, Color(0, 0, 0, 0.35))
	th.set_font("font", type, font(font_name))
	th.set_font_size("font_size", type, size)
	th.set_constant("h_separation", type, T.SPACE_S)
	th.set_constant("outline_size", type, 0)


static func _buttons(th: Theme) -> void:
	_button_states(th, "Button", "wood", T.CREAM, Color("#fff6de"))
	for t in ["PrimaryButton", "DangerButton", "SecondaryButton", "GhostButton", "MenuItem", "CardButton", "TabPill",
			"IconButton"]:
		_var(th, t, "Button")
	_button_states(th, "PrimaryButton", "gold", T.WOOD_DEEP, Color("#1e1005"))
	_button_states(th, "DangerButton", "berry", T.CREAM, Color("#fff6de"))
	_button_states(th, "SecondaryButton", "paper", T.INK, T.WOOD_DEEP, 18, "sans_bold", T.FONT_BODY)
	# Ghost: text-only action on parchment.
	var ghost_pad := Vector4(T.SPACE_M, T.SPACE_S, T.SPACE_M, T.SPACE_S)
	th.set_stylebox("normal", "GhostButton", empty(ghost_pad))
	th.set_stylebox("hover", "GhostButton", flat(Color(0.42, 0.29, 0.14, 0.12), Color(0, 0, 0, 0), 0, T.RADIUS_S, ghost_pad))
	th.set_stylebox("pressed", "GhostButton", flat(Color(0.42, 0.29, 0.14, 0.22), Color(0, 0, 0, 0), 0, T.RADIUS_S, ghost_pad))
	th.set_stylebox("hover_pressed", "GhostButton", flat(Color(0.42, 0.29, 0.14, 0.22), Color(0, 0, 0, 0), 0, T.RADIUS_S, ghost_pad))
	th.set_stylebox("disabled", "GhostButton", empty(ghost_pad))
	th.set_stylebox("focus", "GhostButton", focus_ring())
	th.set_color("font_color", "GhostButton", T.INK_SOFT)
	th.set_color("font_hover_color", "GhostButton", T.INK)
	th.set_color("font_pressed_color", "GhostButton", T.INK)
	th.set_color("font_focus_color", "GhostButton", T.INK)
	th.set_color("font_disabled_color", "GhostButton", T.INK_FAINT)
	th.set_font("font", "GhostButton", font("sans_bold"))
	th.set_font_size("font_size", "GhostButton", T.FONT_BODY)
	# Icon buttons (close, dice): square ghost.
	var ib := Vector4(6, 6, 6, 6)
	th.set_stylebox("normal", "IconButton", empty(ib))
	th.set_stylebox("hover", "IconButton", flat(Color(0.42, 0.29, 0.14, 0.14), Color(0, 0, 0, 0), 0, T.RADIUS_S, ib))
	th.set_stylebox("pressed", "IconButton", flat(Color(0.42, 0.29, 0.14, 0.24), Color(0, 0, 0, 0), 0, T.RADIUS_S, ib))
	th.set_stylebox("disabled", "IconButton", empty(ib))
	th.set_stylebox("focus", "IconButton", focus_ring())
	th.set_color("icon_normal_color", "IconButton", T.INK_SOFT)
	th.set_color("icon_hover_color", "IconButton", T.INK)
	th.set_color("icon_pressed_color", "IconButton", T.INK)
	th.set_color("font_color", "IconButton", T.INK_SOFT)
	th.set_color("font_hover_color", "IconButton", T.INK)
	th.set_font_size("font_size", "IconButton", T.FONT_H3)
	# Main-menu items: large serif text on the dark menu column.
	var mi_pad := Vector4(T.SPACE_XL, T.SPACE_S, T.SPACE_XL, T.SPACE_S + 2)
	var hl := tex("menu_highlight")
	var mi_hover: StyleBox
	if hl != null:
		var sbt := StyleBoxTexture.new()
		sbt.texture = hl
		sbt.content_margin_left = mi_pad.x
		sbt.content_margin_top = mi_pad.y
		sbt.content_margin_right = mi_pad.z
		sbt.content_margin_bottom = mi_pad.w
		mi_hover = sbt
	else:
		mi_hover = flat(Color(T.GOLD, 0.18), Color(0, 0, 0, 0), 0, T.RADIUS_S, mi_pad)
	th.set_stylebox("normal", "MenuItem", empty(mi_pad))
	th.set_stylebox("hover", "MenuItem", mi_hover)
	th.set_stylebox("pressed", "MenuItem", mi_hover)
	th.set_stylebox("hover_pressed", "MenuItem", mi_hover)
	th.set_stylebox("focus", "MenuItem", mi_hover)
	th.set_stylebox("disabled", "MenuItem", empty(mi_pad))
	th.set_color("font_color", "MenuItem", T.CREAM)
	th.set_color("font_hover_color", "MenuItem", T.GOLD_BRIGHT)
	th.set_color("font_pressed_color", "MenuItem", Color("#fff1c4"))
	th.set_color("font_hover_pressed_color", "MenuItem", Color("#fff1c4"))
	th.set_color("font_focus_color", "MenuItem", T.GOLD_BRIGHT)
	th.set_color("font_disabled_color", "MenuItem", Color(T.CREAM, 0.35))
	th.set_color("font_outline_color", "MenuItem", Color(0.1, 0.05, 0.0, 0.6))
	th.set_constant("outline_size", "MenuItem", 0)
	th.set_font("font", "MenuItem", font("display"))
	th.set_font_size("font_size", "MenuItem", 31)
	th.set_constant("align_to_largest_stylebox", "MenuItem", 1)
	# Selectable cards (world size, mode, difficulty ...): toggle buttons.
	var cpad := Vector4(18, 14, 18, 16)
	th.set_stylebox("normal", "CardButton", nine("card_normal", 24, cpad))
	th.set_stylebox("hover", "CardButton", nine("card_hover", 24, cpad))
	th.set_stylebox("pressed", "CardButton", nine("card_selected", 24, cpad))
	th.set_stylebox("hover_pressed", "CardButton", nine("card_selected", 24, cpad))
	th.set_stylebox("disabled", "CardButton", nine("card_disabled", 24, cpad))
	th.set_stylebox("focus", "CardButton", focus_ring())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		th.set_color(c, "CardButton", T.INK)
	th.set_color("font_disabled_color", "CardButton", T.INK_FAINT)
	th.set_font("font", "CardButton", font("sans_bold"))
	th.set_font_size("font_size", "CardButton", T.FONT_BODY)
	# Pills for segmented choices and settings tabs.
	var ppad := Vector4(T.SPACE_L, 6, T.SPACE_L, 8)
	th.set_stylebox("normal", "TabPill", flat(Color(0.42, 0.29, 0.14, 0.08), Color(0.42, 0.29, 0.14, 0.25), 1, 18, ppad))
	th.set_stylebox("hover", "TabPill", flat(Color(0.84, 0.64, 0.28, 0.22), T.GOLD, 1, 18, ppad))
	th.set_stylebox("pressed", "TabPill", flat(T.WOOD, T.WOOD_DEEP, 1, 18, ppad))
	th.set_stylebox("hover_pressed", "TabPill", flat(T.WOOD_LIGHT, T.WOOD_DEEP, 1, 18, ppad))
	th.set_stylebox("disabled", "TabPill", flat(Color(0.42, 0.29, 0.14, 0.04), Color(0.42, 0.29, 0.14, 0.12), 1, 18, ppad))
	var pill_focus := focus_ring()
	pill_focus.set_corner_radius_all(20)
	th.set_stylebox("focus", "TabPill", pill_focus)
	th.set_color("font_color", "TabPill", T.INK_SOFT)
	th.set_color("font_hover_color", "TabPill", T.INK)
	th.set_color("font_pressed_color", "TabPill", T.CREAM)
	th.set_color("font_hover_pressed_color", "TabPill", T.CREAM)
	th.set_color("font_focus_color", "TabPill", T.INK)
	th.set_color("font_disabled_color", "TabPill", T.INK_FAINT)
	th.set_font("font", "TabPill", font("sans_bold"))
	th.set_font_size("font_size", "TabPill", T.FONT_BODY)


static func _label(th: Theme, type: String, f: String, size: int, color: Color, outline: int = 0,
		outline_color: Color = Color(0, 0, 0, 0)) -> void:
	if type != "Label":
		_var(th, type, "Label")
	th.set_font("font", type, font(f))
	th.set_font_size("font_size", type, size)
	th.set_color("font_color", type, color)
	th.set_constant("outline_size", type, outline)
	th.set_color("font_outline_color", type, outline_color)
	th.set_color("font_shadow_color", type, Color(0, 0, 0, 0))


static func _labels(th: Theme) -> void:
	_label(th, "Label", "sans", T.FONT_BODY, T.INK)
	th.set_constant("line_spacing", "Label", 2)
	_label(th, "TitleLabel", "title", T.FONT_TITLE, T.CREAM, 0)
	th.set_color("font_shadow_color", "TitleLabel", Color(0.12, 0.05, 0.0, 0.7))
	th.set_constant("shadow_offset_x", "TitleLabel", 0)
	th.set_constant("shadow_offset_y", "TitleLabel", 4)
	th.set_constant("shadow_outline_size", "TitleLabel", 14)
	_label(th, "HeaderLarge", "display", T.FONT_H1, T.INK)
	_label(th, "HeaderMedium", "display", T.FONT_H2, T.INK)
	_label(th, "HeaderSmall", "display", T.FONT_H3, T.WOOD)
	_label(th, "Caption", "sans", T.FONT_CAPTION, T.INK_SOFT)
	_label(th, "Muted", "sans", T.FONT_BODY, T.INK_SOFT)
	_label(th, "LabelOnWood", "sans_medium", T.FONT_BODY, T.CREAM)
	_label(th, "CaptionOnWood", "sans", T.FONT_CAPTION, T.CREAM_SOFT)
	_label(th, "ErrorLabel", "sans_medium", T.FONT_BODY, T.BERRY)
	_label(th, "SuccessLabel", "sans_medium", T.FONT_BODY, T.LEAF)
	_label(th, "KeyHint", "sans_bold", T.FONT_CAPTION, T.INK_SOFT)
	th.set_stylebox("normal", "KeyHint", flat(Color(0.42, 0.29, 0.14, 0.1), Color(0.42, 0.29, 0.14, 0.35), 1, 5,
			Vector4(7, 1, 7, 2)))
	th.set_font("normal_font", "RichTextLabel", font("sans"))
	th.set_font("bold_font", "RichTextLabel", font("sans_bold"))
	th.set_font("italics_font", "RichTextLabel", font("serif"))
	th.set_font_size("normal_font_size", "RichTextLabel", T.FONT_BODY)
	th.set_font_size("bold_font_size", "RichTextLabel", T.FONT_BODY)
	th.set_font_size("italics_font_size", "RichTextLabel", T.FONT_BODY)
	th.set_color("default_color", "RichTextLabel", T.INK)
	th.set_stylebox("normal", "RichTextLabel", empty())
	th.set_stylebox("focus", "RichTextLabel", empty())


static func _inputs(th: Theme) -> void:
	var pad := Vector4(T.SPACE_M, 9, T.SPACE_M, 10)
	for type in ["LineEdit", "TextEdit"]:
		th.set_stylebox("normal", type, nine("field_normal", 12, pad))
		th.set_stylebox("focus", type, nine("field_focus", 12, pad))
		th.set_stylebox("read_only", type, nine("field_disabled", 12, pad))
		th.set_color("font_color", type, T.INK)
		th.set_color("font_placeholder_color", type, T.INK_FAINT)
		th.set_color("font_uneditable_color", type, T.INK_SOFT)
		th.set_color("caret_color", type, T.WOOD_DEEP)
		th.set_color("selection_color", type, Color(T.GOLD, 0.45))
		th.set_color("font_selected_color", type, T.INK)
		th.set_color("clear_button_color", type, T.INK_SOFT)
		th.set_font("font", type, font("sans"))
		th.set_font_size("font_size", type, T.FONT_BODY)
	th.set_constant("caret_width", "LineEdit", 2)
	# OptionButton: a paper field with a chevron.
	var opad := Vector4(T.SPACE_M, 8, T.SPACE_M, 10)
	th.set_stylebox("normal", "OptionButton", nine("field_normal", 12, opad))
	th.set_stylebox("hover", "OptionButton", nine("field_hover", 12, opad))
	th.set_stylebox("pressed", "OptionButton", nine("field_focus", 12, opad))
	th.set_stylebox("hover_pressed", "OptionButton", nine("field_focus", 12, opad))
	th.set_stylebox("disabled", "OptionButton", nine("field_disabled", 12, opad))
	th.set_stylebox("focus", "OptionButton", focus_ring())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		th.set_color(c, "OptionButton", T.INK)
	th.set_color("font_disabled_color", "OptionButton", T.INK_FAINT)
	th.set_font("font", "OptionButton", font("sans"))
	th.set_font_size("font_size", "OptionButton", T.FONT_BODY)
	var arrow := tex("icon_arrow_down")
	if arrow != null:
		th.set_icon("arrow", "OptionButton", arrow)
	th.set_constant("arrow_margin", "OptionButton", T.SPACE_M)
	# Popup menus (OptionButton lists, context menus).
	th.set_stylebox("panel", "PopupMenu", flat(T.PARCHMENT_LIGHT, T.WOOD, 2, T.RADIUS_M, Vector4(6, 6, 6, 6)))
	th.set_stylebox("hover", "PopupMenu", flat(Color(T.GOLD, 0.35), Color(0, 0, 0, 0), 0, T.RADIUS_S))
	th.set_color("font_color", "PopupMenu", T.INK)
	th.set_color("font_hover_color", "PopupMenu", T.WOOD_DEEP)
	th.set_color("font_disabled_color", "PopupMenu", T.INK_FAINT)
	th.set_font("font", "PopupMenu", font("sans"))
	th.set_font_size("font_size", "PopupMenu", T.FONT_BODY)
	th.set_constant("v_separation", "PopupMenu", 10)
	th.set_constant("h_separation", "PopupMenu", 10)
	var radio_on := tex("icon_radio_on")
	var radio_off := tex("icon_radio_off")
	if radio_on != null:
		th.set_icon("radio_checked", "PopupMenu", radio_on)
		th.set_icon("radio_unchecked", "PopupMenu", radio_off)
		th.set_icon("checked", "PopupMenu", tex("icon_check_on"))
		th.set_icon("unchecked", "PopupMenu", tex("icon_check_off"))
	# Check boxes and switches.
	for type in ["CheckBox", "CheckButton"]:
		var cpad := Vector4(4, 4, 4, 4)
		th.set_stylebox("normal", type, empty(cpad))
		th.set_stylebox("hover", type, flat(Color(0.42, 0.29, 0.14, 0.08), Color(0, 0, 0, 0), 0, T.RADIUS_S, cpad))
		th.set_stylebox("pressed", type, empty(cpad))
		th.set_stylebox("hover_pressed", type, flat(Color(0.42, 0.29, 0.14, 0.08), Color(0, 0, 0, 0), 0, T.RADIUS_S, cpad))
		th.set_stylebox("disabled", type, empty(cpad))
		th.set_stylebox("focus", type, focus_ring())
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			th.set_color(c, type, T.INK)
		th.set_color("font_disabled_color", type, T.INK_FAINT)
		th.set_font("font", type, font("sans"))
		th.set_font_size("font_size", type, T.FONT_BODY)
		th.set_constant("h_separation", type, T.SPACE_S + 2)
	var on := tex("icon_check_on")
	if on != null:
		th.set_icon("checked", "CheckBox", on)
		th.set_icon("unchecked", "CheckBox", tex("icon_check_off"))
		th.set_icon("checked_disabled", "CheckBox", tex("icon_check_on_disabled"))
		th.set_icon("unchecked_disabled", "CheckBox", tex("icon_check_off_disabled"))
		th.set_icon("radio_checked", "CheckBox", radio_on)
		th.set_icon("radio_unchecked", "CheckBox", radio_off)
	var sw_on := tex("icon_switch_on")
	if sw_on != null:
		th.set_icon("checked", "CheckButton", sw_on)
		th.set_icon("unchecked", "CheckButton", tex("icon_switch_off"))
		th.set_icon("checked_disabled", "CheckButton", tex("icon_switch_on"))
		th.set_icon("unchecked_disabled", "CheckButton", tex("icon_switch_off"))


static func _ranges(th: Theme) -> void:
	# Sliders: a dark inset groove with a gold fill and a coin grabber.
	var groove := flat(Color(0.29, 0.17, 0.08, 0.35), Color(0.29, 0.17, 0.08, 0.5), 1, 4, Vector4(0, 4, 0, 4))
	var fill := flat(T.GOLD, T.GOLD_DEEP, 1, 4, Vector4(0, 4, 0, 4))
	th.set_stylebox("slider", "HSlider", groove)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", flat(T.GOLD_BRIGHT, T.GOLD_DEEP, 1, 4, Vector4(0, 4, 0, 4)))
	var knob := tex("icon_knob")
	if knob != null:
		th.set_icon("grabber", "HSlider", knob)
		th.set_icon("grabber_highlight", "HSlider", tex("icon_knob_hover"))
		th.set_icon("grabber_disabled", "HSlider", knob)
	th.set_constant("center_grabber", "HSlider", 0)
	th.set_constant("grabber_offset", "HSlider", 0)
	# Progress bars.
	var bg := flat(Color(0.18, 0.1, 0.04, 0.55), Color(0.18, 0.1, 0.04, 0.8), 1, 7, Vector4(0, 0, 0, 0))
	th.set_stylebox("background", "ProgressBar", bg)
	th.set_stylebox("fill", "ProgressBar", nine("progress_fill", 8, Vector4(0, 0, 0, 0), true,
			flat(T.GOLD, T.GOLD_DEEP, 1, 7)))
	th.set_color("font_color", "ProgressBar", T.INK)
	th.set_font_size("font_size", "ProgressBar", T.FONT_CAPTION)
	_var(th, "LoadingBar", "ProgressBar")
	var lbg := flat(Color(0.08, 0.04, 0.01, 0.6), Color(T.GOLD_DEEP, 0.8), 1, 9, Vector4(0, 0, 0, 0))
	th.set_stylebox("background", "LoadingBar", lbg)
	th.set_color("font_color", "LoadingBar", T.CREAM)
	# Scroll bars: slim wood.
	for type in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", type, flat(Color(0.29, 0.17, 0.08, 0.12), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("scroll_focus", type, flat(Color(0.29, 0.17, 0.08, 0.12), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber", type, flat(Color(T.WOOD, 0.65), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber_highlight", type, flat(T.WOOD, Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber_pressed", type, flat(T.WOOD_DARK, Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		var none := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		for icon in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight",
				"decrement_pressed"]:
			th.set_icon(icon, type, none)


static func _containers(th: Theme) -> void:
	th.set_constant("separation", "VBoxContainer", T.SPACE_M)
	th.set_constant("separation", "HBoxContainer", T.SPACE_M)
	th.set_constant("h_separation", "GridContainer", T.SPACE_L)
	th.set_constant("v_separation", "GridContainer", T.SPACE_M)
	th.set_constant("separation", "HSeparator", T.SPACE_L)
	th.set_stylebox("separator", "HSeparator", flat(Color(T.PARCHMENT_EDGE, 0.9), Color(0, 0, 0, 0), 0, 0, Vector4(0, 1, 0, 0)))
	_var(th, "OrnamentSeparator", "HSeparator")
	var orn := tex("separator")
	if orn != null:
		var sbt := StyleBoxTexture.new()
		sbt.texture = orn
		sbt.content_margin_top = 7
		sbt.content_margin_bottom = 7
		th.set_stylebox("separator", "OrnamentSeparator", sbt)
	th.set_constant("separation", "OrnamentSeparator", 22)
	# Tabs (TabContainer / TabBar): parchment tabs, wood selected.
	var tpad := Vector4(T.SPACE_L, 8, T.SPACE_L, 10)
	th.set_stylebox("tab_unselected", "TabBar", flat(Color(0.42, 0.29, 0.14, 0.1), Color(0, 0, 0, 0), 0, T.RADIUS_S, tpad))
	th.set_stylebox("tab_hovered", "TabBar", flat(Color(T.GOLD, 0.25), Color(0, 0, 0, 0), 0, T.RADIUS_S, tpad))
	th.set_stylebox("tab_selected", "TabBar", flat(T.WOOD, Color(0, 0, 0, 0), 0, T.RADIUS_S, tpad))
	th.set_stylebox("tab_focus", "TabBar", focus_ring())
	th.set_color("font_unselected_color", "TabBar", T.INK_SOFT)
	th.set_color("font_hovered_color", "TabBar", T.INK)
	th.set_color("font_selected_color", "TabBar", T.CREAM)
	th.set_font("font", "TabBar", font("sans_bold"))
	th.set_font_size("font_size", "TabBar", T.FONT_BODY)
	for k in ["tab_unselected", "tab_hovered", "tab_selected", "tab_focus"]:
		th.set_stylebox(k, "TabContainer", th.get_stylebox(k, "TabBar"))
	for k in ["font_unselected_color", "font_hovered_color", "font_selected_color"]:
		th.set_color(k, "TabContainer", th.get_color(k, "TabBar"))
	th.set_font("font", "TabContainer", font("sans_bold"))
	th.set_font_size("font_size", "TabContainer", T.FONT_BODY)
	th.set_stylebox("panel", "TabContainer", empty(Vector4(0, T.SPACE_L, 0, 0)))
	th.set_stylebox("tabbar_background", "TabContainer", empty())
	th.set_constant("side_margin", "TabContainer", 0)
	th.set_stylebox("panel", "ScrollContainer", empty())
	th.set_stylebox("focus", "ScrollContainer", empty())


static func _lists(th: Theme) -> void:
	var pad := Vector4(T.SPACE_S, T.SPACE_S, T.SPACE_S, T.SPACE_S)
	for type in ["ItemList", "Tree"]:
		th.set_stylebox("panel", type, nine("field_normal", 12, pad))
		th.set_stylebox("focus", type, empty())
		th.set_stylebox("selected", type, flat(Color(T.GOLD, 0.35), Color(0, 0, 0, 0), 0, T.RADIUS_S))
		th.set_stylebox("selected_focus", type, flat(Color(T.GOLD, 0.45), T.GOLD_DEEP, 1, T.RADIUS_S))
		th.set_stylebox("hovered", type, flat(Color(T.GOLD, 0.15), Color(0, 0, 0, 0), 0, T.RADIUS_S))
		th.set_stylebox("cursor", type, empty())
		th.set_stylebox("cursor_unfocused", type, empty())
		th.set_color("font_color", type, T.INK)
		th.set_color("font_selected_color", type, T.WOOD_DEEP)
		th.set_color("font_hovered_color", type, T.INK)
		th.set_color("guide_color", type, Color(0, 0, 0, 0))
		th.set_font("font", type, font("sans"))
		th.set_font_size("font_size", type, T.FONT_BODY)
		th.set_constant("v_separation", type, T.SPACE_S)
		th.set_constant("h_separation", type, T.SPACE_S)


static func _var(th: Theme, variation: String, base: String) -> void:
	th.set_type_variation(variation, base)
