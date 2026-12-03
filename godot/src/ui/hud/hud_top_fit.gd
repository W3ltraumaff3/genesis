class_name HudTopFit
extends RefCounted
## Folds the top bar (HudTop) step by step until it fits the screen width
## (QA: at 1280x720 the speed, help and menu buttons ran off the right edge).
## GameUi calls fit() right after HudTop.refresh(). Kept out of hud_top.gd so
## the bar's own code (speed controls) stays with its owner; it only hides,
## shortens and moves text, never changes what a control does.
##
## Fold levels:
##   1  tighter spacing, no separators, short tier text ("Hamlet · 40%"), AI icon only
##   2  compact speed group: narrower speed, lock and skip buttons (all stay)
##   3  chip captions and the date go (the tooltips keep them)
##   4  the Appeal chip goes (its value moves to the Happiness tooltip)
##   5  the Beds chip goes (its value moves to the Villagers tooltip)
##   6  the clock icon goes
##   7  the AI chip goes (its status stays in Settings > AI); room for the
##      players chip in multiplayer

const MAX_FOLD := 7
## Speed group widths: full and compact (speed buttons, lock/skip tools).
const SPEED_W := [44.0, 34.0]
const TOOL_W := [40.0, 30.0]
## Unfold only with this much room to spare (no flicker at the edge).
const HYSTERESIS := 16.0

var fold := 0
## Row width each level needed when the bar last folded past it.
var _need: Dictionary = {}


func fit(top: HudTop, avail: float) -> void:
	if top == null or top.get_child_count() == 0:
		return
	var row := top.get_child(0) as HBoxContainer
	if row == null:
		return
	# HudTop.refresh() just wrote the full tier text.
	var tier := [top._tier_text.text if top._tier_text != null else "", _short_tier(top)]
	_apply(top, row, tier)
	while fold > 0 and _need.has(fold - 1) and float(_need[fold - 1]) + HYSTERESIS <= avail:
		fold -= 1
		_apply(top, row, tier)
	var need := row.get_combined_minimum_size().x
	while need > avail and fold < MAX_FOLD:
		_need[fold] = need
		fold += 1
		_apply(top, row, tier)
		need = row.get_combined_minimum_size().x
	_move_tooltips(top)
	# The bar does not always re-sort after its row shrank back within one
	# frame (refresh writes the long texts, fit shortens them again).
	top.queue_sort()


func _apply(top: HudTop, row: HBoxContainer, tier: Array) -> void:
	row.add_theme_constant_override("separation", 6 if fold < 1 else 3)
	for c in row.get_children():
		if c is VSeparator:
			(c as Control).visible = fold < 1
	if top._tier_text != null:
		top._tier_text.text = str(tier[1]) if fold >= 1 and str(tier[1]) != "" else str(tier[0])
	if top._ai_label != null:
		top._ai_label.visible = fold < 1
	var compact := 1 if fold >= 2 else 0
	for s in top._speed_btns:
		var b: Button = top._speed_btns[s]
		b.custom_minimum_size.x = SPEED_W[compact]
		var box := b.get_parent() as BoxContainer
		if box != null:
			box.add_theme_constant_override("separation", 1 if compact == 1 else 3)
	for b: Button in [top._lock_btn, top._skip_btn]:
		if b != null:
			b.custom_minimum_size.x = TOOL_W[compact]
	top._compact = fold >= 3
	for k in top._chips:
		(top._chips[k]["caption"] as Label).visible = fold < 3
	if top._date != null:
		top._date.visible = fold < 3
	(top._chips["attract"]["panel"] as Control).visible = fold < 4
	(top._chips["beds"]["panel"] as Control).visible = fold < 5
	if top._clock_icon != null:
		top._clock_icon.visible = fold < 6
	if top._ai_chip != null:
		top._ai_chip.visible = fold < 7


## "Hamlet · 40%" (the full text adds " to Village").
func _short_tier(top: HudTop) -> String:
	var t := top.ui.town() if top.ui != null else null
	if t == null or top.ui.world() == null:
		return ""
	var w := top.ui.world()
	var text := GameUiData.tier_name(t.tier)
	if not SimProgress.at_top(t):
		var prog := GameUiData.tier_progress(GameUiData.tier_checklist(w, t, top.ui.summary()))
		text = TranslationServer.translate("%s · %d%%") % [text, int(prog * 100.0)]
	if GameUiData.blessing_left(w, t) > 0:
		text += " · " + TranslationServer.translate("Blessed")
	return text


## Values of hidden chips go into a neighbour's tooltip.
func _move_tooltips(top: HudTop) -> void:
	if top.ui == null or top.ui.world() == null:
		return
	var s := top.ui.summary()
	if fold >= 4:
		var hp := top._chips["happiness"]["panel"] as Control
		var line := TranslationServer.translate("Appeal %d / 100: how much settlers want to come.") % int(s.get("attractiveness", 0))
		if not hp.tooltip_text.contains(line):
			hp.tooltip_text += "\n" + line
	if fold >= 5:
		var pp := top._chips["people"]["panel"] as Control
		var line2 := TranslationServer.translate("Beds: %d of %d taken") % [int(s.get("housed", 0)), int(s.get("beds", 0))]
		if not pp.tooltip_text.contains(line2):
			pp.tooltip_text += "\n" + line2
