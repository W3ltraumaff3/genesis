extends TestCase
## People eat, sleep and work over a 3-day run; view fields stay valid.

const AREAS := ["sim"]


func test_three_days_of_village_life() -> void:
	var w := SimSetup.start_new_world(192, 31, "big_valley", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(w.people.size(), 30, "big valley has 30 people")
	var food_made_before := int(town.stats.get("made_food", 0))
	var anims := {}
	var activities := {}
	var moved := {}
	var hired := {}   ## workplace after the first day (people hired later work less)
	for t in 3 * World.TICKS_PER_DAY:
		Sim.step(w)
		if t == World.TICKS_PER_DAY:
			for pid in w.person_ids():
				hired[pid] = (w.people[pid] as Person).workplace_id
		if t % 37 == 0:
			for pid in w.person_ids():
				var p: Person = w.people[pid]
				anims[p.anim] = true
				activities[p.action] = true
				if p.pos != p.prev_pos:
					moved[pid] = true
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.BABY or not p.alive:
			continue   # babies are fed by their parents
		assert_true(int(p.stats.get("meals", 0)) >= 4, "%s ate %d meals in 3 days" % [p.first_name, int(p.stats.get("meals", 0))])
		assert_true(int(p.stats.get("sleeps", 0)) >= 2, "%s slept %d times" % [p.first_name, int(p.stats.get("sleeps", 0))])
		assert_true(float(p.needs["hunger"]) > 10.0, "%s not starving" % p.first_name)
		assert_true(float(p.needs["health"]) > 80.0, "%s healthy" % p.first_name)
		if p.workplace_id != 0 and int(hired.get(pid, 0)) == p.workplace_id:
			assert_true(int(p.stats.get("work_minutes", 0)) > 6 * 60, "%s worked (%d min)" % [p.first_name, int(p.stats.get("work_minutes", 0))])
		assert_true(p.pos.x >= 0.0 and p.pos.y >= 0.0 and p.pos.x < w.size and p.pos.y < w.size, "inside the world")
		assert_true(moved.has(pid), "%s moved at some point" % p.first_name)
		assert_false(p.activity.is_empty(), "has an activity text")
	assert_true(int(town.stats.get("made_food", 0)) > food_made_before, "farms produced food")
	assert_true(int(town.stats.get("made_wood", 0)) > 0, "woodcutters produced wood")
	for a in ["walk", "sleep", "eat"]:
		assert_true(anims.has(a), "anim %s seen (%s)" % [a, anims.keys()])
	for a in ["sleep", "eat", "work"]:
		assert_true(activities.has(a), "action %s seen (%s)" % [a, activities.keys()])


func test_wagon_people_settle_into_homes() -> void:
	var w := SimSetup.start_new_world(192, 32, "solo", [1], "wagon")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_true(w.people.size() >= 5 and w.people.size() <= 6, "wagon brings 5-6 people (%d)" % w.people.size())
	assert_eq(w.households.size(), 2, "two households")
	for g in ["wood", "stone", "tools", "food"]:
		assert_eq(SimTowns.stock(town, g), int(SimCatalog.bal("wagon.stock." + g)), "wagon %s" % g)
	var types := {}
	for sid in w.structures:
		types[(w.structures[sid] as Structure).type] = true
	assert_true(types.has("shrine") and types.has("stockpile"), "shrine and stockpile stand")
	var builders := 0
	for pid in w.people:
		if (w.people[pid] as Person).profession == "builder":
			builders += 1
	assert_eq(builders, SimCatalog.bali("wagon.builders"), "builders from the wagon")
	for b in ["cottage", "cottage"]:
		var spot := SimSetup.find_spot(w, town, b, town.center, 20)
		SimCommands.execute(w, 1, {"type": "place_blueprint", "building": b, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	Sim.run(w, 2 * World.TICKS_PER_DAY)
	SimTowns.update_stats(w, town)
	assert_eq(town.homeless, 0, "everyone has a roof after two days")
	for hid in w.households:
		var hh: Household = w.households[hid]
		assert_true(hh.home_id != 0, "%s housed" % hh.name)


func test_night_sleep_and_inside_flag() -> void:
	var w := SimSetup.start_new_world(192, 33, "big_valley", [1])
	# Run to 03:00 on day 2.
	Sim.run(w, World.TICKS_PER_DAY + 3 * 60 - w.tick)
	var asleep := 0
	var housed := 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		var hh: Household = w.households[p.household_id]
		if p.anim == "sleep":
			asleep += 1
			if hh.home_id != 0:
				housed += 1
				assert_eq(p.inside, hh.home_id, "%s sleeps inside the home" % p.first_name)
			else:
				assert_eq(p.inside, 0, "campers sleep outdoors")
	assert_true(asleep >= 27, "nearly everyone sleeps at 3 am (%d/30)" % asleep)
	assert_true(housed >= 10, "the cottages are full (%d sleep at home)" % housed)


func test_coarse_step_town_keeps_living() -> void:
	var w := SimSetup.start_new_world(192, 34, "big_valley", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	town.lod = 4
	Sim.run(w, 2 * World.TICKS_PER_DAY)
	var meals := 0
	for pid in w.people:
		meals += int((w.people[pid] as Person).stats.get("meals", 0))
	assert_true(meals > 30 * 3, "coarse town still eats (%d meals)" % meals)
	assert_true(int(town.stats.get("made_food", 0)) > 0, "coarse town still farms")
