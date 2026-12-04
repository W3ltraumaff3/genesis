class_name SimEconData
extends RefCounted
## Read-only ECON data: economy.json, difficulty.json, powers.json,
## goals.json and scenarios.json (cached once, dotted-path access like
## SimCatalog.bal). Data files are part of the game, so this stays pure.

const FILES := {
	"economy": "res://src/data/economy.json",
	"difficulty": "res://src/data/difficulty.json",
	"powers": "res://src/data/powers.json",
	"goals": "res://src/data/goals.json",
	"scenarios": "res://src/data/scenarios.json",
	"ailife": "res://src/data/ailife.json",
}

static var _data: Dictionary = {}
static var _cache: Dictionary = {}


static func file(name: String) -> Dictionary:
	if not _data.has(name):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(FILES.get(name, ""))))
		if parsed is Dictionary:
			_data[name] = parsed
		else:
			push_error("SimEconData: cannot parse %s" % name)
			_data[name] = {}
	return _data[name]


## Value by "file.dotted.path", e.g. get_value("economy.trader.sell_premium").
static func get_value(path: String, fallback: Variant = null) -> Variant:
	if _cache.has(path):
		return _cache[path]
	var parts := path.split(".")
	var cur: Variant = file(parts[0])
	for k in range(1, parts.size()):
		if cur is Dictionary and (cur as Dictionary).has(parts[k]):
			cur = (cur as Dictionary)[parts[k]]
		else:
			return fallback
	_cache[path] = cur
	return cur


static func f(path: String, fallback: float = 0.0) -> float:
	return float(get_value(path, fallback))


static func i(path: String, fallback: int = 0) -> int:
	return int(get_value(path, fallback))


static func d(path: String) -> Dictionary:
	var v: Variant = get_value(path, {})
	return v if v is Dictionary else {}
