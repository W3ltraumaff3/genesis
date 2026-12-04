extends TestCase
## "Support GENESIS" (docs/specs/ui.md §2.10): the main-menu item and the
## pause entry show only with a valid Ko-fi URL from links.json; the dialog
## says honestly where a donation goes, and only "Open Ko-fi" opens the page,
## through a recorder here, so no browser ever starts in a test.

const AREAS := ["ui"]
const Fakes := preload("res://tests/godot/test_ui_shell_fakes.gd")
const TEST_URL := "https://ko-fi.com/test_handle"

var fakes: Fakes
var opened: Array[String] = []


func before_each() -> void:
	fakes = Fakes.new()
	fakes.install()
	opened.clear()


func after_each() -> void:
	ShellLinks.reset_links()
	fakes.uninstall()


func _record(url: String) -> void:
	opened.append(url)


func _texts(n: Node, out: Array[String]) -> Array[String]:
	if n is Label:
		out.append((n as Label).text)
	for c in n.get_children():
		_texts(c, out)
	return out


## The Ko-fi URL from links.json, or TEST_URL when the owner switched it off.
func _data_url() -> String:
	ShellLinks.reset_links()
	var url := ShellLinks.kofi_url()
	if url == "":
		ShellLinks.use_links({"kofi_item": "", "kofi_page": TEST_URL})
		url = TEST_URL
	return url


## A dialog whose opener is the recorder (never OS.shell_open).
func _dialog() -> SupportDialog:
	var d := SupportDialog.new()
	d.open_url = _record
	Fakes.mount(d)
	return d


func test_links_json_is_valid_data() -> void:
	ShellLinks.reset_links()
	var data := ShellLinks.load_links()
	assert_true(data.has("kofi_page") and data.has("kofi_item"), "links.json has kofi_page and kofi_item")
	var page := str(data.get("kofi_page", ""))
	var item := str(data.get("kofi_item", ""))
	assert_true(page == "" or ShellLinks.is_valid_kofi_page(page), "kofi_page is empty or a developer page: '%s'" % page)
	assert_true(item == "" or ShellLinks.is_valid_kofi_item(item), "kofi_item is empty or a shop item: '%s'" % item)
	assert_eq(ShellLinks.kofi_url(), item if item != "" else page, "kofi_url() reads links.json, item first")
	assert_true(ShellLinks.load_links("res://does/not/exist.json").is_empty(), "missing file: no links")


func test_item_preferred_over_page() -> void:
	var item := "https://ko-fi.com/s/a1B2c3D4e5"
	ShellLinks.use_links({"kofi_item": item, "kofi_page": TEST_URL})
	assert_eq(ShellLinks.kofi_url(), item, "the GENESIS shop item wins")
	ShellLinks.use_links({"kofi_item": "", "kofi_page": TEST_URL})
	assert_eq(ShellLinks.kofi_url(), TEST_URL, "the developer page when the item is empty")
	ShellLinks.use_links({"kofi_page": TEST_URL})
	assert_eq(ShellLinks.kofi_url(), TEST_URL, "the developer page when the item is missing")
	ShellLinks.use_links({"kofi_item": "https://evil.example/s/abc", "kofi_page": TEST_URL})
	assert_eq(ShellLinks.kofi_url(), TEST_URL, "an invalid item falls back to the page")
	ShellLinks.use_links({"kofi_item": item, "kofi_page": ""})
	assert_eq(ShellLinks.kofi_url(), item, "the item alone is enough")
	ShellLinks.use_links({"kofi_item": "", "kofi_page": ""})
	assert_eq(ShellLinks.kofi_url(), "", "both empty: nothing")
	assert_false(ShellLinks.has_kofi())
	ShellLinks.use_links({"kofi_item": "https://ko-fi.com.evil.example/s/abc", "kofi_page": "https://evil.example/x"})
	assert_false(ShellLinks.has_kofi(), "invalid hosts: nothing")
	# The item URL shape opens through the dialog like the page.
	ShellLinks.use_links({"kofi_item": item, "kofi_page": TEST_URL})
	var d := _dialog()
	d.open_button.pressed.emit()
	Fakes.unmount(d)
	assert_eq(opened, [item] as Array[String], "Open Ko-fi opens the shop item")


func test_kofi_url_validation() -> void:
	for good in ["https://ko-fi.com/genesisgame", "https://ko-fi.com/Some_Dev42/", "https://www.ko-fi.com/abc"]:
		assert_true(ShellLinks.is_valid_kofi_page(good), "page accepted: %s" % good)
		assert_true(ShellLinks.is_valid_kofi_url(good), "accepted: %s" % good)
	for good in ["https://ko-fi.com/s/a1B2c3D4e5", "https://www.ko-fi.com/s/0123456789/"]:
		assert_true(ShellLinks.is_valid_kofi_item(good), "item accepted: %s" % good)
		assert_true(ShellLinks.is_valid_kofi_url(good), "accepted: %s" % good)
	assert_false(ShellLinks.is_valid_kofi_item("https://ko-fi.com/genesisgame"), "a page is not an item")
	for bad in ["https://ko-fi.com/s/", "https://ko-fi.com/s/abc/def", "https://ko-fi.com/s/ab_c", "https://ko-fi.com/s/abc?x=1",
			"http://ko-fi.com/s/abc", "https://evil.example/s/abc", "https://ko-fi.com.evil.example/s/abc"]:
		assert_false(ShellLinks.is_valid_kofi_item(bad), "item refused: %s" % bad)
		assert_false(ShellLinks.is_valid_kofi_url(bad), "refused: %s" % bad)
	for bad in ["", "http://ko-fi.com/genesisgame", "https://ko-fi.com/", "https://ko-fi.com",
			"https://evil.example/ko-fi.com/x", "https://ko-fi.com.evil.example/x", "https://ko-fi.com@evil.example/x",
			"https://user@ko-fi.com/x", "https://ko-fi.com:8443/x", "https://ko-fi.com/x?ref=1", "https://ko-fi.com/x#top",
			"https://ko-fi.com/x/shop", "https://ko-fi.com/../x", "https://ko-fi.com/x\n", " https://ko-fi.com/x",
			"https://ko-fi.com/x y", "javascript:alert(1)", "file:///C:/Windows/notepad.exe", "ko-fi.com/x",
			"HTTPS://KO-FI.COM/x", "https://ko-fi.com/" + "a".repeat(65)]:
		assert_false(ShellLinks.is_valid_kofi_url(bad), "refused: %s" % bad.c_escape())
	ShellLinks.use_links({"kofi_item": "", "kofi_page": "https://evil.example/x"})
	assert_eq(ShellLinks.kofi_url(), "", "an invalid URL in the data counts as none")
	assert_false(ShellLinks.has_kofi())
	ShellLinks.use_links({"kofi_item": "", "kofi_page": "  " + TEST_URL + "  "})
	assert_eq(ShellLinks.kofi_url(), TEST_URL, "surrounding spaces in the data are ignored")


func test_main_menu_item_with_url() -> void:
	_data_url()
	var m := MainMenu.new()
	Fakes.mount(m)
	assert_true(m.buttons.has("support"), "Support GENESIS in the main menu")
	var b: Button = m.buttons["support"]
	assert_eq(b.text, "Support GENESIS")
	assert_true(b.visible, "shown with a valid Ko-fi URL")
	assert_true(b.icon != null, "cup glyph")
	var ids: Array = []
	for it in MainMenu.ITEMS:
		ids.append(it[0])
	assert_eq(ids.find("support"), ids.find("quit") - 1, "right above Quit")
	assert_eq(ids.find("support"), ids.find("settings") + 1, "right below Settings")
	var play: Button = m.buttons["new"]
	assert_true(b.get_theme_font_size("font_size") < play.get_theme_font_size("font_size"), "smaller type than New world")
	assert_true(b.custom_minimum_size.y < play.custom_minimum_size.y, "lower than New world")
	assert_true(m._focus_list().has(b), "reachable with the keyboard")
	var got: Array[String] = []
	m.action.connect(func(id: String) -> void: got.append(id))
	b.pressed.emit()
	assert_eq(got, ["support"] as Array[String], "emits support")
	Fakes.unmount(m)


func test_main_menu_item_hidden_without_url() -> void:
	for links in [{"kofi_item": "", "kofi_page": ""}, {"kofi_item": "http://ko-fi.com/s/abc", "kofi_page": "http://ko-fi.com/genesisgame"}, {"other": "x"}]:
		ShellLinks.use_links(links)
		var m := MainMenu.new()
		Fakes.mount(m)
		var b: Button = m.buttons["support"]
		assert_false(b.visible, "hidden for %s" % str(links))
		assert_false(m._focus_list().has(b), "not in the focus chain for %s" % str(links))
		Fakes.unmount(m)


func test_pause_menu_entry() -> void:
	_data_url()
	var p := PauseMenu.new()
	Fakes.mount(p)
	assert_true(p.buttons.has("support"), "Support the game in the pause menu")
	var b: Button = p.buttons["support"]
	assert_eq(b.text, "Support the game")
	assert_eq(str(b.theme_type_variation), "GhostButton", "a quiet text button")
	var got: Array[String] = []
	p.action.connect(func(id: String) -> void: got.append(id))
	b.pressed.emit()
	assert_eq(got, ["support"] as Array[String])
	Fakes.unmount(p)
	ShellLinks.use_links({"kofi_item": "", "kofi_page": ""})
	var q := PauseMenu.new()
	Fakes.mount(q)
	assert_false(q.buttons.has("support"), "no entry without a URL")
	Fakes.unmount(q)


func test_dialog_says_where_the_money_goes_then_opens_the_data_url() -> void:
	var url := _data_url()
	var d := _dialog()
	assert_eq(d.title_label.text, "Support GENESIS")
	assert_eq(d.url, url, "URL from links.json")
	var all := " ".join(_texts(d, []))
	for part in ["one independent developer", "is and stays free to play", "beta", "voluntary tip", "my Ko-fi page",
			"goes to me personally", "development time, music, sounds and models", "no in-game rewards", "nothing is unlocked",
			"everyone plays the same game",
			"never handles money or personal data", ShellLinks.display_text(url)]:
		assert_true(all.contains(part), "dialog says: %s" % part)
	assert_eq(d.not_now_button.text, "Not now")
	assert_eq(d.open_button.text, "Open Ko-fi")
	assert_true(opened.is_empty(), "nothing opens before the button is pressed")
	var emitted: Array[String] = []
	d.opened.connect(func(u: String) -> void: emitted.append(u))
	d.open_button.pressed.emit()
	assert_eq(opened, [url] as Array[String], "Open Ko-fi hands the data URL to the opener once")
	assert_eq(emitted, [url] as Array[String])
	assert_true(d.is_closing(), "the dialog closes after opening")
	assert_false(d.open_kofi(), "a closing dialog opens nothing more")
	assert_eq(opened.size(), 1)
	Fakes.unmount(d)


func test_not_now_and_esc_open_nothing() -> void:
	_data_url()
	var d := _dialog()
	d.not_now_button.pressed.emit()
	assert_true(d.is_closing(), "Not now closes")
	Fakes.unmount(d)
	var e := _dialog()
	assert_true(e.back(), "Esc handled")
	assert_true(e.is_closing(), "Esc closes")
	Fakes.unmount(e)
	assert_true(opened.is_empty(), "nothing opened")


func test_invalid_urls_are_refused() -> void:
	_data_url()
	for bad in ["https://evil.example/x", "http://ko-fi.com/genesisgame", "file:///C:/Windows/notepad.exe", ""]:
		var d := _dialog()
		d.url = bad
		assert_false(d.open_kofi(), "refused: %s" % bad)
		assert_false(d.is_closing(), "the dialog stays open")
		assert_true(d.status_label.visible and d.status_label.text != "", "says the link is not available")
		Fakes.unmount(d)
	ShellLinks.use_links({"kofi_item": "https://ko-fi.com.evil.example/s/abc", "kofi_page": "https://ko-fi.com.evil.example/x"})
	var e := _dialog()
	assert_eq(e.url, "", "an invalid data URL never reaches the dialog")
	e.open_button.pressed.emit()
	Fakes.unmount(e)
	assert_true(opened.is_empty(), "no invalid URL was ever opened")


func test_main_opens_the_dialog_only_with_a_url() -> void:
	var url := _data_url()
	var main: Node = (load("res://src/main.tscn") as PackedScene).instantiate()
	main.set("valley_scene", "")
	var no_hud: Array[String] = []
	main.set("hud_scenes", no_hud)
	main.set("splash_enabled", false)
	main.set("release_caches_on_exit", false)
	Fakes.mount(main)
	var menu: MainMenu = main.get("menu")
	assert_true(menu != null and (menu.buttons["support"] as Button).visible, "menu item shown")
	menu.action.emit("support")
	var top: Variant = main.call("top_screen")
	assert_true(top is SupportDialog, "the menu item opens the support dialog")
	if top is SupportDialog:
		var d := top as SupportDialog
		assert_true(main.call("open_support") == d, "a second request reuses the open dialog")
		d.open_url = _record
		d.open_kofi()
		assert_eq(opened, [url] as Array[String])
	ShellLinks.use_links({"kofi_item": "", "kofi_page": ""})
	assert_true(main.call("open_support") == null, "no dialog without a URL")
	Fakes.unmount(main)


func test_no_writes_to_user_data() -> void:
	var before := _user_files()
	_data_url()
	var d := _dialog()
	d.open_kofi()
	Fakes.unmount(d)
	var m := MainMenu.new()
	Fakes.mount(m)
	(m.buttons["support"] as Button).pressed.emit()
	Fakes.unmount(m)
	assert_eq(_user_files(), before, "user:// unchanged by the support flow")
	assert_false(ShellPrefs.persist, "prefs stay in memory in tests")


## Top-level user:// files with their modification times (read only).
static func _user_files() -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at("user://"):
		out[f] = FileAccess.get_modified_time("user://" + f)
	return out
