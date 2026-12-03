class_name PackCharacterLibrary
extends CharacterLibrary
## Villagers from a purchased rigged character pack, described by a JSON
## config (CharacterLibrary.LICENSED_CONFIG, under the gitignored
## res://assets/licensed/ so licensed files never reach the repository).
## Writing a config is all it takes to plug a pack in:
##
## {
##   "id": "goe",
##   "variants": {                      // VillagerLook variants; "use" reuses another entry
##     "adult_f": {"scene": "res://assets/licensed/characters/f.glb", "scale": 1.0},
##     "adult_m": {"scene": "res://assets/licensed/characters/m.glb"},
##     "child_f": {"use": "adult_f", "scale": 0.62, "head_scale": 1.25},
##     "elder_m": {"use": "adult_m", "blend_shapes": {"FaceOldFace": 1.0}}
##   },
##   "animations": {"source": "res://assets/licensed/characters/anims.glb",   // or "kit" or "" (model scene)
##                  "map": {"walk": "Walking", "idle": "Idle", ...}},          // canonical clip -> pack name
##   "bone_map": {"Hips": "pelvis", "RightHand": "hand_r", "Chest": "spine_03", "Head": "head"},
##   "position_bones": ["Hips"],       // canonical bones whose position tracks are kept
##   "slots": {"hair": {"long": "Hair01", "*": "Hair02"}, "beard": {"full": "Beard"}},  // node names shown per style
##   "hide": ["Hair01", "Hair02", "Hair03", "Beard"],                        // slot nodes hidden by default
##   "tint": {"skin": ["Body"], "hair_color": ["Hair01", "Hair02"], "top": ["Shirt"]},  // look colour -> nodes
##   "blend_shapes": {"random": {"Face": 0.35, "Body": 0.25}},               // prefix -> max random weight per seed
##   "props": "kit",                   // reuse the kit's hand tools and goods (attached to bones)
##   "prop_bones": {"hand": "RightHand", "carry": "Chest"},
##   "prop_fix": {"hand": [0, 0, 0, 0, 0, 0]}                                // euler degrees + offset per slot
## }

var config: Dictionary = {}
var _ok := false
var _scenes: Dictionary = {}     ## path -> PackedScene
var _lib: AnimationLibrary
var _map: Dictionary = {}        ## canonical clip -> animation name
var _kit: KitCharacterLibrary
var _tints: Dictionary = {}      ## "node:colour" -> Material


static func from_file(path: String) -> PackCharacterLibrary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		push_warning("character pack config unreadable: %s" % path)
		return null
	return PackCharacterLibrary.new(d)


func _init(cfg: Dictionary = {}) -> void:
	config = cfg
	_ok = _load()


func id() -> String:
	return str(config.get("id", "pack"))


func is_ready() -> bool:
	return _ok


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) if ResourceLoader.exists(path) else null
	return _scenes[path]


func _variant(v: String) -> Dictionary:
	var vars: Dictionary = config.get("variants", {})
	var d: Dictionary = vars.get(v, vars.get("adult_m", {}))
	var guard := 0
	while d.has("use") and guard < 4:
		var base: Dictionary = (vars.get(str(d["use"]), {}) as Dictionary).duplicate()
		for k in d:
			if k != "use":
				base[k] = d[k]
		d = base
		guard += 1
	return d


func _bone(canonical: String) -> String:
	return str((config.get("bone_map", {}) as Dictionary).get(canonical, canonical))


func _load() -> bool:
	var vars: Dictionary = config.get("variants", {})
	if vars.is_empty():
		return false
	for v in vars:
		var d := _variant(str(v))
		if not d.has("scene") or _scene(str(d["scene"])) == null:
			push_warning("character pack: scene missing for %s" % v)
			return false
	var an: Dictionary = config.get("animations", {})
	_map = an.get("map", {})
	var src := str(an.get("source", ""))
	if src == "kit":
		_kit = _kit_lib()
		if _kit == null:
			return false
		src = KitCharacterLibrary.DIR + "villager_anims.glb"
	if src == "":
		src = str(_variant("adult_m").get("scene", ""))
	var ps := _scene(src)
	if ps == null:
		return false
	var root := ps.instantiate()
	var ap := CharacterLibrary.find_node_of(root, "AnimationPlayer") as AnimationPlayer
	_lib = AnimationLibrary.new()
	if ap != null:
		var inv := {}
		var bm: Dictionary = config.get("bone_map", {})
		if str(an.get("source", "")) == "kit":
			inv = bm
		var keep: Array = []
		for b in config.get("position_bones", ["Hips"]):
			keep.append(_bone(str(b)))
		for n in ap.get_animation_list():
			var a := CharacterLibrary.retarget(ap.get_animation(n), "Skeleton", inv, keep, 1.0)
			a.loop_mode = Animation.LOOP_NONE if str(n) == str(_map.get("wave", "wave")) else Animation.LOOP_LINEAR
			_lib.add_animation(n, a)
	root.free()
	if _map.is_empty():
		for n in _lib.get_animation_list():
			_map[str(n)] = str(n)
	if str(config.get("props", "")) == "kit" and _kit == null:
		_kit = _kit_lib()
	return true


func _kit_lib() -> KitCharacterLibrary:
	var k := KitCharacterLibrary.new()
	return k if k.is_ready() else null


func anim_name(_rig: CharacterRig, clip: String) -> String:
	var n := str(_map.get(clip, ""))
	if n == "" or not _lib.has_animation(n):
		# Fallbacks keep the villager alive when a pack lacks a clip.
		for alt in [clip.get_slice("_", 0), "walk" if clip.ends_with("_walk") else "idle"]:
			n = str(_map.get(alt, ""))
			if n != "" and _lib.has_animation(n):
				return n
		return ""
	return n


func create(look: Dictionary) -> CharacterRig:
	if not _ok:
		return null
	var vd := _variant(str(look.get("variant", "adult_m")))
	var inst := _scene(str(vd["scene"])).instantiate() as Node3D
	var src_sk := CharacterLibrary.find_node_of(inst, "Skeleton3D") as Skeleton3D
	var old_ap := CharacterLibrary.find_node_of(inst, "AnimationPlayer")
	if old_ap != null:
		old_ap.get_parent().remove_child(old_ap)
		old_ap.free()
	var rig := CharacterRig.new()
	rig.library = self
	rig.look = look
	rig.name = "Villager"
	var model := Node3D.new()
	model.name = "Model"
	var s := float(look.get("scale", 1.0)) * float(vd.get("scale", 1.0))
	var w := float(look.get("width", 1.0))
	model.scale = Vector3(s * w, s, s * w)
	rig.add_child(model)
	rig.model = model
	model.add_child(inst)
	rig.skeleton = src_sk
	if src_sk != null:
		# The player addresses the skeleton as "Skeleton:<bone>" from the model root.
		var xf := Transform3D.IDENTITY
		var n: Node = src_sk
		while n != null and n != inst:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		_unown(inst)
		src_sk.get_parent().remove_child(src_sk)
		src_sk.name = "Skeleton"
		model.add_child(src_sk)
		src_sk.transform = xf
		_reparent_meshes(inst, src_sk)
		var hs := float(vd.get("head_scale", 1.0))
		var hb := src_sk.find_bone(_bone("Head"))
		if hs != 1.0 and hb >= 0:
			src_sk.set_bone_pose_scale(hb, Vector3.ONE * hs)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	model.add_child(player)
	player.root_node = NodePath("..")
	player.add_animation_library("", _lib)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig.player = player
	_apply_slots(rig, inst, look)
	_apply_tints(inst, look)
	_apply_blend_shapes(inst, look, vd)
	return rig


func _unown(n: Node) -> void:
	n.owner = null
	for c in n.get_children():
		_unown(c)


## Meshes skinned to the skeleton must stay its children (relative skeleton paths).
func _reparent_meshes(n: Node, sk: Skeleton3D) -> void:
	for c in n.get_children():
		_reparent_meshes(c, sk)
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if mi.skin != null or str(mi.skeleton) != "":
				var xf := mi.transform
				mi.get_parent().remove_child(mi)
				sk.add_child(mi)
				mi.transform = xf
				mi.skeleton = NodePath("..")


func _all_named(n: Node, out: Dictionary) -> void:
	out[str(n.name)] = n
	for c in n.get_children():
		_all_named(c, out)


func _apply_slots(rig: CharacterRig, inst: Node, look: Dictionary) -> void:
	var named := {}
	_all_named(rig.model, named)
	for h in config.get("hide", []):
		if named.has(str(h)) and named[str(h)] is Node3D:
			(named[str(h)] as Node3D).visible = false
	var slots: Dictionary = config.get("slots", {})
	for slot in slots:
		var styles: Dictionary = slots[slot]
		var style := str(look.get(slot, ""))
		if style == "":
			continue
		var node_name := str(styles.get(style, styles.get("*", "")))
		if named.has(node_name) and named[node_name] is Node3D:
			(named[node_name] as Node3D).visible = true
			rig.slots[slot] = named[node_name]
	for n in named.values():
		if n is MeshInstance3D and (n as MeshInstance3D).visible and not rig.slots.has("body"):
			rig.slots["body"] = n


func _apply_tints(inst: Node, look: Dictionary) -> void:
	var named := {}
	_all_named(inst.get_parent(), named)
	var tint: Dictionary = config.get("tint", {})
	for key in tint:
		var c: Variant = look.get(key)
		if not (c is Color):
			continue
		for nn in tint[key]:
			var mi: MeshInstance3D = named.get(str(nn)) as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			var k := "%s:%s" % [nn, (c as Color).to_html()]
			if not _tints.has(k):
				var base: Material = mi.get_active_material(0)
				var m: Material = base.duplicate() if base != null else StandardMaterial3D.new()
				if m is BaseMaterial3D:
					(m as BaseMaterial3D).albedo_color = c
				_tints[k] = m
			mi.material_override = _tints[k]


func _apply_blend_shapes(inst: Node, look: Dictionary, vd: Dictionary) -> void:
	var named := {}
	_all_named(inst.get_parent(), named)
	var fixed: Dictionary = vd.get("blend_shapes", {})
	var rnd: Dictionary = (config.get("blend_shapes", {}) as Dictionary).get("random", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = int(float(look.get("blink", 0.0)) * 1000003.0)
	for n in named.values():
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		var m := mi.mesh
		if not (m is ArrayMesh):
			continue
		for i in (m as ArrayMesh).get_blend_shape_count():
			var bs := str((m as ArrayMesh).get_blend_shape_name(i))
			var v := float(fixed.get(bs, 0.0))
			for prefix in rnd:
				if bs.begins_with(str(prefix)):
					v = maxf(v, rng.randf() * float(rnd[prefix]))
			if v != 0.0:
				mi.set_blend_shape_value(i, v)


func set_prop(rig: CharacterRig, slot: String, prop: String) -> void:
	var old: Node = rig.slots.get(slot)
	if old != null:
		old.queue_free()
		rig.slots.erase(slot)
	if prop == "" or _kit == null or rig.skeleton == null:
		return
	var key := "prop_" + prop
	if not _kit._parts.has(key):
		return
	var pd: Dictionary = _kit._parts[key]
	var skin: Skin = pd["skin"]
	var canonical := str((config.get("prop_bones", {}) as Dictionary).get(slot, "RightHand" if slot == "hand" else "Chest"))
	var kit_bone := "RightProp" if slot == "hand" else "Chest"
	var bind := Transform3D.IDENTITY
	for i in skin.get_bind_count():
		if str(skin.get_bind_name(i)) == kit_bone:
			bind = skin.get_bind_pose(i)
	var att := BoneAttachment3D.new()
	att.bone_name = _bone(canonical)
	rig.skeleton.add_child(att)
	var mi := MeshInstance3D.new()
	mi.mesh = pd["meshes"][0]
	mi.material_override = _kit.material()
	var fix: Array = (config.get("prop_fix", {}) as Dictionary).get(slot, [0, 0, 0, 0, 0, 0])
	var fx := Transform3D(Basis.from_euler(Vector3(deg_to_rad(float(fix[0])), deg_to_rad(float(fix[1])), deg_to_rad(float(fix[2])))),
		Vector3(float(fix[3]), float(fix[4]), float(fix[5])))
	mi.transform = fx * bind
	KitCharacterLibrary._palette_on(mi, rig.look)
	att.add_child(mi)
	rig.slots[slot] = att


func apply_lod(rig: CharacterRig, level: int) -> void:
	for slot in ["beard"]:
		var n: Node = rig.slots.get(slot)
		if n is Node3D:
			(n as Node3D).visible = level < 2


func apply_eyes(rig: CharacterRig, closed: bool) -> void:
	# Packs with blink shape keys (ARKit eyeBlink*, GoE AnimEyesClosed*) close the eyes.
	var named := {}
	_all_named(rig.model, named)
	for n in named.values():
		if n is MeshInstance3D and (n as MeshInstance3D).mesh is ArrayMesh:
			var mi := n as MeshInstance3D
			for nm in ["eyeBlinkLeft", "eyeBlinkRight", "AnimEyesClosedL", "AnimEyesClosedR"]:
				var i: int = (mi.mesh as ArrayMesh).find_blend_shape_by_name(nm)
				if i >= 0:
					mi.set_blend_shape_value(i, 1.0 if closed else 0.0)
