class_name LoadDialog
extends ShellDialog
## "Your worlds": saved worlds, newest first, with mode, size, towns, people,
## in-game date and when they were last played. Play or delete (with an
## inline confirmation). Multiplayer saves can reopen for others to join.

signal load_requested(name: String, host: bool)

var list_box: VBoxContainer
var host_check: BaseButton
## Entries shown (tests may pass their own to `show_entries`).
var entries: Array = []
var _confirming := ""


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_M
	title_text = TranslationServer.translate("Your worlds")
	subtitle_text = TranslationServer.translate("Every valley keeps going where you left it.")


func build() -> void:
	list_box = UiKit.vbox(UiTokens.SPACE_S)
	body.add_child(list_box)
	host_check = UiKit.check(tr("Open multiplayer worlds for others to join"), true)
	host_check.tooltip_text = tr("Co-op and Rival gods worlds start hosting with your last host settings.")
	footer.add_child(host_check)
	add_footer_spacer()
	add_footer_button(tr("Back"), "GhostButton", back, 120)
	show_entries(ShellSaves.list())


func show_entries(list: Array) -> void:
	entries = list
	for c in list_box.get_children():
		c.queue_free()
	if list.is_empty():
		var empty := PanelContainer.new()
		empty.theme_type_variation = "InsetPanel"
		var v := UiKit.vbox(UiTokens.SPACE_S)
		v.add_child(UiKit.label(tr("No saved worlds yet."), "HeaderSmall"))
		v.add_child(UiKit.label(tr("Found a new valley from the main menu. Worlds save on their own while you play."), "Caption", true))
		empty.add_child(v)
		list_box.add_child(empty)
	else:
		for e in list:
			list_box.add_child(_row(e))
	refit()
	UiKit.chain_focus(_buttons())


func _buttons() -> Array:
	var out: Array = []
	for row in list_box.get_children():
		if row.has_meta("play") and not row.is_queued_for_deletion():
			out.append(row.get_meta("play"))
	return out


func _row(e: Dictionary) -> Control:
	var name := str(e.get("name", ""))
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	var h := UiKit.hbox(UiTokens.SPACE_M)
	card.add_child(h)
	var v := UiKit.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := UiKit.hbox(UiTokens.SPACE_M)
	top.add_child(UiKit.label(str(e.get("title", name)), "HeaderSmall"))
	top.add_child(UiKit.spacer())
	var when := UiKit.relative_date(int(e.get("modified", 0)))
	if when != "":
		top.add_child(UiKit.label(when, "Caption"))
	v.add_child(top)
	var sum := ShellSaves.summary(e)
	if sum != "":
		v.add_child(UiKit.label(sum, "Caption", true))
	h.add_child(v)
	if _confirming == name:
		var warn := UiKit.label(tr("Delete forever?"), "ErrorLabel")
		h.add_child(warn)
		h.add_child(UiKit.button(tr("Keep"), "GhostButton", _cancel_delete))
		var del := UiKit.button(tr("Delete"), "DangerButton", _delete.bind(name), 110)
		h.add_child(del)
		card.set_meta("play", del)
		del.grab_focus.call_deferred()
	else:
		var del_b := UiKit.button(tr("Delete"), "GhostButton", _ask_delete.bind(name))
		del_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(del_b)
		var play := UiKit.button(tr("Play"), "PrimaryButton", _play.bind(name), 120)
		play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(play)
		card.set_meta("play", play)
	return card


func focus_default() -> void:
	var b := _buttons()
	if not b.is_empty() and is_inside_tree():
		(b[0] as Button).grab_focus()


func _play(name: String) -> void:
	load_requested.emit(name, host_check.button_pressed)


func _ask_delete(name: String) -> void:
	_confirming = name
	show_entries(entries)


func _cancel_delete() -> void:
	_confirming = ""
	show_entries(entries)


func _delete(name: String) -> void:
	_confirming = ""
	ShellSaves.delete(name)
	var keep: Array = []
	for e in entries:
		if str(e.get("name", "")) != name:
			keep.append(e)
	show_entries(keep)
	app_call("toast", [tr("Deleted %s") % ShellSaves.pretty(name)])
	app_call("refresh_menu")


func back() -> bool:
	if _confirming != "":
		_cancel_delete()
		return true
	close()
	return true
