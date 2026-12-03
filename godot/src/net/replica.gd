class_name NetReplica
extends RefCounted
## Client side of the world sync (docs/specs/networking.md §5): a World built
## from a snapshot and kept current by deltas (in seq order) and position packets.

var world: World = null
var seq: int = -1
var schemas: Dictionary = {}
var last_positions_tick: int = -1
var error: String = ""


## Replaces the replica with a snapshot. Returns false (and sets `error`) when
## the bytes are not a valid snapshot of this build.
func load_snapshot(bytes: PackedByteArray) -> bool:
	var d := NetCodec.decode_snapshot(bytes)
	if d.has("error"):
		error = str(d["error"])
		return false
	world = d["world"]
	seq = int(d["seq"])
	schemas = d["schemas"]
	refresh_derived(world, {})
	last_positions_tick = -1
	error = ""
	return true


## Reads seq out of an encoded delta without applying it (-1 if malformed).
static func delta_seq(bytes: PackedByteArray) -> int:
	var body: Variant = _body(bytes)
	if body is Array and not (body as Array).is_empty() and typeof(body[0]) == TYPE_INT:
		return int(body[0])
	return -1


static func _body(bytes: PackedByteArray) -> Variant:
	if bytes.size() < 2 or bytes[0] != NetCodec.DELTA_VERSION:
		return null
	if bytes[1] == NetCodec.DELTA_FLAG_ZSTD:
		return NetCodec.unpack(bytes, 2)
	if bytes[1] != 0:
		return null
	return bytes_to_var(bytes.slice(2))


## Applies one delta. Returns the change summary {kind: {added, changed,
## removed}, terrain, nature, meta, tick, seq}; {"error": ...} when it can't be
## applied (malformed, or not the next seq: the caller then asks for a snapshot).
## Deltas at or before the current seq are skipped: {"skipped": true}.
func apply_delta(bytes: PackedByteArray) -> Dictionary:
	if world == null:
		return {"error": "no world"}
	var body: Variant = _body(bytes)
	if not (body is Array) or (body as Array).size() != 7:
		return {"error": "corrupt delta"}
	var b: Array = body
	if typeof(b[0]) != TYPE_INT or typeof(b[1]) != TYPE_INT or not (b[2] is Dictionary) \
			or not (b[3] is Array) or not (b[4] is Array) or not (b[5] is Dictionary) or not (b[6] is Array):
		return {"error": "corrupt delta"}
	var dseq := int(b[0])
	if dseq <= seq:
		return {"skipped": true}
	if dseq != seq + 1:
		return {"error": "delta gap: have %d, got %d" % [seq, dseq]}
	var changes := {"seq": dseq, "tick": int(b[1])}
	var meta: Dictionary = b[2]
	if not meta.is_empty():
		NetCodec.apply_meta(world, meta)
	changes["meta"] = meta.keys()
	# Terrain chunks.
	var terrain: Array = b[3]
	for c in terrain:
		if not (c is Array) or (c as Array).size() != 3:
			return {"error": "corrupt terrain chunk"}
		var ai := int(c[0])
		if ai < 0 or ai >= NetCodec.TERRAIN_ARRAYS.size():
			return {"error": "corrupt terrain chunk"}
		var name := NetCodec.TERRAIN_ARRAYS[ai]
		var arr: Variant = world.get(name)
		if int(c[1]) < 0:
			var n := int(c[2])
			if n < 0 or n > NetCodec.MAX_TERRAIN_LEN:
				return {"error": "corrupt terrain size"}
			arr.resize(n)
			world.set(name, arr)
			continue
		var data: Variant = c[2]
		if typeof(data) != typeof(arr):
			return {"error": "corrupt terrain chunk"}
		var start := int(c[1]) * NetCodec.TERRAIN_CHUNK
		if start + data.size() > NetCodec.MAX_TERRAIN_LEN:
			return {"error": "corrupt terrain chunk"}
		world.set(name, _patch(arr, start, data))
	changes["terrain"] = not terrain.is_empty()
	# Nature.
	var nature: Array = b[4]
	var nature_changed := false
	if nature.size() == 4:
		if not (nature[0] as Array).is_empty() or not (nature[1] as Array).is_empty():
			_apply_trees(nature[0], nature[1])
			nature_changed = true
		if not (nature[2] as Array).is_empty() or not (nature[3] as Array).is_empty():
			_apply_rocks(nature[2], nature[3])
			nature_changed = true
	changes["nature"] = nature_changed
	# Entities.
	var kinds: Dictionary = b[5]
	for kind in NetCodec.KINDS:
		if not kinds.has(kind):
			continue
		var k: Array = kinds[kind]
		if k.size() != 3:
			return {"error": "corrupt %s" % kind}
		var target: Dictionary = world.get(kind)
		var added: Array = []
		var changed: Array = []
		for entry in k[0]:
			# [id, part indices (empty = all), part bytes]
			var well_formed: bool = entry is Array and (entry as Array).size() == 3
			if not well_formed or not (entry[1] is PackedInt32Array) or not (entry[2] is Array):
				return {"error": "corrupt %s entry" % kind}
			var id := int(entry[0])
			var obj: Object = target.get(id)
			var is_new := obj == null
			if is_new:
				if not (entry[1] as PackedInt32Array).is_empty():
					return {"error": "partial %s %d for an unknown entity" % [kind, id]}
				obj = NetCodec.new_entity(kind)
			if not NetCodec.apply_parts(kind, obj, entry[1], entry[2]):
				return {"error": "corrupt %s entity" % kind}
			target[id] = obj
			if is_new:
				added.append(id)
			else:
				changed.append(id)
		var removed: Array = []
		for id in k[1]:
			if target.erase(int(id)):
				removed.append(int(id))
		for e in k[2]:
			var p: Person = target.get(int(e[0])) if kind == "people" else null
			if p != null:
				p.pos = e[1]
				p.prev_pos = e[1]
				p.facing = e[2]
				p.anim = e[3]
		changes[kind] = {"added": added, "changed": changed, "removed": removed}
	# Events: append the new log entries, keep the same bound as the host.
	var evs: Array = b[6]
	for e in evs:
		var ev: Variant = bytes_to_var(e) if e is PackedByteArray else null
		if not (ev is Dictionary):
			return {"error": "corrupt event"}
		world.events.append(ev)
	if world.events.size() > NetCodec.EVENTS_MAX:
		world.events = world.events.slice(world.events.size() - NetCodec.EVENTS_MAX)
	changes["events"] = evs.size()
	world.tick = int(b[1])
	seq = dseq
	refresh_derived(world, changes)
	return changes


## Rebuilds the host-only caches a replica lacks (they are NET_SKIP fields), so
## helpers like World.structure_at() work on clients too. `changes` = {} after a
## snapshot (rebuild everything) or a delta summary.
static func refresh_derived(w: World, changes: Dictionary) -> void:
	var full := changes.is_empty()
	var st: Dictionary = changes.get("structures", {})
	if (full or not st.is_empty()) and w.has_method("rebuild_occupancy"):
		w.call("rebuild_occupancy")
	var pe: Dictionary = changes.get("people", {})
	if (full or not (pe.get("added", []) as Array).is_empty() or not (pe.get("removed", []) as Array).is_empty()) \
			and w.has_method("mark_people_changed"):
		w.call("mark_people_changed")
	if "cache" in w and w.get("cache") is Dictionary:
		(w.get("cache") as Dictionary).clear()


static func _patch(arr: Variant, start: int, data: Variant) -> Variant:
	var out: Variant = arr
	if out.size() < start + data.size():
		out.resize(start + data.size())
	for i in data.size():
		out[start + i] = data[i]
	return out


func _apply_trees(removed: Array, added: Array) -> void:
	var drop := {}
	for k in removed:
		drop[k] = int(drop.get(k, 0)) + 1
	var tiles := PackedVector2Array()
	var kinds := PackedByteArray()
	for i in world.tree_tiles.size():
		var t := world.tree_tiles[i]
		var kind := world.tree_kinds[i] if i < world.tree_kinds.size() else 0
		var key := Vector3(t.x, t.y, kind)
		if int(drop.get(key, 0)) > 0:
			drop[key] = int(drop[key]) - 1
			continue
		tiles.append(t)
		kinds.append(kind)
	for k in added:
		var v: Vector3 = k
		tiles.append(Vector2(v.x, v.y))
		kinds.append(int(v.z))
	world.tree_tiles = tiles
	world.tree_kinds = kinds


func _apply_rocks(removed: Array, added: Array) -> void:
	var drop := {}
	for k in removed:
		drop[k] = int(drop.get(k, 0)) + 1
	var tiles := PackedVector2Array()
	for t in world.rock_tiles:
		if int(drop.get(t, 0)) > 0:
			drop[t] = int(drop[t]) - 1
			continue
		tiles.append(t)
	for k in added:
		tiles.append(k)
	world.rock_tiles = tiles


## Applies a positions packet; returns its tick or -1 (malformed or stale).
func apply_positions(bytes: PackedByteArray) -> int:
	if world == null:
		return -1
	var t := NetPositions.apply(world, bytes, true)
	if t >= 0:
		last_positions_tick = t
	return t


func state_hash() -> String:
	return NetCodec.world_hash(world) if world != null else ""
