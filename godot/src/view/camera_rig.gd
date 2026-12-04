class_name CameraRig
extends Node3D
## RTS orbit camera: WASD/arrows and screen-edge pan, smooth wheel zoom,
## middle-drag or Q/E rotation, pitch that flattens as you zoom in, terrain
## following and depth of field at close zoom (tilt-shift feel).

const ACTIONS := {
	"cam_forward": [KEY_W, KEY_UP],
	"cam_back": [KEY_S, KEY_DOWN],
	"cam_left": [KEY_A, KEY_LEFT],
	"cam_right": [KEY_D, KEY_RIGHT],
	"cam_rotate_left": [KEY_Q],
	"cam_rotate_right": [KEY_E],
	"cam_zoom_in": [KEY_EQUAL, KEY_KP_ADD],
	"cam_zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
}

@export var min_distance := 7.0
@export var max_distance := 260.0
@export var pan_speed := 1.1          ## fraction of distance per second
@export var edge_pan := true
@export var dof_enabled := true

var camera: Camera3D
var attributes: CameraAttributesPractical
var terrain: ValleyTerrain
var bounds := Rect2(0, 0, 384, 384)
## Desired state (smoothed towards).
var target := Vector3(190, 12, 200)
var yaw := 0.0                ## radians; 0 looks north (-Z)
var distance := 90.0
var pitch_offset := 0.0       ## user tilt on top of the zoom-driven pitch
## Smoothed state.
var _target := Vector3.ZERO
var _yaw := 0.0
var _distance := 90.0
var _pitch_offset := 0.0
var _dragging := false
var input_enabled := true
## Person to follow (0 = none); `person_position` returns their interpolated
## world position (set by the valley). Manual panning stops following.
var follow_id := 0
var person_position: Callable


static func register_actions() -> void:
	for a in ACTIONS:
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a)
		for k in ACTIONS[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
	if not InputMap.has_action("cam_drag_rotate"):
		InputMap.add_action("cam_drag_rotate")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_MIDDLE
		InputMap.action_add_event("cam_drag_rotate", mb)


func _ready() -> void:
	add_to_group("camera_rig")
	register_actions()
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 42.0
	camera.near = 0.25
	camera.far = 4000.0
	attributes = CameraAttributesPractical.new()
	attributes.dof_blur_amount = 0.06
	camera.attributes = attributes
	add_child(camera)
	camera.make_current()
	snap()


## Jump to the desired state without smoothing.
func snap() -> void:
	_target = target
	_yaw = yaw
	_distance = distance
	_pitch_offset = pitch_offset
	_apply()


func set_view(t: Vector3, y: float, d: float, tilt := 0.0) -> void:
	target = t
	yaw = y
	distance = d
	pitch_offset = tilt


## Looks at a world position. `zoom` > 0 also sets the camera distance.
func focus_on(pos: Vector3, zoom := -1.0) -> void:
	target = pos
	if zoom > 0.0:
		distance = clampf(zoom, min_distance, max_distance)


## Follows a villager (0 stops).
func follow(person_id: int) -> void:
	follow_id = person_id


func pitch_for(d: float) -> float:
	var t := clampf(inverse_lerp(min_distance, max_distance, d), 0.0, 1.0)
	return deg_to_rad(lerpf(16.0, 54.0, pow(t, 0.7))) + _pitch_offset


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(min_distance, distance * 0.86)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(max_distance, distance / 0.86)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * 0.006
		pitch_offset = clampf(pitch_offset + mm.relative.y * 0.003, deg_to_rad(-10.0), deg_to_rad(25.0))


func _process(delta: float) -> void:
	if input_enabled:
		_handle_keys(delta)
	if follow_id != 0 and person_position.is_valid():
		var p: Variant = person_position.call(follow_id)
		if p is Vector3 and p != Vector3.INF:
			target = p
		else:
			follow_id = 0
	var k := 1.0 - exp(-delta * 8.0)
	_target = _target.lerp(target, k)
	_yaw = lerp_angle(_yaw, yaw, k)
	_distance = lerpf(_distance, distance, 1.0 - exp(-delta * 7.0))
	_pitch_offset = lerpf(_pitch_offset, pitch_offset, k)
	_apply()


## True while the player types into a text field (chat, names, addresses):
## polled camera keys must not move the map then.
func typing() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var f := vp.gui_get_focus_owner()
	if f is LineEdit:
		return (f as LineEdit).editable and f.is_visible_in_tree()
	if f is TextEdit:
		return (f as TextEdit).editable and f.is_visible_in_tree()
	return false


func _handle_keys(delta: float) -> void:
	var move := Vector2.ZERO
	var keys := not typing()
	if keys:
		move.y -= Input.get_action_strength("cam_forward")
		move.y += Input.get_action_strength("cam_back")
		move.x -= Input.get_action_strength("cam_left")
		move.x += Input.get_action_strength("cam_right")
	if edge_pan and DisplayServer.window_is_focused():
		var vp := get_viewport()
		var mp := vp.get_mouse_position()
		var size := vp.get_visible_rect().size
		var margin := 6.0
		if mp.x >= 0 and mp.y >= 0 and mp.x <= size.x and mp.y <= size.y:
			if mp.x < margin: move.x -= 1.0
			if mp.x > size.x - margin: move.x += 1.0
			if mp.y < margin: move.y -= 1.0
			if mp.y > size.y - margin: move.y += 1.0
	if move != Vector2.ZERO:
		follow_id = 0
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		var v := (right * move.x - fwd * move.y) * distance * pan_speed * delta
		target += v
	if keys and Input.is_action_pressed("cam_rotate_left"):
		yaw += 1.6 * delta
	if keys and Input.is_action_pressed("cam_rotate_right"):
		yaw -= 1.6 * delta
	if keys and Input.is_action_pressed("cam_zoom_in"):
		distance = maxf(min_distance, distance * (1.0 - 1.5 * delta))
	if keys and Input.is_action_pressed("cam_zoom_out"):
		distance = minf(max_distance, distance * (1.0 + 1.5 * delta))
	target.x = clampf(target.x, bounds.position.x, bounds.end.x)
	target.z = clampf(target.z, bounds.position.y, bounds.end.y)
	if terrain != null:
		target.y = lerpf(target.y, terrain.height_at(target.x, target.z), 1.0 - exp(-delta * 4.0))


func _apply() -> void:
	if camera == null:
		return
	var p := pitch_for(_distance)
	var dir := Vector3(sin(_yaw) * cos(p), sin(p), cos(_yaw) * cos(p))
	var pos := _target + dir * _distance
	if terrain != null:
		var ground := terrain.height_at(pos.x, pos.z)
		pos.y = maxf(pos.y, ground + 2.5)
	camera.global_transform = Transform3D(Basis.IDENTITY, pos).looking_at(_target, Vector3.UP)
	if attributes != null:
		var close := 1.0 - smoothstep(25.0, 90.0, _distance)
		attributes.dof_blur_far_enabled = dof_enabled
		attributes.dof_blur_far_distance = _distance * lerpf(1.9, 2.6, 1.0 - close)
		attributes.dof_blur_far_transition = _distance * 1.6
		attributes.dof_blur_near_enabled = dof_enabled and close > 0.05
		attributes.dof_blur_near_distance = _distance * 0.35
		attributes.dof_blur_near_transition = _distance * 0.25
		attributes.dof_blur_amount = lerpf(0.035, 0.09, close)
