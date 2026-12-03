class_name PauseMenu
extends ShellDialog
## In-game menu (Esc): Resume, Save, Load, Players (online: host and
## clients), Settings, Main menu, Quit. Solo pauses the world while open; online worlds keep
## running. Emits `action(id)`.

signal action(id: String)

var buttons: Dictionary = {}
var online := false
var hosting := false
var can_save := true
var world_title := ""
var world_caption := ""


func _init() -> void:
	super._init()
	dialog_width = 440
	scrollable = false
	scrim_color = UiTokens.SCRIM_LIGHT


func build() -> void:
	set_title(world_title if world_title != "" else tr("Paused"),
			world_caption if world_caption != "" else (tr("The world keeps going while you are here.") if online else tr("The valley waits for you.")))
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var items := [["resume", tr("Resume"), "PrimaryButton"]]
	if can_save:
		items.append(["save", tr("Save world"), ""])
		items.append(["load", tr("Load world"), ""])
	if online or hosting:
		items.append(["players", tr("Players"), ""])
	items.append(["settings", tr("Settings"), ""])
	items.append(["menu", tr("Leave to main menu"), "SecondaryButton"])
	items.append(["quit", tr("Quit game"), "SecondaryButton"])
	var list: Array = []
	for it in items:
		var b := UiKit.button(it[1], it[2], _on.bind(it[0]))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons[it[0]] = b
		body.add_child(b)
		list.append(b)
		if it[0] == "resume" or it[0] == "settings":
			body.add_child(UiKit.gap(2))
	UiKit.chain_focus(list)


func focus_default() -> void:
	if is_inside_tree() and buttons.has("resume"):
		(buttons["resume"] as Button).grab_focus()


func _on(id: String) -> void:
	action.emit(id)


func back() -> bool:
	action.emit("resume")
	return true
