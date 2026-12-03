class_name TrafficSim
extends RefCounted
## View-only street traffic (graphics.md §7). Pure and deterministic: vehicles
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

const STEP := 1.0 / 15.0
const MAX_STEPS := 8                 ## per update (a long frame does not snowball)
const HISTORY := 7                   ## tiles of path kept behind each vehicle
const ACCEL := 1.6
const DECEL := 4.0
const GAP := 0.7                     ## metres kept to the vehicle ahead
const JUNCTION_PATIENCE := 4.0       ## s waiting before a blocked junction is entered anyway
const PARK_CHANCE := 0.07            ## per kerb tile passed
const PARK_TIME := Vector2(8.0, 30.0)
const KERB := 0.42                   ## extra lateral offset of a parked vehicle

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
	var segs: Array = []              ## [p0, p1, p2, len] per tile in `tiles` except the last
	var u := 0.0                      ## metres into the current tile (segs[-1])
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

	func cur() -> Vector2i:
		return tiles[tiles.size() - 2]

	func nxt() -> Vector2i:
		return tiles[tiles.size() - 1]

	func prev() -> Vector2i:
		return tiles[tiles.size() - 3] if tiles.size() >= 3 else cur()

	func seg() -> Array:
		return segs[segs.size() - 1]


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
	a.lane = clampf(w * 0.5 - 0.25, 0.18, 0.5)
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
	a.segs = []
	for i in range(0, a.tiles.size() - 1):
		var p := a.tiles[i - 1] if i > 0 else a.tiles[i]
		a.segs.append(TrackLine.curve(p, a.tiles[i], a.tiles[i + 1], a.lane))
	a.u = a.rng.randf() * float(a.seg()[3])
	a.v = 0.0
	if graph.parking[graph.idx(a.cur())] == 1 and a.rng.randf() < VehicleEra.PARKED_SHARE[a.era] * 3.0 and not _parked.has(graph.idx(a.cur())):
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
	var nb := graph.neighbours(cur)
	var opts: Array[Vector2i] = []
	var weights: Array[float] = []
	var din := cur - prev
	var total := 0.0
	for n2 in nb:
		if n2 == prev and nb.size() > 1:
			continue
		var w := 1.0
		if n2 - cur == din:
			w = 2.5
		if absi(n2.x - cur.x) + absi(n2.y - cur.y) == 2:
			w *= 0.6
		if a.town != 0 and graph.town[graph.idx(n2)] != a.town:
			w *= 0.12
		if graph.is_open(n2):
			w *= 0.25
		opts.append(n2)
		weights.append(w)
		total += w
	if opts.is_empty():
		return prev if prev != cur else cur
	var r := a.rng.randf() * total
	for i in opts.size():
		r -= weights[i]
		if r <= 0.0:
			return opts[i]
	return opts[opts.size() - 1]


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


func step() -> void:
	steps += 1
	time += STEP
	if graph != null and not agents.is_empty():
		_step_agents()
	for tr in trains:
		_step_train(tr)


func _step_agents() -> void:
	# Bucket fronts and rears by tile for the look-ahead.
	var buckets := {}
	var fronts: Array[Vector2] = []
	var rears: Array[Vector2] = []
	var heads: Array[Vector2] = []
	for i in agents.size():
		var a := agents[i]
		var f := sample(a, 0.0)
		var r := sample(a, a.length)
		fronts.append(f)
		rears.append(r)
		heads.append((f - r).normalized() if f.distance_squared_to(r) > 1e-6 else Vector2(0, -1))
		for p in [f, r, (f + r) * 0.5]:
			var k := _bucket(p)
			if not buckets.has(k):
				buckets[k] = []
			if not (buckets[k] as Array).has(i):
				(buckets[k] as Array).append(i)
	for i in agents.size():
		var a := agents[i]
		match a.state:
			PARKED:
				a.v = 0.0
				a.braking = false
				a.timer -= STEP
				if a.timer <= 0.0:
					a.state = LEAVING
				continue
			PARKING:
				a.kerb = minf(KERB, a.kerb + STEP * 0.5)
				a.v = maxf(0.0, a.v - DECEL * STEP)
				a.u = minf(a.u + a.v * STEP, float(a.seg()[3]) - 0.05)
				a.braking = true
				if a.v <= 0.01 and a.kerb >= KERB:
					a.state = PARKED
				continue
			LEAVING:
				a.kerb = maxf(0.0, a.kerb - STEP * 0.4)
				if a.kerb <= 0.0:
					a.state = DRIVE
					if int(_parked.get(a.parked_at, -1)) == a.id:
						_parked.erase(a.parked_at)
					a.parked_at = -1
				continue
		_drive(a, i, fronts, rears, heads, buckets)


func _bucket(p: Vector2) -> int:
	return int(floor(p.y / World.TILE_SIZE)) * 4096 + int(floor(p.x / World.TILE_SIZE))


func _drive(a: Agent, i: int, fronts: Array[Vector2], rears: Array[Vector2], heads: Array[Vector2], buckets: Dictionary) -> void:
	var sg := a.seg()
	var seg_len: float = sg[3]
	var want := a.vmax
	var turning := (a.nxt() - a.cur()) != (a.cur() - a.prev())
	if turning:
		want *= 0.6
	var f := fronts[i]
	var h := heads[i]
	var look := maxf(2.2, a.v * 1.4 + 1.6)
	# The vehicle ahead in the same lane.
	var seen := {}
	for p in [f, f + h * look * 0.5, f + h * look]:
		var k := _bucket(p)
		for j: int in buckets.get(k, []):
			if j == i or seen.has(j):
				continue
			seen[j] = true
			var b := agents[j]
			if b.state == PARKED or (b.state != DRIVE and b.kerb > KERB * 0.6):
				continue
			if heads[j].dot(h) < 0.2:
				continue
			for q in [rears[j], (rears[j] + fronts[j]) * 0.5]:
				var rel: Vector2 = q - f
				var along := rel.dot(h)
				if along <= -0.2 or along > look:
					continue
				var side := absf(rel.cross(h))
				if side > 0.75:
					continue
				var gap := along - GAP
				want = minf(want, maxf(0.0, gap) * 1.3)
	# Villagers on the next tiles: crawl.
	if not _walkers.is_empty():
		if _walkers.has(graph.idx(a.nxt())) or (_walkers.has(graph.idx(a.cur())) and a.u < seg_len * 0.5):
			want = minf(want, maxf(0.35, a.vmax * 0.3))
	# Junctions: one vehicle in the junction tile at a time.
	var blocked := false
	var nx := a.nxt()
	var ni := graph.idx(nx)
	var stop_dist := a.v * a.v / (2.0 * DECEL) + 0.6
	if graph.degree(nx) >= 3 and seg_len - a.u < stop_dist + 0.4:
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
	var dv := clampf(want - a.v, -DECEL * STEP, ACCEL * STEP)
	a.braking = dv < -0.02 or a.v < 0.05
	a.v = maxf(0.0, a.v + dv)
	var move := a.v * STEP
	if blocked:
		move = minf(move, maxf(0.0, seg_len - 0.05 - a.u))
	a.u += move
	a.odo += move
	a.waited = a.waited + STEP if a.v < 0.05 else 0.0
	while a.u >= float(a.seg()[3]):
		a.u -= float(a.seg()[3])
		_advance(a)


func _advance(a: Agent) -> void:
	var cur := a.nxt()
	var prev := a.cur()
	var nx := _choose(a, cur, prev)
	a.tiles.append(nx)
	a.segs.append(TrackLine.curve(prev, cur, nx, a.lane))
	while a.tiles.size() > HISTORY + 1:
		a.tiles.pop_front()
		a.segs.pop_front()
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
	if graph.parking[ci] == 1 and not _parked.has(ci) and a.reserved < 0 and graph.degree(cur) <= 2 and a.rng.randf() < PARK_CHANCE:
		a.state = PARKING
		a.timer = a.rng.randf_range(PARK_TIME.x, PARK_TIME.y)
		a.parked_at = ci
		_parked[ci] = a.id


## Position on the ground (x, z metres) `back` metres behind the front.
func sample(a: Agent, back: float) -> Vector2:
	var k := a.segs.size() - 1
	var u := a.u - back
	while u < 0.0 and k > 0:
		k -= 1
		u += float(a.segs[k][3])
	var sg: Array = a.segs[k]
	var ln: float = sg[3]
	var p: Vector2
	var d: Vector2
	if u < 0.0:
		d = TrackLine.bezier_dir(sg[0], sg[1], sg[2], 0.0)
		p = (sg[0] as Vector2) + d * u
	else:
		var t := clampf(u / maxf(ln, 1e-4), 0.0, 1.0)
		p = TrackLine.bezier(sg[0], sg[1], sg[2], t)
		d = TrackLine.bezier_dir(sg[0], sg[1], sg[2], t)
	if a.kerb > 0.0:
		p += TrackLine.right_of(d) * a.kerb
	return p


## Light bits for the shader: 1 lamps, 2 braking.
func light_bits(a: Agent) -> int:
	return (1 if VehicleKit.lights(a.kind) != "" else 0) | (2 if a.braking and a.state != PARKED else 0)


# --- trains, trams and monorail ------------------------------------------------------------

## Puts consists on a line: `count` trains spread along it. `stops`: arc
## lengths where they halt. `stage`: the era of the cars.
func add_trains(line: TrackLine, mode: String, stage: int, count: int, stops: PackedFloat32Array, id_base: int) -> void:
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
	var a := tr.line.pos_at(s + half * tr.dir)
	var b := tr.line.pos_at(s - half * tr.dir)
	var d := (a - b).normalized() if a.distance_squared_to(b) > 1e-8 else tr.line.dir_at(s) * tr.dir
	# The car's own front: flipped cars (rear cabs) and a reversed consist face back.
	if tr.flips[k] != tr.reversed:
		d = -d
	return [(a + b) * 0.5, d]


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
