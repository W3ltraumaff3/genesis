class_name SimRng
extends RefCounted
## Seeded random streams, one per simulation system ("worldgen", "people",
## "ai", "names", "events", ...). Each stream is derived from the world seed and
## the stream name, so adding a new system never shifts the numbers another
## system draws. Streams are created lazily; their state is part of the saved
## and hashed world state.

var world_seed: int = 0
var _streams: Dictionary = {}   ## String -> RandomNumberGenerator


func _init(seed_value: int = 0) -> void:
	world_seed = seed_value


## The stream for one system. Always use the same name for the same system.
func stream(name: String) -> RandomNumberGenerator:
	var r: RandomNumberGenerator = _streams.get(name)
	if r == null:
		r = RandomNumberGenerator.new()
		r.seed = derive_seed(world_seed, name)
		_streams[name] = r
	return r


## SplitMix64-style mixing of a base seed and a stream name.
static func derive_seed(base: int, name: String) -> int:
	var z: int = base ^ (int(name.hash()) * -7046029254386353131)   # 0x9E3779B97F4A7C15
	z = (z ^ (z >> 30)) * -4658895280553007687   # 0xBF58476D1CE4E5B9
	z = (z ^ (z >> 27)) * -7723592293110705685   # 0x94D049BB133111EB
	return z ^ (z >> 31)


## Deterministic integer hash of a few ints (for per-entity noise without
## consuming stream state, e.g. a standing offset per person).
static func hash_ints(a: int, b: int = 0, c: int = 0) -> int:
	var z: int = a * 73856093 ^ b * 19349663 ^ c * 83492791
	z = (z ^ (z >> 16)) * 0x45d9f3b
	z = (z ^ (z >> 16)) * 0x45d9f3b
	return (z ^ (z >> 16)) & 0x7FFFFFFFFFFFFFFF


## Uniform 0..1 from hash_ints.
static func hash01(a: int, b: int = 0, c: int = 0) -> float:
	return float(hash_ints(a, b, c) % 100003) / 100003.0


func to_dict() -> Dictionary:
	var out := {"seed": world_seed, "streams": {}}
	var names: Array = _streams.keys()
	names.sort()
	for n in names:
		var r: RandomNumberGenerator = _streams[n]
		out["streams"][n] = [r.seed, r.state]
	return out


static func from_dict(d: Dictionary) -> SimRng:
	var out := SimRng.new(int(d.get("seed", 0)))
	var streams: Dictionary = d.get("streams", {})
	var names: Array = streams.keys()
	names.sort()
	for n in names:
		var pair: Array = streams[n]
		var r := RandomNumberGenerator.new()
		r.seed = int(pair[0])
		r.state = int(pair[1])
		out._streams[str(n)] = r
	return out
