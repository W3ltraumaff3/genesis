class_name PauseMenu
extends ShellDialog
## In-game menu (Esc): Resume, Save, Load, Players (online: host and
## clients), Settings, Support the game (with a Ko-fi link), Main menu, Quit. Solo pauses the world while open; online worlds keep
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
	if ShellLinks.has_kofi():
		items.append(["support", tr("Support the game"), "GhostButton"])
	items.append(["menu", tr("Leave to main menu"), "SecondaryButton"])
	items.append(["quit", tr("Quit game"), "SecondaryButton"])
	var gap_after := "support" if ShellLinks.has_kofi() else "settings"
	var list: Array = []
	for it in items:
		var b := UiKit.button(it[1], it[2], _on.bind(it[0]))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if it[0] == "support":
			# Quiet text button (ui.md §2.8, §2.10).
			b.icon = UiIcons.glyph("kofi", 22)
			b.tooltip_text = tr("A voluntary tip on Ko-fi; nothing in the game changes")
		buttons[it[0]] = b
		body.add_child(b)
		list.append(b)
		if it[0] == "resume" or it[0] == gap_after:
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
