class_name CharacterLibrary
extends RefCounted
## Source of villager characters (meshes, skeleton, animations, appearance
## slots) behind one interface, so ValleyPeople does not care whether the
## villagers come from our Blender kit (KitCharacterLibrary, always available)
## or from a purchased rigged pack (PackCharacterLibrary, configured by a JSON
## file under the gitignored res://assets/licensed/).
##
## active() picks the pack when its config loads, else the kit.

const LICENSED_CONFIG := "res://assets/licensed/characters/pack.json"
## Purchased bodies converted by tools/blender/build_licensed_villagers.py (gitignored).
const LICENSED_KIT := "res://assets/licensed/characters/"

static var _active: CharacterLibrary


static func active() -> CharacterLibrary:
	if _active == null:
		if FileAccess.file_exists(LICENSED_CONFIG):
			var pack := PackCharacterLibrary.from_file(LICENSED_CONFIG)
			if pack != null and pack.is_ready():
				_active = pack
		if _active == null and FileAccess.file_exists(LICENSED_KIT + "villager_rig.json"):
			var lic := KitCharacterLibrary.new(LICENSED_KIT)
			if lic.is_ready():
				_active = lic
		if _active == null:
			_active = KitCharacterLibrary.new()
	return _active


## Overrides the active library (tests, settings); null resets to auto.
static func set_active(lib: CharacterLibrary) -> void:
	_active = lib


func id() -> String:
	return "none"


func is_ready() -> bool:
	return false


## Builds a rig for a look (VillagerLook.make()).
func create(_look: Dictionary) -> CharacterRig:
	return null


## False when create(look) first has to derive meshes (era cuts: several ms),
## so callers can spread that work over frames.
func is_cheap(_look: Dictionary) -> bool:
	return true


## Asset animation name for a canonical clip ("" if missing).
func anim_name(_rig: CharacterRig, _clip: String) -> String:
	return ""


func has_clip(rig: CharacterRig, clip: String) -> bool:
	var a := anim_name(rig, clip)
	return a != "" and rig.player.has_animation(a)


## slot "hand" (VillagerAnimMap.HAND_PROPS) or "carry" (CARRY_PROPS); "" removes.
func set_prop(_rig: CharacterRig, _slot: String, _prop: String) -> void:
	pass


## 0 near .. 2 far.
func apply_lod(_rig: CharacterRig, _level: int) -> void:
	pass


func apply_eyes(_rig: CharacterRig, _closed: bool) -> void:
	pass


## Facial expression weights (expr_smile, expr_sad, expr_open, expr_angry); no-op without face shapes.
func apply_expression(_rig: CharacterRig, _weights: Dictionary) -> void:
	pass


## Hover/selection glow 0..1 on every mesh of the rig.
func apply_highlight(rig: CharacterRig, v: float) -> void:
	_set_param(rig, "highlight", v)


static func _set_param(n: Node, param: StringName, v: Variant) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).set_instance_shader_parameter(param, v)
	for c in n.get_children():
		_set_param(c, param, v)


## Copies an animation for one skeleton: retargets track paths to
## `skel_path:bone`, keeps rotations, keeps positions only for `keep_pos`
## (scaled by `pos_scale`), drops scale tracks, and applies `bend`
## (bone -> extra rotation in the parent's frame, pre-multiplied).
static func retarget(src: Animation, skel_path: String, bone_map: Dictionary, keep_pos: Array, pos_scale: float,
		bend: Dictionary = {}, pos_offset := Vector3.ZERO) -> Animation:
	var a := src.duplicate(true) as Animation
	for i in range(a.get_track_count() - 1, -1, -1):
		var path := a.track_get_path(i)
		var bone := str(path.get_concatenated_subnames())
		if bone_map.has(bone):
			bone = str(bone_map[bone])
		var t := a.track_get_type(i)
		if t == Animation.TYPE_SCALE_3D or bone == "":
			a.remove_track(i)
			continue
		if t == Animation.TYPE_POSITION_3D and not keep_pos.has(bone):
			a.remove_track(i)
			continue
		a.track_set_path(i, NodePath("%s:%s" % [skel_path, bone]))
		if t == Animation.TYPE_POSITION_3D and (pos_scale != 1.0 or pos_offset != Vector3.ZERO):
			for k in a.track_get_key_count(i):
				a.track_set_key_value(i, k, (a.track_get_key_value(i, k) as Vector3) * pos_scale + pos_offset)
		elif t == Animation.TYPE_ROTATION_3D and bend.has(bone):
			var q: Quaternion = bend[bone]
			for k in a.track_get_key_count(i):
				a.track_set_key_value(i, k, q * (a.track_get_key_value(i, k) as Quaternion))
	return a


static func find_node_of(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var r := find_node_of(c, cls)
		if r != null:
			return r
	return null
