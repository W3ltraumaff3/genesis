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
	# Later stages (plan §2; same sizes as buildings.json; tent and campfire assumed).
	"tent": [2, 2, "homes"], "campfire": [2, 2, "services"],
	"rowhouse": [2, 3, "homes"], "tenement": [2, 3, "homes"], "apartment": [2, 3, "homes"],
	"highrise": [2, 3, "homes"], "skyscraper": [2, 3, "homes"],
	"clay_pit": [3, 3, "industry"], "brickworks": [3, 2, "industry"], "iron_mine": [3, 3, "industry"],
	"smithy": [2, 2, "industry"], "guild_hall": [4, 3, "services"], "library": [3, 3, "services"],
	"aqueduct": [2, 2, "services"], "sand_pit": [3, 3, "industry"], "glassworks": [3, 2, "industry"],
	"sheep_farm": [4, 4, "food"], "weaver": [2, 2, "industry"], "factory": [4, 3, "industry"],
	"coal_mine": [3, 3, "industry"], "steel_mill": [4, 4, "industry"], "rail_station": [4, 2, "services"],
	"rail": [1, 1, "roads"], "hospital": [4, 4, "services"], "power_plant": [4, 4, "industry"],
	"power_line": [1, 1, "services"], "tram_stop": [1, 2, "services"], "department_store": [4, 3, "services"],
	"fire_station": [3, 3, "services"], "police_station": [3, 3, "services"], "office": [3, 3, "services"],
	"cement_works": [4, 3, "industry"], "university": [5, 4, "services"], "stadium": [6, 5, "services"],
	"road_avenue": [1, 1, "roads"], "monorail": [1, 1, "roads"], "park_plaza": [3, 3, "decoration"],
	# Stage landmarks (plan §5).
	"founders_totem": [3, 3, "landmarks"], "stone_circle": [5, 5, "landmarks"], "bell_tower": [3, 3, "landmarks"],
	"clock_tower": [4, 4, "landmarks"], "cathedral": [6, 8, "landmarks"], "observatory": [5, 5, "landmarks"],
	"crystal_palace": [16, 14, "landmarks"], "radio_tower": [4, 4, "landmarks"], "grand_opera": [7, 6, "landmarks"],
	"sky_spire": [12, 12, "landmarks"],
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


## How tall each stage landmark stands, in metres (graphics.md §8). A view
## concern only: the sim never reads it. "height" is the finished height of
## the GLB model and of the procedural stand-in. The model keeps its
## footprint fit and reaches the height by a plain vertical stretch up to
## "max_stretch" (default LandmarkModels.MAX_STRETCH); beyond it the slice
## "band" (from..to as shares of the model's own height: a storey, drum,
## glass tier or lattice section that reads well repeated) is stacked until
## the height fits with a mild "stretch". "taper": the stacked copies narrow
## towards the band's top width (one clean silhouette). "podium": metres of
## procedural glass foyer the model stands on (KitLandmarks.podium). Each
## landmark tops the homes of its stage; the Sky Spire tops the 32-storey
## joined skyscraper with its mast. "model": "glb" (default: the Pixal3D
## model when it exists), "procedural" (always the KitLandmarks design) or
## "hybrid" (the GLB, cut where its needle gets thin - "cut": share of its
## width - as the base of the procedural needle, KitMarvels.spire_needle).
## "crystal": the GLB gets the crystal finish (landmark_crystal.gdshader).
## "natural": the GLB keeps its own proportions (no stretch or stacking).
## "grounds": a garden ring inside the footprint around the building
## ({ring: metres at the sides and back, or side / back, front: metres at
## the street front, style: "palace" | "plaza" | "moat" | "formal"}); the
## building or model fills only
## the rest (landmark_area). "floods": the procedural design also gets the
## night floodlights of the GLB models.
const LANDMARK_SHAPE := {
	"founders_totem": {"height": 10.0},
	"stone_circle": {"height": 4.0},
	"bell_tower": {"height": 24.0},
	"clock_tower": {"height": 28.0, "band": [0.36, 0.52]},
	"cathedral": {"height": 48.0, "max_stretch": 3.0},
	"observatory": {"height": 20.0, "band": [0.18, 0.40], "stretch": 1.5},
	"crystal_palace": {"height": 30.0, "model": "glb", "natural": true, "crystal": true, "floods": true,
		"grounds": {"side": 5.5, "back": 1.0, "front": 6.0, "style": "palace"}},
	"radio_tower": {"height": 75.0, "band": [0.40, 0.85], "taper": true},
	"grand_opera": {"height": 28.0, "podium": 16.0, "max_stretch": 2.5},
	"sky_spire": {"height": 170.0, "band": [0.20, 0.80], "taper": true, "model": "hybrid", "cut": 0.2, "crystal": true,
		"floods": true, "grounds": {"ring": 1.8, "style": "moat"}},
}


## The landmark's shape entry ({} for ids without one: drawn as modelled).
static func landmark_shape(id: String) -> Dictionary:
	return LANDMARK_SHAPE.get(id, {})


## True when the landmark draws its GLB model (if one exists) rather than
## its procedural design.
static func landmark_uses_glb(id: String) -> bool:
	return str(landmark_shape(id).get("model", "glb")) in ["glb", "hybrid"]


## The part of a w x d metre footprint the landmark building itself fills
## (the rest is its garden ring, "grounds").
static func landmark_area(id: String, w: float, d: float) -> Rect2:
	var g: Dictionary = landmark_shape(id).get("grounds", {})
	if g.is_empty():
		return Rect2(0.0, 0.0, w, d)
	var r := float(g.get("ring", 0.0))
	var side := float(g.get("side", r))
	var back := float(g.get("back", r))
	var f := float(g.get("front", r))
	return Rect2(side, back, maxf(w - 2.0 * side, 1.0), maxf(d - back - f, 1.0))


## Finished height of a landmark in metres (0 when it has no target).
static func landmark_height(id: String) -> float:
	return float(landmark_shape(id).get("height", 0.0))


## Buildings without a builder of their own could borrow one of the same
## footprint here; every catalog id has its own now (graphics.md §8).
const STAND_IN := {}


## The BuildingKit builder id that draws `id`.
static func model_id(id: String) -> String:
	return str(STAND_IN.get(id, id))


## True for a landmark or later-update id that has no builder at all (drawn
## as the neutral placeholder at its footprint). Landmarks have procedural
## stand-ins until their GLB exists, so this is false for every catalog id.
static func awaits_model(id: String) -> bool:
	if BuildingKit.BUILDERS.has(model_id(id)):
		return false
	var e: Dictionary = entries().get(id, {})
	return bool(e.get("landmark", false)) or bool(e.get("coming_later", false))
