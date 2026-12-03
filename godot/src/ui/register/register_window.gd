class_name RegisterWindow
extends UiWindow
## Village register (P): People, Households and Family tree tabs.

var tabs: TabContainer
var people: PeopleTab
var households: HouseholdsTab
var family: FamilyTreeView


func _ready() -> void:
	name = "Register"
	_setup_window(tr("Village register"), UiIcons.glyph("scroll", 64), "P")
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override("font_size", GameUiStyle.FONT_BODY)
	body.add_child(tabs)
	people = PeopleTab.new()
	people.ui = ui
	people.name = tr("People")
	tabs.add_child(people)
	households = HouseholdsTab.new()
	households.ui = ui
	households.name = tr("Households")
	tabs.add_child(households)
	family = FamilyTreeView.new()
	family.ui = ui
	family.name = tr("Family tree")
	tabs.add_child(family)
	tabs.tab_changed.connect(func(_i: int) -> void: refresh())


func open(tab: int = -1) -> void:
	if tab >= 0:
		tabs.current_tab = tab
	super.open()


func refresh() -> void:
	if not visible or ui == null or ui.world() == null:
		return
	match tabs.current_tab:
		0:
			people.refresh()
		1:
			households.refresh()
		2:
			family.refresh()


## Opens the family tree for a surname, centred on a person.
func show_family(family_name: String, focus_pid: int = 0) -> void:
	ui.world_map.close()
	tabs.current_tab = 2
	super.open()
	family.show_family(family_name, focus_pid)
