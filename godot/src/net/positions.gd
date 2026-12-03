class_name NetPositions
extends RefCounted
## Quantised people positions for the unreliable 10 Hz channel and the
## interest selection per client (docs/specs/networking.md §5.4).
##
## Packet: u8 version, u32 tick, u8 anim_count, anim strings (u8 len + utf8),
## u16 count, then per person (ids ascending): varint id delta, u16 x, u16 y,
## u8 facing, u8 anim index. x, y = tile coords * 64 (max error 1/128 tile).

const VERSION := 1
const SCALE := 64.0
const MAX_COORD := 65535
const SLOTS := 10                 # far people: one slot of ten per packet -> 1 Hz at 10 Hz
const INTEREST_RADIUS := 64.0     # tiles around the reported camera tile
const MAX_ENTRIES := 600
## People per packet: about 7 B each plus the header and anim names stays
## well under the 1392 B ENet MTU.
const PER_PACKET := 150
const MAX_ANIMS := 255
const SEND_INTERVAL_S := 0.1


static func quantize(pos: Vector2) -> Vector2i:
	return Vector2i(clampi(roundi(pos.x * SCALE), 0, MAX_COORD), clampi(roundi(pos.y * SCALE), 0, MAX_COORD))


static func dequantize(q: Vector2i) -> Vector2:
	return Vector2(q.x / SCALE, q.y / SCALE)


static func quantize_facing(f: float) -> int:
	if is_nan(f) or is_inf(f):
		return 0
	return posmod(roundi(f / TAU * 256.0), 256)


## Radians in [-PI, PI).
static func dequantize_facing(b: int) -> float:
	var f := b * TAU / 256.0
	return f - TAU if f >= PI else f


## Packed state used to skip unchanged near people.
static func state_key(p: Person) -> int:
	var q := quantize(p.pos)
	return q.x | (q.y << 16) | (quantize_facing(p.facing) << 32) | ((p.anim.hash() & 0x3FFF) << 40)


## entries: [[id, pos: Vector2, facing: float, anim: String], ...] (sorted here).
static func encode(tick: int, entries: Array) -> PackedByteArray:
	var list := entries.duplicate()
	list.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	if list.size() > MAX_ENTRIES:
		list.resize(MAX_ENTRIES)
	var anims: Array[String] = []
	var anim_index := {}
	for e in list:
		var a := str(e[3])
		if not anim_index.has(a) and anims.size() < MAX_ANIMS:
			anim_index[a] = anims.size()
			anims.append(a)
	var out := PackedByteArray()
	out.append(VERSION)
	_put_u32(out, tick)
	out.append(anims.size())
	for a in anims:
		var b := a.left(64).to_utf8_buffer()
		if b.size() > 255:
			b = b.slice(0, 255)
		out.append(b.size())
		out.append_array(b)
	_put_u16(out, list.size())
	var prev := 0
	for e in list:
		var id := int(e[0])
		_put_varint(out, maxi(0, id - prev))
		prev = id
		var q := quantize(e[1])
		_put_u16(out, q.x)
		_put_u16(out, q.y)
		out.append(quantize_facing(float(e[2])))
		out.append(int(anim_index.get(str(e[3]), 0)))
	return out


## {"tick": int, "entries": [[id, Vector2, facing, anim]]}, or {} when malformed.
static func decode(bytes: PackedByteArray) -> Dictionary:
	var r := [0]   # read offset, boxed so helpers can advance it
	if bytes.size() < 8 or bytes[0] != VERSION:
		return {}
	r[0] = 1
	var tick := bytes.decode_u32(1)
	r[0] = 5
	var n_anims := int(bytes[5])
	r[0] = 6
	var anims: Array[String] = []
	for i in n_anims:
		if r[0] >= bytes.size():
			return {}
		var l := int(bytes[r[0]])
		if r[0] + 1 + l > bytes.size():
			return {}
		anims.append(bytes.slice(r[0] + 1, r[0] + 1 + l).get_string_from_utf8())
		r[0] += 1 + l
	if r[0] + 2 > bytes.size():
		return {}
	var count := bytes.decode_u16(r[0])
	r[0] += 2
	var entries: Array = []
	var id := 0
	for i in count:
		var d := _get_varint(bytes, r)
		if d < 0 or r[0] + 6 > bytes.size():
			return {}
		id += d
		var q := Vector2i(bytes.decode_u16(r[0]), bytes.decode_u16(r[0] + 2))
		var facing := dequantize_facing(bytes[r[0] + 4])
		var ai := int(bytes[r[0] + 5])
		r[0] += 6
		entries.append([id, dequantize(q), facing, anims[ai] if ai < anims.size() else "idle"])
	return {"tick": tick, "entries": entries}


static func entry_of(p: Person) -> Array:
	return [p.id, p.pos, p.facing, p.anim]


## Every person (snapshot).
static func encode_all(world: World) -> PackedByteArray:
	var entries: Array = []
	for id in world.people:
		entries.append(entry_of(world.people[id]))
	return encode(world.tick, entries)


## Applies a packet to a replica. shift_prev: prev_pos becomes the old pos (for
## interpolation), else both are set to the received position. Returns the
## packet tick, or -1 for a malformed packet.
static func apply(world: World, bytes: PackedByteArray, shift_prev: bool = true) -> int:
	var d := decode(bytes)
	if d.is_empty():
		return -1
	for e in d["entries"]:
		var p: Person = world.people.get(int(e[0]))
		if p == null:
			continue
		var pos: Vector2 = e[1]
		p.prev_pos = p.pos if shift_prev else pos
		p.pos = pos
		p.facing = e[2]
		p.anim = e[3]
	return int(d["tick"])


## Interest selection for one client packet (see spec §5.4). `last_sent`
## (id -> state_key) is updated for the picked people. Returns ids ascending.
static func select(people: Dictionary, camera: Vector2, has_camera: bool, slot: int,
		last_sent: Dictionary, radius: float = INTEREST_RADIUS) -> Array[int]:
	var near: Array[int] = []
	var far: Array[int] = []
	var r2 := radius * radius
	for key in people:
		var id := int(key)
		var p: Person = people[key]
		var due := posmod(id, SLOTS) == slot
		if has_camera and p.pos.distance_squared_to(camera) <= r2:
			var k := state_key(p)
			if due or int(last_sent.get(id, -1)) != k:
				near.append(id)
				last_sent[id] = k
		elif due:
			far.append(id)
			last_sent[id] = state_key(p)
	var out: Array[int] = near
	if out.size() + far.size() > MAX_ENTRIES:
		far.resize(maxi(0, MAX_ENTRIES - out.size()))
	out.append_array(far)
	if out.size() > MAX_ENTRIES:
		out.resize(MAX_ENTRIES)
	out.sort()
	return out


## Builds one client's packet; empty when nobody is due. (Tests and budget
## estimates; Net sends build_packets(), which stay under the MTU.)
static func build_packet(world: World, camera: Vector2, has_camera: bool, slot: int,
		last_sent: Dictionary) -> PackedByteArray:
	var ids := select(world.people, camera, has_camera, slot, last_sent)
	if ids.is_empty():
		return PackedByteArray()
	var entries: Array = []
	for id in ids:
		entries.append(entry_of(world.people[id]))
	return encode(world.tick, entries)


## The packets for one client this interval, each at most PER_PACKET people so
## a packet stays under the ENet MTU (unreliable packets above it are fragmented
## and lost as a whole). Empty when nobody is due.
static func build_packets(world: World, camera: Vector2, has_camera: bool, slot: int,
		last_sent: Dictionary) -> Array[PackedByteArray]:
	var ids := select(world.people, camera, has_camera, slot, last_sent)
	var out: Array[PackedByteArray] = []
	var i := 0
	while i < ids.size():
		var entries: Array = []
		for k in range(i, mini(i + PER_PACKET, ids.size())):
			entries.append(entry_of(world.people[ids[k]]))
		out.append(encode(world.tick, entries))
		i += PER_PACKET
	return out


static func _put_u16(out: PackedByteArray, v: int) -> void:
	out.append(v & 0xFF)
	out.append((v >> 8) & 0xFF)


static func _put_u32(out: PackedByteArray, v: int) -> void:
	for i in 4:
		out.append((v >> (8 * i)) & 0xFF)


static func _put_varint(out: PackedByteArray, v: int) -> void:
	while v >= 0x80:
		out.append((v & 0x7F) | 0x80)
		v >>= 7
	out.append(v)


static func _get_varint(bytes: PackedByteArray, r: Array) -> int:
	var v := 0
	var shift := 0
	while true:
		if r[0] >= bytes.size() or shift > 35:
			return -1
		var b := int(bytes[r[0]])
		r[0] += 1
		v |= (b & 0x7F) << shift
		if b < 0x80:
			return v
		shift += 7
	return -1
