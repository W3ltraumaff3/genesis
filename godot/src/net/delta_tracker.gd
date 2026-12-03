class_name NetDeltaTracker
extends RefCounted
## Host side of the world sync (docs/specs/networking.md §5.1-5.3): the baseline
## of what clients have been sent, the diff against the live world, and a
## backlog of recent deltas for reconnects.

const BACKLOG := 480
## Entity parts with a cadence (NetCodec.CADENCE) are diffed every that many
## rounds; a full step() diffs everything.
const SLOW_EVERY := NetCodec.SLOW_CADENCE

var seq: int = 0
var tick: int = 0
var size: int = 0
var meta: Dictionary = {}           # name -> bytes
var terrain: Array = []            # own copies, NetCodec.TERRAIN_ARRAYS order
var tree_tiles := PackedVector2Array()
var tree_kinds := PackedByteArray()
var rock_tiles := PackedVector2Array()
var trees: Dictionary = {}          # multiset Vector3(x, y, kind) -> count
var rocks: Dictionary = {}          # multiset Vector2 -> count
var entities: Dictionary = {}       # kind -> {id: parts (Array of PackedByteArray)}
var events: Array = []              # encoded log entries, last NetCodec.EVENTS_MAX
var events_last_id: int = 0
var active := false
var rounds: int = 0

var _round: Dictionary = {}         # time-sliced diff in progress (see advance())
var _round_kinds: Dictionary = {}
var _round_summary: Dictionary = {}
var _backlog: Array = []            # [[seq, bytes], ...] oldest first
var _hash_cache := ""
var _hash_seq := -1


## Takes the whole world as the new baseline (first client, new world, size change).
func reset(world: World) -> void:
	seq += 1
	tick = world.tick
	size = world.size
	meta = NetCodec.encode_meta(world)
	# Packed arrays are shared by reference: keep our own copies.
	terrain = []
	for arr in NetCodec.terrain_of(world):
		terrain.append(arr.duplicate())
	tree_tiles = world.tree_tiles.duplicate()
	tree_kinds = world.tree_kinds.duplicate()
	rock_tiles = world.rock_tiles.duplicate()
	trees = NetCodec.tree_set(tree_tiles, tree_kinds)
	rocks = NetCodec.rock_set(rock_tiles)
	entities = NetCodec.encode_entities(world)
	events = NetCodec.encode_events(world.events)
	events_last_id = NetCodec.event_id(world.events.back()) if not world.events.is_empty() else 0
	_backlog.clear()
	_hash_seq = -1
	_cancel_round()
	active = true


func clear() -> void:
	active = false
	entities = {}
	meta = {}
	trees = {}
	rocks = {}
	events = []
	events_last_id = 0
	_backlog.clear()
	_hash_seq = -1
	_cancel_round()


func _cancel_round() -> void:
	_round = {}
	_round_kinds = {}
	_round_summary = {}


## True when the world can't be expressed as a delta (size changed).
func needs_reset(world: World) -> bool:
	return not active or world.size != size


## Diffs the world against the baseline and advances it, all in one go.
## Returns the encoded delta, or an empty array if nothing (not even the tick)
## changed. `changes_out` receives the summary for local listeners.
## A full step also diffs the parts with a cadence.
func step(world: World, changes_out: Dictionary = {}) -> PackedByteArray:
	if _round.is_empty():
		_round = _new_round(true)
	else:
		_round["round_no"] = -1   # kinds still to visit; visited ones wait for the next round
	return advance(world, -1, changes_out)


func _new_round(full: bool) -> Dictionary:
	rounds += 1
	return {"kind": 0, "keys": null, "pos": 0, "new": {}, "acc": {}, "round_no": -1 if full else rounds}


## True while a time-sliced diff round is running.
func round_active() -> bool:
	return not _round.is_empty()


## Time-sliced step: diffs entities for at most `budget_usec` (-1 = no limit)
## and returns null while the round is unfinished, else the delta bytes (empty
## when nothing changed). Entities are encoded at the moment they are visited,
## so a round may mix states from consecutive ticks; the baseline always equals
## exactly what was sent, which is all the checksum relies on.
func advance(world: World, budget_usec: int, changes_out: Dictionary = {}) -> Variant:
	if _round.is_empty():
		_round = _new_round(false)
	var deadline := Time.get_ticks_usec() + budget_usec if budget_usec >= 0 else -1
	var count := 0
	while int(_round["kind"]) < NetCodec.KINDS.size():
		var kind: String = NetCodec.KINDS[int(_round["kind"])]
		var src: Dictionary = world.get(kind)
		if _round["keys"] == null:
			_round["keys"] = src.keys()
			_round["pos"] = 0
			_round["new"] = {}
			_round["acc"] = {"changed": [], "added": [], "changed_ids": [], "added_pos": []}
		var keys: Array = _round["keys"]
		var new_m: Dictionary = _round["new"]
		var acc: Dictionary = _round["acc"]
		var base_m: Dictionary = entities.get(kind, {})
		var pos: int = _round["pos"]
		var round_no: int = _round["round_no"]
		while pos < keys.size():
			var key: Variant = keys[pos]
			pos += 1
			var obj: Object = src.get(key)
			if obj == null:
				continue
			var id := int(key)
			var old: Variant = base_m.get(id)
			if old == null:
				var all := NetCodec.encode_parts(kind, obj)
				new_m[id] = all
				acc["changed"].append([id, PackedInt32Array(), all])
				acc["added"].append(id)
				if kind == "people":
					acc["added_pos"].append(NetPositions.entry_of(obj))
			else:
				var prev: Array = old
				var cur := NetCodec.encode_parts(kind, obj, prev, round_no)
				new_m[id] = cur
				var idxs := PackedInt32Array()
				var bytes: Array = []
				for pi in cur.size():
					if pi >= prev.size() or cur[pi] != prev[pi]:
						idxs.append(pi)
						bytes.append(cur[pi])
				if not idxs.is_empty():
					acc["changed"].append([id, idxs, bytes])
					acc["changed_ids"].append(id)
			count += 1
			if deadline >= 0 and count % 16 == 0 and Time.get_ticks_usec() > deadline:
				_round["pos"] = pos
				return null
		var removed: Array = []
		for id in base_m:
			if not new_m.has(id):
				removed.append(int(id))
		entities[kind] = new_m
		if not (acc["changed"] as Array).is_empty() or not removed.is_empty():
			_round_kinds[kind] = [acc["changed"], removed, acc["added_pos"]]
			_round_summary[kind] = {"added": acc["added"], "changed": acc["changed_ids"], "removed": removed}
		_round["kind"] = int(_round["kind"]) + 1
		_round["keys"] = null
	_round = {}
	var kinds := _round_kinds
	var summary := _round_summary
	_round_kinds = {}
	_round_summary = {}
	for k in summary:
		changes_out[k] = summary[k]

	var meta_changed := {}
	var cur_meta := NetCodec.encode_meta(world)
	for n in cur_meta:
		if not meta.has(n) or meta[n] != cur_meta[n]:
			meta_changed[n] = cur_meta[n]
	meta = cur_meta

	var terrain_chunks: Array = []
	var cur_arrays := NetCodec.terrain_of(world)
	for ai in cur_arrays.size():
		var cur: Variant = cur_arrays[ai]
		var base: Variant = terrain[ai]
		if cur == base:
			continue
		var n: int = cur.size()
		if n != base.size():
			terrain_chunks.append([ai, -1, n])   # resize first
		var chunk := 0
		while chunk * NetCodec.TERRAIN_CHUNK < n:
			var a := chunk * NetCodec.TERRAIN_CHUNK
			var b := mini(a + NetCodec.TERRAIN_CHUNK, n)
			var cs: Variant = cur.slice(a, b)
			if base.size() != n or cs != base.slice(a, b):
				terrain_chunks.append([ai, chunk, cs])
			chunk += 1
		terrain[ai] = cur.duplicate()

	var nature: Array = [[], [], [], []]
	var nature_changed := false
	if world.tree_tiles != tree_tiles or world.tree_kinds != tree_kinds:
		var cur_trees := NetCodec.tree_set(world.tree_tiles, world.tree_kinds)
		var d := NetCodec.multiset_diff(trees, cur_trees)
		nature[0] = d[0]
		nature[1] = d[1]
		trees = cur_trees
		tree_tiles = world.tree_tiles.duplicate()
		tree_kinds = world.tree_kinds.duplicate()
		nature_changed = not (d[0] as Array).is_empty() or not (d[1] as Array).is_empty()
	if world.rock_tiles != rock_tiles:
		var cur_rocks := NetCodec.rock_set(world.rock_tiles)
		var d2 := NetCodec.multiset_diff(rocks, cur_rocks)
		nature[2] = d2[0]
		nature[3] = d2[1]
		rocks = cur_rocks
		rock_tiles = world.rock_tiles.duplicate()
		nature_changed = nature_changed or not (d2[0] as Array).is_empty() or not (d2[1] as Array).is_empty()

	# Events: append-only by id; send the new ones, trim like the client does.
	var new_events: Array = []
	if not world.events.is_empty() and NetCodec.event_id(world.events.back()) > events_last_id:
		for e in world.events:
			if NetCodec.event_id(e) > events_last_id:
				new_events.append(var_to_bytes(NetCodec.quant(e, NetCodec.DEFAULT_STEP)))
		events_last_id = NetCodec.event_id(world.events.back())
		events.append_array(new_events)
		if events.size() > NetCodec.EVENTS_MAX:
			events = events.slice(events.size() - NetCodec.EVENTS_MAX)

	var tick_changed := world.tick != tick
	tick = world.tick
	var quiet: bool = meta_changed.is_empty() and terrain_chunks.is_empty() and not nature_changed
	if quiet and kinds.is_empty() and new_events.is_empty() and not tick_changed:
		return PackedByteArray()
	changes_out["terrain"] = not terrain_chunks.is_empty()
	changes_out["nature"] = nature_changed
	changes_out["meta"] = meta_changed.keys()
	changes_out["events"] = new_events.size()
	seq += 1
	var body := var_to_bytes([seq, tick, meta_changed, terrain_chunks, nature, kinds, new_events])
	var out := PackedByteArray([NetCodec.DELTA_VERSION, 0])
	if body.size() >= NetCodec.DELTA_COMPRESS_MIN:
		out[1] = NetCodec.DELTA_FLAG_ZSTD
		var raw_size := PackedByteArray()
		raw_size.resize(4)
		raw_size.encode_u32(0, body.size())
		out.append_array(raw_size)
		out.append_array(body.compress(FileAccess.COMPRESSION_ZSTD))
	else:
		out.append_array(body)
	_backlog.append([seq, out])
	if _backlog.size() > BACKLOG:
		_backlog.pop_front()
	return out


## Deltas after `after_seq` up to now, or null when the backlog doesn't reach back.
func deltas_since(after_seq: int) -> Variant:
	if not active or after_seq > seq or after_seq < 0:
		return null
	if after_seq == seq:
		return []
	if _backlog.is_empty() or int(_backlog[0][0]) > after_seq + 1:
		return null
	var out: Array = []
	for e in _backlog:
		if int(e[0]) > after_seq:
			out.append(e[1])
	return out


## Snapshot of the baseline (people positions taken from the live world).
func snapshot(world: World) -> PackedByteArray:
	return NetCodec.encode_snapshot(seq, tick, meta, size, terrain, tree_tiles,
			tree_kinds, rock_tiles, entities, NetPositions.encode_all(world), events)


## Hash of the baseline: what every synced client must have at `seq`.
func state_hash() -> String:
	if _hash_seq != seq:
		_hash_cache = NetCodec.hash_parts(tick, meta, size, terrain, trees, rocks, entities, events)
		_hash_seq = seq
	return _hash_cache
