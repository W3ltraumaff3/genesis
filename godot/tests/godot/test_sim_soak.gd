extends TestCase
## 10-day soak with an active player: invariants hold every few hours.

const AREAS := ["sim"]


func _check_invariants(w: World, label: String) -> void:
	for v in SimInvariants.check(w):
		fail("%s: %s" % [label, v])


func test_ten_day_soak_invariants() -> void:
	var w := SimSetup.start_new_world(192, 51, "big_valley", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	w.auto_accept[1] = true
	var builds := ["cottage", "cottage", "farm_field", "cottage", "well", "garden", "cottage", "farm_field", "storehouse", "cottage"]
	var r := RandomNumberGenerator.new()
	r.seed = 5
	for day in 10:
		# The player places something every day and sometimes cancels.
		var b: String = builds[day % builds.size()]
		var spot := SimSetup.find_spot(w, town, b, town.center, town.radius)
		if bool(spot["ok"]):
			var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": b, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
			assert_true(bool(res["ok"]), "day %d placed %s" % [day, b])
			if day == 4:
				Sim.run(w, 200)
				SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": int(res["id"])})
		for part in 6:
			Sim.run(w, World.TICKS_PER_DAY / 6)
			_check_invariants(w, "day %d.%d" % [day, part])
		if not failures.is_empty():
			return
	SimTowns.update_stats(w, town)
	assert_true(town.population >= 25, "the village lives on (%d people)" % town.population)
	assert_true(int(town.stats.get("built", 0)) > 15, "the village grew (%d built)" % int(town.stats.get("built", 0)))
