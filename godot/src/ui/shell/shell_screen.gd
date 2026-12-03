class_name ShellScreen
extends Control
## Base of every shell screen and dialog (docs/specs/ui.md §2). Full-rect,
## themed, animated in and out. The app keeps screens on a stack; Esc /
## controller B calls `back()` on the top one.

signal closed

## The app (main.gd) when running inside it; null in tests.
var app: Node = null
var _closing := false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = GenesisTheme.get_theme()


func _ready() -> void:
	build()
	animate_in()
	focus_default.call_deferred()


## Subclasses build their controls here.
func build() -> void:
	pass


## Esc / controller B. Return true when handled (default: close).
func back() -> bool:
	close()
	return true


## Gives keyboard/controller focus to the most useful control.
func focus_default() -> void:
	pass


func animate_in() -> void:
	modulate.a = 0.0
	var t := create_tween()
	t.tween_property(self, "modulate:a", 1.0, UiTokens.MEDIUM)


func close() -> void:
	if _closing:
		return
	_closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()
	if not is_inside_tree():
		queue_free()
		return
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, UiTokens.FAST)
	t.tween_callback(queue_free)


func is_closing() -> bool:
	return _closing


## Helper: forwards to the app if present.
func app_call(method: String, args: Array = []) -> Variant:
	if app != null and app.has_method(method):
		return app.callv(method, args)
	return null
