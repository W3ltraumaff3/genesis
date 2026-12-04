class_name ValleyPeople
extends Node3D
## Villagers: one rigged, animated character per person (CharacterRig from
## the active CharacterLibrary: our Blender kit, or a licensed pack), placed
## by interpolating prev_pos -> pos. SIM's `anim` hint is turned into a clip
## and props by VillagerAnimMap; the look comes from VillagerLook (matches
## the register portrait), dressed for the town's era (VillagerEra): when a
## town reaches a new era its people change clothes a few per frame.
##
## Performance: mesh LOD by distance, animation LOD (far rigs advance every
## few frames with the summed delta), off-screen rigs don't animate, hidden
## rigs cost nothing.

## Villagers are drawn slightly larger than life so they read from the strategy camera.
const READABILITY := 1.15
const HIDE := 280.0
## Mesh LOD switch distances (metres from the camera).
const LOD_NEAR := 32.0
const LOD_FAR := 75.0
## Animation update rate by distance: [max distance, update every n frames].
const ANIM_RATE := [[40.0, 1], [80.0, 2], [140.0, 3], [INF, 6]]
const SOUND_RANGE := 40.0
## New characters built per frame (the rest follow on the next frames).
const MAX_NEW_PER_FRAME := 3

var world: World
var terrain: ValleyTerrain
var buildings: ValleyBuildings
## Audio autoload (optional): work hits play near the camera.
var audio: Node
## Floating alert icons (hungry, sick, homeless) above villagers.
var show_alerts := true
var library: CharacterLibrary
var _rigs: Dictionary = {}   ## id -> Dictionary
var _holders: Dictionary = {}   ## parent id -> baby id carried this frame
var _held: Dictionary = {}      ## baby id -> true while carried
var _alerts_shown: Array = []   ## ids whose badge is visible
var _alert_timer := 0.0
var _icons: Dictionary = {}     ## icon name -> Texture2D
var _time := 0.0
var _frame := 0
## Counters of the last update (tests, benchmarks).
var stats := {"visible": 0, "animated": 0, "lod": [0, 0, 0]}
## Microseconds spent building new characters (benchmarks).
var make_usec := 0


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	VillagerEra.world = w
	if library == null:
		library = CharacterLibrary.active()


func _look_of(p: Person) -> Dictionary:
	var look := VillagerLook.of(p, VillagerEra.era_of(world, p))
	look["scale"] = float(look["scale"]) * READABILITY
	return look


func _make_rig(p: Person, look: Dictionary = {}) -> Dictionary:
	if look.is_empty():
		look = _look_of(p)
	var rig: CharacterRig = library.create(look) if library != null and library.is_ready() else null
	var root: Node3D = rig if rig != null else Node3D.new()
	root.name = "P%d" % p.id
	add_child(root)
	var alert := Sprite3D.new()
	alert.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	alert.no_depth_test = true
	alert.fixed_size = true
	alert.pixel_size = 0.00012
	alert.position = Vector3(0, 2.45 * float(look["scale"]) / READABILITY, 0)
	alert.visible = false
	alert.render_priority = 10
	alert.shaded = false
	alert.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	root.add_child(alert)
	return {
		"root": root, "rig": rig, "look": look, "alert": alert, "yaw": PI * 0.5 - p.facing,
		"last": Vector3.INF, "speed": 0.0, "hl": 0.0, "key": _look_key(p, world), "alert_y": alert.position.y,
	}


static func _look_key(p: Person, w: World) -> String:
	return "%d:%d:%s:%d:%s" % [p.stage, p.sex, p.profession, p.appearance_seed, VillagerEra.era_of(w, p)]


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
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	stats = {"visible": 0, "animated": 0, "lod": [0, 0, 0]}
	var made := 0
	# The first frame of a world builds everyone; later arrivals are spread,
	# and at most one of them may first derive era meshes (several ms).
	var max_new := MAX_NEW_PER_FRAME if not _rigs.is_empty() else 1 << 28
	var heavy := 0 if not _rigs.is_empty() else -(1 << 30)
	var tries := 0
	for id in world.people:
		var p: Person = world.people[id]
		# New people, or a grown-up / new job / new era (rebuild): a few per
		# frame, so a family of settlers or an era change ripples through town.
		var rebuild := _rigs.has(id) and str(_rigs[id]["key"]) != _look_key(p, world)
		if rebuild or not _rigs.has(id):
			var ok := made < max_new and tries < max_new * 4
			var look := {}
			if ok:
				tries += 1
				look = _look_of(p)
				if library != null and not library.is_cheap(look):
					ok = heavy < 1
					heavy += 1
			if ok:
				if rebuild:
					_drop(id)
				made += 1
				var t0 := Time.get_ticks_usec()
				_rigs[id] = _make_rig(p, look)
				make_usec += Time.get_ticks_usec() - t0
			elif not _rigs.has(id):
				continue
		_update_one(p, _rigs[id], alpha, delta, cam, camera)
	if alerts_now:
		_update_alerts()
	_bob_alerts()
	if _rigs.size() != world.people.size():
		for id in _rigs.keys():
			if not world.people.has(id):
				_drop(id)


func _drop(id: int) -> void:
	var root: Node3D = _rigs[id]["root"]
	remove_child(root)
	root.queue_free()
	_rigs.erase(id)


func _update_one(p: Person, r: Dictionary, alpha: float, delta: float, cam: Vector3, camera: Camera3D) -> void:
	var root: Node3D = r["root"]
	var pos2 := p.prev_pos.lerp(p.pos, alpha)
	var wx := pos2.x * World.TILE_SIZE + 1.0
	var wz := pos2.y * World.TILE_SIZE + 1.0
	var gy := terrain.height_at(wx, wz)
	if buildings != null:
		gy = buildings.walk_height(wx, wz, gy)
	var wp := Vector3(wx, gy, wz)
	var dist := wp.distance_to(cam)
	r["dist"] = dist
	var inside: Variant = p.get("inside")
	# Sleepers indoors are hidden with everyone inside; outdoor sleepers (camps) lie on the ground.
	var hidden := (not p.alive and p.anim != "dead") or (inside is int and int(inside) != 0)
	hidden = hidden or (p.stage == Person.Stage.BABY and _held.has(p.id))
	root.visible = not hidden and dist < HIDE
	var last: Vector3 = r["last"]
	r["last"] = wp
	if not root.visible:
		return
	stats["visible"] = int(stats["visible"]) + 1
	var moved := 0.0 if last == Vector3.INF else Vector2(wp.x - last.x, wp.z - last.z).length()
	var spd := moved / maxf(delta, 1e-4)
	r["speed"] = lerpf(float(r["speed"]), minf(spd, 8.0), 1.0 - exp(-delta * 6.0))
	root.position = wp
	var target := PI * 0.5 - p.facing
	if moved > 0.002:
		target = atan2(wp.x - last.x, wp.z - last.z)
	r["yaw"] = lerp_angle(float(r["yaw"]), target, 1.0 - exp(-delta * 10.0))
	root.rotation.y = r["yaw"]
	var rig: CharacterRig = r["rig"]
	if rig == null:
		return
	var lod := 0 if dist < LOD_NEAR else (1 if dist < LOD_FAR else 2)
	rig.set_lod(lod)
	(stats["lod"] as Array)[lod] = int((stats["lod"] as Array)[lod]) + 1
	_drive(p, r, rig)
	var on_screen := camera == null or camera.is_position_in_frustum(wp + Vector3(0, 0.9, 0))
	if not on_screen:
		return
	var every := 1
	for step in ANIM_RATE:
		if dist < float(step[0]):
			every = int(step[1])
			break
	# Spread far updates over frames.
	if every > 1 and (_frame + p.id) % every != 0:
		rig.tick(delta, 1000000)
		return
	rig.tick(delta, 1)
	stats["animated"] = int(stats["animated"]) + 1
	if dist < SOUND_RANGE:
		if audio == null and is_inside_tree():
			audio = get_node_or_null("/root/Audio")
		if audio != null:
			_work_sound(p, r, rig, wp)
			_footsteps(r, rig)


## Picks clip, playback speed and props from the SIM hint.
func _drive(p: Person, r: Dictionary, rig: CharacterRig) -> void:
	var speed: float = r["speed"]
	var moving := speed > 0.15
	var cg: Variant = p.get("carry_good")
	var good := str(cg) if cg is String else ""
	var holds := _holders.has(p.id)
	var look: Dictionary = r["look"]
	var m := VillagerAnimMap.resolve(p.anim, p.stage, p.profession, moving, speed, good, holds,
		bool(look.get("cane", false)))
	var clip: String = m["clip"]
	var stride := float(m["stride"])
	var rate := 1.0
	if stride > 0.0 and moving:
		var size := float(look.get("scale", 1.0))
		var info := _variant_height(str(look.get("variant", "adult_m")))
		rate = clampf(speed / (stride * size * info), 0.45, 2.4)
	elif clip == "play_jump" or clip == "talk" or clip == "idle":
		rate = 0.9 + 0.2 * float(look.get("blink", 0.5))
	rig.play(clip, rate)
	rig.set_hand(str(m["hand"]))
	rig.set_carry(str(m["carry"]))
	rig.set_eyes_closed(bool(m["eyes_closed"]))
	if rig.lod == 0:
		rig.set_expression(expression(p.happiness, clip, _time + float(look.get("blink", 0.0)) * 10.0))


## Face for a mood (happiness 0..100) and activity: weights for the expr_* shape keys.
static func expression(happiness: float, clip: String, t: float) -> Dictionary:
	if clip in ["sleep", "dead", "pray"]:
		return {}
	var w := {}
	w["expr_smile"] = clampf((happiness - 55.0) / 35.0, 0.0, 1.0) * 0.9
	w["expr_sad"] = clampf((42.0 - happiness) / 30.0, 0.0, 1.0)
	w["expr_angry"] = clampf((20.0 - happiness) / 20.0, 0.0, 1.0)
	if clip == "talk" or clip == "sit_talk":
		w["expr_open"] = 0.15 + 0.35 * absf(sin(t * 9.0) * sin(t * 3.7 + 1.0))
	elif clip == "eat":
		w["expr_open"] = 0.3 * maxf(0.0, sin(t * 5.0))
	elif clip == "play_jump" or clip == "play_skip" or clip == "wave":
		w["expr_smile"] = 1.0
		w["expr_open"] = 0.25
	return w


## Leg length relative to the reference adult (stride scales with it).
func _variant_height(v: String) -> float:
	match v:
		"adult_f", "elder_f":
			return 0.95
		"child_m", "child_f":
			return 0.62
		"baby":
			return 0.4
	return 1.0


## Plays one hit per work cycle, at the moment the tool lands.
const WORK_SOUNDS := {"hoe": ["hoe", 0.58], "chop": ["axe_chop", 0.64], "pick": ["pickaxe", 0.6], "hammer": ["hammer", 0.76]}


func _work_sound(p: Person, r: Dictionary, rig: CharacterRig, wp: Vector3) -> void:
	if not WORK_SOUNDS.has(rig.clip) or not audio.has_method("play_sfx"):
		return
	var spec: Array = WORK_SOUNDS[rig.clip]
	var length := rig.anim_length()
	if length <= 0.0:
		return
	var ph := rig.anim_position() / length
	var hit_at := float(spec[1])
	var prev := float(r.get("ph", ph))
	r["ph"] = ph
	if _crossed(prev, ph, hit_at):
		audio.call("play_sfx", spec[0], wp)


## True when the phase moved past `at` (wrapping at 1).
static func _crossed(prev: float, ph: float, at: float) -> bool:
	if prev <= ph:
		return prev < at and at <= ph
	return at > prev or at <= ph


## Clips whose left foot lands at phase 0 and the right at 0.5 (villager_anims.walk_legs).
const STEP_CLIPS := {"walk": "walk", "carry_walk": "walk", "shoulder_walk": "walk", "baby_walk": "walk",
	"cane_walk": "walk", "run": "run", "play_skip": "run"}


## Foot-plant sounds for walkers near the camera (Audio.footstep caps and culls voices).
func _footsteps(r: Dictionary, rig: CharacterRig) -> void:
	if not STEP_CLIPS.has(rig.clip) or not audio.has_method("footstep"):
		r.erase("fph")
		return
	var length := rig.anim_length()
	if length <= 0.0:
		return
	var ph := rig.anim_position() / length
	var prev := float(r.get("fph", ph))
	r["fph"] = ph
	for foot in [[0.0, "LeftFoot"], [0.5, "RightFoot"]]:
		if _crossed(prev, ph, float(foot[0])):
			# People live at the valley origin: rig -> model -> skeleton transforms give world space.
			var xf := rig.transform * rig.model.transform * rig.skeleton.transform
			var pos := xf.origin
			var b := rig.skeleton.find_bone(str(foot[1]))
			if b >= 0:
				pos = xf * rig.skeleton.get_bone_global_pose(b).origin
			audio.call("footstep", pos, ground_at(pos), STEP_CLIPS[rig.clip])


## World.Ground under a world position; Audio.GROUND_WOOD (100) on bridge decks.
func ground_at(pos: Vector3) -> int:
	var t := Vector2i(int(pos.x / World.TILE_SIZE), int(pos.z / World.TILE_SIZE))
	if buildings != null and buildings.bridge_decks.has(t):
		return 100
	if world == null or not world.in_bounds(t.x, t.y) or world.ground.is_empty():
		return World.Ground.GRASS
	return int(world.ground[world.index(t.x, t.y)])


## Babies ride in the arms of a parent standing next to them.
func _find_holders() -> void:
	_holders.clear()
	_held.clear()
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
			if par.pos.distance_to(b.pos) < 1.6 and par.anim != "sleep" and par.anim != "dead":
				_holders[pid] = b.id
				_held[b.id] = true
				break


func holders() -> Dictionary:
	return _holders


func rig_of(id: int) -> CharacterRig:
	var r: Variant = _rigs.get(id)
	return null if r == null else r["rig"]


## Hover / selection glow on a villager (0 off .. 1 full). Selected villagers wave.
func set_highlight(id: int, v: float) -> void:
	var r: Variant = _rigs.get(id)
	if r == null:
		return
	var was := float(r["hl"])
	r["hl"] = v
	var rig: CharacterRig = r["rig"]
	if rig == null:
		return
	rig.set_highlight(v)
	_alert_timer = 0.0   # refresh alert icons on the next update
	if v >= 0.99 and was < 0.99 and rig.clip in ["idle", "walk", "talk", "sit"]:
		var p: Person = world.people.get(id)
		if p != null and p.stage >= Person.Stage.CHILD and p.anim != "sit":
			rig.play_once("wave")


# --- alert icons ------------------------------------------------------------------

func _icon(name: String) -> Texture2D:
	return AlertBadges.texture(name)


## Most urgent alert for a villager: sick, hungry, homeless.
func alert_for(p: Person) -> String:
	if not p.alive or p.stage == Person.Stage.BABY:
		return ""
	if float(p.needs.get("health", 100.0)) < 35.0:
		return "healer"
	if float(p.needs.get("hunger", 100.0)) < 20.0:
		return "food"
	var leaving: Variant = p.get("leaving")
	if leaving is bool and leaving:
		return "leaving"
	var hh: Household = world.households.get(p.household_id)
	if p.stage >= Person.Stage.ADULT and (hh == null or hh.home_id == 0):
		return "cottage"
	return ""


## Alert icons are rare on purpose: the selected or hovered villager, plus the
## few most urgent cases on screen (sick before hungry before homeless,
## nearer first), fading with distance.
const MAX_ALERTS := 5
const ALERT_RANK := {"healer": 4, "food": 3, "leaving": 2, "cottage": 1}
## Badge height on screen (fixed size) and its gentle bob.
const ALERT_SIZE := 0.026
const ALERT_BOB := 0.05
const ALERT_FADE := [40.0, 110.0]


func _update_alerts() -> void:
	_alerts_shown.clear()
	var picks: Array = []
	for id in _rigs:
		var r: Dictionary = _rigs[id]
		(r["alert"] as Sprite3D).visible = false
		var p: Person = world.people.get(id)
		if p == null or not show_alerts or not (r["root"] as Node3D).visible:
			continue
		var a := alert_for(p)
		if a == "":
			continue
		var dist := float(r.get("dist", 0.0))
		var focused := float(r["hl"]) > 0.0
		if not focused and dist > ALERT_FADE[1]:
			continue
		picks.append([1000000.0 if focused else float(ALERT_RANK.get(a, 0)) * 1000.0 - dist, id, a, dist, focused])
	picks.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	var shown := 0
	for e in picks:
		var focused: bool = e[4]
		if not focused and shown >= MAX_ALERTS:
			continue
		if not focused:
			shown += 1
		var r: Dictionary = _rigs[e[1]]
		var spr: Sprite3D = r["alert"]
		var tex := _icon(str(e[2]))
		spr.texture = tex
		spr.pixel_size = ALERT_SIZE / float(maxi(tex.get_height(), 1))
		var fade := 1.0 if focused else clampf(1.0 - (float(e[3]) - ALERT_FADE[0]) / (ALERT_FADE[1] - ALERT_FADE[0]), 0.2, 1.0)
		spr.modulate = Color(1, 1, 1, 0.95 * fade)
		spr.visible = true
		_alerts_shown.append(e[1])


func _bob_alerts() -> void:
	for id in _alerts_shown:
		var r: Variant = _rigs.get(id)
		if r == null:
			continue
		var spr: Sprite3D = r["alert"]
		spr.position.y = float(r.get("alert_y", spr.position.y)) + sin(_time * 2.4 + float(id) * 1.7) * ALERT_BOB


## Alerts currently drawn (tests).
func visible_alerts() -> int:
	var n := 0
	for id in _rigs:
		if (_rigs[id]["alert"] as Sprite3D).visible:
			n += 1
	return n


# --- speech bubbles (ValleyBubbles) ---------------------------------------------

## Villagers drawn right now within `max_dist` metres of the camera and in
## its frustum: person id -> distance (from the last update).
func visible_people(max_dist: float, camera: Camera3D = null) -> Dictionary:
	var out := {}
	for id in _rigs:
		var r: Dictionary = _rigs[id]
		var root: Node3D = r["root"]
		if not root.visible:
			continue
		var dist := float(r.get("dist", INF))
		if dist > max_dist:
			continue
		if camera != null and not camera.is_position_in_frustum(root.position + Vector3(0, 1.2, 0)):
			continue
		out[id] = dist
	return out


## Where a speech bubble of villager `id` hangs (above the head), or
## Vector3.INF when they are not drawn.
func head_position(id: int) -> Vector3:
	var r: Variant = _rigs.get(id)
	if r == null or not ((r as Dictionary)["root"] as Node3D).visible:
		return Vector3.INF
	var look: Dictionary = (r as Dictionary)["look"]
	return ((r as Dictionary)["root"] as Node3D).position + Vector3(0, 2.15 * float(look.get("scale", 1.0)), 0)


## The highlighted (selected or hovered) villager, 0 when none.
func focused_id() -> int:
	var best := 0
	var best_v := 0.0
	for id in _rigs:
		var v := float(_rigs[id]["hl"])
		if v > best_v:
			best_v = v
			best = id
	return best
