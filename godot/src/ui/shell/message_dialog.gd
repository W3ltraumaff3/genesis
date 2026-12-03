class_name MessageDialog
extends ShellDialog
## Short message or confirmation. `answered(id)` fires once with the id of the
## pressed button ("" when dismissed with Esc).
##
##   var d := MessageDialog.new().as_confirm(tr("Leave the world?"), tr("Your valley is saved."), tr("Leave"), true)
##
## (Instance setters, not static factories: a static func that constructs its
## own class makes the script reference itself, and that cycle kept a whole
## web of scripts alive at exit; see AppCleanup.)
##   d.answered.connect(func(id): if id == "ok": ...)

signal answered(id: String)

var message := ""
## [[id, label, variation], ...] left to right; the last one gets focus.
var buttons: Array = []
var _answered := false
var _focus_button: Button


func as_info(title: String, text: String, ok_label: String = "") -> ShellDialog:
	title_text = title
	message = text
	buttons = [["ok", ok_label if ok_label != "" else TranslationServer.translate("OK"), "PrimaryButton"]]
	return self


func as_confirm(title: String, text: String, ok_label: String, danger: bool = false, cancel_label: String = "") -> ShellDialog:
	title_text = title
	message = text
	buttons = [["cancel", cancel_label if cancel_label != "" else TranslationServer.translate("Cancel"), "GhostButton"],
			["ok", ok_label, "DangerButton" if danger else "PrimaryButton"]]
	return self


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_S
	scrollable = false


func build() -> void:
	if message != "":
		var l := UiKit.label(message, "", true)
		l.custom_minimum_size = Vector2(dialog_width - 90, 0)
		body.add_child(l)
	for b in buttons:
		var btn := add_footer_button(str(b[1]), str(b[2]) if b.size() > 2 else "", answer.bind(str(b[0])), 130)
		_focus_button = btn


func focus_default() -> void:
	if _focus_button != null and is_inside_tree():
		_focus_button.grab_focus()


func answer(id: String) -> void:
	if _answered:
		return
	_answered = true
	answered.emit(id)
	close()


func back() -> bool:
	answer("")
	return true
