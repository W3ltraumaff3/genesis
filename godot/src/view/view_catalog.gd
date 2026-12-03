class_name ViewCatalog
extends RefCounted
## Read-only view of res://src/data/buildings.json for rendering (sizes,
## categories). Falls back to a built-in table when the file is missing so the
## view never breaks on a client with a different data folder.

const PATH := "res://src/data/buildings.json"

## id -> [w, h, category]
const FALLBACK := {
	"road_dirt": [1, 1, "roads"], "road_paved": [1, 1, "roads"],
	"cottage": [2, 2, "homes"], "house": [2, 3, "homes"], "townhouse": [2, 3, "homes"],
	"farm_field": [4, 4, "food"], "mill_bakery": [3, 2, "food"],
	"woodcutter": [2, 2, "industry"], "storehouse": [3, 2, "industry"],
	"quarry": [3, 3, "industry"], "workshop": [2, 2, "industry"],
	"well": [1, 1, "services"], "market": [3, 3, "services"], "tavern": [3, 2, "services"],
	"healer": [2, 2, "services"], "school": [3, 3, "services"], "town_hall": [4, 3, "services"],
	"shrine": [2, 2, "faith"], "chapel": [3, 4, "faith"],
	"garden": [2, 2, "decoration"], "fountain": [2, 2, "decoration"],
	"lantern": [1, 1, "decoration"], "bench": [1, 1, "decoration"], "flower_bed": [1, 1, "decoration"],
	"stockpile": [2, 2, "industry"], "cemetery": [3, 3, "faith"], "bridge": [1, 1, "roads"],
	# Later stages (plan §2; sizes assumed by VIEW until buildings.json has them).
	"tent": [2, 2, "homes"], "campfire": [2, 2, "services"],
	"rowhouse": [2, 3, "homes"], "tenement": [2, 3, "homes"], "apartment": [2, 3, "homes"],
	"highrise": [2, 3, "homes"], "skyscraper": [2, 3, "homes"],
	"clay_pit": [3, 3, "industry"], "brickworks": [3, 3, "industry"], "iron_mine": [3, 3, "industry"],
	"smithy": [2, 2, "industry"], "guild_hall": [3, 3, "services"], "library": [3, 3, "services"],
	"aqueduct": [4, 2, "services"], "sand_pit": [3, 3, "industry"], "glassworks": [3, 3, "industry"],
	"sheep_farm": [4, 4, "food"], "weaver": [2, 3, "industry"], "factory": [4, 3, "industry"],
	"coal_mine": [3, 3, "industry"], "steel_mill": [5, 4, "industry"], "rail_station": [5, 3, "services"],
	"rail": [1, 1, "roads"], "hospital": [4, 3, "services"], "power_plant": [4, 4, "industry"],
	"power_line": [1, 1, "services"], "tram_stop": [1, 2, "services"], "department_store": [3, 3, "services"],
	"fire_station": [3, 3, "services"], "police_station": [3, 2, "services"], "office": [3, 3, "services"],
	"cement_works": [4, 3, "industry"], "university": [5, 4, "services"], "stadium": [7, 6, "services"],
	"road_avenue": [1, 1, "roads"], "monorail": [1, 1, "roads"], "park_plaza": [3, 3, "decoration"],
	# Stage landmarks (plan §5).
	"founders_totem": [3, 3, "landmark"], "stone_circle": [5, 5, "landmark"], "bell_tower": [3, 3, "landmark"],
	"clock_tower": [4, 4, "landmark"], "cathedral": [6, 8, "landmark"], "observatory": [5, 5, "landmark"],
	"crystal_palace": [8, 5, "landmark"], "radio_tower": [4, 4, "landmark"], "grand_opera": [7, 6, "landmark"],
	"sky_spire": [8, 8, "landmark"],
}

## Ids drawn as connected networks: each tile links to neighbours of the
## same network (BuildingKit opts "links").
const LINKED := {"rail": ["rail", "rail_station"], "monorail": ["monorail"], "power_line": ["power_line", "power_plant"],
	"road_avenue": ["road_avenue", "road_paved", "road_dirt"]}

static var _entries: Dictionary = {}
static var _loaded := false


static func entries() -> Dictionary:
	if _loaded:
		return _entries
	_loaded = true
	_entries = {}
	if FileAccess.file_exists(PATH):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if data is Dictionary and (data as Dictionary).get("buildings") is Array:
			for b in (data as Dictionary)["buildings"]:
				if b is Dictionary and b.has("id"):
					_entries[str(b["id"])] = b
	if _entries.is_empty():
		for id in FALLBACK:
			var f: Array = FALLBACK[id]
			_entries[id] = {"id": id, "size": [f[0], f[1]], "category": f[2]}
	return _entries


static func ids() -> Array[String]:
	var out: Array[String] = []
	for k in entries():
		out.append(str(k))
	out.sort()
	return out


## Unrotated size in tiles.
static func size_of(id: String) -> Vector2i:
	var e: Dictionary = entries().get(id, {})
	var s: Variant = e.get("size", null)
	if s is Array and (s as Array).size() >= 2:
		return Vector2i(int(s[0]), int(s[1]))
	var f: Variant = FALLBACK.get(id, null)
	if f is Array:
		return Vector2i(int(f[0]), int(f[1]))
	return Vector2i.ONE


static func category_of(id: String) -> String:
	var e: Dictionary = entries().get(id, {})
	if e.has("category"):
		return str(e["category"])
	var f: Variant = FALLBACK.get(id, null)
	return str(f[2]) if f is Array else ""


static func is_road(id: String) -> bool:
	return id.begins_with("road_")


## Built over water (catalog `on_water`): drawn as a bridge (graphics.md §6).
static func is_bridge(id: String) -> bool:
	var e: Dictionary = entries().get(id, {})
	return bool(e.get("on_water", id == "bridge"))


## Progression buildings (plans/PROGRESSION_PLAN.md) without a builder of
## their own yet borrow one of the same footprint until the eras stream adds
## theirs. Landmarks and later-update buildings (`coming_later`) stay the
## neutral placeholder at their real size (see awaits_model).
const STAND_IN := {
	"rowhouse": "townhouse", "clay_pit": "quarry", "iron_mine": "quarry", "sand_pit": "quarry",
	"brickworks": "storehouse", "glassworks": "storehouse", "smithy": "workshop", "weaver": "workshop",
	"sheep_farm": "farm_field", "aqueduct": "fountain", "guild_hall": "town_hall", "library": "school",
}


## The BuildingKit builder id that draws `id`.
static func model_id(id: String) -> String:
	return str(STAND_IN.get(id, id))


## Landmarks and buildings of later updates have no model yet: drawn as the
## neutral placeholder (BuildingKit) at their real footprint.
static func awaits_model(id: String) -> bool:
	var e: Dictionary = entries().get(id, {})
	return bool(e.get("landmark", false)) or bool(e.get("coming_later", false))
