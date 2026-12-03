class_name NetCodec
extends RefCounted
## World <-> bytes (docs/specs/networking.md §5.2, §5.3).
##
## Entities are encoded by reflection over their script variables, so SIM can
## add fields without touching NET. Floats are snapped to a grid (idempotent),
## so host and client produce byte-identical encodings and the same hash.

const SNAPSHOT_MAGIC := "GNS"
const SNAPSHOT_VERSION := 2
const DELTA_VERSION := 2
const DELTA_FLAG_ZSTD := 1
const DELTA_COMPRESS_MIN := 512
## Decompression guard: never allocate more than this for one snapshot/delta.
const MAX_RAW_SIZE := 256 * 1024 * 1024

const KINDS: Array[String] = ["towns", "households", "people", "structures"]

## World fields with their own encoding (terrain, nature, entity maps, tick).
const WORLD_SPECIAL: Array[String] = ["height", "ground", "fertility", "water_surface", "tree_tiles", "tree_kinds",
		"rock_tiles", "towns", "households", "people", "structures", "tick"]
## Person fields that travel on the positions channel instead (§5.4).
const PERSON_VOLATILE: Array[String] = ["pos", "prev_pos", "facing", "anim"]

## Float grid per field (kind -> field -> step). Everything else: DEFAULT_STEP.
const DEFAULT_STEP := 1.0 / 64.0
const QUANT := {
	"people": {"needs": 1.0, "happiness": 0.5},
	"households": {"mood": 1.0},
	"towns": {"attractiveness": 0.5},
	"structures": {"progress": 1.0 / 256.0, "condition": 1.0},
	"world": {},
}

## Terrain arrays are diffed in chunks of this many elements.
const TERRAIN_CHUNK := 2048
## Per-tile arrays (size * size), synced exactly, diffed in chunks. Order is part of the format.
const TERRAIN_ARRAYS: Array[String] = ["height", "ground", "fertility", "water_surface"]
## Sanity cap for one terrain array (1024 x 1024 tiles).
const MAX_TERRAIN_LEN := 1024 * 1024

static var _schemas: Dictionary = {}   # kind -> Array[String]
static var _plans: Dictionary = {}     # kind -> [names, steps]


# --- Schemas ---------------------------------------------------------------------

static func new_entity(kind: String) -> Object:
	match kind:
		"towns": return Town.new()
		"households": return Household.new()
		"people": return Person.new()
		"structures": return Structure.new()
		"world": return World.new()
	return null


## Synced property names of a kind ("world" = World meta fields), id first.
static func schema(kind: String) -> Array[String]:
	if _schemas.has(kind):
		return _schemas[kind]
	var obj: Object = new_entity(kind)
	var names: Array[String] = schema_of(obj, kind) if obj != null else ([] as Array[String])
	_schemas[kind] = names
	return names


## The synced property names of one object (rules in networking.md §5.2).
static func schema_of(obj: Object, kind: String) -> Array[String]:
	var names: Array[String] = []
	var skip: Array = []
	var script: Script = obj.get_script()
	if script != null:
		var consts: Dictionary = script.get_script_constant_map()
		if consts.get("NET_SKIP") is Array:
			skip = consts["NET_SKIP"]
	for p in obj.get_property_list():
		var name: String = p["name"]
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		if name.begins_with("_") or skip.has(name) or int(p["type"]) == TYPE_OBJECT:
			continue
		if kind == "world" and WORLD_SPECIAL.has(name):
			continue
		if kind == "people" and PERSON_VOLATILE.has(name):
			continue
		var v: Variant = obj.get(name)
		if v is Object:
			continue
		if v is Array and (v as Array).is_typed() and (v as Array).get_typed_builtin() == TYPE_OBJECT:
			continue
		if v is Dictionary and (v as Dictionary).is_typed_value() and (v as Dictionary).get_typed_value_builtin() == TYPE_OBJECT:
			continue
		names.append(name)
	if names.has("id"):
		names.erase("id")
		names.push_front("id")
	return names


static func schemas() -> Dictionary:
	var out := {}
	for k in KINDS:
		out[k] = schema(k)
	out["world"] = schema("world")
	return out


# --- Quantisation ----------------------------------------------------------------

## Snaps floats (also inside vectors and containers) to `step`. Idempotent.
## Containers holding anything that may change are rebuilt untyped so host and
## client encode them the same way.
static func quant(v: Variant, step: float) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if is_nan(f) or is_inf(f):
				return 0.0
			return snappedf(f, step) + 0.0
		TYPE_VECTOR2:
			var a: Vector2 = v
			return Vector2(snappedf(a.x, step), snappedf(a.y, step))
		TYPE_VECTOR3:
			var b: Vector3 = v
			return Vector3(snappedf(b.x, step), snappedf(b.y, step), snappedf(b.z, step))
		TYPE_DICTIONARY:
			var d: Dictionary = v
			var out := {}
			for k in d:
				out[k] = quant(d[k], step)
			return out
		TYPE_ARRAY:
			var arr: Array = v
			if arr.is_typed():
				var t := arr.get_typed_builtin()
				if t != TYPE_FLOAT and t != TYPE_VECTOR2 and t != TYPE_VECTOR3 and t != TYPE_ARRAY \
						and t != TYPE_DICTIONARY and t != TYPE_NIL:
					return arr
			var out2: Array = []
			out2.resize(arr.size())
			for i in arr.size():
				out2[i] = quant(arr[i], step)
			return out2
	return v


## Sets a property, converting containers to the field's typed container.
static func set_prop(obj: Object, name: String, value: Variant) -> void:
	var cur: Variant = obj.get(name)
	if cur is Array and value is Array and (cur as Array).is_typed():
		var a: Array = (cur as Array).duplicate()
		a.assign(value)
		obj.set(name, a)
		return
	if cur is Dictionary and value is Dictionary and (cur as Dictionary).is_typed():
		var d: Dictionary = (cur as Dictionary).duplicate()
		d.assign(value)
		obj.set(name, d)
		return
	obj.set(name, value)


# --- Entities ----------------------------------------------------------------------

static func encode_entity(kind: String, obj: Object) -> PackedByteArray:
	var plan: Array = _plan(kind)
	var names: Array[String] = plan[0]
	var steps: PackedFloat32Array = plan[1]
	var values: Array = []
	values.resize(names.size())
	for i in names.size():
		var step := steps[i]
		values[i] = obj.get(names[i]) if step == 0.0 else quant(obj.get(names[i]), step)
	return var_to_bytes(values)


## [names, steps]: per field the float grid, 0 for types that never hold floats.
static func _plan(kind: String) -> Array:
	if _plans.has(kind):
		return _plans[kind]
	var names := schema(kind)
	var q: Dictionary = QUANT.get(kind, {})
	var steps := PackedFloat32Array()
	var obj: Object = new_entity(kind)
	var types := {}
	if obj != null:
		for p in obj.get_property_list():
			types[p["name"]] = int(p["type"])
	for n in names:
		var t: int = types.get(n, TYPE_NIL)
		var needs := t in [TYPE_NIL, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_ARRAY, TYPE_DICTIONARY]
		steps.append(float(q.get(n, DEFAULT_STEP)) if needs else 0.0)
	_plans[kind] = [names, steps]
	return _plans[kind]


## Applies an encoded entity to `obj` (`names` = the sender's schema). Returns
## false for malformed data.
static func apply_entity(obj: Object, bytes: PackedByteArray, names: Array) -> bool:
	var values: Variant = bytes_to_var(bytes)
	if not (values is Array) or (values as Array).size() != names.size():
		return false
	var arr: Array = values
	for i in names.size():
		var n: String = names[i]
		if n in obj:
			set_prop(obj, n, arr[i])
	return true


static func entity_id(bytes: PackedByteArray) -> int:
	var values: Variant = bytes_to_var(bytes)
	if values is Array and not (values as Array).is_empty() and typeof(values[0]) == TYPE_INT:
		return int(values[0])
	return 0


static func encode_meta(world: World) -> Dictionary:
	var out := {}
	var q: Dictionary = QUANT["world"]
	for n in schema("world"):
		out[n] = var_to_bytes(quant(world.get(n), q.get(n, DEFAULT_STEP)))
	return out


static func apply_meta(world: World, meta: Dictionary) -> void:
	# size first: other fields may depend on it.
	if meta.has("size"):
		set_prop(world, "size", bytes_to_var(meta["size"]))
	for n in meta:
		if n != "size" and str(n) in world:
			set_prop(world, str(n), bytes_to_var(meta[n]))


# --- Nature ------------------------------------------------------------------------

## Multiset of tree keys Vector3(x, y, kind) -> count.
static func tree_set(tiles: PackedVector2Array, kinds: PackedByteArray) -> Dictionary:
	var out := {}
	for i in tiles.size():
		var t := tiles[i]
		var key := Vector3(t.x, t.y, kinds[i] if i < kinds.size() else 0)
		out[key] = int(out.get(key, 0)) + 1
	return out


static func rock_set(tiles: PackedVector2Array) -> Dictionary:
	var out := {}
	for t in tiles:
		out[t] = int(out.get(t, 0)) + 1
	return out


## [removed keys, added keys] between two multisets (keys repeat per count).
static func multiset_diff(old: Dictionary, cur: Dictionary) -> Array:
	var removed: Array = []
	var added: Array = []
	for k in old:
		for i in int(old[k]) - int(cur.get(k, 0)):
			removed.append(k)
	for k in cur:
		for i in int(cur[k]) - int(old.get(k, 0)):
			added.append(k)
	return [removed, added]


static func sorted_keys(multiset: Dictionary) -> Array:
	var out: Array = []
	for k in multiset:
		for i in int(multiset[k]):
			out.append(k)
	out.sort()
	return out


# --- Hash ----------------------------------------------------------------------------

## MD5 over the canonical net state. `entities` = {kind: {id: bytes}}.
static func hash_parts(tick: int, meta: Dictionary, size: int, terrain: Array, trees: Dictionary,
		rocks: Dictionary, entities: Dictionary) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(var_to_bytes([tick, size]))
	var names: Array = meta.keys()
	names.sort()
	for n in names:
		ctx.update(str(n).to_utf8_buffer())
		ctx.update(meta[n])
	for arr in terrain:
		_update(ctx, arr if arr is PackedByteArray else arr.to_byte_array())
	ctx.update(var_to_bytes(sorted_keys(trees)))
	ctx.update(var_to_bytes(sorted_keys(rocks)))
	for kind in KINDS:
		var m: Dictionary = entities.get(kind, {})
		var ids: Array = m.keys()
		ids.sort()
		ctx.update(var_to_bytes(ids.size()))
		for id in ids:
			ctx.update(m[id])
	return ctx.finish().hex_encode()


static func _update(ctx: HashingContext, b: PackedByteArray) -> void:
	ctx.update(var_to_bytes(b.size()))
	if not b.is_empty():
		ctx.update(b)


static func encode_entities(world: World) -> Dictionary:
	var out := {}
	for kind in KINDS:
		var src: Dictionary = world.get(kind)
		var m := {}
		for id in src:
			m[int(id)] = encode_entity(kind, src[id])
		out[kind] = m
	return out


## Hash of a world as the net sees it (what a replica must match).
static func world_hash(world: World) -> String:
	return hash_parts(world.tick, encode_meta(world), world.size, terrain_of(world),
			tree_set(world.tree_tiles, world.tree_kinds), rock_set(world.rock_tiles), encode_entities(world))


## The terrain arrays of a world in TERRAIN_ARRAYS order (shared, not copied).
static func terrain_of(world: World) -> Array:
	var out: Array = []
	for n in TERRAIN_ARRAYS:
		out.append(world.get(n))
	return out


# --- Compression ---------------------------------------------------------------------

static func pack(payload: Variant) -> PackedByteArray:
	var raw := var_to_bytes(payload)
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## Inverse of pack(); null on malformed data.
static func unpack(bytes: PackedByteArray, offset: int = 0) -> Variant:
	if bytes.size() < offset + 4:
		return null
	var raw_size := bytes.decode_u32(offset)
	if raw_size <= 0 or raw_size > MAX_RAW_SIZE:
		return null
	var raw := bytes.slice(offset + 4).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return null
	return bytes_to_var(raw)


# --- Snapshot ------------------------------------------------------------------------

## Full snapshot from baseline parts (see NetDeltaTracker.snapshot()).
static func encode_snapshot(seq: int, tick: int, meta: Dictionary, size: int, terrain: Array,
		tree_tiles: PackedVector2Array, tree_kinds: PackedByteArray, rock_tiles: PackedVector2Array,
		entities: Dictionary, positions: PackedByteArray) -> PackedByteArray:
	var ents := {}
	for kind in KINDS:
		var m: Dictionary = entities.get(kind, {})
		var ids: Array = m.keys()
		ids.sort()
		var list: Array = []
		for id in ids:
			list.append(m[id])
		ents[kind] = list
	var payload: Array = [seq, tick, schemas(), meta, [size] + terrain,
			[tree_tiles, tree_kinds, rock_tiles], ents, positions]
	var out := SNAPSHOT_MAGIC.to_ascii_buffer()
	out.append(SNAPSHOT_VERSION)
	out.append_array(pack(payload))
	return out


## Convenience: snapshot of a world as it is now.
static func snapshot_of(world: World, seq: int = 0) -> PackedByteArray:
	return encode_snapshot(seq, world.tick, encode_meta(world), world.size, terrain_of(world),
			world.tree_tiles, world.tree_kinds, world.rock_tiles, encode_entities(world),
			NetPositions.encode_all(world))


## Decodes a snapshot into {world, seq, schemas} or {error}.
static func decode_snapshot(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8 or bytes.slice(0, 3).get_string_from_ascii() != SNAPSHOT_MAGIC:
		return {"error": "not a snapshot"}
	if bytes[3] != SNAPSHOT_VERSION:
		return {"error": "snapshot version %d, expected %d" % [bytes[3], SNAPSHOT_VERSION]}
	var payload: Variant = unpack(bytes, 4)
	if not (payload is Array) or (payload as Array).size() != 8:
		return {"error": "corrupt snapshot"}
	var p: Array = payload
	if typeof(p[0]) != TYPE_INT or typeof(p[1]) != TYPE_INT or not (p[2] is Dictionary) \
			or not (p[3] is Dictionary) or not (p[4] is Array) or not (p[5] is Array) or not (p[6] is Dictionary):
		return {"error": "corrupt snapshot"}
	var their: Dictionary = p[2]
	var err := check_schemas(their)
	if err != "":
		return {"error": err}
	var world := World.new()
	apply_meta(world, p[3])
	var terrain: Array = p[4]
	if terrain.size() != 1 + TERRAIN_ARRAYS.size():
		return {"error": "corrupt terrain"}
	world.size = int(terrain[0])
	for i in TERRAIN_ARRAYS.size():
		var n := TERRAIN_ARRAYS[i]
		if typeof(terrain[i + 1]) != typeof(world.get(n)):
			return {"error": "corrupt terrain %s" % n}
		world.set(n, terrain[i + 1])
	var nature: Array = p[5]
	if nature.size() != 3:
		return {"error": "corrupt nature"}
	world.tree_tiles = nature[0]
	world.tree_kinds = nature[1]
	world.rock_tiles = nature[2]
	world.tick = int(p[1])
	var ents: Dictionary = p[6]
	for kind in KINDS:
		var names: Array = their.get(kind, [])
		var target: Dictionary = world.get(kind)
		for b in ents.get(kind, []):
			var obj: Object = new_entity(kind)
			if not apply_entity(obj, b, names):
				return {"error": "corrupt %s entity" % kind}
			target[int(obj.get("id"))] = obj
	if p[7] is PackedByteArray:
		NetPositions.apply(world, p[7], false)
	return {"world": world, "seq": int(p[0]), "schemas": their}


## "" when the sender's schemas match ours (same build), else the reason.
static func check_schemas(their: Dictionary) -> String:
	var ours := schemas()
	for kind in ours:
		var a: Array = ours[kind]
		var b: Variant = their.get(kind)
		if not (b is Array) or not _same_names(a, b):
			return "schema of %s differs (host %s, here %s)" % [kind, b, a]
	return ""


static func _same_names(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if str(a[i]) != str(b[i]):
			return false
	return true
