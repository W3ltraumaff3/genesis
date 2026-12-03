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
	if not (body is Array) or (body as Array).size() != 6:
		return {"error": "corrupt delta"}
	var b: Array = body
	if typeof(b[0]) != TYPE_INT or typeof(b[1]) != TYPE_INT or not (b[2] is Dictionary) \
			or not (b[3] is Array) or not (b[4] is Array) or not (b[5] is Dictionary):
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
		var start := int(c[1]) * NetCodec.TERRAIN_CHUNK
		var data: Variant = c[2]
		match ai:
			0: world.height = _patch(world.height, start, data, world.size)
			1: world.ground = _patch(world.ground, start, data, world.size)
			2: world.fertility = _patch(world.fertility, start, data, world.size)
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
		var names: Array = schemas.get(kind, NetCodec.schema(kind))
		var added: Array = []
		var changed: Array = []
		for eb in k[0]:
			var id := NetCodec.entity_id(eb)
			var obj: Object = target.get(id)
			if obj == null:
				obj = NetCodec.new_entity(kind)
				added.append(id)
			else:
				changed.append(id)
			if not NetCodec.apply_entity(obj, eb, names):
				return {"error": "corrupt %s entity" % kind}
			target[id] = obj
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
	world.tick = int(b[1])
	seq = dseq
	return changes


static func _patch(arr: Variant, start: int, data: Variant, size: int) -> Variant:
	var out: Variant = arr
	var want := size * size
	if out.size() != want:
		out.resize(want)
	for i in data.size():
		if start + i < want:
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
