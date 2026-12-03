class_name ToastStack
extends Control
## Short notices at the top of the screen ("Saved Willowmere", "Mara joined")
## and a persistent banner for connection trouble. Never blocks the mouse.
##   toast(text, kind)   kind: info, success, warning, error
##   show_banner(text) / hide_banner()

const KIND_COLORS := {"info": UiTokens.GOLD_BRIGHT, "success": UiTokens.LEAF_LIGHT, "warning": UiTokens.GOLD,
		"error": UiTokens.BERRY_LIGHT}
const MAX_TOASTS := 4
## Default top edge of the toast list; it moves below the title bar of an
## open dialog or HUD window it would cover (ToastAvoid.top).
const TOP := 96.0

var seconds := 3.6
var _list: VBoxContainer
var _banner: PanelContainer
var _banner_label: Label
var _banner_button: Button


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = GenesisTheme.get_theme()


func _ready() -> void:
	_list = UiKit.vbox(UiTokens.SPACE_S)
	_list.anchor_left = 0.5
	_list.anchor_right = 0.5
	_list.offset_left = -360
	_list.offset_right = 360
	_list.offset_top = TOP
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(_list)
	_banner = PanelContainer.new()
	_banner.theme_type_variation = "BannerPanel"
	_banner.anchor_left = 0.5
	_banner.anchor_right = 0.5
	_banner.offset_left = -380
	_banner.offset_right = 380
	_banner.offset_top = 24
	var h := UiKit.hbox(UiTokens.SPACE_L)
	_banner_label = UiKit.label("", "LabelOnWood", true)
	_banner_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(_banner_label)
	_banner_button = UiKit.button("", "SecondaryButton")
	_banner_button.visible = false
	h.add_child(_banner_button)
	_banner.add_child(h)
	_banner.visible = false
	add_child(_banner)


func _process(_delta: float) -> void:
	if _list == null or _list.get_child_count() == 0:
		return
	var top := ToastAvoid.top(_list, TOP)
	if absf(_list.offset_top - top) > 0.5:
		_list.offset_top = top


func toast(text: String, kind: String = "info") -> PanelContainer:
	if _list == null:
		return null
	while _list.get_child_count() >= MAX_TOASTS:
		var old := _list.get_child(0)
		_list.remove_child(old)
		old.queue_free()
	var p := PanelContainer.new()
	p.theme_type_variation = "ToastPanel"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var h := UiKit.hbox(UiTokens.SPACE_M)
	var mark := ColorRect.new()
	mark.color = KIND_COLORS.get(kind, UiTokens.GOLD_BRIGHT)
	mark.custom_minimum_size = Vector2(4, 22)
	h.add_child(mark)
	var l := UiKit.label(text, "LabelOnWood")
	h.add_child(l)
	p.add_child(h)
	_list.add_child(p)
	_list.offset_top = ToastAvoid.top(_list, TOP)
	p.modulate.a = 0.0
	var t := p.create_tween()
	t.tween_property(p, "modulate:a", 1.0, UiTokens.MEDIUM)
	t.tween_interval(seconds)
	t.tween_property(p, "modulate:a", 0.0, UiTokens.SLOW)
	t.tween_callback(p.queue_free)
	return p


func toast_count() -> int:
	return _list.get_child_count() if _list != null else 0


func show_banner(text: String, button_text: String = "", on_button: Callable = Callable()) -> void:
	_banner_label.text = text
	_banner_button.visible = button_text != ""
	_banner_button.text = button_text
	_banner.mouse_filter = Control.MOUSE_FILTER_STOP if button_text != "" else Control.MOUSE_FILTER_IGNORE
	for c in _banner_button.pressed.get_connections():
		_banner_button.pressed.disconnect(c["callable"])
	if on_button.is_valid():
		_banner_button.pressed.connect(on_button)
	if not _banner.visible:
		_banner.visible = true
		_banner.modulate.a = 0.0
		_banner.create_tween().tween_property(_banner, "modulate:a", 1.0, UiTokens.MEDIUM)


func hide_banner() -> void:
	if _banner != null:
		_banner.visible = false


func banner_visible() -> bool:
	return _banner != null and _banner.visible


func banner_text() -> String:
	return _banner_label.text if _banner_label != null else ""
