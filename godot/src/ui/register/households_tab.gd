class_name HouseholdsTab
extends VBoxContainer
## Register, Households tab: family name, members, home, purse, pantry days,
## mood bar and the reasons behind it. Click to inspect the household.
## With several towns a picker shows this town, all towns (with a Town
## column) or one other town (ui.md §11c).

## TOWN is last: the tree only has it while "All towns" is picked.
enum Col { NAME, MEMBERS, HOME, PURSE, PANTRY, MOOD, REASONS, TOWN }
const TITLES: Array[String] = ["Household", "Members", "Home", "Purse", "Pantry", "Mood", "Why", "Town"]

var ui: GameUi
var tree: Tree
var sort_col := Col.NAME
var sort_asc := true
var town_filter := -1          ## -1 = selected town, 0 = all towns, else town id
var _rows: Array[int] = []
var _count: Label
var _town_opt: OptionButton
var _town_ids: Array = []


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var bar := GameUiStyle.hbox(6)
	bar.add_child(GameUiStyle.spacer())
	_town_opt = OptionButton.new()
	_town_opt.name = "TownFilter"
	_town_opt.focus_mode = Control.FOCUS_ALL
	_town_opt.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	_town_opt.visible = false
	_town_opt.item_selected.connect(func(i: int) -> void:
		town_filter = _town_opt.get_item_id(i)
		rebuild())
	bar.add_child(_town_opt)
	add_child(bar)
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
	tree.columns = column_count()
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


## True when every town is listed (the Town column is shown then).
func shows_town() -> bool:
	return town_filter == 0


func column_count() -> int:
	return TITLES.size() if shows_town() else TITLES.size() - 1


func _sync_towns() -> void:
	var w := ui.world()
	var tids := GameUiData.town_ids(w)
	if tids == _town_ids and _town_opt.item_count > 0:
		return
	_town_ids = tids
	_town_opt.clear()
	_town_opt.add_item(tr("This town"), -1)
	if tids.size() > 1:
		_town_opt.add_item(tr("All towns"), 0)
		for tid in tids:
			_town_opt.add_item((w.towns[tid] as Town).name, int(tid))
	for i in _town_opt.item_count:
		if _town_opt.get_item_id(i) == town_filter:
			_town_opt.select(i)
	_town_opt.visible = tids.size() > 1


func ids(w: World) -> Array[int]:
	var out: Array[int] = []
	var tid := ui.town_id if town_filter == -1 else town_filter
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if (tid == 0 or hh.town_id == tid) and not SimTowns.members(w, hh).is_empty():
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
			Col.TOWN:
				keys[hid] = PeopleTab.town_name(w, hh.town_id).to_lower()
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
	_sync_towns()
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
	if tree.columns != column_count():
		tree.columns = column_count()
		if shows_town():
			tree.set_column_expand_ratio(Col.TOWN, 2)
			tree.set_column_clip_content(Col.TOWN, true)
			tree.set_column_title_alignment(Col.TOWN, HORIZONTAL_ALIGNMENT_LEFT)
	var root := tree.create_item()
	_rows = ids(w)
	for i in tree.columns:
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
	it.set_custom_color(Col.PANTRY, GameUiStyle.BERRY if GameUiData.pantry_short(w, hh) else GameUiStyle.INK)
	var town: Town = w.towns.get(hh.town_id)
	it.set_tooltip_text(Col.PANTRY, tr("Food at home. With an empty pantry they eat from the town's stock (%.1f days).") % (town.food_days if town != null else 0.0))
	it.set_cell_mode(Col.MOOD, TreeItem.CELL_MODE_CUSTOM)
	it.set_metadata(Col.MOOD, hh.mood)
	it.set_custom_draw_callback(Col.MOOD, _draw_mood)
	var reasons := GameUiData.household_mood_reasons(w, hh)
	it.set_text(Col.REASONS, ", ".join(reasons))
	it.set_tooltip_text(Col.REASONS, "\n".join(reasons))
	if tree.columns > Col.TOWN:
		it.set_text(Col.TOWN, PeopleTab.town_name(w, hh.town_id))
		if hh.town_id != ui.town_id:
			it.set_custom_color(Col.TOWN, GameUiStyle.SKY)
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
