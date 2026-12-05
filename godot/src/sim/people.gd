class_name SimPeople
extends RefCounted
## People: creation, needs, utility AI and action execution (plan §4.2, §4.3).
##
## A person carries out one action at a time as a list of steps (walk to a
## tile, then act there for a while). They only re-plan when the action ends,
## which keeps the cost per tick low: most ticks are a few float operations
## for walking. Positions are tile coordinates where integer values are tile
## centres (World.tile_to_world adds the half tile).

const DAY := World.TICKS_PER_DAY
const HOUR := World.TICKS_PER_HOUR
const EFFECT_CHUNK := 5

## Balance values cached once (hot path).
static var _bal_ready := false
static var _walk_speed := 0.25
static var _f_child := 0.85
static var _f_elder := 0.8
static var _f_carry := 0.85
static var _f_forest := 0.85
static var _f_dirt := 1.3
static var _f_paved := 1.6
static var _need_interval := 10
static var _wake := 6.0
static var _bed := 21.5
static var _work_start := 7.0
static var _work_end := 18.0
static var _n_hunger := 4.0
static var _n_hunger_sleep := 1.5
static var _n_energy := 4.0
static var _n_energy_work := 5.0
static var _n_social := 2.0
static var _n_fun := 1.5
static var _n_faith := 0.8
static var _n_comfort_home := 2.0
static var _n_comfort_camp := -1.5
static var _n_starving := -2.0
static var _n_exhausted := -0.6
static var _n_recover := 0.5
static var _n_smooth := 0.08


static func _load_balance() -> void:
	if _bal_ready:
		return
	_walk_speed = SimCatalog.balf("walk.tiles_per_tick", 0.25)
	_f_child = SimCatalog.balf("walk.child_factor", 0.85)
	_f_elder = SimCatalog.balf("walk.elder_factor", 0.8)
	_f_carry = SimCatalog.balf("walk.carry_factor", 0.85)
	_f_forest = SimCatalog.balf("walk.forest_factor", 0.85)
	_f_dirt = SimCatalog.balf("walk.road_dirt_factor", 1.3)
	_f_paved = SimCatalog.balf("walk.road_paved_factor", 1.6)
	_need_interval = SimCatalog.bali("needs.interval_ticks", 10)
	_wake = SimCatalog.balf("schedule.wake_hour", 6.0)
	_bed = SimCatalog.balf("schedule.bed_hour", 21.5)
	_work_start = SimCatalog.balf("schedule.work_start_hour", 7.0)
	_work_end = SimCatalog.balf("schedule.work_end_hour", 18.0)
	_n_hunger = SimCatalog.balf("needs.hunger_per_hour", 4.0)
	_n_hunger_sleep = SimCatalog.balf("needs.hunger_sleep_per_hour", 1.5)
	_n_energy = SimCatalog.balf("needs.energy_per_hour", 4.0)
	_n_energy_work = SimCatalog.balf("needs.energy_work_per_hour", 5.0)
	_n_social = SimCatalog.balf("needs.social_per_hour", 2.0)
	_n_fun = SimCatalog.balf("needs.fun_per_hour", 1.5)
	_n_faith = SimCatalog.balf("needs.faith_per_hour", 0.8)
	_n_comfort_home = SimCatalog.balf("needs.comfort_home_per_hour", 2.0)
	_n_comfort_camp = SimCatalog.balf("needs.comfort_homeless_per_hour", -1.5)
	_n_starving = SimCatalog.balf("needs.starving_health_per_hour", -2.0)
	_n_exhausted = SimCatalog.balf("needs.exhausted_health_per_hour", -0.6)
	_n_recover = SimCatalog.balf("needs.recover_health_per_hour", 0.5)
	_n_smooth = SimCatalog.balf("needs.happiness_smoothing", 0.08)
	_bal_ready = true


# --- Creation ---------------------------------------------------------------

## Age in years -> life stage (plan §4.2).
static func stage_for_age(years: float) -> int:
	if years < SimCatalog.balf("ages.child_years", 3):
		return Person.Stage.BABY
	if years < SimCatalog.balf("ages.teen_years", 13):
		return Person.Stage.CHILD
	if years < SimCatalog.balf("ages.adult_years", 18):
		return Person.Stage.TEEN
	if years < SimCatalog.balf("ages.elder_years", 60):
		return Person.Stage.ADULT
	return Person.Stage.ELDER


static func age_years(w: World, p: Person) -> float:
	return float(w.tick - p.birth_tick) / float(DAY * World.DAYS_PER_YEAR)


## Creates a person in a household. `age` in years. Uses the "people" stream.
## `born` = true for babies born now (exact birth tick; the caller blends the
## parents' temperament afterwards).
static func create(w: World, town: Town, hh: Household, sex: int, age: float, at: Vector2i, born: bool = false) -> Person:
	var r := w.rng.stream("people")
	var p := Person.new()
	p.id = w.new_id()
	p.sex = sex
	var list := "female" if sex == Person.Sex.FEMALE else "male"
	p.first_name = unique_first_name(w, hh, list)
	p.family_name = hh.name
	p.birth_tick = w.tick if born else w.tick - int(age * float(DAY * World.DAYS_PER_YEAR)) - r.randi_range(0, DAY * World.DAYS_PER_YEAR - 1)
	p.stage = stage_for_age(age)
	p.town_id = town.id
	p.household_id = hh.id
	p.appearance_seed = r.randi() & 0x7FFFFFFF
	p.temperament = SimLife.random_temperament(r)
	p.traits.assign(SimLife.traits_for(p.temperament, p.stage))
	p.skills = SimLife.random_skills(r, age)
	p.arrived_tick = w.tick
	p.needs = {"hunger": r.randf_range(65.0, 85.0), "energy": r.randf_range(70.0, 90.0), "health": 100.0,
		"social": r.randf_range(50.0, 70.0), "fun": r.randf_range(50.0, 70.0), "comfort": 55.0, "faith": r.randf_range(40.0, 60.0)}
	p.happiness = 60.0
	p.pos = Vector2(at)
	p.prev_pos = p.pos
	p.camp_tile = at
	p.need_acc = p.id % maxi(1, SimCatalog.bali("needs.interval_ticks", 10))
	p.stats = {"meals": 0, "sleeps": 0, "work_minutes": 0, "build_minutes": 0, "delivered": 0}
	p.activity = "Arriving"
	w.people[p.id] = p
	hh.member_ids.append(p.id)
	w.mark_people_changed()
	return p


static func unique_first_name(w: World, hh: Household, list: String) -> String:
	var r := w.rng.stream("names")
	var names := SimCatalog.names(list)
	if names.is_empty():
		return "Nameless"
	var taken: Dictionary = {}
	for pid in hh.member_ids:
		var q: Person = w.people.get(pid)
		if q != null:
			taken[q.first_name] = true
	for attempt in 12:
		var n := str(names[r.randi_range(0, names.size() - 1)])
		if not taken.has(n):
			return n
	return str(names[r.randi_range(0, names.size() - 1)])


static func create_household(w: World, town: Town, family_name: String) -> Household:
	var hh := Household.new()
	hh.id = w.new_id()
	hh.name = family_name
	hh.town_id = town.id
	hh.founded_tick = w.tick
	w.households[hh.id] = hh
	return hh


## A family name not yet used in the town (from the "names" stream).
static func new_family_name(w: World) -> String:
	var r := w.rng.stream("names")
	var names := SimCatalog.names("family")
	var used: Dictionary = {}
	for hid in w.households:
		used[(w.households[hid] as Household).name] = true
	for attempt in 30:
		var n := str(names[r.randi_range(0, names.size() - 1)])
		if not used.has(n):
			return n
	return str(names[r.randi_range(0, names.size() - 1)])


# --- Per tick ---------------------------------------------------------------

## Advances one person by `dt` ticks (1 normally; more for coarse towns).
static func update(w: World, p: Person, dt: int) -> void:
	_load_balance()
	p.prev_pos = p.pos
	if not p.alive:
		return
	p.need_acc += dt
	if p.need_acc >= _need_interval:
		update_needs(w, p, p.need_acc)
		p.need_acc = 0
	# Fast path: in the middle of an act step with no effect due this tick.
	if p.timer > dt and p.act_acc + dt < EFFECT_CHUNK:
		p.timer -= dt
		p.act_acc += dt
		return
	var budget := dt
	var guard := 0
	while budget > 0 and guard < 6:
		guard += 1
		if p.steps.is_empty():
			plan(w, p)
			if p.steps.is_empty():
				break
		var st: Dictionary = p.steps[0]
		if str(st["k"]) == "walk":
			budget = _walk(w, p, st, budget)
		else:
			budget = _act(w, p, st, budget)
		if not p.alive or not w.people.has(p.id):
			return   # departed or died during the step


static func _next_step(p: Person) -> void:
	p.steps.pop_front()
	p.path = PackedVector2Array()
	p.path_i = 0
	p.timer = 0
	if p.steps.is_empty():
		p.action = "idle"


## Walks along the path; returns unused ticks (0 while walking).
static func _walk(w: World, p: Person, st: Dictionary, budget: int) -> int:
	if not st.has("go"):
		st["go"] = true
		p.inside = 0
		var nav := SimNav.for_town(w, p.town_id)
		var from := Vector2i(roundi(p.pos.x), roundi(p.pos.y))
		var to: Vector2i = st["to"]
		if nav != null and nav.contains(from):
			p.path = nav.find_path(w, from, to)
		else:
			p.path = PackedVector2Array([Vector2(to)])
		p.path_i = 0
		if not str(st.get("txt", "")).is_empty():
			p.activity = str(st["txt"])
	p.anim = "carry" if p.carry_amount > 0 else "walk"
	var left := _speed(w, p) * float(budget)
	while left > 0.0 and p.path_i < p.path.size():
		var target := p.path[p.path_i]
		var d := target - p.pos
		var dist := d.length()
		if dist > 0.0001:
			p.facing = atan2(d.y, d.x)
		if dist <= left:
			p.pos = target
			left -= dist
			p.path_i += 1
		else:
			p.pos += d / dist * left
			left = 0.0
	if p.path_i >= p.path.size():
		_next_step(p)
		return 0 if left <= 0.0 else maxi(0, int(left / maxf(0.01, _speed(w, p))))
	return 0


static func _speed(w: World, p: Person) -> float:
	var s := _walk_speed
	if p.stage == Person.Stage.CHILD or p.stage == Person.Stage.BABY:
		s *= _f_child
	elif p.stage == Person.Stage.ELDER:
		s *= _f_elder
	if p.carry_amount > 0:
		s *= _f_carry
	var x := clampi(roundi(p.pos.x), 0, w.size - 1)
	var y := clampi(roundi(p.pos.y), 0, w.size - 1)
	match w.ground[y * w.size + x]:
		World.Ground.ROAD_DIRT:
			s *= _f_dirt
		World.Ground.ROAD_PAVED:
			s *= _f_paved
		World.Ground.FOREST_FLOOR:
			s *= _f_forest
	return s


## Called when an act step becomes current: animation, text, standing spot.
static func _begin_act(w: World, p: Person) -> void:
	var st: Dictionary = p.steps[0]
	if str(st["k"]) != "act":
		return
	p.timer = int(st["t"])
	p.anim = str(st.get("anim", "idle"))
	if not str(st.get("txt", "")).is_empty():
		p.activity = str(st["txt"])
	p.inside = int(st.get("inside", 0))
	# Small per-person offset so people at the same spot don't overlap.
	if not bool(st.get("exact", false)):
		var ox := (SimRng.hash01(p.id, 11) - 0.5) * 0.6
		var oy := (SimRng.hash01(p.id, 23) - 0.5) * 0.6
		p.pos = Vector2(roundf(p.pos.x) + ox, roundf(p.pos.y) + oy)
	p.prev_pos = p.pos if p.prev_pos.distance_squared_to(p.pos) > 1.0 else p.prev_pos


## Runs an act step; returns unused ticks. Continuous effects (sleep, work,
## build, talk...) are applied in chunks of EFFECT_CHUNK ticks, which keeps
## most person-ticks to a counter decrement.
static func _act(w: World, p: Person, st: Dictionary, budget: int) -> int:
	if not st.has("go"):
		st["go"] = true
		p.act_acc = 0
		_begin_act(w, p)
	var used := mini(budget, maxi(p.timer, 0))
	p.timer -= used
	p.act_acc += used
	var fx := str(st["fx"])
	var keep_going := true
	if p.act_acc >= EFFECT_CHUNK or p.timer <= 0:
		keep_going = _effect_tick(w, p, st, fx, p.act_acc)
		p.act_acc = 0
	if p.timer <= 0 or not keep_going:
		_effect_end(w, p, st, fx)
		_next_step(p)
		return budget - used
	return 0


## Per-tick part of an effect. Returns false to end the step early.
static func _effect_tick(w: World, p: Person, st: Dictionary, fx: String, ticks: int) -> bool:
	var hours := float(ticks) / float(HOUR)
	match fx:
		"sleep":
			p.needs["energy"] = minf(100.0, float(p.needs["energy"]) + SimCatalog.balf("needs.energy_sleep_per_hour", 12.5) * hours)
			# Wake early from a nap once rested.
			if bool(st.get("nap", false)) and float(p.needs["energy"]) >= 95.0:
				return false
		"work":
			return _work_tick(w, p, st, ticks)
		"build":
			var s: Structure = w.structures.get(int(st["id"]))
			if s == null or s.state == Structure.State.DONE:
				return false
			var rate := SimCatalog.balf("construction.builder_rate", 1.0) if p.profession == "builder" \
				else SimCatalog.balf("construction.helper_rate", 0.5)
			if s.progress >= SimConstruction.material_fraction(s) - SimConstruction.EPS:
				return false
			SimConstruction.add_work(w, s, rate * hours * SimWeather.outdoor_factor(w))
			p.stats["build_minutes"] = int(p.stats.get("build_minutes", 0)) + ticks
			if s.state == Structure.State.DONE:
				return false
		"talk":
			# Who is around is re-checked every 15 minutes, not every tick.
			if not st.has("co") or w.tick >= int(st.get("co_t", 0)):
				st["co"] = _company(w, p, SimCatalog.balf("social.company_radius", 3.0))
				st["co_t"] = w.tick + 15
			var company := int(st["co"])
			var gain := SimCatalog.balf("social.talk_per_hour", 22.0) * hours * (SimCatalog.balf("social.company_bonus", 1.6) if company > 0 else 1.0)
			p.needs["social"] = minf(100.0, float(p.needs["social"]) + gain)
			p.needs["fun"] = minf(100.0, float(p.needs["fun"]) + gain * 0.3)
			p.anim = "talk" if company > 0 else "idle"
		"pray":
			p.needs["faith"] = minf(100.0, float(p.needs["faith"]) + SimCatalog.balf("social.pray_faith_per_hour", 30.0) * hours)
			var town: Town = w.towns.get(p.town_id)
			if town != null:
				var raw := hours * (0.5 + float(p.temperament.get("pious", 50)) / 100.0)
				town.faith += raw
				# Booked apart so only real prayer counts as income (faith_and_goals.md §1).
				town.econ["prayed"] = float(town.econ.get("prayed", 0.0)) + raw
		"play":
			p.needs["fun"] = minf(100.0, float(p.needs["fun"]) + SimCatalog.balf("social.play_fun_per_hour", 25.0) * hours)
			p.needs["social"] = minf(100.0, float(p.needs["social"]) + 6.0 * hours)
		"rest":
			p.needs["fun"] = minf(100.0, float(p.needs["fun"]) + 8.0 * hours)
	return true


## Completion part of an effect.
static func _effect_end(w: World, p: Person, st: Dictionary, fx: String) -> void:
	var town: Town = w.towns.get(p.town_id)
	match fx:
		"eat":
			var got := 0
			var food := SimCatalog.bali("meal.food", 1)
			var hh: Household = w.households.get(p.household_id)
			if str(st.get("src", "")) == "pantry" and hh != null:
				var have := int(hh.pantry.get("food", 0))
				got = mini(have, food)
				hh.pantry["food"] = have - got
			if got < food and town != null:
				got += SimTowns.take_stock(town, "food", food - got, "households")
			if got > 0:
				p.needs["hunger"] = minf(100.0, float(p.needs["hunger"]) + SimCatalog.balf("meal.hunger", 38.0) * float(got) / float(food))
				p.stats["meals"] = int(p.stats.get("meals", 0)) + 1
				if town != null:
					town.stats["meals"] = int(town.stats.get("meals", 0)) + 1
		"sleep":
			p.stats["sleeps"] = int(p.stats.get("sleeps", 0)) + 1
		"work":
			var skill := SimLife.skill_for(p.profession)
			if not skill.is_empty():
				var gain := SimCatalog.balf("life.skill_per_work_hour", 0.4) * float(int(st["t"])) / float(HOUR) \
					* (1.0 + SimProgress.effect(w, w.towns.get(p.town_id), "learn"))
				p.skills[skill] = snappedf(minf(100.0, float(p.skills.get(skill, 10.0)) + gain), 0.1)
		"learn":
			var kinds: Array = SimLife.SKILLS
			var k: String = kinds[SimRng.hash_ints(p.id, w.tick) % kinds.size()]
			var gain := SimCatalog.balf("life.learn_per_hour", 1.5) * float(int(st["t"])) / float(HOUR) \
				* (1.0 + SimProgress.effect(w, w.towns.get(p.town_id), "learn"))
			p.skills[k] = snappedf(minf(100.0, float(p.skills.get(k, 0.0)) + gain), 0.1)
			p.needs["fun"] = minf(100.0, float(p.needs["fun"]) + 5.0)
		"depart":
			SimMigration.despawn(w, p)
			return
		"pickup":
			var g := str(st["good"])
			var want := int(st["n"])
			var got := SimTowns.take_stock(town, g, want, "sites") if town != null else 0
			p.carry_good = g
			p.carry_amount = got
			if got < want:
				# Stock ran short: release the unfilled reservation.
				var s: Structure = w.structures.get(int(st["id"]))
				if s != null:
					s.incoming[g] = maxi(0, int(s.incoming.get(g, 0)) - (want - got))
				for later in p.steps:
					if str(later.get("fx", "")) == "deliver":
						later["n"] = got
			if got == 0:
				_drop_rest(p)
		"deliver":
			var s: Structure = w.structures.get(int(st["id"]))
			var took := SimConstruction.deliver(w, s, p.carry_good, p.carry_amount, int(st["n"]))
			var back := p.carry_amount - took
			if back > 0 and town != null:
				SimTowns.add_stock(town, p.carry_good, back, "sites")
			p.stats["delivered"] = int(p.stats.get("delivered", 0)) + took
			p.carry_good = ""
			p.carry_amount = 0
		"take_food":
			var got := SimTowns.take_stock(town, "food", int(st["n"]), "households") if town != null else 0
			p.carry_good = "food"
			p.carry_amount = got
			if got == 0:
				_drop_rest(p)
		"fill_pantry":
			var hh: Household = w.households.get(p.household_id)
			if p.carry_amount > 0:
				if hh != null and hh.home_id != 0:
					hh.pantry["food"] = int(hh.pantry.get("food", 0)) + p.carry_amount
				elif town != null:
					SimTowns.add_stock(town, p.carry_good, p.carry_amount, "households")
			p.carry_good = ""
			p.carry_amount = 0
	p.inside = 0


## Drops the current plan, releasing hauling reservations and returning
## carried goods (deaths, departures, interruptions).
static func abort_action(w: World, p: Person) -> void:
	var town: Town = w.towns.get(p.town_id)
	for st in p.steps:
		if str(st.get("fx", "")) == "deliver":
			var s: Structure = w.structures.get(int(st["id"]))
			if s != null:
				var g := str(st["good"])
				s.incoming[g] = maxi(0, int(s.incoming.get(g, 0)) - int(st["n"]))
				if int(s.incoming[g]) == 0:
					s.incoming.erase(g)
	if p.carry_amount > 0 and town != null:
		# A load for a site goes back as "sites", food for the pantry as "households".
		var why := "households"
		for st in p.steps:
			if str(st.get("fx", "")) == "deliver":
				why = "sites"
		SimTowns.add_stock(town, p.carry_good, p.carry_amount, why)
	p.carry_good = ""
	p.carry_amount = 0
	p.steps.clear()
	p.path = PackedVector2Array()
	p.path_i = 0
	p.timer = 0
	p.act_acc = 0
	p.inside = 0
	p.action = "idle"


## Keeps only the current step (the action ends after it).
static func _drop_rest(p: Person) -> void:
	var current: Dictionary = p.steps[0]
	p.steps.clear()
	p.steps.append(current)


static func _work_tick(w: World, p: Person, st: Dictionary, ticks: int) -> bool:
	var s: Structure = w.structures.get(p.workplace_id)
	if s == null or s.state != Structure.State.DONE or s.id != int(st["id"]):
		return false
	p.stats["work_minutes"] = int(p.stats.get("work_minutes", 0)) + ticks
	var b := SimCatalog.building(s.type)
	var good := str(b.get("produces", ""))
	var town: Town = w.towns.get(s.town_id)
	if good.is_empty() or town == null:
		return true
	if SimCoins.structure_paused(w, s):
		p.activity = SimServices.closed_reason(w, s)
		return true
	var recipe := production_key(b)
	var rate := SimCatalog.balf("production.%s.per_worker_hour" % recipe, 0.5) * SimProgress.prod_factor(w, town, good)
	if good == "food":
		var fw := SimCatalog.balf("production.food.fertility_weight", 0.6)
		rate *= (1.0 - fw) + fw * field_fertility(w, s) * 2.0
	if p.stage == Person.Stage.TEEN or p.stage == Person.Stage.ELDER:
		rate *= 0.5
	var skill := SimLife.skill_for(p.profession)
	if not skill.is_empty():
		rate *= 0.8 + float(p.skills.get(skill, 10.0)) / 200.0
	if p.profession == "farmer" or p.profession == "woodcutter" or p.profession == "miner":
		rate *= SimWeather.outdoor_factor(w)
	if good == "food":
		rate *= SimWeather.field_factor(w)
	s.work_accum += rate * float(ticks) / float(HOUR)
	while s.work_accum >= 1.0:
		var inputs: Dictionary = SimCatalog.bal("production.%s.inputs" % recipe, {})
		var short := ""
		for g in inputs:
			if short.is_empty() and SimEconomy.input_free(w, town, str(g), recipe) < int(inputs[g]):
				short = str(g)
		if not short.is_empty():
			s.work_accum = minf(s.work_accum, 1.0)
			p.activity = "Waiting for materials"
			SimFlows.wait(town, s.type, short, ticks)
			return true
		for g in inputs:
			SimTowns.take_stock(town, str(g), int(inputs[g]), "use:" + s.type)
		s.work_accum -= 1.0
		SimTowns.add_stock(town, good, 1, "make:" + s.type)
		town.stats["made_" + good] = int(town.stats.get("made_" + good, 0)) + 1
	return true


## The balance.json production entry of a workplace: "recipes.<id>" for
## buildings with a `recipe` (the smithy makes tools from ore), else its good.
static func production_key(b: Dictionary) -> String:
	var r := str(b.get("recipe", ""))
	return ("recipes." + r) if not r.is_empty() else str(b.get("produces", ""))


## Mean fertility of a field 0..1 (cached on the structure's footprint).
static func field_fertility(w: World, s: Structure) -> float:
	var key := "fert_%d" % s.id
	if w.cache.has(key):
		return float(w.cache[key])
	var sum := 0.0
	var n := 0
	for dy in s.footprint.y:
		for dx in s.footprint.x:
			var t := s.tile + Vector2i(dx, dy)
			if w.in_bounds(t.x, t.y):
				sum += float(w.fertility[w.index(t.x, t.y)]) / 255.0
				n += 1
	var f := clampf(sum / maxf(1.0, float(n)), 0.25, 1.0)
	w.cache[key] = f
	return f


## People of the same town within `radius` tiles doing a social action.
static func _company(w: World, p: Person, radius: float) -> int:
	var n := 0
	var r2 := radius * radius
	for pid in SimTowns.socializers(w, p.town_id):
		if pid == p.id:
			continue
		var q: Person = w.people[pid]
		if q.pos.distance_squared_to(p.pos) <= r2:
			n += 1
			if n >= 3:
				break
	return n


# --- Needs ------------------------------------------------------------------

static func update_needs(w: World, p: Person, ticks: int) -> void:
	_load_balance()
	var h := float(ticks) / float(HOUR)
	var n := p.needs
	var sleeping := p.action == "sleep" and p.timer > 0
	var working := p.action == "work" or p.action == "build" or p.action == "haul"
	var idle_k := 0.3 if sleeping else 1.0
	var hunger := clampf(float(n["hunger"]) - (_n_hunger_sleep if sleeping else _n_hunger) * h, 0.0, 100.0)
	var energy := float(n["energy"])
	if not sleeping:
		var tire := _n_energy
		if working:
			tire = _n_energy_work * maxf(0.2, 1.0 - SimProgress.effect(w, w.towns.get(p.town_id), "work_energy"))
		energy = clampf(energy - tire * h, 0.0, 100.0)
	var social := clampf(float(n["social"]) - _n_social * h * idle_k, 0.0, 100.0)
	var fun := clampf(float(n["fun"]) - _n_fun * h * idle_k, 0.0, 100.0)
	var faith := clampf(float(n["faith"]) - _n_faith * h, 0.0, 100.0)
	var hh: Household = w.households.get(p.household_id)
	var housed := hh != null and hh.home_id != 0
	# Without decoration and services a home tops out at 85 comfort.
	var comfort := clampf(float(n["comfort"]) + (_n_comfort_home if housed else _n_comfort_camp) * h, 0.0, 85.0)
	var health := float(n["health"])
	if hunger <= 3.0:
		health += _n_starving * h
	elif energy <= 3.0:
		health += _n_exhausted * h
	elif hunger > 30.0:
		health += _n_recover * h
	health = clampf(health, 1.0, 100.0)
	n["hunger"] = hunger
	n["energy"] = energy
	n["social"] = social
	n["fun"] = fun
	n["faith"] = faith
	n["comfort"] = comfort
	n["health"] = health
	if p.stage == Person.Stage.BABY:
		# Parents feed and carry babies.
		n["hunger"] = maxf(hunger, 60.0)
		n["energy"] = maxf(energy, 50.0)
	# The explained target is recomputed about once per game hour.
	if p.happiness_reasons.is_empty() or (w.tick + p.id) % HOUR < ticks:
		recompute_mood(w, p)
	var k := clampf(_n_smooth * float(ticks) / 10.0, 0.0, 1.0)
	p.happiness = clampf(p.happiness + (p.mood_target - p.happiness) * k, 0.0, 100.0)


## Happiness target and its explanation (plan §4.3: "+8 lovely garden").
static func recompute_mood(w: World, p: Person) -> void:
	var n := p.needs
	var reasons: Array[Dictionary] = []
	_reason(reasons, "Well fed", "Hungry", (float(n["hunger"]) - 50.0) * 0.25)
	_reason(reasons, "Rested", "Tired", (float(n["energy"]) - 50.0) * 0.1)
	if float(n["health"]) < 80.0:
		_reason(reasons, "", "Unwell", (float(n["health"]) - 80.0) * 0.25)
	_reason(reasons, "Good company", "Lonely", (float(n["social"]) - 50.0) * 0.12)
	_reason(reasons, "Having fun", "Bored", (float(n["fun"]) - 50.0) * 0.08)
	_reason(reasons, "Comfortable", "Uncomfortable", (float(n["comfort"]) - 50.0) * 0.12)
	_reason(reasons, "At peace with the gods", "Doubting", (float(n["faith"]) - 50.0) * 0.08)
	var hh: Household = w.households.get(p.household_id)
	if hh == null or hh.home_id == 0:
		if hh != null and hh.tent:
			reasons.append({"label": "Living in a tent", "value": -6.0})
		else:
			reasons.append({"label": "No home", "value": -10.0})
	var keep: Array[Dictionary] = []
	for e in p.mood_effects:
		if int(e["until"]) > w.tick:
			keep.append(e)
			reasons.append({"label": str(e["label"]), "value": float(e["value"])})
	if keep.size() != p.mood_effects.size():
		p.mood_effects = keep
	for m in SimHooks.happiness_modifiers(w, p):
		reasons.append({"label": str(m.get("label", "")), "value": float(m.get("value", 0.0))})
	var target := 55.0
	for e in reasons:
		target += float(e["value"])
	reasons.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va := absf(float(a["value"]))
		var vb := absf(float(b["value"]))
		return va > vb if va != vb else str(a["label"]) < str(b["label"]))
	var shown: Array[Dictionary] = []
	for e in reasons:
		if shown.size() >= 8 or absf(float(e["value"])) < 1.0:
			break
		shown.append({"label": e["label"], "value": snappedf(float(e["value"]), 0.1)})
	p.happiness_reasons = shown
	p.mood_target = clampf(target, 0.0, 100.0)


static func _reason(out: Array[Dictionary], good: String, bad: String, value: float) -> void:
	var label := good if value >= 0.0 else bad
	if not label.is_empty():
		out.append({"label": label, "value": value})


# --- Planning (utility AI) --------------------------------------------------

## Chooses the next action from needs, time of day, job and town state.
static func plan(w: World, p: Person) -> void:
	var town: Town = w.towns.get(p.town_id)
	p.steps.clear()
	p.path = PackedVector2Array()
	p.path_i = 0
	p.timer = 0
	p.inside = 0
	p.target_id = 0
	if town == null:
		return
	var r := w.rng.stream("ai")
	var hour := w.hour()
	var night := hour >= _bed or hour < _wake
	if p.leaving:
		_make_steps(w, p, town, null, null, "leave", r)
		return
	var n := p.needs
	var hh: Household = w.households.get(p.household_id)
	var home: Structure = null
	if hh != null and hh.home_id != 0:
		home = w.structures.get(hh.home_id)
	var child := p.stage == Person.Stage.CHILD or p.stage == Person.Stage.BABY
	var pantry := int(hh.pantry.get("food", 0)) if hh != null else 0
	var stock_food := SimTowns.stock(town, "food")
	var hunger := float(n["hunger"])
	var energy := float(n["energy"])
	if p.stage == Person.Stage.BABY and not night:
		_make_steps(w, p, town, hh, home, "baby", r)
		return
	var best := "wander"
	var best_score := 8.0 + r.randf() * 6.0
	var scores: Dictionary = {}
	# Sleep.
	if night:
		scores["sleep"] = 100.0 + (100.0 - energy) * 0.2
	elif energy < 25.0:
		scores["sleep"] = 70.0 + (25.0 - energy)
	# Eat.
	if hunger < 65.0 and (pantry > 0 or stock_food > 0):
		scores["eat"] = (100.0 - hunger) * 1.15 + (30.0 if hunger < 20.0 else 0.0)
	var work_end := _work_end
	if p.stage == Person.Stage.ELDER:
		work_end = SimCatalog.balf("life.elder_work_end_hour", 12.0)   # part-time
	var workday := hour >= _work_start and hour < work_end - 0.5
	if not child and workday and energy > 12.0:
		var job: Structure = w.structures.get(p.workplace_id) if p.workplace_id != 0 else null
		if job != null and job.state == Structure.State.DONE:
			scores["work"] = 62.0 + float(p.temperament.get("diligent", 50)) * 0.05
		var sites: Array = SimTowns.index(w, town.id)["sites"]
		if not sites.is_empty():
			if p.profession == "builder" or p.profession == "hauler":
				scores["construct"] = 64.0
			elif job == null and p.stage != Person.Stage.TEEN:
				scores["construct"] = 45.0
			elif p.stage != Person.Stage.TEEN and SimTowns.builder_count(w, town.id) == 0:
				# No builders at all: workers take turns on the sites.
				scores["construct"] = 65.0
		if home != null and pantry < SimCatalog.bali("meal.pantry_low", 3) and stock_food >= SimCatalog.bali("carry.pantry_trip", 6):
			scores["stock_pantry"] = 48.0 - float(pantry) * 5.0
	if not night:
		scores["socialize"] = (100.0 - float(n["social"])) * 0.7 * (0.7 + float(p.temperament.get("sociable", 50)) / 166.0)
		if p.partner_id == 0 and p.stage == Person.Stage.ADULT and not workday:
			scores["socialize"] += SimCatalog.balf("social.single_social_bonus", 12.0)   # looking for love
		if not (SimTowns.index(w, town.id)["shrines"] as Array).is_empty() and float(n["faith"]) < 70.0:
			scores["pray"] = (100.0 - float(n["faith"])) * 0.6 * (0.6 + float(p.temperament.get("pious", 50)) / 125.0)
		if child:
			scores["play"] = 50.0 + (100.0 - float(n["fun"])) * 0.3
			if hour >= 8.0 and hour < 14.0 and not (SimTowns.index(w, town.id)["schools"] as Array).is_empty():
				scores["learn"] = 72.0
		scores["rest"] = (100.0 - float(n["fun"])) * 0.35
		if town.festival_until > w.tick:
			scores["festival"] = 88.0
	var keys: Array = scores.keys()
	keys.sort()
	for k in keys:
		var s: float = float(scores[k]) + r.randf() * 6.0
		if s > best_score:
			best_score = s
			best = k
	if not _make_steps(w, p, town, hh, home, best, r) and best != "wander":
		_make_steps(w, p, town, hh, home, "wander", r)


static func _make_steps(w: World, p: Person, town: Town, hh: Household, home: Structure, what: String,
		r: RandomNumberGenerator) -> bool:
	var steps: Array[Dictionary] = []
	var hour := w.hour()
	match what:
		"sleep":
			var spot := home.entrance if home != null else p.camp_tile
			var ticks: int
			var nap := false
			if hour >= _bed:
				ticks = int((24.0 - hour + _wake) * HOUR)
			elif hour < _wake:
				ticks = int((_wake - hour) * HOUR)
			else:
				ticks = 90
				nap = true
			ticks += r.randi_range(0, 20)
			steps.append({"k": "walk", "to": spot, "txt": "Going home to sleep" if home != null else "Going to the camp to sleep"})
			steps.append({"k": "act", "t": maxi(ticks - 30, 20), "fx": "sleep", "anim": "sleep", "nap": nap,
				"inside": home.id if home != null else 0, "txt": "Sleeping" if home != null else "Sleeping under the stars"})
			p.target_id = home.id if home != null else 0
		"eat":
			var t := SimCatalog.bali("meal.ticks", 25)
			if home != null and hh != null and int(hh.pantry.get("food", 0)) > 0:
				steps.append({"k": "walk", "to": home.entrance, "txt": "Going home to eat"})
				steps.append({"k": "act", "t": t, "fx": "eat", "src": "pantry", "anim": "eat", "inside": home.id, "txt": "Eating at home"})
			else:
				var store := SimTowns.storage_point(w, town, Vector2i(roundi(p.pos.x), roundi(p.pos.y)))
				steps.append({"k": "walk", "to": store, "txt": "Getting food from the stores"})
				steps.append({"k": "act", "t": t, "fx": "eat", "src": "stock", "anim": "eat", "txt": "Eating by the stores"})
		"work":
			var job: Structure = w.structures.get(p.workplace_id)
			if job == null:
				return false
			var b := SimCatalog.building(job.type)
			var end_h := SimCatalog.balf("life.elder_work_end_hour", 12.0) if p.stage == Person.Stage.ELDER else _work_end
			var end_ticks := int((end_h - hour) * HOUR)
			var t := clampi(mini(SimCatalog.bali("schedule.work_chunk_ticks", 120), end_ticks), 20, 240)
			var spot := job.entrance
			var inside := job.id
			var anim := "build"
			var verb := "Working at the %s" % str(b.get("name", job.type)).to_lower()
			match p.profession:
				"farmer":
					spot = job.tile + Vector2i(r.randi_range(0, job.footprint.x - 1), r.randi_range(0, job.footprint.y - 1))
					inside = 0
					anim = "work_hoe"
					verb = "Tending the field"
				"woodcutter":
					spot = _nearby_nature(w, job, w.tree_mask(), SimCatalog.bali("nearby.forest_radius", 8), r, job.entrance)
					inside = 0
					anim = "work_axe"
					verb = "Felling wood"
				"miner":
					spot = _nearby_nature(w, job, w.rock_mask(), SimCatalog.bali("nearby.rock_radius", 8), r, job.entrance)
					inside = 0
					anim = "work_pick"
					verb = "Cutting stone"
				"merchant":
					anim = "talk"
				"hauler":
					anim = "carry"
					inside = 0
			p.action = "work"
			p.target_id = job.id
			steps.append({"k": "walk", "to": spot, "txt": "Walking to work"})
			steps.append({"k": "act", "t": t, "fx": "work", "id": job.id, "anim": anim, "inside": inside, "txt": verb})
		"construct":
			steps = SimConstruction.plan_task(w, town, p)
			if steps.is_empty():
				return false
			p.steps = steps
			return true
		"stock_pantry":
			var n := SimCatalog.bali("carry.pantry_trip", 6)
			var store := SimTowns.storage_point(w, town, home.entrance)
			steps.append({"k": "walk", "to": store, "txt": "Fetching food for the family"})
			steps.append({"k": "act", "t": 10, "fx": "take_food", "n": n, "anim": "carry", "txt": "Packing food"})
			steps.append({"k": "walk", "to": home.entrance, "txt": "Carrying food home"})
			steps.append({"k": "act", "t": 8, "fx": "fill_pantry", "anim": "carry", "inside": home.id, "txt": "Filling the pantry"})
		"socialize":
			var spot := _gathering_spot(w, town, p, r)
			steps.append({"k": "walk", "to": spot, "txt": "Looking for company"})
			steps.append({"k": "act", "t": r.randi_range(35, 70), "fx": "talk", "anim": "talk", "txt": "Chatting"})
		"pray":
			var shrines: Array = SimTowns.index(w, town.id)["shrines"]
			var s: Structure = w.structures[shrines[r.randi_range(0, shrines.size() - 1)]]
			p.target_id = s.id
			steps.append({"k": "walk", "to": s.entrance, "txt": "Going to the shrine"})
			steps.append({"k": "act", "t": r.randi_range(25, 45), "fx": "pray", "anim": "pray", "txt": "Praying"})
		"play":
			var spot := _wander_tile(w, town, p, r, 6)
			steps.append({"k": "walk", "to": spot, "txt": "Running off to play"})
			steps.append({"k": "act", "t": r.randi_range(30, 60), "fx": "play", "anim": "play", "txt": "Playing"})
		"rest":
			var spot := home.entrance if home != null and r.randf() < 0.5 else _wander_tile(w, town, p, r, 5)
			steps.append({"k": "walk", "to": spot, "txt": "Taking a break"})
			steps.append({"k": "act", "t": r.randi_range(25, 50), "fx": "rest", "anim": "sit", "txt": "Resting"})
		"baby":
			if home != null:
				steps.append({"k": "walk", "to": home.entrance, "txt": "Carried home"})
				steps.append({"k": "act", "t": r.randi_range(60, 120), "fx": "idle", "anim": "sleep" if r.randf() < 0.5 else "idle",
					"inside": home.id, "txt": "Babbling at home"})
			else:
				steps.append({"k": "walk", "to": p.camp_tile, "txt": "Carried to the camp"})
				steps.append({"k": "act", "t": r.randi_range(60, 120), "fx": "idle", "anim": "idle", "txt": "Babbling by the tents"})
		"learn":
			var schools: Array = SimTowns.index(w, town.id)["schools"]
			var school: Structure = w.structures[schools[0]]
			p.target_id = school.id
			steps.append({"k": "walk", "to": school.entrance, "txt": "Off to school"})
			steps.append({"k": "act", "t": 120, "fx": "learn", "anim": "sit", "inside": school.id, "txt": "Learning at school"})
		"festival":
			var spot := SimSocial.festival_spot(w, town) + Vector2i(r.randi_range(-3, 3), r.randi_range(-3, 3))
			var kid := p.stage == Person.Stage.CHILD
			steps.append({"k": "walk", "to": spot, "txt": "Joining the festival"})
			steps.append({"k": "act", "t": r.randi_range(60, 100), "fx": "play" if kid else "talk", "anim": "play" if kid else "talk",
				"txt": "Celebrating"})
		"leave":
			steps.append({"k": "walk", "to": SimMigration.entry_point(w, town), "txt": "Leaving the valley"})
			steps.append({"k": "act", "t": 2, "fx": "depart", "anim": "walk", "exact": true, "txt": "Leaving the valley"})
		_:
			what = "wander"
			var spot := _wander_tile(w, town, p, r, 8)
			steps.append({"k": "walk", "to": spot, "txt": "Strolling"})
			steps.append({"k": "act", "t": r.randi_range(10, 30), "fx": "idle", "anim": "idle", "txt": "Looking around"})
	if what != "work":
		p.action = what
	p.steps = steps
	return true


## A tree/rock tile near a workplace (a walkable neighbour of it).
static func _nearby_nature(w: World, s: Structure, mask: PackedByteArray, radius: int, r: RandomNumberGenerator,
		fallback: Vector2i) -> Vector2i:
	var c := s.tile + s.footprint / 2
	var found: Array[Vector2i] = []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var x := c.x + dx
			var y := c.y + dy
			if w.in_bounds(x, y) and mask[w.index(x, y)] != 0:
				found.append(Vector2i(x, y))
	if found.is_empty():
		return fallback
	var t := found[r.randi_range(0, found.size() - 1)]
	var nav := SimNav.for_town(w, s.town_id)
	return nav.nearest_walkable(w, t, 2) if nav != null else t


static func _gathering_spot(w: World, town: Town, p: Person, r: RandomNumberGenerator) -> Vector2i:
	# Singles seek out their crush (courtship needs time together).
	var crush := SimSocial.crush_of(w, p)
	if crush != null and r.randf() < 0.6:
		return Vector2i(roundi(crush.pos.x), roundi(crush.pos.y)) + Vector2i(r.randi_range(-1, 1), r.randi_range(-1, 1))
	# Join someone already chatting, else the shrine or the town centre.
	var chatting: Array[int] = []
	for pid in SimTowns.socializers(w, town.id):
		var q: Person = w.people[pid]
		if pid != p.id and q.action == "socialize":
			chatting.append(pid)
	if not chatting.is_empty() and r.randf() < 0.8:
		var q: Person = w.people[chatting[r.randi_range(0, chatting.size() - 1)]]
		var at := Vector2i(roundi(q.pos.x), roundi(q.pos.y))
		if q.steps.size() > 1 and q.steps[0].has("to"):
			at = q.steps[0]["to"]
		return at + Vector2i(r.randi_range(-1, 1), r.randi_range(-1, 1))
	var shrines: Array = SimTowns.index(w, town.id)["shrines"]
	if not shrines.is_empty() and r.randf() < 0.5:
		var s: Structure = w.structures[shrines[0]]
		return s.entrance + Vector2i(r.randi_range(-2, 2), r.randi_range(0, 2))
	return town.center + Vector2i(r.randi_range(-3, 3), r.randi_range(-3, 3))


static func _wander_tile(w: World, town: Town, p: Person, r: RandomNumberGenerator, reach: int) -> Vector2i:
	var from := Vector2i(roundi(p.pos.x), roundi(p.pos.y))
	var t := from + Vector2i(r.randi_range(-reach, reach), r.randi_range(-reach, reach))
	# Stay inside the territory.
	if Vector2(t - town.center).length() > float(town.radius):
		t = town.center + Vector2i(r.randi_range(-reach, reach), r.randi_range(-reach, reach))
	return t
