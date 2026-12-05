class_name TrafficSim
extends RefCounted
## View-only street traffic (graphics.md §9). Pure and deterministic: vehicles
## come from the world seed, the road network and each town's era and
## population; they advance in fixed steps (`STEP`), so the same inputs and the
## same amount of time give the same streets on every machine. Nothing here is
## simulation state and nothing is synced: a client derives the same kind of
## traffic from the replicated world.
##
## Ambient vehicles drive on the right (`lane`), take turns at junctions (one
## vehicle in a junction tile at a time, first come first served), keep their
## distance to the vehicle ahead, slow down for villagers in their way and now
## and then park at a kerb next to a building. Trains, trams and monorail cars
## run on `TrackLine`s fed by ValleyTraffic.

const STEP := 1.0 / 30.0
const ADT := STEP * 2.0              ## each vehicle moves every other step (half the work per frame)
const MAX_STEPS := 12                ## per update (a long frame does not snowball)
const HISTORY := 7                   ## tiles of path kept behind each vehicle
const ACCEL := 1.6
const DECEL := 4.0
const GAP := 0.7                     ## metres kept to the vehicle ahead
const JUNCTION_PATIENCE := 4.0       ## s waiting before a blocked junction is entered anyway
const CROSS_PATIENCE := 6.0          ## s before a vehicle blocked by crossing traffic edges on
const PARK_CHANCE := 0.07            ## per kerb tile passed
const PARK_TIME := Vector2(8.0, 30.0)
const KERB := 1.15                   ## lateral shift of a parked vehicle: off the street onto the verge

enum { DRIVE, PARKING, PARKED, LEAVING }


class Agent:
	var id := 0
	var kind := ""
	var variant := 0
	var town := 0
	var era := 0
	var paint := Color.WHITE
	var tint := 0
	var rng := RandomNumberGenerator.new()
	var tiles: Array[Vector2i] = []   ## path: history .. prev, cur, next
	## Curve of each tile in `tiles` except the last (control points, length).
	var c0 := PackedVector2Array()
	var c1 := PackedVector2Array()
	var c2 := PackedVector2Array()
	var ln := PackedFloat32Array()
	var u := 0.0                      ## metres into the current tile (the last curve)
	var v := 0.0
	var vmax := 2.0
	var length := 3.0
	var lane := 0.45
	var state := 0
	var timer := 0.0
	var waited := 0.0
	var odo := 0.0
	var braking := false
	var reserved := -1
	var kerb := 0.0
	var parked_at := -1
	## Cached for drawing: mesh key, leg stride, lamp bit, headlight strength.
	var key := ""
	var stride := 0.0
	var lamps := 0
	var glow := 0.0
	var last_step := 0
	var width := 1.2                ## the step that last moved it (drawing extrapolates from there)

	func cur() -> Vector2i:
		return tiles[tiles.size() - 2]

	func nxt() -> Vector2i:
		return tiles[tiles.size() - 1]

	func prev() -> Vector2i:
		return tiles[tiles.size() - 3] if tiles.size() >= 3 else cur()

	func seg_len() -> float:
		return ln[ln.size() - 1]

	func push_seg(cv: Array) -> void:
		c0.append(cv[0])
		c1.append(cv[1])
		c2.append(cv[2])
		ln.append(cv[3])

	func drop_first() -> void:
		c0.remove_at(0)
		c1.remove_at(0)
		c2.remove_at(0)
		ln.remove_at(0)


class Train:
	var id := 0
	var kinds: Array[String] = []
	var flips: Array[bool] = []
	var offsets := PackedFloat32Array()   ## arc length from the head to each car's centre
	var lengths := PackedFloat32Array()
	var line: TrackLine
	var stops := PackedFloat32Array()     ## arc lengths of stations
	var s := 0.0                          ## head position
	var dir := 1.0
	var reversed := false                 ## push-pull: the consist runs tail first
	var v := 0.0
	var vmax := 6.0
	var dwell := 0.0
	var next_stop := -1
	var paint := Color.WHITE
	var height := 0.0                     ## above the ground (monorail)
	var mode := ""                        ## rail, tram, monorail
	var departed := false                 ## a departure this step (sound cue)
	var total := 0.0
	## Station lines (simulation.md §16e): past this arc length the track
	## dives underground (DIVE metres down per metre, at most DIVE_MAX); -1 = never.
	var dive_s := -1.0


var world_seed := 0
var graph: RoadGraph
var agents: Array[Agent] = []
var trains: Array[Train] = []
var steps := 0
var time := 0.0
var _acc := 0.0
var _reserve: Dictionary = {}        ## tile index -> agent id
var _parked: Dictionary = {}         ## tile index -> agent id
var _walkers: Dictionary = {}        ## tile index -> true (villagers on roads)
## Sound hooks raised during the last update: [{name, pos: Vector2}].
var cues: Array[Dictionary] = []


func _init(seed_v := 0) -> void:
	world_seed = seed_v


static func hash3(a: int, b: int, c: int) -> int:
	return hash([a, b, c]) & 0x7fffffff


func set_graph(g: RoadGraph) -> void:
	graph = g
	# Vehicles whose tiles are gone are dropped and respawned by populate().
	var keep: Array[Agent] = []
	for a in agents:
		var ok := true
		for t in a.tiles:
			if not graph.is_road(t):
				ok = false
				break
		if ok:
			keep.append(a)
		else:
			_release(a)
	agents = keep
	_agents_rev += 1


## Villagers on the road (tile coordinates); vehicles slow down for them.
func set_walkers(positions: PackedVector2Array) -> void:
	_walkers.clear()
	if graph == null:
		return
	for p in positions:
		var t := Vector2i(roundi(p.x), roundi(p.y))
		if graph.is_road(t):
			_walkers[graph.idx(t)] = true


# --- population ------------------------------------------------------------------------

## Wanted vehicles per town: {town id: {"count": n, "stage": s}}. Agents are
## identified by (town, slot); their kind depends on the seed, slot and era.
func populate(wanted: Dictionary) -> void:
	if graph == null:
		return
	var want_ids := {}
	for town_id in wanted:
		var spec: Dictionary = wanted[town_id]
		var n := int(spec.get("count", 0))
		for slot in n:
			want_ids[int(town_id) * 4096 + slot] = spec
	var keep: Array[Agent] = []
	var have := {}
	for a in agents:
		var spec: Variant = want_ids.get(a.id)
		if spec == null or VehicleEra.of_stage(int((spec as Dictionary).get("stage", 0))) != a.era:
			_release(a)
			continue
		keep.append(a)
		have[a.id] = true
	agents = keep
	var ids: Array = want_ids.keys()
	ids.sort()
	for id in ids:
		if have.has(id):
			continue
		var spec: Dictionary = want_ids[id]
		var a := _spawn(int(id), int(id) / 4096, int(spec.get("stage", 0)))
		if a != null:
			agents.append(a)
	agents.sort_custom(func(x: Agent, y: Agent) -> bool: return x.id < y.id)
	_agents_rev += 1


func _pick_kind(rng: RandomNumberGenerator, stage: int) -> String:
	var mix := VehicleEra.road_mix(stage)
	var total := 0.0
	var keys: Array = mix.keys()
	keys.sort()
	for k in keys:
		total += float(mix[k])
	var r := rng.randf() * total
	for k in keys:
		r -= float(mix[k])
		if r <= 0.0:
			return str(k)
	return str(keys[keys.size() - 1]) if not keys.is_empty() else "hand_cart"


func _spawn(id: int, town_id: int, stage: int) -> Agent:
	var pool: PackedInt32Array = graph.town_tiles.get(town_id, PackedInt32Array())
	if pool.is_empty():
		return null
	var a := Agent.new()
	a.id = id
	a.town = town_id
	a.era = VehicleEra.of_stage(stage)
	a.rng.seed = hash3(world_seed, id, a.era)
	a.kind = _pick_kind(a.rng, stage)
	a.variant = a.rng.randi_range(0, VehicleKit.variants(a.kind) - 1)
	var pal := VehicleKit.palette(a.kind)
	a.paint = pal[a.rng.randi_range(0, pal.size() - 1)]
	a.tint = a.rng.randi_range(0, VehicleKit.TINTS.size() - 1)
	a.vmax = VehicleKit.speed(a.kind) * a.rng.randf_range(0.85, 1.1)
	a.length = VehicleKit.length_of(a.kind)
	var w := float(VehicleKit.info(a.kind)["width"])
	# Clear of oncoming traffic; wide vehicles overhang the kerb of a one-tile street.
	a.lane = clampf(w * 0.5 + 0.03, 0.2, 0.62)
	a.width = w
	a.key = "%s/%d" % [a.kind, a.variant]
	a.stride = VehicleKit.stride(a.kind)
	a.lamps = 1 if VehicleKit.lights(a.kind) != "" else 0
	if VehicleKit.lights(a.kind) == "lamps":
		a.glow = 0.35 if a.kind == "bicycle" else 1.0
	# Start tile: by hash, probing past tiles another vehicle already holds.
	var taken := {}
	for o in agents:
		taken[graph.idx(o.cur())] = true
	var start := a.rng.randi_range(0, pool.size() - 1)
	var t0 := Vector2i.ZERO
	var found := false
	for k in pool.size():
		var i := pool[(start + k * 7) % pool.size()]
		var t := graph.tile(i)
		if taken.has(i) or graph.is_open(t):
			continue
		t0 = t
		found = true
		break
	if not found:
		t0 = graph.tile(pool[start])
	# A short history behind it so long vehicles start on the road.
	var back: Array[Vector2i] = [t0]
	var last := t0
	var before := Vector2i(-1, -1)
	for k in HISTORY - 2:
		var nb := graph.neighbours(last)
		var opts: Array[Vector2i] = []
		for n2 in nb:
			if n2 != before:
				opts.append(n2)
		if opts.is_empty():
			if nb.is_empty():
				break
			opts = nb
		var pick := opts[a.rng.randi_range(0, opts.size() - 1)]
		before = last
		last = pick
		back.append(pick)
	back.reverse()
	a.tiles = back
	var nx := _choose(a, a.cur(), a.prev())
	a.tiles.append(nx)
	for i in range(0, a.tiles.size() - 1):
		var p := a.tiles[i - 1] if i > 0 else a.tiles[i]
		a.push_seg(TrackLine.curve(p, a.tiles[i], a.tiles[i + 1], a.lane))
	a.u = a.rng.randf() * a.seg_len()
	a.v = 0.0
	if graph.parking[graph.idx(a.cur())] == 1 and a.nxt() - a.cur() == a.cur() - a.prev() and graph.verge_right(a.prev(), a.cur()) and a.rng.randf() < VehicleEra.PARKED_SHARE[a.era] * 3.0 and not _parked.has(graph.idx(a.cur())):
		a.state = PARKED
		a.kerb = KERB
		a.timer = a.rng.randf_range(PARK_TIME.x, PARK_TIME.y)
		a.parked_at = graph.idx(a.cur())
		_parked[a.parked_at] = a.id
	return a


func _release(a: Agent) -> void:
	if a.reserved >= 0 and int(_reserve.get(a.reserved, -1)) == a.id:
		_reserve.erase(a.reserved)
	if a.parked_at >= 0 and int(_parked.get(a.parked_at, -1)) == a.id:
		_parked.erase(a.parked_at)


## Next tile after `cur` coming from `prev`: straight on preferred, the own
## town preferred, plazas avoided, a U-turn only at a dead end.
func _choose(a: Agent, cur: Vector2i, prev: Vector2i) -> Vector2i:
	var g := graph
	var ci := cur.y * g.size + cur.x
	var bits := g.links[ci]
	var din := cur - prev
	var total := 0.0
	var count := g.deg[ci]
	_opt_n = 0
	for d in 8:
		if (bits & (1 << d)) == 0:
			continue
		var o := RoadGraph.DIRS[d]
		var n2 := cur + o
		if n2 == prev and count > 1:
			continue
		var ni := n2.y * g.size + n2.x
		var w := 2.5 if o == din else 1.0
		if d >= 4:
			w *= 0.6
		if a.town != 0 and g.town[ni] != a.town:
			w *= 0.12
		if g.open[ni] == 1:
			w *= 0.25
		_opts[_opt_n] = n2
		_weights[_opt_n] = w
		_opt_n += 1
		total += w
	if _opt_n == 0:
		return prev if prev != cur else cur
	var r := a.rng.randf() * total
	for i in _opt_n:
		r -= _weights[i]
		if r <= 0.0:
			return _opts[i]
	return _opts[_opt_n - 1]


var _opts: Array[Vector2i] = [Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO]
var _weights := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
var _opt_n := 0


# --- stepping --------------------------------------------------------------------------

## Advances by `delta` seconds of traffic time in fixed steps.
func update(delta: float) -> void:
	cues.clear()
	_acc += maxf(delta, 0.0)
	var n := 0
	while _acc >= STEP and n < MAX_STEPS:
		_acc -= STEP
		step()
		n += 1
	if n == MAX_STEPS:
		_acc = minf(_acc, STEP)


## Seconds into the next step (for smooth drawing between steps).
func lead() -> float:
	return _acc


## Seconds of travel a vehicle has not been moved for (drawing extrapolates).
func lead_of(a: Agent) -> float:
	return _acc + float(steps - a.last_step) * STEP


func step() -> void:
	steps += 1
	time += STEP
	if graph != null and not agents.is_empty():
		_street_rail()
		_step_agents(steps % 2)
	for tr in trains:
		_step_train(tr)


## Tram cars on the street, as segments vehicles must not drive into.
var _rail_a := PackedVector2Array()
var _rail_b := PackedVector2Array()


func _street_rail() -> void:
	_rail_a.resize(0)
	_rail_b.resize(0)
	for tr in trains:
		if tr.mode != "tram":
			continue
		for k in tr.kinds.size():
			var cd: Array = train_car(tr, k)
			var c: Vector2 = cd[0]
			var d: Vector2 = cd[1]
			var half := tr.lengths[k] * 0.5
			_rail_a.append(c - d * half)
			_rail_b.append(c + d * half)


## Stops short of a tram car crossing or standing in the way.
func _avoid_trams(a: Agent, f: Vector2, h: Vector2, look: float, want: float) -> float:
	var reach := a.width * 0.5 + 1.1
	for k in _rail_a.size():
		var p := _rail_a[k]
		var q := _rail_b[k]
		for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var rel := p.lerp(q, t) - f
			var along := rel.dot(h)
			if along <= -0.2 or along > look:
				continue
			if absf(rel.cross(h)) > reach:
				continue
			want = minf(want, maxf(0.0, along - GAP) * 1.3)
	return want


func _step_agents(parity: int) -> void:
	# Fronts and rears of every vehicle, bucketed by tile for the look-ahead.
	var n := agents.size()
	# Only the half that moved last step needs new fronts and rears.
	var full := _fronts.size() != n or _cache_rev != _agents_rev
	_fronts.resize(n)
	_rears.resize(n)
	_heads.resize(n)
	_stamp.resize(n)
	_stamp.fill(-1)
	_buckets.clear()
	_ent_agent.resize(0)
	_ent_next.resize(0)
	_cache_rev = _agents_rev
	for i in n:
		var a := agents[i]
		if full or i % 2 != parity:
			var f0 := sample(a, 0.0)
			var r0 := sample(a, a.length)
			_fronts[i] = f0
			_rears[i] = r0
			var d := f0 - r0
			_heads[i] = d / sqrt(d.length_squared()) if d.length_squared() > 1e-6 else Vector2(0, -1)
		var f := _fronts[i]
		var r := _rears[i]
		var kf := _bucket(f)
		var kr := _bucket(r)
		_bucket_add(kf, i)
		if kr != kf:
			_bucket_add(kr, i)
	# Half of the vehicles move per step (alternating), each at ADT.
	for i in range(parity, n, 2):
		var a := agents[i]
		a.last_step = steps
		match a.state:
			PARKED:
				a.v = 0.0
				a.braking = false
				a.timer -= ADT
				if a.timer <= 0.0:
					a.state = LEAVING
				continue
			PARKING:
				a.kerb = minf(KERB, a.kerb + ADT * 0.8)
				a.v = maxf(0.0, a.v - DECEL * ADT)
				a.u = minf(a.u + a.v * ADT, a.seg_len() - 0.05)
				a.braking = true
				if a.v <= 0.01 and a.kerb >= KERB:
					a.state = PARKED
				continue
			LEAVING:
				a.kerb = maxf(0.0, a.kerb - ADT * 0.7)
				if a.kerb <= 0.0:
					a.state = DRIVE
					if int(_parked.get(a.parked_at, -1)) == a.id:
						_parked.erase(a.parked_at)
					a.parked_at = -1
				continue
		_drive(a, i)


var _fronts := PackedVector2Array()
var _agents_rev := 0                 ## bumped when the vehicle list changes
var _cache_rev := -1
var _rears := PackedVector2Array()
var _heads := PackedVector2Array()
var _stamp := PackedInt32Array()
var _buckets: Dictionary = {}        ## tile key -> first entry in _ent_agent / _ent_next
var _ent_agent := PackedInt32Array()
var _ent_next := PackedInt32Array()


func _bucket_add(k: int, i: int) -> void:
	_ent_agent.append(i)
	_ent_next.append(int(_buckets.get(k, -1)))
	_buckets[k] = _ent_agent.size() - 1


func _bucket(p: Vector2) -> int:
	return int(floor(p.y * 0.5)) * 4096 + int(floor(p.x * 0.5))


## Slows `want` for a vehicle ahead in the same lane found in bucket `k`.
func _follow(i: int, k: int, f: Vector2, h: Vector2, look: float, want: float) -> float:
	var e := int(_buckets.get(k, -1))
	while e >= 0:
		var j := _ent_agent[e]
		e = _ent_next[e]
		if j == i or _stamp[j] == i:
			continue
		_stamp[j] = i
		var b := agents[j]
		if b.state == PARKED or (b.state != DRIVE and b.kerb > KERB * 0.6):
			continue
		var dot := _heads[j].dot(h)
		var same := dot > 0.5
		if dot < -0.5:
			continue   # oncoming: the other lane
		if not same and agents[i].waited > CROSS_PATIENCE:
			continue   # a stand-off across a crossing: go
		var reach := 0.75 if same else (agents[i].width + b.width) * 0.5 + 0.25
		var r := _rears[j]
		var fj := _fronts[j]
		for pass_i in 3:
			var q := r if pass_i == 0 else ((r + fj) * 0.5 if pass_i == 1 else fj)
			var rel := q - f
			var along := rel.dot(h)
			if along <= -0.2 or along > look:
				continue
			if absf(rel.cross(h)) > reach:
				continue
			want = minf(want, maxf(0.0, along - GAP) * 1.3)
	return want


func _drive(a: Agent, i: int) -> void:
	var seg_len := a.seg_len()
	var want := a.vmax
	var nx := a.nxt()
	var cur := a.cur()
	if (nx - cur) != (cur - a.prev()):
		want *= 0.6
	var f := _fronts[i]
	var h := _heads[i]
	var look := maxf(2.2, a.v * 1.4 + 1.6)
	# The vehicle ahead in the same lane.
	var k0 := _bucket(f)
	want = _follow(i, k0, f, h, look, want)
	var k1 := _bucket(f + h * (look * 0.5))
	if k1 != k0:
		want = _follow(i, k1, f, h, look, want)
	var k2 := _bucket(f + h * look)
	if k2 != k1 and k2 != k0:
		want = _follow(i, k2, f, h, look, want)
	if not _rail_a.is_empty() and a.waited < CROSS_PATIENCE:
		want = _avoid_trams(a, f, h, look, want)
	var ni := graph.idx(nx)
	# Villagers on the next tiles: crawl.
	if not _walkers.is_empty():
		if _walkers.has(ni) or (_walkers.has(graph.idx(cur)) and a.u < seg_len * 0.5):
			want = minf(want, maxf(0.35, a.vmax * 0.3))
	# Junctions: one vehicle in the junction tile at a time.
	var blocked := false
	var stop_dist := a.v * a.v / (2.0 * DECEL) + 0.6
	if seg_len - a.u < stop_dist + 0.4 and graph.deg[ni] >= 3:
		var holder := int(_reserve.get(ni, -1))
		if holder == -1 or holder == a.id:
			_reserve[ni] = a.id
			if a.reserved >= 0 and a.reserved != ni and int(_reserve.get(a.reserved, -1)) == a.id:
				_reserve.erase(a.reserved)
			a.reserved = ni
		elif a.waited < JUNCTION_PATIENCE:
			blocked = true
			want = minf(want, maxf(0.0, seg_len - a.u - 0.15) * 1.2)
	# Integrate.
	var dv := clampf(want - a.v, -DECEL * ADT, ACCEL * ADT)
	a.braking = dv < -0.02 or a.v < 0.05
	a.v = maxf(0.0, a.v + dv)
	var move := a.v * ADT
	if blocked:
		move = minf(move, maxf(0.0, seg_len - 0.05 - a.u))
	a.u += move
	a.odo += move
	a.waited = a.waited + ADT if a.v < 0.05 else 0.0
	while a.u >= a.seg_len():
		a.u -= a.seg_len()
		_advance(a)


func _advance(a: Agent) -> void:
	var cur := a.nxt()
	var prev := a.cur()
	var nx := _choose(a, cur, prev)
	a.tiles.append(nx)
	a.push_seg(TrackLine.curve(prev, cur, nx, a.lane))
	while a.tiles.size() > HISTORY + 1:
		a.tiles.pop_front()
		a.drop_first()
	# Left a junction: free it once the tail is out.
	if a.reserved >= 0:
		var rt := graph.tile(a.reserved)
		var inside := false
		var tail := ceili(a.length / World.TILE_SIZE) + 1
		for k in range(maxi(0, a.tiles.size() - 1 - tail), a.tiles.size() - 1):
			if a.tiles[k] == rt:
				inside = true
		if not inside:
			if int(_reserve.get(a.reserved, -1)) == a.id:
				_reserve.erase(a.reserved)
			a.reserved = -1
	# Now and then pull in at a kerb.
	var ci := graph.idx(cur)
	if graph.parking[ci] == 1 and not _parked.has(ci) and a.reserved < 0 and nx - cur == cur - prev and graph.verge_right(prev, cur) and a.rng.randf() < PARK_CHANCE:
		a.state = PARKING
		a.timer = a.rng.randf_range(PARK_TIME.x, PARK_TIME.y)
		a.parked_at = ci
		_parked[ci] = a.id


## Position on the ground (x, z metres) `back` metres behind the front.
func sample(a: Agent, back: float) -> Vector2:
	var k := a.ln.size() - 1
	var u := a.u - back
	while u < 0.0 and k > 0:
		k -= 1
		u += a.ln[k]
	var p0 := a.c0[k]
	var p1 := a.c1[k]
	var p2 := a.c2[k]
	var p: Vector2
	if u < 0.0:
		var d0 := p1 - p0
		if d0.length_squared() < 1e-10:
			d0 = p2 - p0
		var dn := d0.normalized()
		p = p0 + dn * u
		if a.kerb > 0.0:
			p += Vector2(-dn.y, dn.x) * a.kerb
		return p
	var t := minf(u / maxf(a.ln[k], 1e-4), 1.0)
	var s := 1.0 - t
	p = p0 * (s * s) + p1 * (2.0 * s * t) + p2 * (t * t)
	if a.kerb > 0.0:
		var d := (p1 - p0) * (2.0 * s) + (p2 - p1) * (2.0 * t)
		if d.length_squared() > 1e-10:
			d = d.normalized()
			p += Vector2(-d.y, d.x) * a.kerb
	return p


## Light bits for the shader: 1 lamps, 2 braking.
func light_bits(a: Agent) -> int:
	return a.lamps | (2 if a.braking and a.state != PARKED else 0)


# --- trains, trams and monorail ------------------------------------------------------------

const DIVE := 2.0
const DIVE_MAX := 9.0

## Puts consists on a line: `count` trains spread along it. `stops`: arc
## lengths where they halt. `stage`: the era of the cars.
## `max_cars` > 0 shortens the consist (its first cars and its last, so a
## push-pull unit keeps both cabs); `dive_s` >= 0: the line goes underground
## from there (a rail station's tunnel mouth).
func add_trains(line: TrackLine, mode: String, stage: int, count: int, stops: PackedFloat32Array, id_base: int,
		max_cars := 0, dive_s := -1.0) -> void:
	for k in count:
		var tr := Train.new()
		tr.id = id_base + k
		tr.line = line
		tr.mode = mode
		tr.stops = stops
		var kinds: Array[String]
		match mode:
			"tram": kinds = VehicleEra.tram_consist(stage)
			"monorail": kinds = VehicleEra.monorail_consist()
			_: kinds = VehicleEra.train_consist(stage, hash3(world_seed, tr.id, 3))
		if max_cars > 0 and kinds.size() > max_cars:
			var short: Array[String] = []
			short.assign(kinds.slice(0, max_cars - 1))
			short.append(kinds[kinds.size() - 1])
			kinds = short
		tr.dive_s = dive_s
		var off := 0.0
		for name in kinds:
			var flip := name.ends_with("_rear")
			var kind := name.trim_suffix("_rear")
			var ln := VehicleKit.length_of(kind)
			tr.kinds.append(kind)
			tr.flips.append(flip)
			tr.lengths.append(ln)
			tr.offsets.append(off + ln * 0.5)
			off += ln + 0.25
		tr.total = off
		tr.vmax = VehicleKit.speed(tr.kinds[0])
		var rng := RandomNumberGenerator.new()
		rng.seed = hash3(world_seed, tr.id, 7)
		var pal := VehicleKit.palette(tr.kinds[0])
		tr.paint = pal[rng.randi_range(0, pal.size() - 1)]
		tr.height = 5.5 if mode == "monorail" else (0.15 if mode == "rail" else 0.02)
		var span := tr.total - 0.25
		if line.loop:
			tr.s = line.length * float(k) / float(maxi(count, 1))
		else:
			# One consist per line end to end; a second one starts at the far end.
			tr.dir = 1.0 if k % 2 == 0 else -1.0
			tr.s = span if tr.dir > 0.0 else line.length - span
		trains.append(tr)


func clear_trains() -> void:
	trains.clear()


func _step_train(tr: Train) -> void:
	tr.departed = false
	var line := tr.line
	if line == null or line.length < tr.total + 2.0:
		return
	if tr.dwell > 0.0:
		tr.dwell -= STEP
		if tr.dwell <= 0.0:
			tr.departed = true
			cues.append({"name": "%s_depart" % tr.mode, "pos": line.pos_at(tr.s)})
		return
	# Distance to the next halt: a station ahead or the end of the line.
	var to_halt := INF
	for st in tr.stops:
		var d := (st - tr.s) * tr.dir
		if line.loop:
			d = fposmod(d, line.length)
		if d > 0.3 and d < to_halt:
			to_halt = d
	if not line.loop:
		to_halt = minf(to_halt, (line.length - tr.s) if tr.dir > 0.0 else tr.s)
	var want := tr.vmax
	if to_halt < INF:
		want = minf(want, sqrt(2.0 * maxf(to_halt - 0.05, 0.0)) + 0.1)
	# Keep apart from the consist ahead on the same line.
	for other in trains:
		if other == tr or other.line != line or other.dir != tr.dir:
			continue
		var gap := (other.s - tr.s) * tr.dir - (other.total - 0.25)
		if line.loop:
			gap = fposmod((other.s - tr.s) * tr.dir, line.length) - (other.total - 0.25)
		if gap > -0.5 and gap < 14.0:
			want = minf(want, maxf(0.0, gap - 3.0) * 0.6)
	tr.v = maxf(0.0, tr.v + clampf(want - tr.v, -1.2 * STEP, 0.8 * STEP))
	var move := minf(tr.v * STEP, maxf(to_halt, 0.0))
	tr.s += move * tr.dir
	if line.loop:
		tr.s = fposmod(tr.s, line.length)
	if to_halt < INF and to_halt - move < 0.06 and tr.v < 0.4:
		tr.v = 0.0
		tr.dwell = 10.0 if tr.mode == "rail" else 7.0
		if not line.loop and ((tr.dir > 0.0 and tr.s >= line.length - 0.1) or (tr.dir < 0.0 and tr.s <= 0.1)):
			# Reverse in place: the last car leads back (push-pull).
			tr.s -= (tr.total - 0.25) * tr.dir
			tr.dir = -tr.dir
			tr.reversed = not tr.reversed
		cues.append({"name": "%s_halt" % tr.mode, "pos": line.pos_at(tr.s)})


## Centre of car k of a train and its heading (ground plane).
func train_car(tr: Train, k: int) -> Array:
	var off := tr.offsets[k]
	if tr.reversed:
		off = (tr.total - 0.25) - off
	var half := tr.lengths[k] * 0.4
	var s := tr.s - off * tr.dir
	var sa := s + half * tr.dir
	var sb := s - half * tr.dir
	var a := tr.line.pos_at(sa)
	var b := tr.line.pos_at(sb)
	var d := (a - b).normalized() if a.distance_squared_to(b) > 1e-8 else tr.line.dir_at(s) * tr.dir
	# The car's own front: flipped cars (rear cabs) and a reversed consist face back.
	var flip := tr.flips[k] != tr.reversed
	if flip:
		d = -d
	# [centre, heading, arc length at the car's front, at its back].
	return [(a + b) * 0.5, d, sb if flip else sa, sa if flip else sb]


## How far below the track's normal height arc length `s` lies (station
## lines dive into their tunnel; 0 elsewhere).
func depth_at(tr: Train, s: float) -> float:
	if tr.dive_s < 0.0:
		return 0.0
	return clampf((s - tr.dive_s) * DIVE, 0.0, DIVE_MAX)


# --- inspection (tests, tools) ---------------------------------------------------------------

## A comparable snapshot of every vehicle (determinism checks).
func snapshot() -> Array:
	var out: Array = []
	for a in agents:
		var p := sample(a, 0.0)
		out.append([a.id, a.kind, a.variant, a.state, snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(a.v, 0.001)])
	for tr in trains:
		out.append([tr.id, tr.kinds[0], snappedf(tr.s, 0.001), tr.dir])
	return out
