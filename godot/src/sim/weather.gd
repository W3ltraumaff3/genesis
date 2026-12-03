class_name SimWeather
extends RefCounted
## Weather (synced in World.weather for VIEW): spells of a few hours to a day
## from a seeded Markov chain ("weather" stream), so the same world always has
## the same sky. Rain wets the soil (World.weather.wet, 0..1): fields grow a
## little more on wet soil; rain and storms slow outdoor work a little.
##
## World.weather = { kind: "clear"|"cloudy"|"overcast"|"drizzle"|"rain"|"storm",
##   intensity: 0..1, wind: 0..1, wet: 0..1, until: tick the spell ends,
##   local: [{ tile: Vector2i, radius: int, until: int }] (miracle rain) }

const KINDS: Array[String] = ["clear", "cloudy", "overcast", "drizzle", "rain", "storm"]
const WET_KINDS: Array[String] = ["drizzle", "rain", "storm"]

## Next spell probabilities per current kind (rows sum to 1).
const NEXT := {
	"clear": {"clear": 0.35, "cloudy": 0.55, "overcast": 0.1},
	"cloudy": {"clear": 0.35, "cloudy": 0.2, "overcast": 0.33, "drizzle": 0.12},
	"overcast": {"cloudy": 0.3, "overcast": 0.15, "drizzle": 0.3, "rain": 0.22, "storm": 0.03},
	"drizzle": {"cloudy": 0.2, "overcast": 0.35, "drizzle": 0.15, "rain": 0.3},
	"rain": {"overcast": 0.35, "drizzle": 0.3, "rain": 0.2, "storm": 0.08, "cloudy": 0.07},
	"storm": {"rain": 0.65, "overcast": 0.35},
}
## Spell length in hours [min, max] per kind.
const HOURS := {"clear": [6, 24], "cloudy": [3, 12], "overcast": [3, 10], "drizzle": [2, 6], "rain": [2, 8], "storm": [1, 3]}
## Typical intensity and wind per kind.
const BASE := {"clear": [0.0, 0.15], "cloudy": [0.3, 0.25], "overcast": [0.6, 0.35], "drizzle": [0.3, 0.3],
	"rain": [0.7, 0.45], "storm": [1.0, 0.9]}


static func ensure(w: World) -> void:
	if not w.weather.has("kind"):
		w.weather = {"kind": "clear", "intensity": 0.0, "wind": 0.1, "wet": 0.3, "until": 0, "local": []}


## Called by Sim.step at the start of every hour.
static func hourly(w: World) -> void:
	ensure(w)
	var r := w.rng.stream("weather")
	if w.tick >= int(w.weather["until"]):
		var cur := str(w.weather["kind"])
		var roll := r.randf()
		var next := cur
		var table: Dictionary = NEXT.get(cur, NEXT["clear"])
		for k in KINDS:
			if not table.has(k):
				continue
			roll -= float(table[k])
			if roll <= 0.0:
				next = k
				break
		var hours: Array = HOURS[next]
		w.weather["kind"] = next
		w.weather["until"] = w.tick + r.randi_range(int(hours[0]), int(hours[1])) * World.TICKS_PER_HOUR
	var base: Array = BASE[str(w.weather["kind"])]
	w.weather["intensity"] = snappedf(clampf(float(base[0]) + r.randf_range(-0.12, 0.12), 0.0, 1.0), 0.01)
	w.weather["wind"] = snappedf(clampf(float(base[1]) + r.randf_range(-0.15, 0.15), 0.0, 1.0), 0.01)
	# Soil moisture: rain wets it, dry spells dry it out.
	var wet := float(w.weather.get("wet", 0.3))
	if is_wet(w):
		wet += 0.06 * float(w.weather["intensity"]) + 0.02
	else:
		wet -= 0.012 if str(w.weather["kind"]) == "clear" else 0.006
	w.weather["wet"] = snappedf(clampf(wet, 0.0, 1.0), 0.001)
	var keep: Array = []
	for lr: Dictionary in w.weather.get("local", []):
		if int(lr["until"]) > w.tick:
			keep.append(lr)
	w.weather["local"] = keep


static func is_wet(w: World) -> bool:
	return WET_KINDS.has(str(w.weather.get("kind", "clear")))


## Output multiplier for outdoor work (fields, felling, quarrying, building):
## rain and storms slow it a little.
static func outdoor_factor(w: World) -> float:
	match str(w.weather.get("kind", "clear")):
		"drizzle":
			return 0.95
		"rain":
			return 0.9
		"storm":
			return 0.75
	return 1.0


## Field growth bonus from soil moisture (up to +10 %).
static func field_factor(w: World) -> float:
	return 1.0 + 0.1 * float(w.weather.get("wet", 0.3))


## Miracle rain: a local shower for `hours` around `tile` (VIEW draws it) and
## wet soil.
static func local_rain(w: World, tile: Vector2i, radius: int, hours: int) -> void:
	ensure(w)
	var list: Array = w.weather.get("local", [])
	list.append({"tile": tile, "radius": radius, "until": w.tick + hours * World.TICKS_PER_HOUR})
	w.weather["local"] = list
	w.weather["wet"] = snappedf(minf(1.0, float(w.weather.get("wet", 0.3)) + 0.15), 0.001)
