class_name BirdFlocks
extends RefCounted
## Flock brains for the ambient birds. Only flocks think (10 times a second);
## the birds of a flock follow the flock's recent path in the vertex shader
## (bird.gdshader): every bird replays the path a fixed delay behind the
## leader, offset sideways and up in the path frame, with its own weave. So a
## flock turns where its leader turned (like a real stream of birds), banks
## per bird, lands and takes off in a ripple, and the CPU never touches a
## single bird per frame.
##
## The path history is an RGBAF image, HIST samples per flock row, two texels
## per sample: (x, y, z, bank) and (landed, flap, hidden, 0). The layer uploads
## it after every tick; bird_pose() mirrors the shader for tools and tests.

const DT := 0.1
const HIST := 32
const MAX_TICKS_PER_FRAME := 5
enum Mode { FLY, SOAR, LAND, GROUND, TAKEOFF, HIDE, HIDDEN }
## Kinds of landing spots (instance data, shader): walk on the ground, sit on
## a perch, paddle on water.
enum Spot { GROUND, PERCH, WATER }

var env: BirdEnv
var flocks: Array[Dictionary] = []
var image: Image
var head := HIST - 1        ## absolute index of the newest sample
var clock := 0.0            ## seconds since setup
var hour := 12.0            ## time of day (0..24)
var rain := 0.0             ## 0..1
## Flock indices whose landing spots changed since the layer last looked.
var spots_dirty: Array[int] = []
var _acc := 0.0
var _rng := RandomNumberGenerator.new()


## Creates the flocks of every species for a preset. `scale` multiplies the
## flock counts (0 hides the birds).
func setup(e: BirdEnv, preset: String, seed_i: int, start_hour := 12.0, scale := 1.0) -> void:
	env = e
	hour = start_hour
	_rng.seed = seed_i * 131 + 17
	flocks.clear()
	for sp in BirdSpecies.NAMES:
		var c := BirdSpecies.counts(preset, sp, scale)
		if sp == "duck" and env.water.size() < 6:
			continue
		var first := 0
		for k in c.x:
			flocks.append(_new_flock(sp, flocks.size(), c.y, first))
			first += c.y
	image = Image.create(HIST * 2, maxi(flocks.size(), 1), false, Image.FORMAT_RGBAF)
	for f in flocks:
		_start(f)
		_prefill(f)


func bird_count(species := "") -> int:
	var n := 0
	for f in flocks:
		if species == "" or f["species"] == species:
			n += int(f["n"])
	return n


func flocks_of(species: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in flocks:
		if f["species"] == species:
			out.append(f)
	return out


## Seconds since the newest sample (the shader's head_age).
func head_age() -> float:
	return _acc


## Steps the flocks; returns the number of new samples (0 = nothing to upload).
func advance(delta: float) -> int:
	clock += delta
	_acc += delta
	var ticks := 0
	while _acc >= DT:
		_acc -= DT
		if ticks < MAX_TICKS_PER_FRAME:
			_tick()
			ticks += 1
	return ticks


func _tick() -> void:
	head += 1
	var col := (head % HIST) * 2
	for f in flocks:
		_think(f)
		_move(f)
		var p: Vector3 = f["pos"]
		var row: int = f["row"]
		image.set_pixel(col, row, Color(p.x, p.y, p.z, float(f["bank"])))
		image.set_pixel(col + 1, row, Color(float(f["land"]), float(f["flap"]), float(f["hidden"]), 0.0))


# --- flocks ---------------------------------------------------------------------------

func _new_flock(sp: String, row: int, n: int, first: int) -> Dictionary:
	var sd := BirdSpecies.data(sp)
	var birds: Array[Dictionary] = []
	var dl: Array = sd["delay"]
	for i in n:
		var t := float(i) / float(maxi(n - 1, 1))
		# Leader first, the rest strung out behind with jittered delays and
		# alternating sides (separation by construction).
		var delay := lerpf(float(dl[0]), float(dl[1]), t) + (_rng.randf_range(-0.12, 0.12) if i > 0 else 0.0)
		var side := (-1.0 if i % 2 == 1 else 1.0) * (0.25 + 0.75 * t)
		var lat := float(sd["lateral"]) * side * _rng.randf_range(0.6, 1.0) if i > 0 else 0.0
		# Never below the leader's path: the path alone keeps them off the ground.
		var up := float(sd["vertical"]) * _rng.randf_range(0.0, 1.0) if i > 0 else 0.0
		birds.append({
			"slot": Vector3(lat, up, 0.0), "delay": clampf(delay, 0.22, (HIST - 3) * DT),
			"seed": _rng.randf(), "size": 1.0 + _rng.randf_range(-1.0, 1.0) * float(sd["size_jitter"]),
			"alt": 1.0 if _rng.randf() < float(sd["alt_chance"]) else 0.0,
			"spot": Vector3.ZERO, "yaw": _rng.randf() * TAU, "grad": Vector2.ZERO,
		})
	var home := _home(sp)
	var radius := float(sd["lateral"]) + float(sd["wander"]) + 1.0
	return {
		"species": sp, "sd": sd, "row": row, "n": n, "first": first, "birds": birds,
		"home": home, "pos": home, "heading": _rng.randf() * TAU, "speed": float(sd["speed"]),
		"bank": 0.0, "land": 0.0, "flap": 1.0, "hidden": 0.0, "mode": Mode.FLY,
		"target": home, "alt": float((sd["cruise"] as Array)[0]), "timer": 0.0, "center": home,
		"spot_kind": Spot.GROUND, "circle": home, "circle_r": 35.0, "circle_dir": 1.0,
		"radius": radius, "margin": float(sd["vertical"]) + 0.4 * float(sd["wander"]) + 0.3,
		"phase": "", "hops": 0,
	}


func _home(sp: String) -> Vector3:
	var t := env.town
	match sp:
		"duck":
			return BirdEnv.pick(env.water, t, 160.0, _rng)
		"sparrow":
			var y := BirdEnv.pick(env.yards, t, 60.0, _rng)
			return y if y != Vector3.INF else t + Vector3(_rng.randf_range(-10, 10), 0, _rng.randf_range(-10, 10))
		"crow":
			var q := BirdEnv.pick(env.fields, t, 170.0, _rng)
			return q if q != Vector3.INF else t
		_:
			var a := _rng.randf() * TAU
			var r := _rng.randf_range(20.0, 90.0)
			return _clamp_xz(t + Vector3(cos(a) * r, 0.0, sin(a) * r))


func _clamp_xz(p: Vector3) -> Vector3:
	var m := 12.0
	return Vector3(clampf(p.x, m, env.extent - m), p.y, clampf(p.z, m, env.extent - m))


## Day or roost for a species at the current hour and weather.
func _phase(sp: String) -> String:
	var h := hour
	match sp:
		"swallow":
			return "day" if h >= 5.5 and h < 20.9 else "roost"
		"crow":
			return "day" if h >= 6.0 and h < 19.9 else "roost"
		"buzzard":
			return "day" if h >= 8.5 and h < 18.6 and rain < 0.6 else "roost"
		"duck":
			return "day" if h >= 5.5 and h < 21.5 else "roost"
		"sparrow":
			return "day" if h >= 6.0 and h < 19.6 and rain < 0.6 else "roost"
	return "day"


func _dawn_or_dusk() -> bool:
	return (hour >= 5.5 and hour < 8.5) or (hour >= 18.0 and hour < 21.5)


## Initial state from the time of day: roosting birds start settled.
func _start(f: Dictionary) -> void:
	var sp: String = f["species"]
	var phase := _phase(sp)
	f["phase"] = phase
	var home: Vector3 = f["home"]
	f["pos"] = Vector3(home.x, env.floor_at(home, f["radius"]) + float(f["alt"]) + float(f["margin"]), home.z)
	if phase == "roost":
		match sp:
			"crow":
				_land_at(f, _roost_center(f), Spot.PERCH)
				_settle(f)
			"duck":
				_land_at(f, home, Spot.WATER)
				_settle(f)
			_:
				f["hidden"] = 1.0
				f["mode"] = Mode.HIDDEN
				f["pos"] = _hide_point(f)
		return
	match sp:
		"duck":
			_land_at(f, home, Spot.WATER)
			_settle(f)
			f["timer"] = _rng.randf_range(5.0, 60.0)
		"sparrow":
			_land_at(f, home, Spot.GROUND)
			_settle(f)
			f["timer"] = _rng.randf_range(2.0, 20.0)
		"crow":
			if _rng.randf() < 0.5:
				_land_at(f, home, Spot.GROUND)
				_settle(f)
				f["timer"] = _rng.randf_range(5.0, 30.0)
			else:
				_fly_to(f, _next_waypoint(f))
		"buzzard":
			_soar(f, home)
			var p: Vector3 = f["pos"]
			p.y = env.floor_at(p, 10.0) + _rng.randf_range(50.0, 75.0)
			f["pos"] = p
		_:
			_fly_to(f, _next_waypoint(f))


## Fills the whole history with the current state (no replay of nothing).
func _prefill(f: Dictionary) -> void:
	var p: Vector3 = f["pos"]
	var h: float = f["heading"]
	var v := Vector3(sin(h), 0.0, cos(h)) * float(f["speed"])
	var moving := int(f["mode"]) in [Mode.FLY, Mode.SOAR]
	for k in HIST:
		var back := float(HIST - 1 - k) * DT
		var q := p - v * back if moving else p
		if moving:
			q.y = maxf(q.y, env.ground_floor(q, float(f["radius"])) + 0.3)
		var col := ((head - (HIST - 1 - k)) % HIST + HIST) % HIST * 2
		image.set_pixel(col, f["row"], Color(q.x, q.y, q.z, 0.0))
		image.set_pixel(col + 1, f["row"], Color(float(f["land"]), float(f["flap"]), float(f["hidden"]), 0.0))


func _settle(f: Dictionary) -> void:
	f["land"] = 1.0
	f["mode"] = Mode.GROUND
	f["pos"] = f["center"]
	f["flap"] = 0.0


func _fly_to(f: Dictionary, target: Vector3) -> void:
	var sd: Dictionary = f["sd"]
	var cr: Array = sd["cruise"]
	f["target"] = _clamp_xz(target)
	f["alt"] = _rng.randf_range(float(cr[0]), float(cr[1]))
	f["mode"] = Mode.FLY
	f["timer"] = 40.0


func _soar(f: Dictionary, c: Vector3) -> void:
	f["mode"] = Mode.SOAR
	f["circle"] = _clamp_xz(c)
	f["circle_r"] = _rng.randf_range(28.0, 45.0)
	f["circle_dir"] = 1.0 if _rng.randf() < 0.5 else -1.0
	f["timer"] = _rng.randf_range(50.0, 110.0)


func _next_waypoint(f: Dictionary) -> Vector3:
	var home: Vector3 = f["home"]
	match f["species"]:
		"swallow":
			# Low over fields and water near home, short legs, sharp turns.
			var pool := env.water if (_rng.randf() < 0.35 and not env.water.is_empty()) else env.fields
			var q := BirdEnv.pick(pool, home, 70.0, _rng)
			if q == Vector3.INF or _rng.randf() < 0.3:
				var a := _rng.randf() * TAU
				q = home + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(15.0, 60.0)
			return q
		"crow":
			var q := BirdEnv.pick(env.fields, home, 160.0, _rng)
			return q if q != Vector3.INF else home
		"duck":
			var a := _rng.randf() * TAU
			return home + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(50.0, 120.0)
		"sparrow":
			var q := BirdEnv.pick(env.yards, f["pos"], 30.0, _rng)
			return q if q != Vector3.INF else home
	var a := _rng.randf() * TAU
	return home + Vector3(cos(a), 0.0, sin(a)) * 150.0


func _roost_center(f: Dictionary) -> Vector3:
	var near := BirdEnv.nearest(env.trees, f["home"], 220.0, 1)
	return near[0] if not near.is_empty() else f["home"]


func _hide_point(f: Dictionary) -> Vector3:
	var sp: String = f["species"]
	var home: Vector3 = f["home"]
	if sp == "buzzard":
		var away := Vector3(home.x - env.town.x, 0.0, home.z - env.town.z)
		away = away.normalized() if away.length() > 1.0 else Vector3(1, 0, 0)
		var p := home + away * 380.0
		p.y = env.floor_at(p, 10.0) + 70.0
		return p
	var near := BirdEnv.nearest(env.houses, home, 400.0, 1)
	if near.is_empty():
		return Vector3(home.x, env.ground(home.x, home.z) + 3.0, home.z)
	return near[0]


## Chooses per-bird landing spots around `c` and starts the descent.
func _land_at(f: Dictionary, c: Vector3, kind: int) -> void:
	var sd: Dictionary = f["sd"]
	var birds: Array[Dictionary] = f["birds"]
	var n := birds.size()
	var spots := PackedVector3Array()
	match kind:
		Spot.PERCH:
			spots = env.perches(c, 35.0, maxi(3, n / 2 + 1), _rng)
		Spot.WATER:
			spots = BirdEnv.nearest(env.water, c, 60.0, n * 2)
	var center := c
	if kind == Spot.WATER and not spots.is_empty():
		center = spots[0]
	elif kind == Spot.PERCH and not spots.is_empty():
		center = spots[0]
	for i in n:
		var b := birds[i]
		var p := center
		match kind:
			Spot.PERCH:
				if spots.is_empty():
					p = c + Vector3(0, 8.0, 0)
				else:
					# Up on the crown; a second bird on the same tree sits a little lower.
					var layer_k := float(i / spots.size())
					p = spots[i % spots.size()] + Vector3(_rng.randf_range(-0.5, 0.5), -0.35 * layer_k, _rng.randf_range(-0.5, 0.5))
			Spot.WATER:
				var q := spots[i % spots.size()] if not spots.is_empty() else c
				p = q + Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
				var wy := env.water_at(p.x, p.z)
				p.y = wy if wy > -INF else q.y
			_:
				var r := 2.2 if f["species"] == "sparrow" else 6.0
				for k in 6:
					var a := _rng.randf() * TAU
					var d := sqrt(_rng.randf()) * r
					p = c + Vector3(cos(a) * d, 0.0, sin(a) * d)
					if env.water_at(p.x, p.z) == -INF and env.obstacle(p.x, p.z) - env.ground(p.x, p.z) <= 1.6:
						break
				p.y = env.ground(p.x, p.z)
				var e := 0.8
				b["grad"] = Vector2(env.ground(p.x + e, p.z) - env.ground(p.x - e, p.z), env.ground(p.x, p.z + e) - env.ground(p.x, p.z - e)) / (2.0 * e)
		if kind != Spot.GROUND:
			b["grad"] = Vector2.ZERO
		b["spot"] = p
		b["yaw"] = _rng.randf() * TAU
	f["center"] = center
	f["spot_kind"] = kind
	f["mode"] = Mode.LAND
	f["timer"] = 25.0
	spots_dirty.append(int(f["row"]))


# --- thinking ---------------------------------------------------------------------------

func _think(f: Dictionary) -> void:
	var sp: String = f["species"]
	var phase := _phase(sp)
	var changed: bool = phase != f["phase"]
	f["phase"] = phase
	f["timer"] = float(f["timer"]) - DT
	var mode: int = f["mode"]
	var timer: float = f["timer"]
	var arrived := _dist_h(f["pos"], f["target"]) < 12.0
	if phase == "roost":
		match sp:
			"crow":
				if changed or (mode == Mode.GROUND and int(f["spot_kind"]) != Spot.PERCH):
					if mode == Mode.GROUND:
						_take_off(f)
					else:
						_fly_to(f, _roost_center(f))
						f["roosting"] = true
				elif mode == Mode.FLY and _dist_h(f["pos"], f["target"]) < 30.0:
					_land_at(f, f["target"], Spot.PERCH)
				elif mode == Mode.TAKEOFF and float(f["land"]) <= 0.0:
					_fly_to(f, _roost_center(f))
			"duck":
				if mode == Mode.FLY and changed:
					_fly_to(f, f["home"])
				if mode == Mode.FLY and arrived:
					_land_at(f, f["home"], Spot.WATER)
			_:
				if mode != Mode.HIDE and mode != Mode.HIDDEN:
					if mode == Mode.GROUND:
						_take_off(f)
					elif mode != Mode.TAKEOFF or float(f["land"]) <= 0.0:
						f["mode"] = Mode.HIDE
						f["target"] = _hide_point(f)
		_finish_modes(f)
		return
	# Day.
	if mode == Mode.HIDDEN:
		f["mode"] = Mode.TAKEOFF if sp == "sparrow" else Mode.FLY
		if sp == "buzzard":
			_fly_to(f, f["home"])
		elif sp == "sparrow":
			f["land"] = 0.0
			_land_at(f, BirdEnv.pick(env.yards, f["home"], 40.0, _rng) if not env.yards.is_empty() else f["home"], Spot.GROUND)
		else:
			_fly_to(f, _next_waypoint(f))
		return
	if mode == Mode.HIDE:
		_fly_to(f, _next_waypoint(f))
		return
	match sp:
		"swallow":
			if mode == Mode.FLY and (arrived or timer <= 0.0):
				_fly_to(f, _next_waypoint(f))
				f["timer"] = _rng.randf_range(3.0, 7.0)
			elif mode == Mode.GROUND or mode == Mode.LAND:
				_take_off(f)
		"crow":
			if mode == Mode.GROUND and timer <= 0.0:
				_take_off(f)
			elif mode == Mode.TAKEOFF and float(f["land"]) <= 0.0:
				_fly_to(f, _next_waypoint(f))
			elif mode == Mode.FLY and (arrived or timer <= 0.0):
				if _rng.randf() < 0.75 and not env.fields.is_empty():
					_land_at(f, f["target"], Spot.GROUND)
				else:
					_fly_to(f, _next_waypoint(f))
		"buzzard":
			if mode == Mode.SOAR:
				var p: Vector3 = f["pos"]
				var top := env.floor_at(p, 10.0) + float((f["sd"]["cruise"] as Array)[1])
				if timer <= 0.0 or p.y > top:
					var a := _rng.randf() * TAU
					_fly_to(f, f["home"] + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(40.0, 160.0))
					f["timer"] = 30.0
			elif mode == Mode.FLY and (arrived or timer <= 0.0):
				_soar(f, f["pos"])
		"duck":
			if mode == Mode.GROUND and timer <= 0.0:
				_take_off(f)
				f["hops"] = _rng.randi_range(2, 3)
			elif mode == Mode.TAKEOFF and float(f["land"]) <= 0.0:
				_fly_to(f, _next_waypoint(f))
			elif mode == Mode.FLY and (arrived or timer <= 0.0):
				f["hops"] = int(f["hops"]) - 1
				if int(f["hops"]) <= 0:
					_land_at(f, f["home"], Spot.WATER)
				else:
					_fly_to(f, _next_waypoint(f))
		"sparrow":
			if mode == Mode.GROUND and timer <= 0.0:
				_take_off(f)
			elif mode == Mode.TAKEOFF and float(f["land"]) <= 0.0:
				_fly_to(f, _next_waypoint(f))
				f["alt"] = _rng.randf_range(2.0, 4.0)
			elif mode == Mode.FLY and (arrived or timer <= 0.0):
				_land_at(f, f["target"], Spot.GROUND)
	_finish_modes(f)


## Mode bookkeeping shared by day and roost: landing ramps, ground timers.
func _finish_modes(f: Dictionary) -> void:
	var mode: int = f["mode"]
	var sp: String = f["species"]
	if mode == Mode.LAND:
		var d := _dist_h(f["pos"], f["center"])
		var c: Vector3 = f["center"]
		var close := d < 3.0 and absf((f["pos"] as Vector3).y - c.y) < 3.0
		if close or float(f["timer"]) <= 0.0:
			f["land"] = minf(1.0, float(f["land"]) + DT / 1.2)
			if float(f["land"]) >= 1.0:
				f["mode"] = Mode.GROUND
				f["pos"] = c
				var busy := _dawn_or_dusk()
				match sp:
					"crow":
						f["timer"] = _rng.randf_range(10.0, 25.0) if busy else _rng.randf_range(20.0, 50.0)
					"duck":
						f["timer"] = _rng.randf_range(30.0, 90.0) if busy else _rng.randf_range(70.0, 200.0)
					"sparrow":
						f["timer"] = _rng.randf_range(10.0, 35.0)
					_:
						f["timer"] = 20.0
	elif mode == Mode.TAKEOFF:
		f["land"] = maxf(0.0, float(f["land"]) - DT / 1.0)
	elif mode == Mode.HIDE:
		var t: Vector3 = f["target"]
		var far := 15.0 if sp == "buzzard" else 3.0
		if _dist_h(f["pos"], t) < far:
			f["hidden"] = minf(1.0, float(f["hidden"]) + DT / 0.8)
			if float(f["hidden"]) >= 1.0:
				f["mode"] = Mode.HIDDEN
	if mode != Mode.HIDE and mode != Mode.HIDDEN:
		f["hidden"] = maxf(0.0, float(f["hidden"]) - DT / 0.8)
	if mode == Mode.FLY or mode == Mode.SOAR or mode == Mode.HIDE:
		f["land"] = maxf(0.0, float(f["land"]) - DT / 1.0)


func _take_off(f: Dictionary) -> void:
	f["mode"] = Mode.TAKEOFF
	f["heading"] = float(f["heading"]) + _rng.randf_range(-1.0, 1.0)
	f["speed"] = float(f["sd"]["speed"]) * 0.5


static func _dist_h(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- moving -------------------------------------------------------------------------------

func _move(f: Dictionary) -> void:
	var sd: Dictionary = f["sd"]
	var mode: int = f["mode"]
	var p: Vector3 = f["pos"]
	var cruise: float = sd["speed"]
	if mode == Mode.GROUND or mode == Mode.HIDDEN:
		f["flap"] = 0.0
		f["bank"] = lerpf(float(f["bank"]), 0.0, 0.3)
		return
	var target: Vector3 = f["target"]
	var speed: float = f["speed"]
	var want_speed := cruise
	if mode == Mode.LAND:
		target = f["center"]
		var d := _dist_h(p, target)
		want_speed = lerpf(cruise * 0.45, cruise, clampf(d / 35.0, 0.0, 1.0))
		if d < 2.0:
			want_speed = d / 2.0 * cruise * 0.45
	elif mode == Mode.TAKEOFF:
		want_speed = cruise * 0.7
	elif mode == Mode.SOAR:
		want_speed = cruise * 0.9
	speed = move_toward(speed, want_speed, 4.0 * DT)
	f["speed"] = speed
	# Heading: toward the target (or around the thermal), turn-rate limited.
	var heading: float = f["heading"]
	var want := heading
	if mode == Mode.SOAR:
		var c: Vector3 = f["circle"]
		var r: float = f["circle_r"]
		var s: float = f["circle_dir"]
		var radial := Vector2(p.x - c.x, p.z - c.z)
		var dist := maxf(radial.length(), 0.01)
		var theta := atan2(radial.x, radial.y)
		want = theta + s * (PI * 0.5 + clampf((dist - r) / r, -0.6, 0.6))
		# The thermal drifts with the wind.
		f["circle"] = c + Vector3(0.15, 0.0, 0.05) * DT
	elif mode != Mode.TAKEOFF:
		var to := Vector2(target.x - p.x, target.z - p.z)
		if to.length() > 0.3:
			want = atan2(to.x, to.y)
	# A wall ahead too high to climb over in time (a house next to the yard, a
	# tree line): slow down, climb steeply and turn towards the lower side.
	if mode == Mode.FLY or mode == Mode.TAKEOFF or mode == Mode.HIDE:
		var d0 := Vector3(sin(heading), 0.0, cos(heading))
		var ahead := maxf(speed * 1.2, 5.0)
		var need := env.floor_at(p + d0 * ahead, 1.5) + float(sd["clear"]) - p.y
		if need > 0.0 and need > float(sd["climb"]) * 2.0 * ahead / maxf(speed, 1.0):
			var lft := env.floor_at(p + d0.rotated(Vector3.UP, 0.8) * ahead, 1.5)
			var rgt := env.floor_at(p + d0.rotated(Vector3.UP, -0.8) * ahead, 1.5)
			want = heading + (0.8 if lft < rgt else -0.8)
			speed = maxf(speed * 0.8, 2.0)
			f["speed"] = speed
	var turn := clampf(wrapf(want - heading, -PI, PI), -float(sd["turn"]) * DT, float(sd["turn"]) * DT)
	heading = wrapf(heading + turn, -PI, PI)
	f["heading"] = heading
	var omega := turn / DT
	var bank_k := 1.6 if mode == Mode.SOAR else 1.0
	var bank_want := clampf(atan(speed * omega / 9.81) * bank_k, -1.0, 1.0)
	f["bank"] = lerpf(float(f["bank"]), bank_want, 0.35)
	var dir := Vector3(sin(heading), 0.0, cos(heading))
	var np := p + dir * speed * DT
	# Height: keep clear of terrain, trees and roofs under the whole flock,
	# looking a second or two ahead.
	var rad: float = f["radius"]
	var margin: float = f["margin"]
	var floor_now := env.floor_at(np, rad)
	var look := maxf(speed, 6.0)
	var floor_ahead := maxf(env.floor_at(np + dir * look, rad), env.floor_at(np + dir * look * 2.0, rad))
	var min_y := floor_now + float(sd["clear"]) + margin
	var want_y := maxf(floor_now, floor_ahead) + float(f["alt"]) + margin
	# Never below the ground under any bird of the flock (hard; the birds fly
	# at or above the path), even while landing; obstacles (trees, roofs) are
	# cleared by climbing early and fast (soft).
	var hard_y := env.ground_floor(np, rad) + 0.3
	var climb: float = sd["climb"]
	if maxf(floor_now, floor_ahead) + float(sd["clear"]) + margin > p.y:
		climb *= 2.0
	var vy := 0.0
	match mode:
		Mode.LAND:
			var c: Vector3 = f["center"]
			var d := _dist_h(np, c)
			var glide := c.y + maxf(0.0, d * 0.35)
			if d > 25.0:
				glide = maxf(glide, minf(want_y, p.y))
			# Come in over roofs and trees, drop onto the spot at the end.
			var final_d := 10.0 if int(f["spot_kind"]) == Spot.PERCH else 6.0
			var over := maxf(env.floor_at(np, 1.5), env.floor_at(np + dir * minf(d, 8.0), 1.5)) + 0.6
			want_y = maxf(glide, over) if d > final_d else glide
			min_y = over if d > final_d else c.y
			vy = clampf((want_y - p.y) * 1.2, -float(sd["climb"]) * 1.6, climb)
		Mode.TAKEOFF:
			vy = climb * 0.9
			min_y = minf(min_y, p.y)
		Mode.SOAR:
			vy = 0.6 if p.y < want_y + 40.0 else 0.0
		Mode.HIDE:
			var hp: Vector3 = f["target"]
			var d := _dist_h(np, hp)
			if d < 25.0:
				want_y = hp.y + d * 0.3
				min_y = minf(min_y, want_y)
			vy = clampf((want_y - p.y) * 0.8, -climb * 1.5, climb)
		_:
			vy = clampf((want_y - p.y) * 0.8, -climb * 1.3, climb)
	np.y = p.y + vy * DT
	if np.y < min_y:
		np.y = maxf(np.y, minf(min_y, p.y + 6.0 * DT))
	np.y = maxf(np.y, hard_y)
	if mode == Mode.LAND and _dist_h(np, f["center"]) < 0.3:
		np = Vector3((f["center"] as Vector3).x, np.y, (f["center"] as Vector3).z)
	f["pos"] = np
	var flap := 1.0
	match mode:
		Mode.SOAR:
			flap = 0.0
		Mode.LAND:
			flap = 0.5
		_:
			flap = 0.25 if vy < -1.2 else 1.0
	if f["species"] == "buzzard" and mode == Mode.FLY:
		flap = 0.0 if vy <= 0.2 else 0.6
	f["flap"] = lerpf(float(f["flap"]), flap, 0.4)


# --- the bird pose (mirrors bird.gdshader for tools and tests) ---------------------------

## Path sample `back` seconds behind the newest sample: [pos, vel, bank, state].
func sample(row: int, back_s: float) -> Array:
	var kf := float(head) - clampf((back_s - _acc) / DT, 1.0, float(HIST) - 3.0)
	var k0 := floori(kf)
	var t := kf - float(k0)
	var p: Array[Color] = []
	for k in [k0 - 1, k0, k0 + 1, k0 + 2]:
		p.append(image.get_pixel((int(k) % HIST + HIST) % HIST * 2, row))
	var s0 := image.get_pixel((k0 % HIST + HIST) % HIST * 2 + 1, row)
	var s1 := image.get_pixel(((k0 + 1) % HIST + HIST) % HIST * 2 + 1, row)
	var a := Vector3(p[0].r, p[0].g, p[0].b)
	var b := Vector3(p[1].r, p[1].g, p[1].b)
	var c := Vector3(p[2].r, p[2].g, p[2].b)
	var d := Vector3(p[3].r, p[3].g, p[3].b)
	var pos := 0.5 * ((2.0 * b) + (-a + c) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (-a + 3.0 * b - 3.0 * c + d) * t * t * t)
	var vel := 0.5 * ((-a + c) + 2.0 * (2.0 * a - 5.0 * b + 4.0 * c - d) * t + 3.0 * (-a + 3.0 * b - 3.0 * c + d) * t * t) / DT
	return [pos, vel, lerpf(p[1].a, p[2].a, t), Color(lerpf(s0.r, s1.r, t), lerpf(s0.g, s1.g, t), lerpf(s0.b, s1.b, t), 0.0)]


## World position and flight direction of bird `i` of flock `fi` right now
## (without the shader's wing pose; for cameras, tools and tests).
func bird_pose(fi: int, i: int) -> Dictionary:
	var f := flocks[fi]
	var sd: Dictionary = f["sd"]
	var b: Dictionary = (f["birds"] as Array[Dictionary])[i]
	var s := sample(int(f["row"]), float(b["delay"]))
	var pos: Vector3 = s[0]
	var vel: Vector3 = s[1]
	var st: Color = s[3]
	var fwd := vel.normalized() if vel.length() > 0.3 else Vector3(sin(float(f["heading"])), 0.0, cos(float(f["heading"])))
	var right := fwd.cross(Vector3.UP).normalized() if absf(fwd.y) < 0.99 else Vector3.RIGHT
	var up := right.cross(fwd).normalized()
	var slot: Vector3 = b["slot"]
	var seed_v: float = b["seed"]
	var wa: float = sd["wander"]
	var wf: float = float(sd["wander_hz"]) * TAU
	var t := fmod(clock, 4096.0)
	var w := Vector3(wa * sin(t * wf * (0.7 + 0.6 * fract(seed_v * 7.13)) + seed_v * 40.0),
		0.2 * wa * (1.0 + sin(t * wf * (0.6 + 0.5 * fract(seed_v * 3.71)) + seed_v * 77.0)),
		0.5 * wa * sin(t * wf * (0.5 + 0.5 * fract(seed_v * 5.19)) + seed_v * 13.0))
	var fwd_h := Vector3(fwd.x, 0.0, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.05 else fwd
	var fly := pos + right * (slot.x + w.x) + up * (slot.y + w.y) + fwd_h * w.z
	var land := smoothstep(0.0, 1.0, st.r)
	var g: Vector3 = b["spot"]
	var stand := float(sd["stand"]) * float(sd["size"]) * float(b["size"])
	var p := fly.lerp(g + Vector3(0.0, stand, 0.0), land)
	return {"pos": p, "dir": fwd, "land": land, "hidden": st.b, "flying": fly}


static func fract(x: float) -> float:
	return x - floorf(x)
