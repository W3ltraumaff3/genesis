extends TestCase
## Typing into a text field (chat, names, addresses) must not move the map:
## the camera polls WASD/QE/zoom keys, so it has to skip them while a
## LineEdit or TextEdit has the focus.

const AREAS := ["view", "ui"]


func test_camera_keys_ignored_while_typing() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var rig := CameraRig.new()
	rig.edge_pan = false
	tree.root.add_child(rig)
	rig.bounds = Rect2(-1000, -1000, 2000, 2000)
	rig.target = Vector3(10, 0, 10)
	var field := LineEdit.new()
	tree.root.add_child(field)
	field.grab_focus()
	assert_true(rig.typing(), "a focused line edit counts as typing")
	Input.action_press("cam_forward")
	Input.action_press("cam_rotate_left")
	var t0 := rig.target
	var yaw0 := rig.yaw
	rig._handle_keys(0.1)
	assert_eq(rig.target, t0, "W does not pan while typing")
	assert_eq(rig.yaw, yaw0, "Q does not rotate while typing")
	field.release_focus()
	assert_false(rig.typing(), "no focus, no typing")
	rig._handle_keys(0.1)
	assert_true(rig.target.distance_to(t0) > 0.001, "W pans again after typing")
	assert_true(absf(rig.yaw - yaw0) > 0.0001, "Q rotates again after typing")
	Input.action_release("cam_forward")
	Input.action_release("cam_rotate_left")
	field.free()
	rig.free()
