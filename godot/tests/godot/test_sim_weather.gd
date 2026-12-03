extends TestCase
## Weather: deterministic, believable spells, saved, effects, miracle rain.

const AREAS := ["sim"]


func _sky(w: World, days: int) -> Array:
	var out: Array = []
	for h in days * 24:
		Sim.run(w, World.TICKS_PER_HOUR)
		out.append([w.weather["kind"], w.weather["intensity"], w.weather["wind"]])
	return out


func test_same_seed_same_weather() -> void:
	var a := SimSetup.start_new_world(192, 111, "solo", [1], "wagon")
	var b := SimSetup.start_new_world(192, 111, "solo", [1], "wagon")
	var sa := _sky(a, 6)
	var sb := _sky(b, 6)
	assert_eq(str(sa), str(sb), "same seed, same sky")
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "same state")
	var c := SimSetup.start_new_world(192, 112, "solo", [1], "wagon")
	assert_true(str(_sky(c, 6)) != str(sa), "another seed, another sky")


func test_spells_are_believable() -> void:
	var w := WorldGen.generate(192, 113)
	SimWeather.ensure(w)
	var counts := {}
	var spells := 0
	var last := ""
	var run := 0
	var longest := 0
	for h in 60 * 24:
		w.tick = h * World.TICKS_PER_HOUR
		SimWeather.hourly(w)
		var k := str(w.weather["kind"])
		assert_has(SimWeather.KINDS, k, "known kind")
		for f in ["intensity", "wind", "wet"]:
			assert_true(float(w.weather[f]) >= 0.0 and float(w.weather[f]) <= 1.0, "%s in 0..1" % f)
		counts[k] = int(counts.get(k, 0)) + 1
		if k == last:
			run += 1
		else:
			spells += 1
			run = 1
			last = k
		longest = maxi(longest, run)
	var hours := 60.0 * 24.0
	assert_true(float(counts.get("storm", 0)) / hours < 0.06, "storms are rare (%s)" % [counts])
	assert_true(float(counts.get("clear", 0) + counts.get("cloudy", 0)) / hours > 0.35, "mostly fair (%s)" % [counts])
	assert_true(counts.has("rain") or counts.has("drizzle"), "it rains sometimes")
	var mean_spell := hours / float(spells)
	assert_true(mean_spell >= 2.0 and mean_spell <= 24.0, "spells of hours to a day (mean %.1f h)" % mean_spell)


func test_weather_saved_and_effects() -> void:
	var w := SimSetup.start_new_world(192, 114, "solo", [1], "wagon")
	Sim.run(w, 30 * World.TICKS_PER_HOUR)
	var save: GDScript = load("res://src/autoload/save.gd")
	var back: World = save.from_bytes(save.to_bytes(w))
	assert_eq(str(back.weather), str(w.weather), "weather saved")
	w.weather["kind"] = "storm"
	assert_true(SimWeather.outdoor_factor(w) < 1.0, "storms slow outdoor work")
	w.weather["kind"] = "clear"
	assert_eq(SimWeather.outdoor_factor(w), 1.0, "fair weather does not")
	w.weather["wet"] = 1.0
	assert_true(SimWeather.field_factor(w) > 1.0, "wet soil helps the fields")


func test_miracle_rain_is_local_and_reported() -> void:
	var w := SimSetup.start_new_world(192, 115, "solo", [1], "wagon")
	Sim.step(w)
	w.faith_pools[1] = 500.0
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var res := SimCommands.execute(w, 1, {"type": "power_rain", "tile": town.center})
	assert_true(bool(res["ok"]), "rain: %s" % res)
	var local: Array = w.weather["local"]
	assert_eq(local.size(), 1, "a local shower")
	assert_eq(local[0]["tile"], town.center, "where the god pointed")
	var ev: Dictionary = {}
	for e in w.events:
		if str(e["kind"]) == "miracle":
			ev = e
	assert_eq(str(ev["data"]["power"]), "power_rain", "miracle carries the power")
	assert_eq(ev["data"]["tile"], town.center, "and the place")
	Sim.run(w, 4 * World.TICKS_PER_HOUR)
	assert_true((w.weather["local"] as Array).is_empty(), "the shower passes")
	var p: Person = w.people[w.person_ids()[0]]
	SimCommands.execute(w, 1, {"type": "power_inspire", "person": p.id})
	var last: Dictionary = w.events[w.events.size() - 1]
	assert_eq(str(last["kind"]), "miracle", "inspire is visible as a miracle")
	assert_eq(int(last["data"]["person"]), p.id, "on that person")
