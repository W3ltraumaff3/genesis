class_name ValleyPeople
extends Node3D
## Villagers: one small rig of shared low-poly parts per person (tinted per
## instance), placed by interpolating prev_pos -> pos and animated
## procedurally from the `anim` hint (walk, carry, work_hoe, work_axe,
## work_pick, build, sit, sleep, pray, talk, eat, play, idle, dead).

const FAR := 150.0
## Villagers are drawn slightly larger than life so they read from the strategy camera.
const READABILITY := 1.15
const HIDE := 280.0

var world: World
var terrain: ValleyTerrain
var buildings: ValleyBuildings
## Audio autoload (optional): work hits play near the camera.
var audio: Node
const SOUND_RANGE := 40.0
var _rigs: Dictionary = {}   ## id -> Dictionary
## Floating alert icons (hungry, sick, homeless) above villagers.
var show_alerts := true
## Face details are dropped beyond this distance (head LOD).
const FACE_LOD := 45.0
var _holders: Dictionary = {}   ## parent id -> baby id carried this frame
var _alert_timer := 0.0
var _icons: Dictionary = {}     ## icon name -> Texture2D
var _time := 0.0
var _frame := 0


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t


func _part(parent: Node3D, mesh_name: String, color: Color, pos := Vector3.ZERO, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = PersonKit.mesh(mesh_name)
	mi.position = pos
	mi.set_instance_shader_parameter("tint", color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(mi)
	return mi


func _make_rig(p: Person) -> Dictionary:
	var a := PersonKit.appearance(p)
	var root := Node3D.new()
	root.name = "P%d" % p.id
	add_child(root)
	var s: float = float(a["scale"]) * READABILITY
	var wd: float = a["width"]
	var figure := Node3D.new()
	figure.scale = Vector3(s * wd, s, s * wd)
	root.add_child(figure)
	var body := Node3D.new()
	body.position = Vector3(0, 0.9, 0)
	figure.add_child(body)
	var top: Color = a["top"]
	var skin: Color = a["skin"]
	var bottom: Color = a["bottom"]
	_part(body, "torso", top, Vector3(0, 0.05, 0))
	_part(body, a["lower"], bottom if a["lower"] == "hem" else (top if a["lower"] == "robe" else bottom), Vector3(0, 0.05, 0))
	if a["apron"] != null:
		_part(body, "apron", a["apron"], Vector3(0, 0.05, 0), false)
	var head := Node3D.new()
	head.position = Vector3(0, 0.66, 0)
	var hs: float = a["head_scale"]
	head.scale = Vector3(hs, hs, hs)
	body.add_child(head)
	var head_mi := _part(head, "head", skin)
	if a["hair"] != "":
		_part(head, a["hair"], a["hair_color"], Vector3.ZERO, false)
	if a["beard"]:
		_part(head, "beard", (a["hair_color"] as Color).darkened(0.1), Vector3.ZERO, false)
	if a["hat"] != "":
		_part(head, a["hat"], a["hat_color"])
	var arms: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.205, 0.6, 0)
		body.add_child(arm)
		_part(arm, "arm", top.darkened(0.05))
		_part(arm, "hand", skin, Vector3(0, -0.62, 0), false)
		arms.append(arm)
	var legs: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.085, 0.86, 0)
		figure.add_child(leg)
		_part(leg, "leg", bottom.darkened(0.15))
		legs.append(leg)
	var tool := MeshInstance3D.new()
	tool.material_override = null
	tool.set_instance_shader_parameter("tint", Color.WHITE)
	tool.visible = false
	arms[1].add_child(tool)
	tool.position = Vector3(0, -0.62, 0.02)
	var carried := MeshInstance3D.new()
	carried.mesh = PersonKit.mesh("tool_crate")
	carried.set_instance_shader_parameter("tint", Color.WHITE)
	carried.position = Vector3(0, 0.35, 0.32)
	carried.visible = false
	body.add_child(carried)
	var baby := MeshInstance3D.new()
	baby.mesh = PersonKit.mesh("baby_bundle")
	baby.set_instance_shader_parameter("tint", Color.WHITE)
	baby.position = Vector3(-0.05, 0.38, 0.2)
	baby.rotation = Vector3(0, 0.9, 0)
	baby.visible = false
	body.add_child(baby)
	var alert := Sprite3D.new()
	alert.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	alert.no_depth_test = true
	alert.fixed_size = true
	alert.pixel_size = 0.00012
	alert.position = Vector3(0, 2.6, 0)
	alert.visible = false
	alert.render_priority = 10
	root.add_child(alert)
	var rng := RandomNumberGenerator.new()
	rng.seed = p.appearance_seed
	return {
		"root": root, "figure": figure, "body": body, "head": head, "arm_l": arms[0], "arm_r": arms[1],
		"leg_l": legs[0], "leg_r": legs[1], "tool": tool, "carried": carried, "tool_name": "",
		"phase": rng.randf() * TAU, "yaw": PI * 0.5 - p.facing, "last": Vector3.INF, "speed": 0.0,
		"cycle": 0.0, "scale": s, "head_mi": head_mi, "far": false, "baby": baby, "alert": alert,
		"cane": bool(a.get("cane", false)), "carry_mesh": "tool_crate", "hl": 0.0,
	}


func update(alpha: float, delta: float, cam: Vector3) -> void:
	if world == null:
		return
	_time += delta
	_frame += 1
	_find_holders()
	_alert_timer -= delta
	var alerts_now := _alert_timer <= 0.0
	if alerts_now:
		_alert_timer = 1.0
	for id in world.people:
		var p: Person = world.people[id]
		if not _rigs.has(id):
			_rigs[id] = _make_rig(p)
		_update_one(p, _rigs[id], alpha, delta, cam)
		if alerts_now:
			_update_alert(p, _rigs[id])
	if _rigs.size() != world.people.size():
		for id in _rigs.keys():
			if not world.people.has(id):
				(_rigs[id]["root"] as Node3D).queue_free()
				_rigs.erase(id)


func _set_tool(r: Dictionary, name: String) -> void:
	if r["tool_name"] == name:
		return
	r["tool_name"] = name
	var t: MeshInstance3D = r["tool"]
	if name == "":
		t.visible = false
	else:
		t.mesh = PersonKit.mesh(name)
		t.visible = true


func _update_one(p: Person, r: Dictionary, alpha: float, delta: float, cam: Vector3) -> void:
	var root: Node3D = r["root"]
	var pos2 := p.prev_pos.lerp(p.pos, alpha)
	var wx := pos2.x * World.TILE_SIZE + 1.0
	var wz := pos2.y * World.TILE_SIZE + 1.0
	var gy := terrain.height_at(wx, wz)
	if buildings != null:
		gy = buildings.walk_height(wx, wz, gy)
	var wp := Vector3(wx, gy, wz)
	var dist := wp.distance_to(cam)
	var inside: Variant = p.get("inside")
	var hidden := (not p.alive and p.anim != "dead") or (p.anim == "sleep" and p.stage != Person.Stage.BABY)
	hidden = hidden or (inside is int and int(inside) != 0)
	hidden = hidden or (p.stage == Person.Stage.BABY and _holders.values().has(p.id))
	root.visible = not hidden and dist < HIDE
	if not root.visible:
		r["last"] = wp
		return
	var last: Vector3 = r["last"]
	var moved := 0.0 if last == Vector3.INF else Vector2(wp.x - last.x, wp.z - last.z).length()
	r["last"] = wp
	var spd := moved / maxf(delta, 1e-4)
	r["speed"] = lerpf(float(r["speed"]), minf(spd, 6.0), 1.0 - exp(-delta * 6.0))
	root.position = wp
	var target := PI * 0.5 - p.facing
	if moved > 0.002:
		target = atan2(wp.x - last.x, wp.z - last.z)
	r["yaw"] = lerp_angle(float(r["yaw"]), target, 1.0 - exp(-delta * 10.0))
	root.rotation.y = r["yaw"]
	var far := dist > FACE_LOD
	if far != bool(r["far"]):
		r["far"] = far
		(r["head_mi"] as MeshInstance3D).mesh = PersonKit.mesh("head_far" if far else "head")
	if dist > FAR and (_frame + p.id) % 4 != 0:
		return
	_animate(p, r, delta)
	if audio != null and dist < SOUND_RANGE:
		_work_sound(p, r, wp)


func _animate(p: Person, r: Dictionary, delta: float) -> void:
	var t := _time + float(r["phase"])
	var body: Node3D = r["body"]
	var head: Node3D = r["head"]
	var al: Node3D = r["arm_l"]
	var ar: Node3D = r["arm_r"]
	var ll: Node3D = r["leg_l"]
	var lr: Node3D = r["leg_r"]
	var figure: Node3D = r["figure"]
	var carried: MeshInstance3D = r["carried"]
	# Reset pose.
	figure.rotation = Vector3.ZERO
	figure.position = Vector3.ZERO
	body.position = Vector3(0, 0.9, 0)
	body.rotation = Vector3.ZERO
	head.rotation = Vector3.ZERO
	al.rotation = Vector3(0, 0, -0.08)
	ar.rotation = Vector3(0, 0, 0.08)
	ll.rotation = Vector3.ZERO
	lr.rotation = Vector3.ZERO
	carried.visible = false
	var anim := p.anim
	var cg: Variant = p.get("carry_good")
	if anim == "walk" and cg is String and str(cg) != "":
		anim = "carry"
	var speed: float = r["speed"]
	var moving := speed > 0.15
	if (anim == "walk" or anim == "carry" or anim == "play") and not moving:
		anim = "idle" if anim != "carry" else "carry_idle"
	var tool := ""
	match anim:
		"walk", "play", "carry":
			var stride := 0.75 * float(r["scale"])
			var run := anim == "play"
			r["cycle"] = float(r["cycle"]) + delta * speed / maxf(stride, 0.2) * (0.5 if not run else 0.6)
			var s := sin(float(r["cycle"]) * TAU)
			var amp := 0.85 if run else 0.55
			ll.rotation.x = s * amp
			lr.rotation.x = -s * amp
			body.position.y = 0.9 + absf(cos(float(r["cycle"]) * TAU)) * (0.07 if run else 0.035)
			body.rotation.x = 0.06 if not run else 0.18
			if anim == "carry":
				al.rotation = Vector3(-1.15, 0, 0.25)
				ar.rotation = Vector3(-1.15, 0, -0.25)
				carried.visible = true
				body.rotation.x = -0.04
			else:
				al.rotation.x = -s * amp * 0.8
				ar.rotation.x = s * amp * 0.8
				if p.profession == "baker" or p.profession == "merchant":
					tool = "tool_basket"
					ar.rotation = Vector3(-0.25, 0, 0.12)
			head.rotation.y = sin(t * 0.4) * 0.15
		"carry_idle":
			al.rotation = Vector3(-1.15, 0, 0.25)
			ar.rotation = Vector3(-1.15, 0, -0.25)
			carried.visible = true
		"work_hoe":
			tool = "tool_hoe"
			var k := sin(t * 2.6)
			body.rotation.x = 0.35 + 0.15 * k
			al.rotation = Vector3(-0.9 - 0.45 * k, 0, 0.35)
			ar.rotation = Vector3(-0.7 - 0.55 * k, 0, -0.2)
			ll.rotation = Vector3(-0.25, 0, -0.08)
			lr.rotation = Vector3(0.25, 0, 0.08)
			head.rotation.x = 0.2
		"work_axe", "work_pick":
			tool = "tool_axe" if anim == "work_axe" else "tool_pick"
			var ph := fmod(t * 0.8, 1.0)
			var swing := smoothstep(0.0, 0.6, ph) if ph < 0.6 else 1.0 - smoothstep(0.6, 0.75, ph)
			ar.rotation = Vector3(-0.4 - 2.4 * swing, 0, -0.1)
			al.rotation = Vector3(-0.4 - 2.2 * swing, 0, 0.35)
			body.rotation.x = 0.35 - 0.45 * swing
			ll.rotation = Vector3(-0.3, 0, -0.1)
			lr.rotation = Vector3(0.2, 0, 0.1)
		"build":
			tool = "tool_hammer"
			var hk := absf(sin(t * 4.5))
			ar.rotation = Vector3(-1.0 - 0.9 * hk, 0, -0.1)
			al.rotation = Vector3(-0.9, 0, 0.3)
			body.rotation.x = 0.22
		"sit":
			body.position.y = 0.5
			ll.position.y = 0.48
			lr.position.y = 0.48
			ll.rotation.x = -1.35
			lr.rotation.x = -1.3
			al.rotation = Vector3(-0.5, 0, -0.1)
			ar.rotation = Vector3(-0.5, 0, 0.1)
			head.rotation.y = sin(t * 0.3) * 0.4
			body.rotation.x = -0.05
		"sleep", "dead":
			figure.rotation = Vector3(-PI * 0.5, 0, 0)
			figure.position = Vector3(0, 0.15, -0.9)
		"pray":
			body.position.y = 0.48
			ll.position.y = 0.5
			lr.position.y = 0.5
			ll.rotation.x = 1.45
			lr.rotation.x = 1.45
			al.rotation = Vector3(-0.85 - 0.08 * sin(t), 0, -0.35)
			ar.rotation = Vector3(-0.85 - 0.08 * sin(t), 0, 0.35)
			head.rotation.x = 0.35
		"talk":
			ar.rotation = Vector3(-0.5 - 0.35 * sin(t * 2.3), 0, -0.25 - 0.2 * sin(t * 1.7))
			head.rotation = Vector3(0.08 * sin(t * 3.0), 0.25 * sin(t * 0.7), 0)
			body.rotation.z = 0.03 * sin(t * 0.9)
		"eat":
			var e := maxf(sin(t * 1.2), 0.0)
			ar.rotation = Vector3(-0.3 - 1.9 * e, 0, -0.35 * e)
			head.rotation.x = -0.1 * e
		_:
			body.rotation.z = sin(t * 0.6) * 0.03
			al.rotation.x = sin(t * 0.8) * 0.05
			ar.rotation.x = -sin(t * 0.8) * 0.05
			head.rotation.y = sin(t * 0.25) * 0.35
	if p.stage == Person.Stage.ELDER and anim != "sleep" and anim != "dead":
		body.rotation.x += 0.15
		if tool == "" and bool(r["cane"]) and not carried.visible:
			tool = "tool_cane"
			ar.rotation = Vector3(-0.35 + 0.1 * sin(float(r["cycle"]) * TAU), 0, 0.15)
	if carried.visible:
		var cm := _carry_mesh(p)
		if cm != str(r["carry_mesh"]):
			r["carry_mesh"] = cm
			carried.mesh = PersonKit.mesh(cm)
		if cm == "carry_logs":
			# Logs ride on the right shoulder.
			carried.position = Vector3(0.16, 0.66, 0.05)
			carried.rotation = Vector3(0, 0.25, 0)
			al.rotation = Vector3(-0.2, 0, 0.1)
			ar.rotation = Vector3(-2.6, 0, -0.25)
		else:
			carried.position = Vector3(0, 0.35, 0.32)
			carried.rotation = Vector3.ZERO
	# A parent carrying their baby on the left arm.
	var holds := _holders.has(p.id)
	(r["baby"] as MeshInstance3D).visible = holds
	if holds:
		al.rotation = Vector3(-1.1, 0, 0.55)
	_set_tool(r, tool)


## Plays one hit per work cycle (matches the procedural swing rates).
const WORK_SOUNDS := {"work_axe": ["axe_chop", 0.8], "work_pick": ["pickaxe", 0.8], "work_hoe": ["hoe", 0.4138], "build": ["hammer", 1.4324]}


func _work_sound(p: Person, r: Dictionary, wp: Vector3) -> void:
	if not WORK_SOUNDS.has(p.anim) or not audio.has_method("play_sfx"):
		return
	var spec: Array = WORK_SOUNDS[p.anim]
	var cycle := floori((_time + float(r["phase"])) * float(spec[1]) + 0.35)
	if int(r.get("hit", -1)) != cycle:
		if int(r.get("hit", -1)) >= 0:
			audio.call("play_sfx", spec[0], wp)
		r["hit"] = cycle



static func _carry_mesh(p: Person) -> String:
	var g: Variant = p.get("carry_good")
	match str(g) if g != null else "":
		"wood":
			return "carry_logs"
		"stone":
			return "carry_stone"
		"food", "grain", "flour", "bread":
			return "carry_sack"
		"tools":
			return "tool_crate"
	return "tool_crate"


## Babies ride in the arms of a parent standing next to them.
func _find_holders() -> void:
	_holders.clear()
	for id in world.people:
		var b: Person = world.people[id]
		if b.stage != Person.Stage.BABY or not b.alive:
			continue
		for pid in b.parent_ids:
			var par: Person = world.people.get(pid)
			if par == null or not par.alive or par.stage < Person.Stage.TEEN or _holders.has(pid):
				continue
			var pin: Variant = par.get("inside")
			if pin is int and int(pin) != 0:
				continue
			if par.pos.distance_to(b.pos) < 1.6 and par.anim != "sleep":
				_holders[pid] = b.id
				break


## Hover / selection glow on a villager (0 off .. 1 full).
func set_highlight(id: int, v: float) -> void:
	var r: Variant = _rigs.get(id)
	if r == null:
		return
	r["hl"] = v
	_apply_highlight(r["root"], v)


func _apply_highlight(n: Node, v: float) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).set_instance_shader_parameter("highlight", v)
	for c in n.get_children():
		_apply_highlight(c, v)


# --- alert icons ------------------------------------------------------------------

func _icon(name: String) -> Texture2D:
	if _icons.has(name):
		return _icons[name]
	var path := "res://assets/icons/%s.png" % name
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	if tex == null:
		# Fallback: a coloured disc.
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		var col := {"food": Color(0.95, 0.6, 0.2), "healer": Color(0.9, 0.2, 0.2), "cottage": Color(0.3, 0.55, 0.9)}.get(name, Color.WHITE) as Color
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length()
				img.set_pixel(x, y, Color(col, clampf(30.0 - d, 0.0, 1.0)))
		tex = ImageTexture.create_from_image(img)
	_icons[name] = tex
	return tex


## Most urgent alert for a villager: sick, hungry, homeless.
func alert_for(p: Person) -> String:
	if not p.alive or p.stage == Person.Stage.BABY:
		return ""
	if float(p.needs.get("health", 100.0)) < 35.0:
		return "healer"
	if float(p.needs.get("hunger", 100.0)) < 20.0:
		return "food"
	var hh: Household = world.households.get(p.household_id)
	if p.stage >= Person.Stage.ADULT and (hh == null or hh.home_id == 0):
		return "cottage"
	return ""


func _update_alert(p: Person, r: Dictionary) -> void:
	var spr: Sprite3D = r["alert"]
	var a := alert_for(p) if show_alerts else ""
	spr.visible = a != ""
	if a != "":
		var tex := _icon(a)
		spr.texture = tex
		spr.pixel_size = 0.032 / float(maxi(tex.get_height(), 1))
		spr.modulate = Color(1, 1, 1, 0.92)
