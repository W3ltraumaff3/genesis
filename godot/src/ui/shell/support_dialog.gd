class_name SupportDialog
extends ShellDialog
## "Support GENESIS" (docs/specs/ui.md §2.10): says honestly who makes the
## game and where a tip goes, then opens Ko-fi (the GENESIS shop item, else
## the developer page) in the web browser. Opened only by the player; the
## game never handles money.

## Emitted with the URL after it was handed to the browser.
signal opened(url: String)

## The Ko-fi page (validated by ShellLinks; checked again before opening).
var url := ""
## Opens the URL; tests swap it for a recorder so no browser starts.
var open_url: Callable = _open_in_browser
var open_button: Button
var not_now_button: Button
var status_label: Label


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_S + 60
	scrollable = false
	url = ShellLinks.kofi_url()


func build() -> void:
	set_title(tr("Support GENESIS"), tr("Entirely voluntary"))
	var w := dialog_width - 90
	for text in [
		tr("GENESIS is made by one independent developer. The game is and stays free to play, and so is the beta."),
		tr("If you'd like to support its development, you can leave a voluntary tip on my Ko-fi page. It goes to me personally and pays for development time, music, sounds and models."),
		tr("There are no in-game rewards: nothing is unlocked, and everyone plays the same game."),
	]:
		var l := UiKit.label(text, "", true)
		l.custom_minimum_size = Vector2(w, 0)
		body.add_child(l)
	var note := UiKit.label(tr("Open Ko-fi opens %s in your web browser. GENESIS itself never handles money or personal data.")
			% ShellLinks.display_text(url), "Muted", true)
	note.custom_minimum_size = Vector2(w, 0)
	body.add_child(note)
	status_label = UiKit.label("", "ErrorLabel", true)
	status_label.custom_minimum_size = Vector2(w, 0)
	status_label.visible = false
	body.add_child(status_label)
	not_now_button = add_footer_button(tr("Not now"), "GhostButton", close, 130)
	open_button = add_footer_button(tr("Open Ko-fi"), "PrimaryButton", open_kofi, 160)
	var cup := UiIcons.glyph("kofi", 24)
	if cup != null:
		open_button.icon = cup
	UiKit.chain_focus([not_now_button, open_button])


func focus_default() -> void:
	if open_button != null and is_inside_tree():
		open_button.grab_focus()


## Hands the Ko-fi page to the browser and closes. Refuses (false, nothing
## opens) when the URL is not a valid Ko-fi page.
func open_kofi() -> bool:
	if is_closing():
		return false
	if not ShellLinks.is_valid_kofi_url(url):
		if status_label != null:
			status_label.text = tr("This link is not available.")
			status_label.visible = true
		return false
	open_url.call(url)
	opened.emit(url)
	app_call("toast", [tr("Ko-fi opens in your web browser. Thank you!"), "info"])
	close()
	return true


## The real opener: never in headless runs (dedicated server, tests, tools).
func _open_in_browser(target: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	OS.shell_open(target)
