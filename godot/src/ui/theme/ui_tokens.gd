class_name UiTokens
extends RefCounted
## Design tokens of the GENESIS UI (docs/specs/ui.md §3): colours, spacing,
## radii, font sizes and motion. Every UI stream reads these instead of
## hard-coding values, so the whole game shares one warm parchment-and-wood
## storybook look.

# --- colours -------------------------------------------------------------------

## Paper and wood.
const PARCHMENT := Color("#f3e5c4")
const PARCHMENT_LIGHT := Color("#faf1dc")
const PARCHMENT_DARK := Color("#e2cc9f")
const PARCHMENT_EDGE := Color("#c9a86f")
const WOOD := Color("#7a4b26")
const WOOD_LIGHT := Color("#9a6534")
const WOOD_DARK := Color("#4a2c14")
const WOOD_DEEP := Color("#2e1b0c")

## Ink (text on parchment). INK on PARCHMENT has a contrast ratio above 11:1.
const INK := Color("#3a2614")
const INK_SOFT := Color("#6a5034")
const INK_FAINT := Color("#9a8060")

## Text on wood and on dark overlays (contrast above 9:1 on WOOD_DARK).
const CREAM := Color("#fbf0d6")
const CREAM_SOFT := Color("#e6d2aa")

## Accents.
const GOLD := Color("#d6a447")
const GOLD_BRIGHT := Color("#f4cc6c")
const GOLD_DEEP := Color("#a8772a")
const LEAF := Color("#5f8a3a")        ## success, positive values
const LEAF_LIGHT := Color("#8fb85e")
const BERRY := Color("#a8402e")       ## danger, errors
const BERRY_LIGHT := Color("#d9694f")
const SKY := Color("#3f6f9c")         ## info, links, multiplayer
const SKY_LIGHT := Color("#7fb0d8")
const DUSK := Color("#2a1a2e")        ## night overlays

## Overlays behind modal dialogs and under menu art.
const SCRIM := Color(0.09, 0.05, 0.02, 0.62)
const SCRIM_LIGHT := Color(0.09, 0.05, 0.02, 0.35)
const SHADOW := Color(0.08, 0.04, 0.0, 0.45)

# --- spacing (4 px grid) -------------------------------------------------------------

const SPACE_XXS := 2
const SPACE_XS := 4
const SPACE_S := 8
const SPACE_M := 12
const SPACE_L := 16
const SPACE_XL := 24
const SPACE_XXL := 32
const SPACE_HUGE := 48

# --- radii ------------------------------------------------------------------------

const RADIUS_S := 6
const RADIUS_M := 10
const RADIUS_L := 16

# --- type scale (px at UI scale 1.0, 1080p reference) ------------------------------------

const FONT_CAPTION := 15
const FONT_BODY := 19
const FONT_BODY_LARGE := 22
const FONT_BUTTON := 21
const FONT_H3 := 24
const FONT_H2 := 30
const FONT_H1 := 40
const FONT_TITLE := 112

# --- motion (seconds) ---------------------------------------------------------------

const FAST := 0.12
const MEDIUM := 0.22
const SLOW := 0.45
const FADE := 0.6

# --- layout ---------------------------------------------------------------------

## Reference resolution the UI is designed for (canvas_items stretch).
const REFERENCE_SIZE := Vector2i(1920, 1080)
const UI_SCALE_MIN := 0.75
const UI_SCALE_MAX := 1.5
## The interface never draws smaller than this over the reference size (at
## 100 % interface size): canvas_items stretch alone shrinks a 1280x720
## window to 0.67, which drew 15 px captions at 10 px (QA). 0.93 keeps the
## smallest HUD text (14 px) at 13 px, captions at 14 px, body text at 17.7 px.
const MIN_EFFECTIVE_SCALE := 0.93
## The HUD needs at least this much room in canvas units (the folded top bar
## alone is about 1300 wide); a larger interface size is limited so the
## layout never gets smaller than this (QA: 1280x720 at 150 % left an
## 917x516 HUD with the speed buttons off screen and cards over the build bar).
const MIN_LOGICAL_SIZE := Vector2(1366, 768)
const DIALOG_WIDTH_S := 520
const DIALOG_WIDTH_M := 760
const DIALOG_WIDTH_L := 980
const BUTTON_HEIGHT := 48
const BUTTON_HEIGHT_S := 36


## Contrast ratio between two colours (WCAG 2.x relative luminance).
static func contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _luminance(c: Color) -> float:
	var ch := func(v: float) -> float:
		return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * float(ch.call(c.r)) + 0.7152 * float(ch.call(c.g)) + 0.0722 * float(ch.call(c.b))
