class_name SimDifficulty
extends RefCounted
## Difficulty presets (plan §4.6, difficulty.json): Gentle, Normal, Hard.
## `World.difficulty` holds the preset id; every system asks `mult()`.

const IDS: Array[String] = ["gentle", "normal", "hard"]


static func is_valid(id: String) -> bool:
	return IDS.has(id)


static func preset(w: World) -> Dictionary:
	var id := w.difficulty if is_valid(w.difficulty) else "normal"
	return SimEconData.d("difficulty.presets." + id)


## Multiplier or value of the current preset: "food", "construction",
## "faith", "emigration_mood", "immigration", "start" (coins),
## "start_goods" (the founders' cart), "trader_premium".
static func mult(w: World, key: String) -> float:
	var fallback := 0.0 if key == "immigration" else 1.0
	if key == "emigration_mood":
		fallback = 25.0
	return float(preset(w).get(key, fallback))


static func display_name(w: World) -> String:
	return str(preset(w).get("name", "Normal"))


## Construction cost of a catalog building under the current preset
## (rounded, never below 1 for a good the catalog charges).
static func scaled_cost(w: World, building_id: String) -> Dictionary:
	var base: Dictionary = SimCatalog.building(building_id).get("cost_int", {})
	var m := mult(w, "construction")
	if is_equal_approx(m, 1.0):
		return base.duplicate()
	var out := {}
	for g in base:
		out[g] = maxi(1, roundi(float(base[g]) * m))
	return out
