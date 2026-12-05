class_name SimCatalog
extends RefCounted
## Read-only game data: the building catalog (buildings.json), balance values
## (balance.json) and name lists (names.json). Loaded once and cached.
## Data files are part of the game (res://), so reading them keeps the
## simulation pure.

const BUILDINGS_PATH := "res://src/data/buildings.json"
const BALANCE_PATH := "res://src/data/balance.json"
const NAMES_PATH := "res://src/data/names.json"

## Stage ids in order; index == Town.Tier value (plans/PROGRESSION_PLAN.md §2).
## The field is still called `tier` (contract); players see "stages".
const TIER_IDS: Array[String] = ["camp", "hamlet", "village", "market_town", "town", "city", "industrial_city",
	"electric_city", "metropolis", "megacity"]
## Era of each stage (index == stage).
const ERAS: Array[String] = ["medieval", "medieval", "medieval", "medieval", "medieval", "early_modern", "industrial",
	"electric", "modern", "modern"]

## The player's materials (at most eight, plan §2 "Goods budget"): stocks,
## pantries, construction costs, traders and trade between towns.
const GOODS: Array[String] = ["food", "wood", "stone", "tools", "goods", "bricks", "steel", "concrete"]
## Intermediates that stay inside their production chain (Town.chain): never
## in costs, the materials bar, traders or trade between towns.
const CHAIN_GOODS: Array[String] = ["clay", "ore", "sand", "wool", "coal"]

## Categories that never need road access and don't block walking.
const OPEN_CATEGORIES: Array[String] = ["roads", "decoration"]

static var _buildings: Dictionary = {}
static var _building_order: Array[String] = []
static var _balance: Dictionary = {}
static var _names: Dictionary = {}
static var _bal_cache: Dictionary = {}


static func _load_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("SimCatalog: cannot parse %s" % path)
	return {}


static func _ensure() -> void:
	if not _buildings.is_empty():
		return
	var data := _load_json(BUILDINGS_PATH)
	for b in data.get("buildings", []):
		var entry: Dictionary = b
		var id: String = entry["id"]
		var size: Array = entry.get("size", [1, 1])
		entry["w"] = int(size[0])
		entry["h"] = int(size[1])
		entry["tier_index"] = maxi(0, TIER_IDS.find(str(entry.get("tier", "hamlet"))))
		entry["coming_later"] = bool(entry.get("coming_later", false))
		var cost: Dictionary = {}
		var raw_cost: Dictionary = entry.get("cost", {})
		for g in GOODS:
			var amount := int(raw_cost.get(g, 0))
			if amount > 0:
				cost[g] = amount
		entry["cost_int"] = cost
		var jobs: Dictionary = {}
		var raw_jobs: Dictionary = entry.get("jobs", {})
		for k in raw_jobs:
			jobs[str(k)] = int(raw_jobs[k])
		entry["jobs_int"] = jobs
		_buildings[id] = entry
		_building_order.append(id)
	_balance = _load_json(BALANCE_PATH)
	_names = _load_json(NAMES_PATH)


## Full catalog entry, or {} when unknown. Extra derived keys: w, h,
## tier_index, cost_int (good -> int, only > 0), jobs_int (profession -> int).
static func building(id: String) -> Dictionary:
	_ensure()
	return _buildings.get(id, {})


static func has_building(id: String) -> bool:
	_ensure()
	return _buildings.has(id)


static func building_ids() -> Array[String]:
	_ensure()
	return _building_order


static func balance() -> Dictionary:
	_ensure()
	return _balance


## Balance value by dotted path, e.g. bal("walk.tiles_per_tick", 0.25).
static func bal(path: String, fallback: Variant = null) -> Variant:
	if _bal_cache.has(path):
		return _bal_cache[path]
	_ensure()
	var cur: Variant = _balance
	for part in path.split("."):
		if cur is Dictionary and (cur as Dictionary).has(part):
			cur = (cur as Dictionary)[part]
		else:
			return fallback
	_bal_cache[path] = cur
	return cur


static func balf(path: String, fallback: float = 0.0) -> float:
	return float(bal(path, fallback))


static func bali(path: String, fallback: int = 0) -> int:
	return int(bal(path, fallback))


static func names(list: String) -> Array:
	_ensure()
	return _names.get(list, [])


## Helpers on catalog entries.
static func is_home(b: Dictionary) -> bool:
	return int(b.get("households", 0)) > 0


static func is_landmark(b: Dictionary) -> bool:
	return bool(b.get("landmark", false))


## Data for a later update (stages 7-10): in the catalog, never buildable yet.
static func is_coming_later(b: Dictionary) -> bool:
	return bool(b.get("coming_later", false))


static func is_chain_good(good: String) -> bool:
	return CHAIN_GOODS.has(good)


static func is_road(b: Dictionary) -> bool:
	return str(b.get("category", "")) == "roads"


## Track tiles (no catalog building has `track` since 0.3.1, when rail, power
## lines and the monorail were retired; simulation.md §16e): laid like
## roads (category roads, dragged by the build tool) but they keep the
## ground, give no road access and don't speed up walking.
static func is_track(b: Dictionary) -> bool:
	return b.has("track")


## "rail", "power", "monorail" or "" for anything else.
static func track_kind(b: Dictionary) -> String:
	return str(b.get("track", ""))


## A walkable road that changes the ground (dirt, paved, avenue; not tracks).
static func is_street(b: Dictionary) -> bool:
	return is_road(b) and not is_track(b) and not bool(b.get("on_water", false))


static func is_field(b: Dictionary) -> bool:
	return str(b.get("id", "")) == "farm_field"


static func is_storage(b: Dictionary) -> bool:
	return bool(b.get("storage", false))


## Fields, roads and decoration may be placed without road access.
static func needs_road_access(b: Dictionary) -> bool:
	return not (is_road(b) or is_field(b) or str(b.get("category", "")) == "decoration")


## People walk across roads, fields and small decoration; other footprints
## are walked around.
static func is_walkable(b: Dictionary) -> bool:
	return is_road(b) or is_field(b) or str(b.get("category", "")) == "decoration"


static func job_slots(b: Dictionary) -> int:
	var n := 0
	var jobs: Dictionary = b.get("jobs_int", {})
	for k in jobs:
		n += int(jobs[k])
	return n


## Footprint size after rotation (odd quarter turns swap w and h).
static func footprint(b: Dictionary, rotation: int) -> Vector2i:
	var w := int(b.get("w", 1))
	var h := int(b.get("h", 1))
	return Vector2i(h, w) if rotation % 2 == 1 else Vector2i(w, h)
