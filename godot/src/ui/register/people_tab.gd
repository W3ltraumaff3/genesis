class_name PeopleTab
extends VBoxContainer
## Register, People tab: sortable, filterable table with portrait, name,
## age and stage, household, home, job, happiness bar, top need and status
## icons, and their dream (life goal, faith_and_goals.md §8). Quick filters: needs attention, unemployed, children, elders,
## leaving, single (free to court), feuding, by town, plus a name search.
## With "All towns" a Town column names each person's town (ui.md §11c).
## Click a row to focus the camera and open the inspector; double-click to
## follow; the row's sparkle button opens Miracles with them as the target.

## TOWN is last: the tree only has it while "All towns" is picked.
enum Col { NAME, AGE, HOUSEHOLD, HOME, JOB, HAPPY, NEED, STATUS, GOAL, TOWN }
const TITLES: Array[String] = ["Name", "Age", "Household", "Home", "Job", "Happiness", "Top need", "Status", "Dream",
	"Town"]
const FILTERS: Array[String] = ["all", "attention", "unemployed", "children", "elders", "leaving", "single", "feuding"]
const FILTER_NAMES := {
	"all": "Everyone", "attention": "Needs attention", "unemployed": "Unemployed", "children": "Children",
	"elders": "Elders", "leaving": "Leaving", "single": "Single", "feuding": "Feuding",
}
const FILTER_TIPS := {
	"single": "Free to court: Nudge hearts can match them", "feuding": "Their family is in a feud: Mediate can end it",
}
## Row button: open Miracles with this person as the target.
const BTN_MIRACLES := 1

var ui: GameUi
var tree: Tree
var filter := "all"
var town_filter := -1          ## -1 = selected town, 0 = all towns, else town id
var search := ""
var sort_col := Col.NAME
var sort_asc := true

var _filter_btns: Dictionary = {}
var _town_opt: OptionButton
var _search: LineEdit
var _count: Label
var _rows: Array[int] = []       ## person ids in table order
var _items: Dictionary = {}      ## person id -> TreeItem
var _town_ids: Array = []


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var bar := GameUiStyle.hbox(6)
	var group := ButtonGroup.new()
	for f in FILTERS:
		var b := Button.new()
		b.theme_type_variation = "TabPill"
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.text = tr(str(FILTER_NAMES[f]))
		b.tooltip_text = tr(str(FILTER_TIPS.get(f, "")))
		b.button_pressed = f == filter
		b.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
		b.pressed.connect(func() -> void:
			filter = f
			rebuild())
		_filter_btns[f] = b
		bar.add_child(b)
	bar.add_child(GameUiStyle.spacer())
	_town_opt = OptionButton.new()
	_town_opt.name = "TownFilter"
	_town_opt.focus_mode = Control.FOCUS_ALL
	_town_opt.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	_town_opt.item_selected.connect(func(i: int) -> void:
		town_filter = _town_opt.get_item_id(i)
		rebuild())
	bar.add_child(_town_opt)
	_search = LineEdit.new()
	_search.placeholder_text = tr("Search names…")
	_search.custom_minimum_size = Vector2(200, 0)
	_search.clear_button_enabled = true
	_search.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	_search.text_changed.connect(func(t: String) -> void:
		search = t.strip_edges().to_lower()
		rebuild())
	bar.add_child(_search)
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
	tree.set_column_expand(Col.NAME, true)
	tree.set_column_expand_ratio(Col.NAME, 3)
	tree.set_column_custom_minimum_width(Col.NAME, 230)
	tree.set_column_expand(Col.AGE, false)
	tree.set_column_custom_minimum_width(Col.AGE, 110)
	tree.set_column_expand_ratio(Col.HOUSEHOLD, 2)
	tree.set_column_expand_ratio(Col.HOME, 2)
	tree.set_column_expand_ratio(Col.JOB, 3)
	tree.set_column_expand(Col.HAPPY, false)
	tree.set_column_custom_minimum_width(Col.HAPPY, 130)
	tree.set_column_expand(Col.NEED, false)
	tree.set_column_custom_minimum_width(Col.NEED, 120)
	tree.set_column_expand(Col.STATUS, false)
	tree.set_column_custom_minimum_width(Col.STATUS, 130)
	tree.columns = column_count()
	tree.set_column_expand_ratio(Col.GOAL, 3)
	tree.column_title_clicked.connect(_on_title_clicked)
	tree.item_selected.connect(_on_selected)
	tree.item_activated.connect(_on_activated)
	tree.button_clicked.connect(_on_button)
	add_child(tree)
	_count = GameUiStyle.label("", "Caption")
	add_child(_count)


func _on_title_clicked(column: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	if sort_col == column:
		sort_asc = not sort_asc
	else:
		sort_col = column
		sort_asc = column != Col.HAPPY and column != Col.STATUS
	rebuild()


func _on_selected() -> void:
	var it := tree.get_selected()
	if it != null:
		ui.select_person(int(it.get_metadata(0)), true)


func _on_button(item: TreeItem, _column: int, id: int, mouse_button: int) -> void:
	if id == BTN_MIRACLES and mouse_button == MOUSE_BUTTON_LEFT and item != null:
		ui.powers.open_for(int(item.get_metadata(0)))


func _on_activated() -> void:
	var it := tree.get_selected()
	if it != null:
		ui.follow_person(int(it.get_metadata(0)))


func _sync_towns() -> void:
	var w := ui.world()
	var ids := GameUiData.town_ids(w)
	if ids == _town_ids and _town_opt.item_count > 0:
		return
	_town_ids = ids
	_town_opt.clear()
	_town_opt.add_item(tr("This town"), -1)
	if ids.size() > 1:
		_town_opt.add_item(tr("All towns"), 0)
		for tid in ids:
			_town_opt.add_item((w.towns[tid] as Town).name, int(tid))
	_town_opt.visible = ids.size() > 1


## True when every town is listed (the Town column is shown then).
func shows_town() -> bool:
	return town_filter == 0


## Columns of the tree: the Town column only with "All towns".
func column_count() -> int:
	return TITLES.size() if shows_town() else TITLES.size() - 1


func _setup_town_column() -> void:
	var want := column_count()
	if tree.columns != want:
		tree.columns = want
	if want > Col.TOWN:
		tree.set_column_expand_ratio(Col.TOWN, 2)
		tree.set_column_clip_content(Col.TOWN, true)
		tree.set_column_title_alignment(Col.TOWN, HORIZONTAL_ALIGNMENT_LEFT)


## People ids matching the current filters, sorted.
func filtered_ids(w: World) -> Array[int]:
	var out: Array[int] = []
	var tid := ui.town_id if town_filter == -1 else town_filter
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive:
			continue
		if tid != 0 and p.town_id != tid:
			continue
		if not matches(w, p, filter, search):
			continue
		out.append(pid)
	sort_ids(w, out, sort_col, sort_asc)
	return out


static func matches(w: World, p: Person, f: String, query: String) -> bool:
	if query != "" and not GameUiData.display_name(p).to_lower().contains(query):
		return false
	match f:
		"attention":
			return GameUiData.needs_attention(w, p)
		"unemployed":
			return GameUiData.is_unemployed(p)
		"children":
			return p.stage <= Person.Stage.TEEN
		"elders":
			return p.stage == Person.Stage.ELDER
		"leaving":
			return "leaving" in GameUiData.status_flags(w, p)
		"single":
			return SimSocial.can_court(w, p)
		"feuding":
			return GameUiData.household_feuds(w, p.household_id) > 0
	return true


static func sort_key(w: World, p: Person, col: int) -> Variant:
	match col:
		Col.NAME:
			return (p.family_name + " " + p.first_name).to_lower()
		Col.AGE:
			return w.tick - p.birth_tick
		Col.HOUSEHOLD:
			return GameUiData.household_name(w, p).to_lower()
		Col.HOME:
			return GameUiData.home_text(w, p).to_lower()
		Col.JOB:
			return GameUiData.job_text(w, p).to_lower()
		Col.HAPPY:
			return p.happiness
		Col.NEED:
			return float(GameUiData.top_need(p)[1])
		Col.STATUS:
			return GameUiData.status_flags(w, p).size()
		Col.TOWN:
			return town_name(w, p.town_id).to_lower()
		Col.GOAL:
			return goal_text(w, p).to_lower()
	return p.id


## Name of a town ("" when there is none).
static func town_name(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	return t.name if t != null else ""


static func sort_ids(w: World, ids: Array[int], col: int, asc: bool) -> void:
	var keys: Dictionary = {}
	for pid in ids:
		keys[pid] = sort_key(w, w.people[pid], col)
	ids.sort_custom(func(a: int, b: int) -> bool:
		var ka: Variant = keys[a]
		var kb: Variant = keys[b]
		if ka == kb:
			return a < b
		return (ka < kb) if asc else (ka > kb))


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	_sync_towns()
	var ids := filtered_ids(w)
	# Same rows: update values in place (keeps scroll and selection).
	var same := ids.size() == _rows.size()
	if same:
		var set_now: Dictionary = {}
		for pid in ids:
			set_now[pid] = true
		for pid in _rows:
			if not set_now.has(pid):
				same = false
				break
	if not same:
		rebuild()
		return
	for pid in _rows:
		_fill(w, _items[pid], w.people[pid])
	_update_count(w)


func rebuild() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var sel := int(ui.selection["id"]) if ui.selection["kind"] == "person" else 0
	tree.clear()
	_items.clear()
	_setup_town_column()
	var root := tree.create_item()
	_rows = filtered_ids(w)
	for i in tree.columns:
		var t := tr(TITLES[i])
		if i == sort_col:
			t += " ▲" if sort_asc else " ▼"
		tree.set_column_title(i, t)
	for pid in _rows:
		var it := tree.create_item(root)
		it.set_metadata(0, pid)
		_fill(w, it, w.people[pid])
		if (w.people[pid] as Person).alive:
			it.add_button(Col.NAME, UiIcons.glyph("sparkle", 24), BTN_MIRACLES, false, tr("Miracles for %s") % (w.people[pid] as Person).first_name)
		_items[pid] = it
		if pid == sel:
			it.select(0)
	_update_count(w)


func _update_count(w: World) -> void:
	var tid := ui.town_id if town_filter == -1 else town_filter
	var total := 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive and (tid == 0 or p.town_id == tid):
			total += 1
	_count.text = tr("%d of %d villagers shown · click a row to inspect, double-click to follow, the sparkle opens Miracles · click a column to sort") % [_rows.size(), total]


func _fill(w: World, it: TreeItem, p: Person) -> void:
	it.set_icon(Col.NAME, UiIcons.portrait(p, 48))
	it.set_icon_max_width(Col.NAME, 30)
	it.set_text(Col.NAME, GameUiData.display_name(p))
	it.set_text(Col.AGE, "%d · %s" % [GameUiData.age_years(w, p), GameUiData.stage_name(p.stage)])
	it.set_text(Col.HOUSEHOLD, GameUiData.household_name(w, p))
	it.set_text(Col.HOME, GameUiData.home_text(w, p))
	it.set_text(Col.JOB, GameUiData.job_text(w, p))
	it.set_tooltip_text(Col.JOB, p.activity)
	if tree.columns > Col.TOWN:
		it.set_text(Col.TOWN, town_name(w, p.town_id))
		if p.town_id != ui.town_id:
			it.set_custom_color(Col.TOWN, GameUiStyle.SKY)
	it.set_cell_mode(Col.HAPPY, TreeItem.CELL_MODE_CUSTOM)
	it.set_metadata(Col.HAPPY, p.happiness)
	it.set_custom_draw_callback(Col.HAPPY, _draw_happy)
	it.set_tooltip_text(Col.HAPPY, tr("Happiness %d") % int(p.happiness))
	var need: Array = GameUiData.top_need(p)
	it.set_text(Col.NEED, "%s %d" % [tr(str(GameUiData.NEED_NAMES.get(need[0], need[0]))), int(need[1])])
	it.set_custom_color(Col.NEED, GameUiStyle.BERRY if float(need[1]) < 25.0 else (GameUiStyle.INK_SOFT if float(need[1]) > 50.0 else Color("#9a6a20")))
	var flags := GameUiData.status_flags(w, p)
	it.set_cell_mode(Col.STATUS, TreeItem.CELL_MODE_CUSTOM)
	it.set_metadata(Col.STATUS, flags)
	it.set_custom_draw_callback(Col.STATUS, _draw_status)
	var tips: Array[String] = []
	for f in flags:
		tips.append(tr(str(GameUiData.STATUS_TEXT[f])))
	it.set_tooltip_text(Col.STATUS, ", ".join(tips) if not tips.is_empty() else tr("Doing fine"))
	it.set_text(Col.GOAL, goal_text(w, p))
	it.set_tooltip_text(Col.GOAL, goal_tip(w, p))
	it.set_custom_color(Col.GOAL, GameUiStyle.WOOD)
	var dim := not p.alive
	for c in tree.columns:
		if dim:
			it.set_custom_color(c, GameUiStyle.INK_FAINT)


## The register's Dream cell: the goal's short text, "Deciding…" while an
## offer is pending, else "" (ui.md §11b).
static func goal_text(w: World, p: Person) -> String:
	if p == null or not p.alive:
		return ""
	if SimLifeGoals.has_goal(p):
		return TranslationServer.translate(SimLifeGoals.short_text(w, p.life_goal))
	if not p.goal_offer.is_empty():
		return TranslationServer.translate("Deciding…")
	return ""


static func goal_tip(w: World, p: Person) -> String:
	var lines: Array[String] = []
	if SimLifeGoals.has_goal(p):
		var days := float(w.tick - int(p.life_goal.get("since", w.tick))) / float(World.TICKS_PER_DAY)
		lines.append(TranslationServer.translate("Dreams of %s") % SimLifeGoals.dream(w, p))
		lines.append(TranslationServer.translate("For %s") % GameUiData.duration_text(int(days * World.TICKS_PER_DAY)))
		var h := SimLifeGoals.hint(w, p)
		if h != "":
			lines.append(h)
	elif not p.goal_offer.is_empty():
		lines.append(TranslationServer.translate("Thinking about what they want from life"))
	var last := SimLifeGoals.last_outcome(w, p)
	if last != "":
		lines.append(last)
	return "
".join(lines)


func _draw_happy(item: TreeItem, rect: Rect2) -> void:
	var v := float(item.get_metadata(Col.HAPPY))
	var bar := Rect2(rect.position + Vector2(6, rect.size.y * 0.5 - 5), Vector2(rect.size.x - 44, 10))
	tree.draw_rect(bar, Color(0.42, 0.29, 0.14, 0.16))
	var fill := bar
	fill.size.x = bar.size.x * clampf(v / 100.0, 0.0, 1.0)
	tree.draw_rect(fill, GameUiStyle.mood_color(v))
	var font := GameUiStyle.font("sans_bold")
	tree.draw_string(font, Vector2(bar.end.x + 6, rect.position.y + rect.size.y * 0.5 + 6), str(int(v)), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, GameUiStyle.INK_SOFT)


func _draw_status(item: TreeItem, rect: Rect2) -> void:
	var flags: Array = item.get_metadata(Col.STATUS)
	var x := rect.position.x + 4
	for f in flags:
		var tex := UiIcons.glyph(str(GameUiData.STATUS_GLYPHS[f]), 32)
		tree.draw_texture_rect(tex, Rect2(Vector2(x, rect.position.y + rect.size.y * 0.5 - 10), Vector2(20, 20)), false)
		x += 23
		if x > rect.end.x - 20:
			break
