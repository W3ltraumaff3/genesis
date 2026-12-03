class_name LandmarkChoice
extends UiWindow
## The lasting bonus of a finished landmark (plans/PROGRESSION_PLAN.md §5):
## three cards (economy, people, faith); choosing one sends
## `choose_landmark_bonus`. Opens when a landmark is finished and from the
## landmark's building panel; changing a chosen bonus later costs faith.

var landmark := ""
var town_id := 0
var _intro: Label
var _cards: HBoxContainer

const KIND_GLYPH := {"economy": "coins", "people": "smile", "faith": "faith"}
const KIND_NAME := {"economy": "Economy", "people": "People", "faith": "Faith"}


func _ready() -> void:
	name = "LandmarkChoice"
	modal = true
	_setup_window(tr("Landmark bonus"), UiIcons.glyph("star", 64), "")
	_intro = GameUiStyle.label("", "Small", true)
	body.add_child(_intro)
	_cards = GameUiStyle.hbox(12)
	_cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_cards)


func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(900.0, vp.x - 64.0)
	var h := minf(440.0, vp.y - 160.0)
	return Rect2((vp.x - w) * 0.5, (vp.y - h) * 0.5, w, h)


## Shows the choice for `lm` in town `tid`.
func show_for(tid: int, lm: String) -> void:
	town_id = tid
	landmark = lm
	open()


func refresh() -> void:
	if not visible or ui == null:
		return
	var w := ui.world()
	var t: Town = w.towns.get(town_id) if w != null else null
	if t == null or landmark.is_empty():
		return
	title_label.text = tr(GameUiData.building_name(landmark))
	var cur := str(t.landmark_bonus.get(landmark, ""))
	if cur.is_empty():
		_intro.text = tr("The %s is finished! Choose one lasting bonus for %s.") % [tr(GameUiData.building_name(landmark)), t.name]
	else:
		_intro.text = tr("Changing the bonus costs %d faith.") % SimProgress.change_cost()
	GameUiStyle.clear(_cards)
	for b in SimProgress.bonuses(landmark):
		_cards.add_child(_card(t, b, cur))


func _card(t: Town, b: Dictionary, cur: String) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := GameUiStyle.vbox(8)
	p.add_child(v)
	var kind := str(b.get("kind", "economy"))
	var h := GameUiStyle.hbox(8)
	var ic := TextureRect.new()
	ic.texture = UiIcons.icon("landmark_bonus_" + kind, 48)
	ic.custom_minimum_size = Vector2(32, 32)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(ic)
	h.add_child(GameUiStyle.label(tr(str(KIND_NAME.get(kind, kind))).to_upper(), "SectionTitle"))
	v.add_child(h)
	var name := GameUiStyle.label(tr(str(b.get("name", ""))), "Value")
	v.add_child(name)
	var text := GameUiStyle.label(tr(str(b.get("text", ""))), "Caption", true)
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(text)
	var id := str(b["id"])
	var label := tr("Choose")
	if cur == id:
		label = tr("Chosen")
	elif not cur.is_empty():
		label = tr("Change (%d faith)") % SimProgress.change_cost()
	var cmd := {"type": "choose_landmark_bonus", "town": t.id, "landmark": landmark, "bonus": id}
	var btn := GameUiStyle.button(label, "PrimaryButton", func() -> void:
		ui.submit(cmd, func(res: Dictionary) -> void:
			if bool(res.get("ok", false)):
				close()))
	var check := SimCommands.validate(ui.world(), ui.player_id(), cmd)
	btn.disabled = cur == id or not bool(check["ok"])
	if not bool(check["ok"]) and cur != id:
		btn.tooltip_text = tr(str(check.get("reason", "")))
	v.add_child(btn)
	return p
