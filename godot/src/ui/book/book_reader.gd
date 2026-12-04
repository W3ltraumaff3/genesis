class_name BookReader
extends ShellScreen
## The Book of the Valley (docs/specs/ui.md §12): an open book on a dark desk.
## Spread 0 is the title page with the contents; every chapter is one spread
## (left page: art, family portraits, facts; right page: title and prose).
## Reads SimBook.assemble(world) and follows World.history.rev, so chapters
## the chronicler writes in the background appear while the book is open.

## The world to read (set before adding; refreshed through `world_source`).
var world: World = null
## Callable() -> World, polled for a replaced world (optional).
var world_source: Callable = Callable()
## Callable(book) -> String: exports and returns a message ("" = no export button).
var exporter: Callable = Callable()
## Opens on this chapter key ("" = the contents).
var start_key := ""

var book: Dictionary = {}
var spread := 0
var _rev := -1
var _poll := 0.0

var _book_box: HBoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _prev: Button
var _next: Button
var _page_label: Label
var _export: Button


func setup(w: World, key: String = "") -> BookReader:
	world = w
	start_key = key
	return self


func build() -> void:
	name = "BookReader"
	var desk := ColorRect.new()
	desk.color = Color(UiTokens.WOOD_DEEP, 0.94)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	desk.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(desk)
	var outer := UiKit.vbox(UiTokens.SPACE_M)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.offset_left = 40
	outer.offset_right = -40
	outer.offset_top = 28
	outer.offset_bottom = -24
	add_child(outer)
	# The cover: dark wood around two parchment pages.
	var cover := PanelContainer.new()
	cover.add_theme_stylebox_override("panel", GenesisTheme.flat(UiTokens.WOOD_DARK, UiTokens.GOLD_DEEP, 2, UiTokens.RADIUS_L,
		Vector4(18, 18, 18, 18)))
	cover.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(cover)
	_book_box = UiKit.hbox(0)
	cover.add_child(_book_box)
	_left = _page(true)
	_right = _page(false)
	# Footer: navigation.
	var foot := UiKit.hbox(UiTokens.SPACE_M)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	_prev = UiKit.button(tr("‹ Previous"), "SecondaryButton", prev_page, 170)
	_page_label = UiKit.label("", "LabelOnWood")
	_page_label.custom_minimum_size = Vector2(260, 0)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next = UiKit.button(tr("Next ›"), "SecondaryButton", next_page, 170)
	var contents := UiKit.button(tr("Contents"), "SecondaryButton", func() -> void: show_spread(0), 150)
	foot.add_child(contents)
	foot.add_child(UiKit.gap(UiTokens.SPACE_XL))
	foot.add_child(_prev)
	foot.add_child(_page_label)
	foot.add_child(_next)
	foot.add_child(UiKit.gap(UiTokens.SPACE_XL))
	if exporter.is_valid():
		_export = UiKit.button(tr("Export the book"), "SecondaryButton", export_book, 190)
		foot.add_child(_export)
	foot.add_child(UiKit.button(tr("Close"), "PrimaryButton", close, 150))
	outer.add_child(foot)
	reload()
	var at := 0
	if start_key != "":
		at = index_of(start_key)
	show_spread(maxi(0, at))


func _page(left: bool) -> VBoxContainer:
	var page := PanelContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := GenesisTheme.flat(UiTokens.PARCHMENT_LIGHT if left else UiTokens.PARCHMENT, UiTokens.PARCHMENT_EDGE, 1,
		UiTokens.RADIUS_S, Vector4(44, 34, 44, 30))
	# The gutter: a darker edge where the pages meet.
	if left:
		sb.border_width_right = 6
	else:
		sb.border_width_left = 6
	sb.border_color = UiTokens.PARCHMENT_DARK
	page.add_theme_stylebox_override("panel", sb)
	_book_box.add_child(page)
	var v := UiKit.vbox(UiTokens.SPACE_M)
	page.add_child(v)
	return v


## Re-reads the book from the world (keeps the open chapter).
func reload() -> void:
	if world_source.is_valid():
		var w: Variant = world_source.call()
		if w is World:
			world = w
	if world == null:
		book = {"title": tr("The Book of the Valley"), "subtitle": "", "chapters": [], "stats": {}}
		_rev = -1
		return
	book = SimBook.assemble(world)
	_rev = int(SimHistory.record(world).get("rev", 0))


func chapters() -> Array:
	return book.get("chapters", [])


## Spread index of a chapter key (contents = 0), -1 when missing.
func index_of(key: String) -> int:
	var list := chapters()
	for i in list.size():
		if str(list[i]["key"]) == key:
			return i + 1
	return -1


func spread_count() -> int:
	return chapters().size() + 1


func current_key() -> String:
	return "" if spread == 0 else str(chapters()[spread - 1]["key"])


func next_page() -> void:
	show_spread(spread + 1)


func prev_page() -> void:
	show_spread(spread - 1)


func show_spread(i: int) -> void:
	spread = clampi(i, 0, spread_count() - 1)
	for c in _left.get_children() + _right.get_children():
		c.queue_free()
		(c.get_parent() as Node).remove_child(c)
	if spread == 0:
		_title_page()
	else:
		_chapter_page(chapters()[spread - 1])
	_prev.disabled = spread == 0
	_next.disabled = spread >= spread_count() - 1
	_page_label.text = tr("Contents") if spread == 0 else tr("Chapter %d of %d") % [spread, chapters().size()]
	GameUiStyle.sound("ui_click")


func _title_page() -> void:
	var art := BookArt.plate(["book_of_the_valley", "great_work", "tierup"], Vector2(0, 430), "book")
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(art)
	var t := UiKit.label(str(book.get("title", "")), "HeaderLarge")
	t.add_theme_font_override("font", GenesisTheme.font("title"))
	t.add_theme_font_size_override("font_size", 46)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left.add_child(t)
	var sub := UiKit.label(str(book.get("subtitle", "")), "Muted", true)
	sub.add_theme_font_override("font", GenesisTheme.font("serif"))
	sub.add_theme_font_size_override("font_size", UiTokens.FONT_BODY_LARGE)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left.add_child(sub)
	var stats: Dictionary = book.get("stats", {})
	if not stats.is_empty():
		var line := UiKit.label(VictoryScreen.stats_line(stats), "Caption", true)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_left.add_child(line)
	if not bool(book.get("complete", false)):
		var note := UiKit.label(tr("The story so far: the last chapter is still being written."), "Caption", true)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_left.add_child(note)
	# Contents.
	var head := UiKit.label(tr("Contents"), "HeaderLarge")
	_right.add_child(head)
	_right.add_child(UiKit.separator(true))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(scroll)
	var list := UiKit.vbox(2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var last_town := -1
	var buttons: Array = []
	var w := world
	for i in chapters().size():
		var ch: Dictionary = chapters()[i]
		var town := int(ch.get("town", 0))
		if str(ch["kind"]) in ["era", "family"] and town != last_town and w != null and w.towns.has(town):
			last_town = town
			var th := UiKit.label((w.towns[town] as Town).name, "HeaderSmall")
			list.add_child(UiKit.margin(th, 0, UiTokens.SPACE_S, 0, 0))
		elif not (str(ch["kind"]) in ["era", "family"]):
			last_town = -1
		var b := UiKit.button("%d.  %s" % [i + 1, ch["title"]], "GhostButton", show_spread.bind(i + 1))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.name = "Toc%d" % (i + 1)
		list.add_child(b)
		buttons.append(b)
	UiKit.chain_focus(buttons, false)


func _chapter_page(ch: Dictionary) -> void:
	var art := BookArt.plate(ch.get("art", []), Vector2(0, 300), _glyph_for(str(ch.get("kind", ""))))
	_left.add_child(art)
	var portraits: Array = ch.get("portraits", [])
	if not portraits.is_empty() and world != null:
		var row := UiKit.hbox(UiTokens.SPACE_L)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.name = "Portraits"
		for pid in portraits:
			var p: Person = world.people.get(int(pid))
			if p != null:
				row.add_child(_portrait(p))
		_left.add_child(row)
	var facts: Array = ch.get("facts", [])
	if not facts.is_empty():
		_left.add_child(UiKit.separator(true))
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var fl := UiKit.vbox(2)
		fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fl.name = "Facts"
		for f in facts:
			var l := UiKit.label("•  " + str(f), "Caption", true)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			fl.add_child(l)
		scroll.add_child(fl)
		_left.add_child(scroll)
	else:
		_left.add_child(UiKit.spacer(false))
	# Right page: title, subtitle, prose.
	var t := UiKit.label(str(ch.get("title", "")), "HeaderLarge", true)
	t.name = "ChapterTitle"
	t.add_theme_font_size_override("font_size", 38)
	_right.add_child(t)
	var sub := UiKit.label(str(ch.get("subtitle", "")), "Muted", true)
	sub.add_theme_font_override("font", GenesisTheme.font("serif"))
	_right.add_child(sub)
	_right.add_child(UiKit.separator(true))
	var scroll2 := ScrollContainer.new()
	scroll2.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(scroll2)
	var prose := UiKit.label(str(ch.get("prose", "")), "", true)
	prose.name = "Prose"
	prose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prose.add_theme_font_override("font", GenesisTheme.font("serif"))
	prose.add_theme_font_size_override("font_size", 23)
	prose.add_theme_color_override("font_color", UiTokens.INK)
	prose.add_theme_constant_override("line_spacing", 6)
	var pad := UiKit.margin(prose, 0, 4, 12, 4)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # else the wrapped text gets no width
	scroll2.add_child(pad)
	var foot := UiKit.label(tr("Chapter %d") % spread, "Caption")
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right.add_child(foot)


func _portrait(p: Person) -> Control:
	var v := UiKit.vbox(2)
	v.custom_minimum_size = Vector2(132, 0)
	var r := TextureRect.new()
	r.texture = UiIcons.portrait(p, 128)
	r.custom_minimum_size = Vector2(104, 104)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if not p.alive:
		r.modulate = Color(0.86, 0.8, 0.72)
	r.tooltip_text = SimEvents.full_name(p)
	var c := CenterContainer.new()
	c.add_child(r)
	v.add_child(c)
	var n := UiKit.label(SimEvents.full_name(p), "Caption", true)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.add_theme_color_override("font_color", UiTokens.INK)
	v.add_child(n)
	var dates := tr("aged %d") % SimBook.lifespan_years(world, p)
	if not p.alive:
		dates = tr("died aged %d") % SimBook.lifespan_years(world, p)
	var d := UiKit.label(dates, "Caption", true)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(d)
	return v


static func _glyph_for(kind: String) -> String:
	return {"family": "house", "lives": "person", "miracles": "flame", "era": "scroll", "epilogue": "crown"}.get(kind, "book")


func export_book() -> void:
	if not exporter.is_valid():
		return
	exporter.call(book)


func _process(delta: float) -> void:
	_poll += delta
	if _poll < 1.0:
		return
	_poll = 0.0
	var w: World = world
	if world_source.is_valid():
		var got: Variant = world_source.call()
		w = got if got is World else null
	if w == null:
		return
	if w != world or int(SimHistory.record(w).get("rev", 0)) != _rev:
		var key := current_key()
		reload()
		var at := index_of(key) if key != "" else 0
		show_spread(maxi(0, at))


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_RIGHT, KEY_PAGEDOWN:
			next_page()
		KEY_LEFT, KEY_PAGEUP:
			prev_page()
		KEY_HOME:
			show_spread(0)
		_:
			return
	get_viewport().set_input_as_handled()


func focus_default() -> void:
	if _next != null and not _next.disabled:
		_next.grab_focus()
