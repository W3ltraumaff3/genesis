class_name GuideWindow
extends HelpOverlay
## F1: the searchable Guide (tutorial.md §4). Topics from tutorial.json,
## one generated topic per catalog building, and Controls (HelpOverlay.KEYS).
## Tips' "Learn more" and the tutorial's "Guide" button open a topic directly.

var search_edit: LineEdit
var current_topic := ""
## topic id -> list button (tests and the QA driver).
var topic_buttons: Dictionary = {}
var _list: VBoxContainer
var _title: Label
var _section: Label
var _text: Label
var _keys: GridContainer
var _chapters: Label
var _empty: Label
var _group := ButtonGroup.new()
var _content_scroll: ScrollContainer


func _ready() -> void:
	name = "Help"
	modal = true
	_setup_window(tr("Guide"), UiIcons.glyph("help", 64), "F1")
	var h := GameUiStyle.hbox(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(h)
	# Left: search and topics.
	var left := GameUiStyle.vbox(8)
	left.custom_minimum_size = Vector2(300, 0)
	search_edit = LineEdit.new()
	search_edit.placeholder_text = tr("Search the guide ...")
	search_edit.clear_button_enabled = true
	search_edit.custom_minimum_size = Vector2(0, 40)
	search_edit.text_changed.connect(func(_t: String) -> void: filter(search_edit.text))
	search_edit.text_submitted.connect(func(_t: String) -> void:
		var hits := TutorialData.search(search_edit.text)
		if not hits.is_empty():
			show_topic(hits[0]))
	left.add_child(search_edit)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list = GameUiStyle.vbox(2)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	left.add_child(sc)
	h.add_child(left)
	# Right: the topic.
	_content_scroll = ScrollContainer.new()
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var right := GameUiStyle.vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_section = GameUiStyle.label("", "SectionTitle")
	right.add_child(_section)
	_title = GameUiStyle.label("", "PanelTitle", true)
	_title.add_theme_font_size_override("font_size", 28)
	right.add_child(_title)
	_text = GameUiStyle.label("", "Small", true)
	_text.add_theme_font_size_override("font_size", GameUiStyle.FONT_BODY)
	right.add_child(_text)
	_keys = GridContainer.new()
	_keys.columns = 2
	_keys.add_theme_constant_override("h_separation", 16)
	_keys.add_theme_constant_override("v_separation", 5)
	right.add_child(_keys)
	_chapters = GameUiStyle.label("", "Hint", true)
	right.add_child(_chapters)
	_empty = GameUiStyle.label(tr("Nothing found. Try another word."), "Hint", true)
	_empty.visible = false
	right.add_child(_empty)
	_content_scroll.add_child(right)
	h.add_child(_content_scroll)
	filter("")
	show_topic("getting_started")


## Panel: centred, as wide as the help window, using the screen's height.
func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(1180.0, vp.x - 80.0)
	var top := float(GameUiStyle.HUD_HEIGHT) + 16.0
	var hgt := maxf(320.0, vp.y - top - 100.0)
	return Rect2((vp.x - w) * 0.5, top, w, hgt)


## (UiWindow's own _notification runs as well: Godot calls it for every
## script in the chain.)
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible and panel != null:
		_layout()


## Opens the guide at a topic (unknown ids open the start page).
func open_topic(id: String) -> void:
	if not visible:
		open()
	if search_edit.text != "" and not TutorialData.search(search_edit.text).has(id):
		search_edit.text = ""
		filter("")
	show_topic(id if TutorialData.has_topic(id) else "getting_started")


## Rebuilds the topic list for a search ("" = everything by section).
func filter(query: String) -> Array[String]:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	topic_buttons.clear()
	var hits := TutorialData.search(query)
	var by_section: Dictionary = {}
	for id in hits:
		var sec := str(TutorialData.topic(id).get("section", "start"))
		if not by_section.has(sec):
			by_section[sec] = []
		(by_section[sec] as Array).append(id)
	var order: Array = []
	if query.strip_edges() == "":
		for s in TutorialData.guide_sections():
			order.append(str((s as Array)[0]))
	else:
		# Search: best hits first, still grouped under their section.
		for id in hits:
			var sec := str(TutorialData.topic(id).get("section", "start"))
			if not order.has(sec):
				order.append(sec)
	for sec in order:
		if not by_section.has(sec):
			continue
		_list.add_child(GameUiStyle.label(_section_title(str(sec)).to_upper(), "SectionTitle"))
		for id in by_section[sec]:
			var b := GameUiStyle.button(tr(str(TutorialData.topic(id).get("title", id))), "RowButton", show_topic.bind(str(id)))
			b.toggle_mode = true
			b.button_group = _group
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.focus_mode = Control.FOCUS_ALL
			b.set_pressed_no_signal(str(id) == current_topic)
			topic_buttons[str(id)] = b
			_list.add_child(b)
	_empty.visible = hits.is_empty()
	if not hits.is_empty() and query.strip_edges() != "" and not hits.has(current_topic):
		show_topic(hits[0])
	return hits


static func _section_title(id: String) -> String:
	for s in TutorialData.guide_sections():
		if str((s as Array)[0]) == id:
			return TranslationServer.translate(str((s as Array)[1]))
	return id.capitalize()


func show_topic(id: String) -> void:
	var t := TutorialData.topic(id)
	if t.is_empty():
		return
	current_topic = id
	_section.text = _section_title(str(t.get("section", ""))).to_upper()
	_title.text = tr(str(t.get("title", "")))
	_text.text = tr(str(t.get("text", "")))
	for c in _keys.get_children():
		_keys.remove_child(c)
		c.queue_free()
	for k in t.get("keys", []):
		var pair: Array = k
		if str(pair[1]) == "":
			_keys.add_child(GameUiStyle.label(tr(str(pair[0])).to_upper(), "SectionTitle"))
			_keys.add_child(Control.new())
			continue
		var key := PanelContainer.new()
		key.theme_type_variation = "Badge"
		key.add_child(GameUiStyle.label(str(pair[0]), "Hint"))
		key.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_keys.add_child(key)
		_keys.add_child(GameUiStyle.label(tr(str(pair[1])), "Small"))
	_keys.visible = _keys.get_child_count() > 0
	var names: Array[String] = []
	for cid in TutorialData.chapters_for_topic(id):
		names.append(tr("Chapter %d · %s") % [TutorialData.chapter_index(cid) + 1, tr(str(TutorialData.chapter(cid).get("title", "")))])
	_chapters.text = tr("In the tutorial: %s") % ", ".join(names) if not names.is_empty() else ""
	_chapters.visible = not names.is_empty()
	for k in topic_buttons:
		(topic_buttons[k] as Button).set_pressed_no_signal(str(k) == id)
	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0
