extends TestCase
## The daily rules spread over the waking day (simulation.md §2, owner: "a
## lot of stuff plopped up"): every person once a day at their own minute,
## deterministic, exactly once across save/load and on the day an old save is
## loaded, no tick much busier than the rest, and the events turn up over the
## whole day instead of in the morning.

const AREAS := ["sim"]

const SAVE := "res://src/autoload/save.gd"
const EVENTS_TOOL := "res://tools/balance_events.gd"


func _world(seed_value: int = 5) -> World:
	return SimSetup.start_new_world(192, seed_value, "solo", [1], "big_valley")


## Ticks from now to `minute` of the day `days_ahead` days later (0 = the next
## time that minute comes).
static func _until(w: World, minute: int, days_ahead: int = 0) -> int:
	return posmod(minute - w.tick, World.TICKS_PER_DAY) + days_ahead * World.TICKS_PER_DAY


## Faith's daily rule lowers every fear by faith.fear_decay and nothing else
## touches fear: a counter of how often a person's daily rules ran.
func _mark(w: World) -> Dictionary:
	var start := {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive:
			p.fear = {1: 90.0}
			start[pid] = true
	return start


func _runs(w: World, pid: int) -> int:
	var p: Person = w.people.get(pid)
	if p == null or not p.alive:
		return -1
	return int(round((90.0 - float(p.fear.get(1, 90.0))) / SimFaith.fv("fear_decay", 3.0)))


func test_every_minute_has_its_slot_and_every_id_one_minute() -> void:
	var minutes := {}
	for id in range(1, 3000):
		var m := Sim.life_minute(id)
		assert_true(m > Sim.DAY_FROM and m < Sim.DAY_UNTIL, "id %d at %d within the waking day" % [id, m])
		assert_eq(m % Sim.SLOT_STEP, 1, "life slots off the towns' hourly minutes (3 i)")
		minutes[m] = int(minutes.get(m, 0)) + 1
		# The schedule's slot at that minute is the one holding this id.
		assert_eq(((m - Sim.DAY_FROM - 1) / Sim.SLOT_STEP * Sim.LIFE_INV) % Sim.LIFE_SLOTS, id % Sim.LIFE_SLOTS, "id %d in its minute's slot" % id)
		var wm := Sim.wedding_minute(id)
		assert_true(wm >= 14 * 60 and wm < 18 * 60, "weddings in the afternoon: %d" % wm)
		assert_eq(((wm - Sim.WEDDING_FROM) / Sim.SLOT_STEP * Sim.WEDDING_INV) % Sim.WEDDING_SLOTS, id % Sim.WEDDING_SLOTS, "id %d in its wedding slot" % id)
	assert_eq(minutes.size(), Sim.LIFE_SLOTS, "every slot used")
	# A young world's low ids are spread over the whole day, not the morning.
	var hours := {}
	for id in range(1, 31):
		hours[Sim.life_minute(id) / 60] = true
	assert_true(hours.size() >= 10, "ids 1-30 in %d different hours" % hours.size())
	var most := 0
	for m in minutes:
		most = maxi(most, int(minutes[m]))
	assert_true(most <= 3000 / Sim.LIFE_SLOTS + 1, "evenly spread: at most %d ids per minute" % most)
	var towns := {}
	for tid in range(1, 40):
		var m := Sim.migration_minute(tid)
		assert_true(m >= 8 * 60 and m < 17 * 60, "migration in the day: %d" % m)
		assert_true(m % Sim.SLOT_STEP != 0, "off the towns' hourly minutes")
		towns[m] = true
	assert_eq(towns.size(), 39, "every town at its own minute")
	assert_true(absi(Sim.migration_minute(2) - Sim.migration_minute(1)) >= 60, "neighbouring towns hours apart")
	# The slot helper finds exactly the ids of a slot, ascending, whichever way it looks.
	var w := _world()
	var all := {}
	for k in Sim.LIFE_SLOTS:
		var ids := Sim.slot_ids(w, w.people, k, Sim.LIFE_SLOTS)
		for i in ids.size():
			assert_eq(ids[i] % Sim.LIFE_SLOTS, k)
			if i > 0:
				assert_true(ids[i] > ids[i - 1], "ascending")
			all[ids[i]] = true
	assert_eq(all.size(), w.people.size(), "every person in exactly one slot")
	assert_eq(Array(Sim.slot_ids(w, w.people, 3, 20)), Array(w.person_ids()).filter(func(id: int) -> bool: return id % 20 == 3), "filter path")


func test_once_a_day_per_person_across_save_and_load() -> void:
	var w := _world()
	Sim.run(w, _until(w, 5 * 60, 1))   # 05:00 of day 2: the spread plan runs
	assert_true(Sim.spread_day(w), "a new world plans the spread day from day 2")
	var marked := _mark(w)
	assert_true(marked.size() > 20, "people to watch: %d" % marked.size())
	Sim.run(w, _until(w, 13 * 60 + 31))
	var some := 0
	for pid in marked:
		some += maxi(0, _runs(w, pid))
	assert_true(some > 0 and some < marked.size(), "by 13:31 some had their turn, not all (%d of %d)" % [some, marked.size()])
	var save: GDScript = load(SAVE)
	var c: World = save.from_bytes(save.to_bytes(w))
	Sim.run(w, _until(w, 5 * 60))
	Sim.run(c, _until(c, 5 * 60))
	assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(w), "same day after loading at 13:31")
	for pid in marked:
		for x: World in [w, c]:
			var n := _runs(x, pid)
			assert_true(n == 1 or n == -1, "person %d ran %d times" % [pid, n])
	Sim.run(c, World.TICKS_PER_DAY)
	for pid in marked:
		var n := _runs(c, pid)
		assert_true(n == 2 or n == -1, "next day once more: person %d ran %d times" % [pid, n])


## Saves from before the spread plan: the day they are loaded on finishes the
## old morning schedule, the spread plan starts the next day.
func test_old_saves_change_over_without_double_or_missed_days() -> void:
	# Loaded at 06:10: the old schedule had run slices 0..8 of 20 already.
	var w := _world()
	Sim.run(w, _until(w, 6 * 60 + 10, 1))
	w.econ.erase(Sim.PLAN_KEY)   # as saved before the change
	var day := w.day()
	var marked := _mark(w)
	Sim.run(w, _until(w, 5 * 60))
	assert_eq(int(w.econ[Sim.PLAN_KEY]), day + 1, "spread plan from the next day")
	for pid in marked:
		var n := _runs(w, pid)
		if n >= 0:
			assert_eq(n, 1 if pid % Sim.LEGACY_SLICES >= 9 else 0, "person %d: the old slices still due ran once" % pid)
	Sim.run(w, World.TICKS_PER_DAY)
	for pid in marked:
		var n := _runs(w, pid)
		if n >= 0:
			assert_eq(n, 2 if pid % Sim.LEGACY_SLICES >= 9 else 1, "then once on the spread day")
	# Loaded in the afternoon: the old morning ran that day, nothing runs twice.
	var v := _world(6)
	Sim.run(v, _until(v, 15 * 60, 1))
	v.econ.erase(Sim.PLAN_KEY)
	var mv := _mark(v)
	Sim.run(v, _until(v, 5 * 60))
	for pid in mv:
		var n := _runs(v, pid)
		assert_true(n <= 0, "nothing more on the day loaded at 15:00 (person %d: %d)" % [pid, n])
	# Loaded before 06:00: the spread plan starts that very day.
	var u := _world(7)
	Sim.run(u, _until(u, 4 * 60, 1))
	u.econ.erase(Sim.PLAN_KEY)
	var mu := _mark(u)
	Sim.run(u, _until(u, 23 * 60))
	assert_eq(int(u.econ[Sim.PLAN_KEY]), u.day(), "spread from the day loaded at 04:00")
	for pid in mu:
		var n := _runs(u, pid)
		assert_true(n == 1 or n == -1, "once that day (person %d: %d)" % [pid, n])


func test_same_seed_same_event_log() -> void:
	var tool: GDScript = load(EVENTS_TOOL)
	var a := SimSetup.start_new_world(192, 11, "solo", [1], "wagon")
	var b := SimSetup.start_new_world(192, 11, "solo", [1], "wagon")
	var la: Array = tool.collect(a, 6)
	var lb: Array = tool.collect(b, 6)
	assert_true(la.size() > 5, "something happened: %d events" % la.size())
	assert_eq(la, lb, "identical event logs")
	assert_eq(a.events, b.events, "identical event texts")
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b))


## The owner's complaint: most of a day's cards landed between 06:00 and 07:00.
func test_events_spread_over_the_day() -> void:
	var tool: GDScript = load(EVENTS_TOOL)
	var w := SimSetup.start_new_world(192, 3, "solo", [1], "wagon")
	var log: Array = tool.collect(w, 24)
	var ticks: Array[int] = []
	var hours := {}
	for e: Array in log:
		if tool.is_card(str(e[1])):
			ticks.append(int(e[0]))
			hours[(int(e[0]) % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR] = true
	assert_true(ticks.size() >= 20, "cards in 24 days: %d" % ticks.size())
	var m: Dictionary = tool.measures(ticks)
	print("    24 days: %d cards, %.0f%% at 06:00-06:59, %d hours of the day, most %d in 10 s at 1x" % [ticks.size(),
		float(m["share_0600"]) * 100.0, hours.size(), m["max_window"]])
	assert_true(float(m["share_0600"]) < 0.1, "no morning pile-up: %.0f%% at 06:00-06:59" % (float(m["share_0600"]) * 100.0))
	assert_true(hours.size() >= 8, "cards in many hours of the day: %d" % hours.size())
	assert_true(int(m["max_window"]) <= 4, "at most a few within 10 s at 1x: %d" % m["max_window"])


## Per-tick cost stays flat: a slot holds a 280th of the people (the old
## morning slices a 20th), and no minute of the daily schedule takes long.
func test_no_busy_minute_with_six_hundred_people() -> void:
	var w := SimSetup.start_new_world(384, 1, "rivals", [1, 2, 3, 4], "wagon")
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		t.stock["food"] = 3000
		var made := 0
		while made < 145:
			var hh := SimPeople.create_household(w, t, SimPeople.new_family_name(w))
			for k in 3:
				SimPeople.create(w, t, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(w, t))
			made += 3
	var most := 0
	for k in Sim.LIFE_SLOTS:
		most = maxi(most, Sim.slot_ids(w, w.people, k, Sim.LIFE_SLOTS).size())
	assert_true(most <= w.people.size() / Sim.LIFE_SLOTS * 2 + 2, "at most %d people per minute (of %d)" % [most, w.people.size()])
	Sim.run(w, _until(w, 0, 1))   # midnight of day 2: a spread day ahead
	var worst := 0
	var worst_at := 0
	var busy := 0
	for minute in World.TICKS_PER_DAY:
		var t0 := Time.get_ticks_usec()
		Sim._daily_schedule(w, minute)
		var us := Time.get_ticks_usec() - t0
		if us > 10000:
			busy += 1
		if us > worst:
			worst = us
			worst_at = minute
	print("    600 people: busiest daily-schedule minute %02d:%02d, %.1f ms; %d minutes over 10 ms" % [worst_at / 60, worst_at % 60, worst / 1000.0, busy])
	# The 600-person budget is 100 ticks/s (10 ms per tick for everything).
	# Measured alone: the busiest minute is the late rules at 12:49 (about
	# 3 ms; the old 06:01-06:20 slices took up to 3.5 ms each), the whole
	# day about 50 ms. A one-off rebuild or a busy machine (the full suite
	# measured 20 ms once) may still spike a minute now and then.
	assert_true(busy <= 3, "the daily rules rarely take a tick's whole budget: %d minutes over 10 ms" % busy)
	assert_true(worst < 60000, "and never several ticks' worth: %.1f ms" % (worst / 1000.0))


## Sim.daily (tests, tools) still runs every daily rule at once.
func test_daily_all_at_once() -> void:
	var w := _world()
	var marked := _mark(w)
	Sim.daily(w)
	for pid in marked:
		var n := _runs(w, pid)
		assert_true(n == 1 or n == -1, "once: person %d ran %d times" % [pid, n])
