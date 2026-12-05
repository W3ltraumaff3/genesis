class_name HelpOverlay
extends UiWindow
## Keys and a short how-to (F1).

const KEYS: Array = [
	["Camera", ""], ["W A S D / edges", "Move"], ["Q / E, middle drag", "Turn"], ["Wheel", "Zoom"], ["Home", "Back to the town"],
	["Time", ""], ["Space", "Pause / resume"], ["1 2 3 4", "Speed 1× 2× 5× 10×"], ["N", "Skip to morning (at night)"],
	["Game", ""], ["Esc", "Back; with nothing open, the menu"], ["F5", "Quick save"], ["F11", "Fullscreen"],
	["Building", ""], ["Click a card", "Pick a building"], ["R", "Rotate (roads: flip the corner)"], ["Shift + click", "Place several"],
	["Drag", "Lay a road"], ["X", "Demolish / cancel"], ["U", "Upgrade"], ["X / U + drag", "Select an area, click to apply"], ["Delete", "Demolish the selected building"],
	["Right click / Esc", "Cancel"],
	["Panels", ""], ["P", "Village register"], ["M", "World map"], ["K", "Trade and the valley"], ["I", "Goods: where each comes from and goes"], ["G", "Goals"], ["T", "Research"], ["F", "Miracles and prayers"],
	["O", "Overlays"], ["B", "Fold the build bar"], ["[ ]", "Switch town"], ["Double-click", "Follow a villager"], ["F1", "This help"],
]
const TIPS: Array[String] = [
	"Place blueprints: villagers haul the materials and build them.",
	"Every building but fields and decoration needs a road within 2 tiles.",
	"Alerts under the top bar explain every shortage. Click them for the causes.",
	"Settlers come when there are free beds, jobs, food and happy people.",
	"Faith comes from prayer at shrines. Spend it on miracles, but never for free.",
	"The register (P) shows everyone: who is hungry, homeless, in love or about to leave.",
]


func _ready() -> void:
	name = "Help"
	modal = true
	_setup_window(tr("Keys and help"), UiIcons.glyph("help", 64), "F1")
	var h := GameUiStyle.hbox(28)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(h)
	var cols: Array[GridContainer] = []
	for i in 2:
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 16)
		g.add_theme_constant_override("v_separation", 5)
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.append(g)
		h.add_child(g)
	var col := 0
	for i in KEYS.size():
		var k: Array = KEYS[i]
		if str(k[1]) == "" and i > 0 and str(k[0]) == "Building":
			col = 1
		var g := cols[col]
		if str(k[1]) == "":
			var t := GameUiStyle.label(tr(str(k[0])).to_upper(), "SectionTitle")
			g.add_child(t)
			g.add_child(Control.new())
			continue
		var key := PanelContainer.new()
		key.theme_type_variation = "Badge"
		key.add_child(GameUiStyle.label(str(k[0]), "Hint"))
		key.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g.add_child(key)
		g.add_child(GameUiStyle.label(tr(str(k[1])), "Small"))
	var tips := GameUiStyle.vbox(8)
	tips.custom_minimum_size = Vector2(360, 0)
	tips.add_child(GameUiStyle.label(tr("GOOD TO KNOW"), "SectionTitle"))
	for t in TIPS:
		tips.add_child(GameUiStyle.label("• " + tr(t), "Small", true))
	h.add_child(tips)


func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(1180.0, vp.x - 80.0)
	var hgt := minf(640.0, vp.y - 160.0)
	return Rect2((vp.x - w) * 0.5, (vp.y - hgt) * 0.5, w, hgt)
