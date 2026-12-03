class_name HouseholdsTab
extends VBoxContainer
## Register, Households tab: family name, members, home, purse, pantry days,
## mood bar and the reasons behind it. Click to inspect the household.

enum Col { NAME, MEMBERS, HOME, PURSE, PANTRY, MOOD, REASONS }
const TITLES: Array[String] = ["Household", "Members", "Home", "Purse", "Pantry", "Mood", "Why"]

var ui: GameUi
var tree: Tree
var sort_col := Col.NAME
var sort_asc := true
var _rows: Array[int] = []
var _count: Label


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	tree = Tree.new()
	tree.theme_type_variation = "RegisterTree"
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.columns = TITLES.size()
	tree.column_titles_visible = true
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_ROW
	tree.allow_reselect = true
	for i in TITLES.size():
		tree.set_column_title(i, tr(TITLES[i]))
		tree.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_LEFT)
		tree.set_column_clip_content(i, true)
	tree.set_column_custom_minimum_width(Col.NAME, 200)
	tree.set_column_expand(Col.MEMBERS, false)
	tree.set_column_custom_minimum_width(Col.MEMBERS, 210)
	tree.set_column_expand(Col.PURSE, false)
	tree.set_column_custom_minimum_width(Col.PURSE, 90)
	tree.set_column_expand(Col.PANTRY, false)
	tree.set_column_custom_minimum_width(Col.PANTRY, 100)
	tree.set_column_expand(Col.MOOD, false)
	tree.set_column_custom_minimum_width(Col.MOOD, 130)
	tree.set_column_expand_ratio(Col.REASONS, 3)
	tree.column_title_clicked.connect(func(c: int, mb: int) -> void:
		if mb != MOUSE_BUTTON_LEFT:
			return
		if sort_col == c:
			sort_asc = not sort_asc
		else:
			sort_col = c
			sort_asc = c != Col.MOOD
		rebuild())
	tree.item_selected.connect(func() -> void:
		var it := tree.get_selected()
		if it != null:
			ui.select("household", int(it.get_metadata(0))))
	tree.item_activated.connect(func() -> void:
		var it := tree.get_selected()
		if it == null:
			return
		var hh: Household = ui.world().households.get(int(it.get_metadata(0)))
		if hh != null and hh.home_id != 0:
			ui.select_structure(hh.home_id))
	add_child(tree)
	_count = GameUiStyle.label("", "Caption")
	add_child(_count)


func ids(w: World) -> Array[int]:
	var out: Array[int] = []
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == ui.town_id and not SimTowns.members(w, hh).is_empty():
			out.append(hid)
	var keys: Dictionary = {}
	for hid in out:
		var hh: Household = w.households[hid]
		match sort_col:
			Col.MEMBERS:
				keys[hid] = SimTowns.members(w, hh).size()
			Col.HOME:
				keys[hid] = GameUiData.structure_name(w, hh.home_id)
			Col.PURSE:
				keys[hid] = hh.purse
			Col.PANTRY:
				keys[hid] = GameUiData.pantry_days(w, hh)
			Col.MOOD:
				keys[hid] = hh.mood
			_:
				keys[hid] = hh.name.to_lower()
	var asc := sort_asc
	out.sort_custom(func(a: int, b: int) -> bool:
		var ka: Variant = keys[a]
		var kb: Variant = keys[b]
		if ka == kb:
			return a < b
		return (ka < kb) if asc else (ka > kb))
	return out


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var now := ids(w)
	if now != _rows:
		rebuild()
		return
	var root := tree.get_root()
	if root == null:
		rebuild()
		return
	var it := root.get_first_child()
	while it != null:
		_fill(w, it, w.households[int(it.get_metadata(0))])
		it = it.get_next()


func rebuild() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	tree.clear()
	var root := tree.create_item()
	_rows = ids(w)
	for i in TITLES.size():
		tree.set_column_title(i, tr(TITLES[i]) + ((" ▲" if sort_asc else " ▼") if i == sort_col else ""))
	for hid in _rows:
		var it := tree.create_item(root)
		it.set_metadata(0, hid)
		_fill(w, it, w.households[hid])
	_count.text = tr("%d households · click to inspect, double-click to see their home") % _rows.size()


func _fill(w: World, it: TreeItem, hh: Household) -> void:
	var members := SimTowns.members(w, hh)
	it.set_icon(Col.NAME, UiIcons.glyph("people", 40))
	it.set_icon_max_width(Col.NAME, 24)
	it.set_text(Col.NAME, tr("The %s") % hh.name)
	var names: Array[String] = []
	for p in members:
		names.append(p.first_name)
	it.set_text(Col.MEMBERS, "%d · %s" % [members.size(), ", ".join(names)])
	it.set_tooltip_text(Col.MEMBERS, ", ".join(names))
	it.set_text(Col.HOME, GameUiData.structure_name(w, hh.home_id) if hh.home_id != 0 else tr("No home"))
	if hh.home_id == 0:
		it.set_custom_color(Col.HOME, GameUiStyle.BERRY)
	it.set_text(Col.PURSE, tr("%d coins") % hh.purse)
	var pd := GameUiData.pantry_days(w, hh)
	it.set_text(Col.PANTRY, tr("%.1f days") % pd)
	it.set_custom_color(Col.PANTRY, GameUiStyle.BERRY if pd < 1.0 else GameUiStyle.INK)
	it.set_cell_mode(Col.MOOD, TreeItem.CELL_MODE_CUSTOM)
	it.set_metadata(Col.MOOD, hh.mood)
	it.set_custom_draw_callback(Col.MOOD, _draw_mood)
	var reasons := GameUiData.household_mood_reasons(w, hh)
	it.set_text(Col.REASONS, ", ".join(reasons))
	it.set_tooltip_text(Col.REASONS, "\n".join(reasons))
	if GameUiData.household_leaving(hh):
		it.set_text(Col.REASONS, tr("Leaving! ") + ", ".join(reasons))
		it.set_custom_color(Col.REASONS, GameUiStyle.BERRY)


func _draw_mood(item: TreeItem, rect: Rect2) -> void:
	var v := float(item.get_metadata(Col.MOOD))
	var bar := Rect2(rect.position + Vector2(6, rect.size.y * 0.5 - 5), Vector2(rect.size.x - 44, 10))
	tree.draw_rect(bar, Color(0.42, 0.29, 0.14, 0.16))
	var fill := bar
	fill.size.x = bar.size.x * clampf(v / 100.0, 0.0, 1.0)
	tree.draw_rect(fill, GameUiStyle.mood_color(v))
	tree.draw_string(GameUiStyle.font("sans_bold"), Vector2(bar.end.x + 6, rect.position.y + rect.size.y * 0.5 + 6), str(int(v)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, GameUiStyle.INK_SOFT)
