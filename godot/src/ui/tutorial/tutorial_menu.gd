class_name TutorialMenu
extends ShellDialog
## Main menu > Tutorial (tutorial.md §1.1): every chapter with its summary,
## length and a check mark when done; Play on each row, and Start from the
## beginning / Continue with chapter N, Reset progress.

signal play_requested(chapter_id: String)

## chapter id -> Play button (tests and the QA driver).
var play_buttons: Dictionary = {}
var start_button: Button
var reset_button: Button
var _list: VBoxContainer


func _init() -> void:
	super._init()
	title_text = tr("Tutorial")
	subtitle_text = tr("Learn GENESIS in short chapters in a calm practice valley. Solo only; your progress is remembered.")
	dialog_width = UiTokens.DIALOG_WIDTH_L
	body_height = 560.0


func build() -> void:
	_list = UiKit.vbox(UiTokens.SPACE_S)
	body.add_child(_list)
	reset_button = add_footer_button(tr("Reset progress"), "GhostButton", _confirm_reset, 0)
	add_footer_spacer()
	start_button = add_footer_button("", "PrimaryButton", _start_default, 260)
	refresh()


func refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	play_buttons.clear()
	var ids := TutorialData.chapter_ids()
	var next := TutorialStore.next_open(ids)
	var n := 0
	for c in TutorialData.chapters():
		n += 1
		_list.add_child(_row(n, c as Dictionary, str((c as Dictionary)["id"]) == next))
	if next == "" or next == ids[0]:
		start_button.text = tr("Start from the beginning")
	else:
		start_button.text = tr("Continue with chapter %d") % (ids.find(next) + 1)
	reset_button.disabled = TutorialStore.done_chapters().is_empty()
	var focus: Array = [start_button]
	for id in ids:
		if play_buttons.has(id):
			focus.append(play_buttons[id])
	UiKit.chain_focus(focus)


func _row(n: int, c: Dictionary, is_next: bool) -> Control:
	var id := str(c["id"])
	var done := TutorialStore.is_done(id)
	var panel := PanelContainer.new()
	panel.theme_type_variation = "CardPanel"
	var h := UiKit.hbox(UiTokens.SPACE_M)
	var num := UiKit.label(str(n), "HeaderMedium")
	num.custom_minimum_size = Vector2(44, 0)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if done:
		num.text = "✓"
		num.add_theme_color_override("font_color", UiTokens.LEAF)
	h.add_child(num)
	var v := UiKit.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UiKit.label(tr(str(c.get("title", ""))), "HeaderSmall", true)
	v.add_child(title)
	var meta := tr("about %d minutes") % int(c.get("minutes", 3))
	if bool(c.get("info_only", false)):
		meta += "  ·  " + tr("information only")
	if done:
		meta += "  ·  " + tr("done")
	v.add_child(UiKit.label(tr(str(c.get("summary", ""))) + "  (" + meta + ")", "Muted", true))
	h.add_child(v)
	var play := UiKit.button(tr("Play"), "PrimaryButton" if is_next else "SecondaryButton",
			func() -> void: _play(id), 120)
	play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	play.tooltip_text = tr("Play chapter %d: %s") % [n, tr(str(c.get("title", "")))]
	play_buttons[id] = play
	h.add_child(play)
	panel.add_child(h)
	return panel


func focus_default() -> void:
	if start_button != null and start_button.is_inside_tree():
		start_button.grab_focus()


func _start_default() -> void:
	var ids := TutorialData.chapter_ids()
	var next := TutorialStore.next_open(ids)
	_play(next if next != "" else ids[0])


func _play(id: String) -> void:
	play_requested.emit(id)


func _confirm_reset() -> void:
	if app == null or not app.has_method("push_screen"):
		TutorialStore.reset_progress()
		refresh()
		return
	var d: MessageDialog = MessageDialog.new().as_confirm(tr("Reset tutorial progress?"),
			tr("Every chapter is marked as not done again."), tr("Reset"), true)
	d.answered.connect(func(a: String) -> void:
		if a == "ok":
			TutorialStore.reset_progress()
			refresh())
	app.call("push_screen", d)
