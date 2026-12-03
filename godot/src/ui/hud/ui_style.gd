class_name GameUiStyle
extends RefCounted
## Look of the in-game interface (HUD, build bar, register, inspector, cards).
##
## Colours mirror SHELL's design tokens (`res://src/ui/theme/ui_tokens.gd`):
## warm parchment, wood and gold. At runtime the shared theme
## (`res://src/ui/theme/genesis_theme.tres`) is the base when it exists; the
## in-game variations below are merged on top. Without it (this branch before
## the SHELL merge, headless tests) a matching fallback theme is built, so
## every panel looks right either way.
##
## In-game variations (set `theme_type_variation`):
##   PanelContainer: HudBar, HudChip, HudChipWarn, HudChipAlert, HudPopup,
##                   GamePanel, GameInset, GameCard, WoodPanel, CardPanel, InsetPanel
##   Label:          HudValue, HudCaption, HudTitle, PanelTitle, HeaderSmall,
##                   Caption, Muted, LabelOnWood, CaptionOnWood, KeyHint, Value
##   Button:         HudButton, HudToggle, BuildItem, PrimaryButton,
##                   SecondaryButton, GhostButton, DangerButton, TabPill, IconButton

# --- colours (same values as UiTokens) -------------------------------------------

const PARCHMENT := Color("#f3e5c4")
const PARCHMENT_LIGHT := Color("#faf1dc")
const PARCHMENT_DARK := Color("#e2cc9f")
const PARCHMENT_EDGE := Color("#c9a86f")
const WOOD := Color("#7a4b26")
const WOOD_LIGHT := Color("#9a6534")
const WOOD_DARK := Color("#4a2c14")
const WOOD_DEEP := Color("#2e1b0c")
const INK := Color("#3a2614")
const INK_SOFT := Color("#6a5034")
const INK_FAINT := Color("#9a8060")
const CREAM := Color("#fbf0d6")
const CREAM_SOFT := Color("#e6d2aa")
const GOLD := Color("#d6a447")
const GOLD_BRIGHT := Color("#f4cc6c")
const GOLD_DEEP := Color("#a8772a")
const LEAF := Color("#5f8a3a")
const LEAF_LIGHT := Color("#8fb85e")
const BERRY := Color("#a8402e")
const BERRY_LIGHT := Color("#d9694f")
const SKY := Color("#3f6f9c")
const SKY_LIGHT := Color("#7fb0d8")
const AMBER := Color("#d88a2c")
const AMBER_LIGHT := Color("#f2b25a")
const SCRIM := Color(0.09, 0.05, 0.02, 0.62)
const SHADOW := Color(0.08, 0.04, 0.0, 0.45)

## Glass-wood background of the HUD bars.
const HUD_BG := Color(0.15, 0.09, 0.045, 0.9)
const HUD_BG_SOFT := Color(0.22, 0.14, 0.07, 0.86)
const HUD_EDGE := Color(0.66, 0.47, 0.17, 0.85)

## Category colours of the build bar (also used by the procedural icons).
const CATEGORY_COLORS := {
	"homes": Color("#c0623f"),
	"food": Color("#c79a2e"),
	"industry": Color("#7d5a3a"),
	"services": Color("#3f7aa3"),
	"faith": Color("#c9a13c"),
	"decoration": Color("#6f9a46"),
	"roads": Color("#8a7a62"),
}

# --- sizes (px at UI scale 1, 1080p reference) -----------------------------------------

## Smallest text anywhere in the HUD (build costs, tiny captions): with
## UiTokens.MIN_EFFECTIVE_SCALE it never draws below 13 px.
const FONT_MIN := 14
const FONT_CAPTION := 15
const FONT_SMALL := 17
const FONT_BODY := 19
const FONT_H3 := 24
const FONT_H2 := 30
const RADIUS := 10
const HUD_HEIGHT := 58
const BUILD_BAR_HEIGHT := 196

const SHELL_THEME := "res://src/ui/theme/genesis_theme.tres"
const SHELL_FONTS := "res://src/ui/theme/fonts/"

static var _theme: Theme = null
static var _fonts: Dictionary = {}
static var shell_theme_loaded := false


## The theme to set on the game UI root (cached).
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var th: Theme = null
	if ResourceLoader.exists(SHELL_THEME):
		var base := load(SHELL_THEME) as Theme
		if base != null:
			th = base.duplicate() as Theme
			shell_theme_loaded = true
	if th == null:
		th = _fallback_base()
	_game_variations(th)
	_theme = th
	return th


static func t(text: String) -> String:
	return TranslationServer.translate(text)


# --- fonts --------------------------------------------------------------------------

## "display" (serif headings), "sans", "sans_medium", "sans_bold".
static func font(role: String) -> Font:
	if _fonts.has(role):
		return _fonts[role]
	var f: Font = null
	match role:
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
		var sys := SystemFont.new()
		match role:
			"display", "serif":
				sys.font_names = PackedStringArray(["Georgia", "Cambria", "Noto Serif", "DejaVu Serif", "Times New Roman"])
				sys.font_weight = 700 if role == "display" else 400
			_:
				sys.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "DejaVu Sans", "Arial"])
				sys.font_weight = 700 if role == "sans_bold" else (500 if role == "sans_medium" else 400)
		f = sys
	_fonts[role] = f
	return f


static func _file(file: String) -> Font:
	var path := SHELL_FONTS + file
	if not ResourceLoader.exists(path):
		return null
	var ff := load(path) as FontFile
	if ff != null and ff.fallbacks.is_empty():
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "DejaVu Sans", "Arial"])
		ff.fallbacks = [sys]
	return ff


static func _variation(file: String, weight: int) -> Font:
	var base := _file(file)
	if base == null:
		return null
	var v := FontVariation.new()
	v.base_font = base
	v.variation_opentype = {"wght": weight}
	return v


# --- style boxes ------------------------------------------------------------------

static func flat(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = RADIUS,
		pad: Vector4 = Vector4(12, 8, 12, 8)) -> StyleBoxFlat:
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


static func empty(pad: Vector4 = Vector4.ZERO) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_right = pad.z
	sb.content_margin_bottom = pad.w
	return sb


static func shadowed(sb: StyleBoxFlat, size: int = 10, offset: Vector2 = Vector2(0, 4)) -> StyleBoxFlat:
	sb.shadow_color = SHADOW
	sb.shadow_size = size
	sb.shadow_offset = offset
	return sb


## Parchment panel with a wood rim (side panels, windows).
static func parchment_panel(pad: Vector4 = Vector4(18, 16, 18, 16)) -> StyleBoxFlat:
	var sb := flat(PARCHMENT, WOOD, 3, 14, pad)
	sb.border_blend = false
	return shadowed(sb, 14, Vector2(0, 6))


static func _var(th: Theme, name: String, base: String) -> void:
	th.set_type_variation(name, base)


static func _label(th: Theme, type: String, role: String, size: int, color: Color, outline: int = 0,
		outline_color: Color = Color(0, 0, 0, 0)) -> void:
	if type != "Label":
		_var(th, type, "Label")
	th.set_font("font", type, font(role))
	th.set_font_size("font_size", type, size)
	th.set_color("font_color", type, color)
	if outline > 0:
		th.set_constant("outline_size", type, outline)
		th.set_color("font_outline_color", type, outline_color)


static func _button(th: Theme, type: String, normal: StyleBox, hover: StyleBox, pressed: StyleBox, disabled: StyleBox,
		text: Color, text_hover: Color, text_pressed: Color, role: String = "sans_bold", size: int = FONT_BODY) -> void:
	if type != "Button":
		_var(th, type, "Button")
	th.set_stylebox("normal", type, normal)
	th.set_stylebox("hover", type, hover)
	th.set_stylebox("pressed", type, pressed)
	th.set_stylebox("hover_pressed", type, pressed)
	th.set_stylebox("disabled", type, disabled)
	var focus := flat(Color(0, 0, 0, 0), GOLD_BRIGHT, 2, RADIUS)
	focus.draw_center = false
	focus.set_expand_margin_all(2)
	th.set_stylebox("focus", type, focus)
	th.set_color("font_color", type, text)
	th.set_color("font_hover_color", type, text_hover)
	th.set_color("font_pressed_color", type, text_pressed)
	th.set_color("font_hover_pressed_color", type, text_pressed)
	th.set_color("font_focus_color", type, text_hover)
	th.set_color("font_disabled_color", type, Color(text, 0.4))
	th.set_color("icon_normal_color", type, Color.WHITE)
	th.set_color("icon_hover_color", type, Color.WHITE)
	th.set_color("icon_pressed_color", type, Color.WHITE)
	th.set_color("icon_disabled_color", type, Color(1, 1, 1, 0.4))
	th.set_font("font", type, font(role))
	th.set_font_size("font_size", type, size)


# --- fallback base theme (only when SHELL's theme is not in the project) ------------

static func _fallback_base() -> Theme:
	var th := Theme.new()
	th.default_font = font("sans")
	th.default_font_size = FONT_BODY
	_label(th, "Label", "sans", FONT_BODY, INK)
	_label(th, "HeaderSmall", "display", FONT_H3, WOOD)
	_label(th, "HeaderMedium", "display", FONT_H2, WOOD_DARK)
	_label(th, "Caption", "sans", FONT_CAPTION, INK_SOFT)
	_label(th, "Muted", "sans", FONT_BODY, INK_SOFT)
	_label(th, "LabelOnWood", "sans_medium", FONT_BODY, CREAM)
	_label(th, "CaptionOnWood", "sans", FONT_CAPTION, CREAM_SOFT)
	_label(th, "ErrorLabel", "sans_medium", FONT_BODY, BERRY)
	_label(th, "SuccessLabel", "sans_medium", FONT_BODY, LEAF)
	_label(th, "KeyHint", "sans_bold", FONT_CAPTION, INK_SOFT)
	th.set_stylebox("panel", "PanelContainer", parchment_panel())
	th.set_stylebox("panel", "Panel", parchment_panel())
	_var(th, "WoodPanel", "PanelContainer")
	th.set_stylebox("panel", "WoodPanel", shadowed(flat(WOOD_DARK, WOOD_DEEP, 3, 14, Vector4(22, 18, 22, 18))))
	_var(th, "CardPanel", "PanelContainer")
	th.set_stylebox("panel", "CardPanel", flat(PARCHMENT_LIGHT, PARCHMENT_EDGE, 2, 12, Vector4(16, 12, 16, 12)))
	_var(th, "InsetPanel", "PanelContainer")
	th.set_stylebox("panel", "InsetPanel", flat(Color(0.42, 0.29, 0.14, 0.08), Color(0.42, 0.29, 0.14, 0.25), 1, 8))
	# Buttons: wood by default.
	_button(th, "Button", flat(WOOD, WOOD_DEEP, 2, RADIUS, Vector4(18, 8, 18, 8)),
		flat(WOOD_LIGHT, WOOD_DEEP, 2, RADIUS, Vector4(18, 8, 18, 8)),
		flat(WOOD_DARK, WOOD_DEEP, 2, RADIUS, Vector4(18, 9, 18, 7)),
		flat(Color(WOOD, 0.45), Color(WOOD_DEEP, 0.4), 2, RADIUS, Vector4(18, 8, 18, 8)),
		CREAM, Color("#fff6de"), CREAM)
	_button(th, "PrimaryButton", flat(GOLD, GOLD_DEEP, 2, RADIUS, Vector4(20, 8, 20, 8)),
		flat(GOLD_BRIGHT, GOLD_DEEP, 2, RADIUS, Vector4(20, 8, 20, 8)),
		flat(GOLD_DEEP, WOOD_DARK, 2, RADIUS, Vector4(20, 9, 20, 7)),
		flat(Color(GOLD, 0.4), Color(GOLD_DEEP, 0.4), 2, RADIUS, Vector4(20, 8, 20, 8)),
		WOOD_DEEP, Color("#1e1005"), WOOD_DEEP)
	_button(th, "SecondaryButton", flat(PARCHMENT_LIGHT, PARCHMENT_EDGE, 2, RADIUS, Vector4(16, 7, 16, 7)),
		flat(Color("#fff7e4"), GOLD, 2, RADIUS, Vector4(16, 7, 16, 7)),
		flat(PARCHMENT_DARK, WOOD, 2, RADIUS, Vector4(16, 8, 16, 6)),
		flat(Color(PARCHMENT_LIGHT, 0.5), Color(PARCHMENT_EDGE, 0.4), 2, RADIUS, Vector4(16, 7, 16, 7)),
		INK, WOOD_DEEP, INK)
	_button(th, "DangerButton", flat(BERRY, Color("#6e2416"), 2, RADIUS, Vector4(18, 8, 18, 8)),
		flat(BERRY_LIGHT, Color("#6e2416"), 2, RADIUS, Vector4(18, 8, 18, 8)),
		flat(Color("#83301f"), Color("#6e2416"), 2, RADIUS, Vector4(18, 9, 18, 7)),
		flat(Color(BERRY, 0.4), Color(0, 0, 0, 0), 0, RADIUS, Vector4(18, 8, 18, 8)),
		CREAM, Color("#fff6de"), CREAM)
	var gpad := Vector4(10, 6, 10, 6)
	_button(th, "GhostButton", empty(gpad), flat(Color(0.42, 0.29, 0.14, 0.12), Color(0, 0, 0, 0), 0, 8, gpad),
		flat(Color(0.42, 0.29, 0.14, 0.22), Color(0, 0, 0, 0), 0, 8, gpad), empty(gpad), INK_SOFT, INK, INK)
	_button(th, "IconButton", empty(Vector4(6, 6, 6, 6)), flat(Color(0.42, 0.29, 0.14, 0.14), Color(0, 0, 0, 0), 0, 8, Vector4(6, 6, 6, 6)),
		flat(Color(0.42, 0.29, 0.14, 0.24), Color(0, 0, 0, 0), 0, 8, Vector4(6, 6, 6, 6)), empty(Vector4(6, 6, 6, 6)),
		INK_SOFT, INK, INK, "sans_bold", FONT_H3)
	var ppad := Vector4(16, 6, 16, 6)
	_button(th, "TabPill", flat(Color(0.42, 0.29, 0.14, 0.08), Color(0.42, 0.29, 0.14, 0.25), 1, 18, ppad),
		flat(Color(0.84, 0.64, 0.28, 0.22), GOLD, 1, 18, ppad), flat(WOOD, WOOD_DEEP, 1, 18, ppad),
		flat(Color(0.42, 0.29, 0.14, 0.04), Color(0.42, 0.29, 0.14, 0.12), 1, 18, ppad), INK_SOFT, INK, CREAM)
	# Inputs.
	for type in ["LineEdit", "TextEdit"]:
		th.set_stylebox("normal", type, flat(PARCHMENT_LIGHT, PARCHMENT_EDGE, 2, 8, Vector4(12, 6, 12, 6)))
		th.set_stylebox("focus", type, flat(Color("#fffaf0"), GOLD, 2, 8, Vector4(12, 6, 12, 6)))
		th.set_stylebox("read_only", type, flat(PARCHMENT_DARK, PARCHMENT_EDGE, 1, 8, Vector4(12, 6, 12, 6)))
		th.set_color("font_color", type, INK)
		th.set_color("font_placeholder_color", type, INK_FAINT)
		th.set_color("caret_color", type, WOOD_DARK)
		th.set_color("selection_color", type, Color(GOLD, 0.45))
		th.set_font("font", type, font("sans"))
		th.set_font_size("font_size", type, FONT_BODY)
	th.set_stylebox("normal", "OptionButton", flat(PARCHMENT_LIGHT, PARCHMENT_EDGE, 2, 8, Vector4(12, 6, 30, 6)))
	th.set_stylebox("hover", "OptionButton", flat(Color("#fff7e4"), GOLD, 2, 8, Vector4(12, 6, 30, 6)))
	th.set_stylebox("pressed", "OptionButton", flat(PARCHMENT_DARK, WOOD, 2, 8, Vector4(12, 6, 30, 6)))
	th.set_stylebox("focus", "OptionButton", empty())
	th.set_stylebox("disabled", "OptionButton", flat(PARCHMENT_DARK, PARCHMENT_EDGE, 1, 8, Vector4(12, 6, 30, 6)))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		th.set_color(c, "OptionButton", INK)
	th.set_stylebox("panel", "PopupMenu", flat(PARCHMENT_LIGHT, WOOD, 2, 8, Vector4(6, 6, 6, 6)))
	th.set_stylebox("hover", "PopupMenu", flat(Color(GOLD, 0.35), Color(0, 0, 0, 0), 0, 6))
	th.set_color("font_color", "PopupMenu", INK)
	th.set_color("font_hover_color", "PopupMenu", WOOD_DEEP)
	th.set_font_size("font_size", "PopupMenu", FONT_BODY)
	# Tooltips.
	th.set_stylebox("panel", "TooltipPanel", flat(Color(0.16, 0.09, 0.04, 0.96), GOLD_DEEP, 1, 8, Vector4(12, 8, 12, 8)))
	th.set_color("font_color", "TooltipLabel", CREAM)
	th.set_font("font", "TooltipLabel", font("sans"))
	th.set_font_size("font_size", "TooltipLabel", FONT_CAPTION + 1)
	# Ranges and scrolling.
	th.set_stylebox("background", "ProgressBar", flat(Color(0.42, 0.29, 0.14, 0.18), Color(0, 0, 0, 0), 0, 6, Vector4.ZERO))
	th.set_stylebox("fill", "ProgressBar", flat(LEAF, Color(0, 0, 0, 0), 0, 6, Vector4.ZERO))
	th.set_font_size("font_size", "ProgressBar", FONT_CAPTION)
	th.set_color("font_color", "ProgressBar", INK)
	for sb_type in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", sb_type, flat(Color(0.42, 0.29, 0.14, 0.1), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber", sb_type, flat(Color(WOOD, 0.55), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber_highlight", sb_type, flat(Color(WOOD, 0.8), Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
		th.set_stylebox("grabber_pressed", sb_type, flat(WOOD_DARK, Color(0, 0, 0, 0), 0, 6, Vector4(4, 4, 4, 4)))
	# Tabs.
	th.set_stylebox("tab_selected", "TabBar", flat(WOOD, WOOD_DEEP, 0, 10, Vector4(18, 8, 18, 8)))
	th.set_stylebox("tab_unselected", "TabBar", flat(Color(0.42, 0.29, 0.14, 0.1), Color(0, 0, 0, 0), 0, 10, Vector4(18, 8, 18, 8)))
	th.set_stylebox("tab_hovered", "TabBar", flat(Color(0.84, 0.64, 0.28, 0.25), Color(0, 0, 0, 0), 0, 10, Vector4(18, 8, 18, 8)))
	th.set_color("font_selected_color", "TabBar", CREAM)
	th.set_color("font_unselected_color", "TabBar", INK_SOFT)
	th.set_color("font_hovered_color", "TabBar", INK)
	th.set_font("font", "TabBar", font("sans_bold"))
	th.set_font_size("font_size", "TabBar", FONT_BODY)
	# Separators.
	th.set_stylebox("separator", "HSeparator", flat(Color(0.42, 0.29, 0.14, 0.3), Color(0, 0, 0, 0), 0, 0, Vector4(0, 1, 0, 1)))
	th.set_constant("separation", "HSeparator", 10)
	th.set_stylebox("separator", "VSeparator", flat(Color(0.42, 0.29, 0.14, 0.3), Color(0, 0, 0, 0), 0, 0, Vector4(1, 0, 1, 0)))
	# Check boxes.
	th.set_color("font_color", "CheckBox", INK)
	th.set_color("font_hover_color", "CheckBox", WOOD_DEEP)
	th.set_color("font_pressed_color", "CheckBox", INK)
	th.set_color("font_hover_pressed_color", "CheckBox", WOOD_DEEP)
	th.set_color("font_color", "CheckButton", INK)
	th.set_color("font_pressed_color", "CheckButton", INK)
	th.set_color("font_hover_color", "CheckButton", WOOD_DEEP)
	return th


# --- in-game variations (always added) ------------------------------------------

static func _game_variations(th: Theme) -> void:
	# HUD bars and chips on dark glassy wood.
	_var(th, "HudBar", "PanelContainer")
	var bar := flat(HUD_BG, HUD_EDGE, 0, 0, Vector4(14, 6, 14, 6))
	bar.border_width_bottom = 2
	bar.corner_radius_bottom_left = 16
	bar.corner_radius_bottom_right = 16
	th.set_stylebox("panel", "HudBar", shadowed(bar, 12, Vector2(0, 4)))
	_var(th, "HudChip", "PanelContainer")
	th.set_stylebox("panel", "HudChip", flat(Color(1, 0.92, 0.75, 0.06), Color(1, 0.9, 0.7, 0.1), 1, 9, Vector4(9, 3, 10, 3)))
	_var(th, "HudChipWarn", "PanelContainer")
	th.set_stylebox("panel", "HudChipWarn", flat(Color(AMBER, 0.28), Color(AMBER_LIGHT, 0.7), 1, 9, Vector4(9, 3, 10, 3)))
	_var(th, "HudChipAlert", "PanelContainer")
	th.set_stylebox("panel", "HudChipAlert", flat(Color(BERRY, 0.42), Color(BERRY_LIGHT, 0.85), 1, 9, Vector4(9, 3, 10, 3)))
	_var(th, "HudPopup", "PanelContainer")
	th.set_stylebox("panel", "HudPopup", shadowed(flat(Color(0.14, 0.085, 0.04, 0.95), HUD_EDGE, 1, 12, Vector4(14, 12, 14, 12)), 14))
	_var(th, "HudFloat", "PanelContainer")
	var fl := flat(HUD_BG, HUD_EDGE, 1, 16, Vector4(12, 10, 12, 10))
	th.set_stylebox("panel", "HudFloat", shadowed(fl, 14, Vector2(0, 5)))
	# Parchment windows and cards.
	_var(th, "GamePanel", "PanelContainer")
	th.set_stylebox("panel", "GamePanel", parchment_panel())
	_var(th, "GameInset", "PanelContainer")
	th.set_stylebox("panel", "GameInset", flat(Color(0.42, 0.29, 0.14, 0.07), Color(0.42, 0.29, 0.14, 0.22), 1, 10, Vector4(12, 10, 12, 10)))
	_var(th, "GameCard", "PanelContainer")
	th.set_stylebox("panel", "GameCard", shadowed(flat(PARCHMENT_LIGHT, WOOD, 2, 14, Vector4(0, 0, 0, 14)), 12, Vector2(0, 5)))
	_var(th, "GameRow", "PanelContainer")
	th.set_stylebox("panel", "GameRow", flat(Color(1, 1, 1, 0.35), Color(0.42, 0.29, 0.14, 0.16), 1, 8, Vector4(10, 6, 10, 6)))
	_var(th, "Badge", "PanelContainer")
	th.set_stylebox("panel", "Badge", flat(Color(0.42, 0.29, 0.14, 0.12), Color(0, 0, 0, 0), 0, 7, Vector4(6, 1, 7, 1)))
	# Labels.
	_label(th, "HudValue", "sans_bold", FONT_BODY, CREAM)
	_label(th, "HudCaption", "sans_medium", FONT_CAPTION, CREAM_SOFT)
	_label(th, "HudTitle", "display", FONT_H3, GOLD_BRIGHT, 4, Color(0.1, 0.05, 0.0, 0.55))
	_label(th, "PanelTitle", "display", FONT_H3 + 2, WOOD_DARK)
	_label(th, "SectionTitle", "sans_bold", FONT_CAPTION + 1, WOOD)
	th.set_constant("outline_size", "SectionTitle", 0)
	_label(th, "Value", "sans_bold", FONT_BODY, INK)
	_label(th, "Small", "sans", FONT_SMALL, INK)
	_label(th, "SmallMuted", "sans", FONT_SMALL, INK_SOFT)
	_label(th, "Hint", "sans_bold", FONT_CAPTION, INK_SOFT)
	_label(th, "ToastLabel", "sans_medium", FONT_BODY, CREAM)
	_label(th, "CardTitle", "display", FONT_H3, WOOD_DEEP)
	# HUD buttons (on dark wood).
	var hpad := Vector4(10, 4, 10, 4)
	_button(th, "HudButton", empty(hpad), flat(Color(1, 0.85, 0.55, 0.14), Color(0, 0, 0, 0), 0, 8, hpad),
		flat(Color(GOLD, 0.85), GOLD_BRIGHT, 1, 8, hpad), empty(hpad), CREAM_SOFT, CREAM, WOOD_DEEP, "sans_bold", FONT_BODY)
	_button(th, "HudToggle", flat(Color(1, 0.92, 0.75, 0.05), Color(1, 0.9, 0.7, 0.1), 1, 9, hpad),
		flat(Color(1, 0.85, 0.55, 0.16), Color(GOLD, 0.6), 1, 9, hpad),
		flat(Color(GOLD, 0.9), GOLD_BRIGHT, 1, 9, hpad), flat(Color(1, 1, 1, 0.02), Color(0, 0, 0, 0), 0, 9, hpad),
		CREAM_SOFT, CREAM, WOOD_DEEP, "sans_bold", FONT_SMALL)
	var ipad := Vector4(6, 6, 6, 4)
	_button(th, "BuildItem", flat(Color(0.98, 0.93, 0.82, 0.96), Color(PARCHMENT_EDGE, 0.9), 2, 12, ipad),
		flat(Color("#fff8e6"), GOLD, 2, 12, ipad), flat(Color("#f6dfa8"), GOLD_DEEP, 3, 12, ipad),
		flat(Color(0.86, 0.8, 0.7, 0.85), Color(0.5, 0.42, 0.32, 0.5), 2, 12, ipad), INK, WOOD_DEEP, WOOD_DEEP, "sans_bold", FONT_CAPTION)
	_var(th, "FloatToggle", "Button")
	_button(th, "FloatToggle", flat(Color(HUD_BG, 0.86), Color(HUD_EDGE, 0.6), 1, 9, hpad),
		flat(Color(HUD_BG_SOFT, 0.95), GOLD, 1, 9, hpad), flat(Color(GOLD, 0.95), GOLD_BRIGHT, 1, 9, hpad),
		flat(Color(HUD_BG, 0.5), Color(0, 0, 0, 0), 0, 9, hpad), CREAM_SOFT, CREAM, WOOD_DEEP, "sans_bold", FONT_SMALL)
	_var(th, "CategoryTab", "Button")
	var cpad := Vector4(12, 5, 14, 5)
	_button(th, "CategoryTab", empty(cpad), flat(Color(1, 0.85, 0.55, 0.14), Color(0, 0, 0, 0), 0, 10, cpad),
		flat(Color(PARCHMENT, 0.96), GOLD, 1, 10, cpad), empty(cpad), CREAM_SOFT, CREAM, WOOD_DEEP, "sans_bold", FONT_SMALL)
	_var(th, "RowButton", "Button")
	var rpad := Vector4(8, 4, 8, 4)
	_button(th, "RowButton", empty(rpad), flat(Color(0.84, 0.64, 0.28, 0.18), Color(0, 0, 0, 0), 0, 8, rpad),
		flat(Color(0.84, 0.64, 0.28, 0.3), Color(0, 0, 0, 0), 0, 8, rpad), empty(rpad), INK, WOOD_DEEP, WOOD_DEEP, "sans_medium", FONT_SMALL)
	th.set_constant("h_separation", "RowButton", 8)
	_var(th, "LinkButtonInk", "Button")
	_button(th, "LinkButtonInk", empty(Vector4(2, 0, 2, 0)), flat(Color(0.84, 0.64, 0.28, 0.2), Color(0, 0, 0, 0), 0, 5, Vector4(2, 0, 2, 0)),
		flat(Color(0.84, 0.64, 0.28, 0.35), Color(0, 0, 0, 0), 0, 5, Vector4(2, 0, 2, 0)), empty(Vector4(2, 0, 2, 0)), SKY, Color("#2c5378"), Color("#2c5378"), "sans_bold", FONT_SMALL)
	# Register table (Tree) on parchment.
	_var(th, "RegisterTree", "Tree")
	th.set_stylebox("panel", "RegisterTree", flat(Color(1, 0.98, 0.93, 0.55), Color(0.42, 0.29, 0.14, 0.25), 1, 10, Vector4(4, 4, 4, 4)))
	th.set_stylebox("focus", "RegisterTree", empty())
	th.set_stylebox("selected", "RegisterTree", flat(Color(GOLD, 0.35), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO))
	th.set_stylebox("selected_focus", "RegisterTree", flat(Color(GOLD, 0.45), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO))
	th.set_stylebox("hovered", "RegisterTree", flat(Color(GOLD, 0.14), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO))
	th.set_stylebox("title_button_normal", "RegisterTree", flat(Color(0.42, 0.29, 0.14, 0.14), Color(0, 0, 0, 0), 0, 4, Vector4(8, 6, 8, 6)))
	th.set_stylebox("title_button_hover", "RegisterTree", flat(Color(0.84, 0.64, 0.28, 0.3), Color(0, 0, 0, 0), 0, 4, Vector4(8, 6, 8, 6)))
	th.set_stylebox("title_button_pressed", "RegisterTree", flat(Color(0.84, 0.64, 0.28, 0.45), Color(0, 0, 0, 0), 0, 4, Vector4(8, 6, 8, 6)))
	th.set_color("title_button_color", "RegisterTree", WOOD_DARK)
	th.set_font("title_button_font", "RegisterTree", font("sans_bold"))
	th.set_font_size("title_button_font_size", "RegisterTree", FONT_CAPTION + 1)
	th.set_color("font_color", "RegisterTree", INK)
	th.set_color("font_selected_color", "RegisterTree", WOOD_DEEP)
	th.set_color("font_hovered_color", "RegisterTree", WOOD_DEEP)
	th.set_color("guide_color", "RegisterTree", Color(0.42, 0.29, 0.14, 0.12))
	th.set_color("relationship_line_color", "RegisterTree", Color(0, 0, 0, 0))
	th.set_font("font", "RegisterTree", font("sans"))
	th.set_font_size("font_size", "RegisterTree", FONT_SMALL)
	th.set_constant("v_separation", "RegisterTree", 6)
	th.set_constant("h_separation", "RegisterTree", 8)
	th.set_constant("item_margin", "RegisterTree", 6)
	th.set_constant("draw_guides", "RegisterTree", 1)
	th.set_constant("icon_max_width", "RegisterTree", 34)
	th.set_constant("inner_item_margin_left", "RegisterTree", 6)
	th.set_constant("inner_item_margin_right", "RegisterTree", 6)
	# Bars.
	_var(th, "NeedBar", "ProgressBar")
	th.set_stylebox("background", "NeedBar", flat(Color(0.42, 0.29, 0.14, 0.16), Color(0, 0, 0, 0), 0, 5, Vector4.ZERO))
	th.set_stylebox("fill", "NeedBar", flat(LEAF, Color(0, 0, 0, 0), 0, 5, Vector4.ZERO))
	th.set_font_size("font_size", "NeedBar", 1)
	th.set_color("font_color", "NeedBar", Color(0, 0, 0, 0))


## Fill colour for a 0..100 value (red -> amber -> green).
static func mood_color(v: float) -> Color:
	if v < 25.0:
		return BERRY_LIGHT
	if v < 45.0:
		return AMBER_LIGHT
	if v < 65.0:
		return Color("#c9b84e")
	return LEAF_LIGHT


## A ProgressBar styled as a coloured need/happiness bar.
static func need_bar(value: float, height: int = 10, color: Color = Color(0, 0, 0, 0)) -> ProgressBar:
	var b := ProgressBar.new()
	b.theme_type_variation = "NeedBar"
	b.min_value = 0
	b.max_value = 100
	b.value = value
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	set_bar_color(b, color if color.a > 0.0 else mood_color(value))
	return b


## Bar colour for a faith fill level (GameUiData.faith_level): gold, amber, berry.
static func faith_color(level: int) -> Color:
	return [GOLD, AMBER, BERRY_LIGHT][clampi(level, 0, 2)]


static func set_bar_color(b: ProgressBar, c: Color) -> void:
	var fill := flat(c, Color(0, 0, 0, 0), 0, 5, Vector4.ZERO)
	b.add_theme_stylebox_override("fill", fill)


static func label(text: String, variation: String = "", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, variation: String = "", on_pressed: Callable = Callable(), tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.pressed.connect(sound.bind("ui_click"))
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func panel(variation: String = "GamePanel") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	return p


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


## UI sound through the Audio autoload (AUDIO stream), when it exists:
## ui_click, ui_open, ui_close, ui_confirm, ui_error, notification.
static func sound(name: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var audio := tree.root.get_node_or_null("Audio")
	if audio != null and audio.has_method("play_ui"):
		audio.call("play_ui", name)
