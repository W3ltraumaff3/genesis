class_name SimTowns
extends RefCounted
## Town-level rules: structure index per town, housing and job assignment,
## stock helpers, hourly statistics and settlement tiers (plan §4.2, §4.6).


## Structure ids of a town grouped by role, cached per structures_revision:
## { "sites": [...], "homes": [...], "workplaces": [...], "storages": [...],
##   "shrines": [...], "roads": [...], "tracks": [...], "all": [...] } (ascending ids;
##   "roads" are streets and bridges, "tracks" rail, power lines and monorail).
static func index(w: World, town_id: int) -> Dictionary:
	var key := "town_index_%d" % town_id
	var cached: Dictionary = w.cache.get(key, {})
	if not cached.is_empty() and int(cached["rev"]) == w.structures_revision:
		return cached
	var out := {"rev": w.structures_revision, "sites": [], "homes": [], "workplaces": [], "storages": [],
		"shrines": [], "roads": [], "tracks": [], "schools": [], "cemeteries": [], "social": [], "all": []}
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.town_id != town_id or s.state == Structure.State.RUIN:
			continue
		out["all"].append(sid)
		var b := SimCatalog.building(s.type)
		if SimCatalog.is_track(b):
			out["tracks"].append(sid)
		elif SimCatalog.is_road(b):
			out["roads"].append(sid)
		if s.state != Structure.State.DONE:
			out["sites"].append(sid)
			continue
		if SimCatalog.is_home(b):
			out["homes"].append(sid)
		if SimCatalog.job_slots(b) > 0:
			out["workplaces"].append(sid)
		if SimCatalog.is_storage(b):
			out["storages"].append(sid)
		if (b.get("coverage", {}) as Dictionary).has("faith"):
			out["shrines"].append(sid)
		if (b.get("coverage", {}) as Dictionary).has("school"):
			out["schools"].append(sid)
		if b.has("graves"):
			out["cemeteries"].append(sid)
		if s.type == "tavern" or s.type == "market":
			out["social"].append(sid)
	w.cache[key] = out
	return out


## Ids of the town's living people, ascending. Cached until people change
## (call World.mark_people_changed after births, deaths and moves).
static func residents(w: World, town_id: int) -> PackedInt32Array:
	var key := "residents_%d" % town_id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.people_rev:
		return cached[1]
	var out := PackedInt32Array()
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive and p.town_id == town_id:
			out.append(pid)
	w.cache[key] = [w.people_rev, out]
	return out


## People of the town chatting or playing right now (cached per tick).
static func socializers(w: World, town_id: int) -> PackedInt32Array:
	var key := "social_%d" % town_id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.tick:
		return cached[1]
	var out := PackedInt32Array()
	for pid in residents(w, town_id):
		var p: Person = w.people[pid]
		if p.action == "socialize" or p.action == "play" or p.action == "festival":
			out.append(pid)
	w.cache[key] = [w.tick, out]
	return out


## Builders in the town (cached per tick). Haulers only carry materials, so
## they don't count: without builders, workers take turns on the sites.
static func builder_count(w: World, town_id: int) -> int:
	var key := "builders_%d" % town_id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.tick:
		return int(cached[1])
	var n := 0
	for pid in residents(w, town_id):
		var prof := (w.people[pid] as Person).profession
		if prof == "builder":
			n += 1
	w.cache[key] = [w.tick, n]
	return n


## Open construction sites ordered by priority (high first), then id.
static func sites_by_priority(w: World, town_id: int) -> Array:
	var ids: Array = (index(w, town_id)["sites"] as Array).duplicate()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var pa: int = (w.structures[a] as Structure).priority
		var pb: int = (w.structures[b] as Structure).priority
		return pa > pb if pa != pb else a < b)
	return ids


## The entrance of the storage (stockpile/storehouse) nearest to `from`, or
## the town centre when there is none.
static func storage_point(w: World, town: Town, from: Vector2i) -> Vector2i:
	var best := town.center
	var best_d := INF
	for sid in index(w, town.id)["storages"]:
		var s: Structure = w.structures[sid]
		var d := Vector2(s.entrance - from).length_squared()
		if d < best_d:
			best_d = d
			best = s.entrance
	return best


## Stock of a material, or of a chain intermediate (Town.chain: clay, ore,
## sand, wool) which never mixes with the materials.
static func stock(town: Town, good: String) -> int:
	if SimCatalog.is_chain_good(good):
		return int(town.chain.get(good, 0))
	return int(town.stock.get(good, 0))


## `why` names what the change is for in the goods record (SimFlows.REASONS,
## "make:<type>" / "use:<type>" for workshops; "" = not a flow: setup, merges).
static func add_stock(town: Town, good: String, amount: int, why: String) -> void:
	var have := stock(town, good)
	var now := maxi(0, have + amount)
	if SimCatalog.is_chain_good(good):
		town.chain[good] = now
	else:
		town.stock[good] = now
	SimFlows.note(town, good, why, now - have)


## Takes up to `amount` (never more than available); returns what was taken.
static func take_stock(town: Town, good: String, amount: int, why: String) -> int:
	var have := stock(town, good)
	var got := mini(have, maxi(0, amount))
	if SimCatalog.is_chain_good(good):
		town.chain[good] = have - got
	else:
		town.stock[good] = have - got
	SimFlows.note(town, good, why, -got)
	return got


static func members(w: World, hh: Household) -> Array[Person]:
	var out: Array[Person] = []
	for pid in hh.member_ids:
		var p: Person = w.people.get(pid)
		if p != null and p.alive:
			out.append(p)
	return out


## Beds in use and households living in a home.
static func home_load(w: World, home_id: int) -> Vector2i:
	var beds := 0
	var hhs := 0
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.home_id == home_id:
			hhs += 1
			beds += members(w, hh).size()
	return Vector2i(beds, hhs)


## Beds in use and households per home of a town: home id -> Vector2i(beds, households).
static func home_loads(w: World, town_id: int) -> Dictionary:
	var loads: Dictionary = {}
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == town_id and hh.home_id != 0:
			loads[hh.home_id] = (loads.get(hh.home_id, Vector2i.ZERO) as Vector2i) + Vector2i(members(w, hh).size(), 1)
	return loads


## A finished home with a free household slot and `beds` free beds (lowest
## id), or 0.
static func free_home(w: World, town: Town, beds: int) -> int:
	if town == null:
		return 0
	var loads := home_loads(w, town.id)
	for sid in index(w, town.id)["homes"]:
		var cap := SimHomes.capacity(w.structures[sid])
		var load: Vector2i = loads.get(sid, Vector2i.ZERO)
		if load.y < cap.y and load.x + beds <= cap.x:
			return sid
	return 0


## Free beds in homes with a free household slot (immigration).
static func free_beds(w: World, town: Town) -> int:
	var loads := home_loads(w, town.id)
	var n := 0
	for sid in index(w, town.id)["homes"]:
		var cap := SimHomes.capacity(w.structures[sid])
		var load: Vector2i = loads.get(sid, Vector2i.ZERO)
		if load.y < cap.y:
			n += maxi(0, cap.x - load.x)
	return n


## Unfilled job slots in finished workplaces.
static func open_jobs(w: World, town: Town) -> int:
	var used: Dictionary = {}
	for pid in residents(w, town.id):
		var p: Person = w.people[pid]
		if p.workplace_id != 0:
			used[p.workplace_id] = int(used.get(p.workplace_id, 0)) + 1
	var n := 0
	for sid in index(w, town.id)["workplaces"]:
		n += maxi(0, SimCatalog.job_slots(SimCatalog.building((w.structures[sid] as Structure).type)) - int(used.get(sid, 0)))
	return n


static func workers_of(w: World, workplace_id: int) -> int:
	var n := 0
	var s: Structure = w.structures.get(workplace_id)
	if s == null:
		return 0
	for pid in residents(w, s.town_id):
		var p: Person = w.people[pid]
		if p.alive and p.workplace_id == workplace_id:
			n += 1
	return n


static func can_work(p: Person) -> bool:
	return p.alive and not p.leaving and (p.stage == Person.Stage.ADULT or p.stage == Person.Stage.TEEN or p.stage == Person.Stage.ELDER)


## Moves homeless households into finished homes with free household slots
## and enough beds (lowest household id first, nearest free home).
static func assign_homes(w: World, town: Town) -> int:
	var moved := 0
	var homes: Array = index(w, town.id)["homes"]
	if homes.is_empty():
		return 0
	# Beds and households in use per home, in one pass.
	var loads: Dictionary = {}
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.home_id != 0:
			loads[hh.home_id] = (loads.get(hh.home_id, Vector2i.ZERO) as Vector2i) + Vector2i(members(w, hh).size(), 1)
	# Bigger families first (children shouldn't camp while singles have
	# cottages), then by id.
	var waiting: Array = []
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == town.id and hh.home_id == 0 and not (hh.leaving_tick >= 0 and w.tick >= hh.leaving_tick):
			var n := members(w, hh).size()
			if n > 0:
				waiting.append([n, hid])
	waiting.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	for item: Array in waiting:
		var hh: Household = w.households[item[1]]
		var size: int = item[0]
		var best := 0
		var best_d := INF
		for sid in homes:
			var s: Structure = w.structures[sid]
			var cap := SimHomes.capacity(s)
			var load: Vector2i = loads.get(sid, Vector2i.ZERO)
			if load.y >= cap.y or load.x + size > cap.x:
				continue
			var d := Vector2(s.entrance - town.center).length_squared()
			if d < best_d:
				best_d = d
				best = sid
		if best != 0:
			hh.home_id = best
			hh.tent = false
			loads[best] = (loads.get(best, Vector2i.ZERO) as Vector2i) + Vector2i(size, 1)
			moved += 1
	return moved


## A player's suggestion: the household moves into another home of its town
## (validated by SimCommands: finished home with room).
static func move_household(w: World, hh: Household, home_id: int) -> void:
	var home: Structure = w.structures[home_id]
	hh.home_id = home_id
	hh.tent = false
	for m in members(w, hh):
		m.camp_tile = home.entrance
		SimEvents.remember(w, m, "We moved into a new home")
		if m.inside != 0 and m.inside != home_id and m.action == "sleep":
			SimPeople.abort_action(w, m)   # wake up and walk over
	SimEvents.add(w, "moved_home", hh.town_id, "The %s family moved house" % hh.name, [], [hh.id], {"home": home_id})


## Gives unemployed working-age people a free job slot (nearest to home).
## Builders and haulers chosen by the player keep their profession.
static func assign_jobs(w: World, town: Town) -> int:
	var places: Array = index(w, town.id)["workplaces"]
	if places.is_empty():
		return 0
	var free: Dictionary = {}   # workplace id -> free slots
	var used: Dictionary = {}
	for pid in residents(w, town.id):
		var p: Person = w.people[pid]
		if p.alive and p.workplace_id != 0:
			used[p.workplace_id] = int(used.get(p.workplace_id, 0)) + 1
	for sid in places:
		var slots := SimCatalog.job_slots(SimCatalog.building((w.structures[sid] as Structure).type))
		var f := slots - int(used.get(sid, 0))
		if f > 0:
			free[sid] = f
	var assigned := 0
	# Adults and elders first; teens fill what is left as apprentices.
	var order: Array[int] = []
	for teen_pass in [false, true]:
		for pid in residents(w, town.id):
			if ((w.people[pid] as Person).stage == Person.Stage.TEEN) == teen_pass:
				order.append(pid)
	for pid in order:
		if free.is_empty():
			break
		var p: Person = w.people[pid]
		if p.town_id != town.id or not can_work(p) or p.workplace_id != 0 or p.profession == "builder":
			continue
		var origin := _home_tile(w, p, town)
		var best := 0
		var best_d := INF
		for sid in free:
			var d := Vector2((w.structures[sid] as Structure).entrance - origin).length_squared()
			if d < best_d or (d == best_d and sid < best):
				best_d = d
				best = sid
		take_job(w, p, best)
		free[best] = int(free[best]) - 1
		if int(free[best]) <= 0:
			free.erase(best)
		assigned += 1
	return assigned


## Puts a person on a workplace; profession follows the first job kind
## with a free slot (workplace 0 clears the job).
static func take_job(w: World, p: Person, workplace_id: int) -> void:
	p.workplace_id = workplace_id
	if workplace_id == 0:
		if p.profession != "builder":
			p.profession = ""
		return
	var s: Structure = w.structures[workplace_id]
	var jobs: Dictionary = SimCatalog.building(s.type).get("jobs_int", {})
	var kinds: Array = jobs.keys()
	kinds.sort()
	var counts: Dictionary = {}
	for pid in residents(w, s.town_id):
		var q: Person = w.people[pid]
		if q != p and q.alive and q.workplace_id == workplace_id:
			counts[q.profession] = int(counts.get(q.profession, 0)) + 1
	p.profession = str(kinds[0])
	for k in kinds:
		if int(counts.get(k, 0)) < int(jobs[k]):
			p.profession = str(k)
			break


static func _home_tile(w: World, p: Person, town: Town) -> Vector2i:
	var hh: Household = w.households.get(p.household_id)
	if hh != null and hh.home_id != 0 and w.structures.has(hh.home_id):
		return (w.structures[hh.home_id] as Structure).entrance
	return town.center


## Hourly bookkeeping: housing, jobs, statistics, household mood.
static func hourly(w: World, town: Town) -> void:
	assign_homes(w, town)
	assign_jobs(w, town)
	staff_crew(w, town)
	balance_labour(w, town)
	update_stats(w, town)


## Labour follows food (simulation.md §4): one adult an hour moves from the
## food workplaces into a free non-food slot while food is plentiful, or
## back to a free field slot while it runs short. Only when nobody is
## unemployed (the job market fills free slots first).
static func balance_labour(w: World, town: Town) -> void:
	var rich := town.food_days > SimCatalog.balf("production.labour.food_rich_days", 30.0)
	var poor := town.food_days < SimCatalog.balf("production.labour.food_poor_days", 10.0)
	var ids := residents(w, town.id).duplicate()
	ids.sort()
	var staff: Dictionary = {}   # workplace -> [adult worker ids]
	for pid in ids:
		var p: Person = w.people[pid]
		if not p.alive or p.leaving or p.stage != Person.Stage.ADULT:
			continue
		if p.workplace_id == 0:
			if p.profession != "builder" and p.profession != "hauler":
				return   # someone is unemployed: the job market comes first
			continue
		if p.profession == "hauler":
			continue
		if not staff.has(p.workplace_id):
			staff[p.workplace_id] = []
		(staff[p.workplace_id] as Array).append(pid)
	var places: Array = (index(w, town.id)["workplaces"] as Array).duplicate()
	places.sort()
	var keys := staff.keys()
	keys.sort()
	# An empty workplace (its last worker died or left) gets one worker from
	# the fullest workplace that keeps at least one (no farmer while food
	# runs short).
	for sid in places:
		var s: Structure = w.structures[sid]
		if workers_of(w, sid) > 0 or SimCoins.structure_paused(w, s) or SimCatalog.job_slots(SimCatalog.building(s.type)) <= 0:
			continue
		var donor := 0
		var size := 1
		for k in keys:
			var d: Structure = w.structures.get(k)
			if d == null or (poor and str(SimCatalog.building(d.type).get("produces", "")) == "food"):
				continue
			if (staff[k] as Array).size() > size:
				size = (staff[k] as Array).size()
				donor = k
		if donor != 0:
			take_job(w, w.people[int((staff[donor] as Array).back())], sid)
			return
		break
	if not rich and not poor:
		return
	var to := 0
	for sid in places:
		var s: Structure = w.structures[sid]
		var food := str(SimCatalog.building(s.type).get("produces", "")) == "food"
		if food != poor or SimCoins.structure_paused(w, s):
			continue
		if workers_of(w, sid) < SimCatalog.job_slots(SimCatalog.building(s.type)):
			to = sid
			break
	if to == 0:
		return
	var from := 0
	var most := 0 if rich else 1
	for sid in keys:
		var s: Structure = w.structures.get(sid)
		if s == null:
			continue
		var food := str(SimCatalog.building(s.type).get("produces", "")) == "food"
		if food != rich:
			continue
		if (staff[sid] as Array).size() > most:
			most = (staff[sid] as Array).size()
			from = sid
	if from == 0:
		return
	take_job(w, w.people[int((staff[from] as Array).back())], to)


## Builders the town wants: base + residents / per_people, at most max.
static func crew_target(w: World, town: Town) -> int:
	var n := residents(w, town.id).size()
	return mini(SimCatalog.bali("construction.crew.max", 10),
		SimCatalog.bali("construction.crew.base", 2) + n / maxi(1, SimCatalog.bali("construction.crew.per_people", 25)))


## The builder crew grows with the town (simulation.md §3): while a site has
## work left, one person an hour joins a short crew; after a day without
## sites, one builder an hour above the base goes back to the job market.
static func staff_crew(w: World, town: Town) -> void:
	var busy := false
	for sid in index(w, town.id)["sites"]:
		if (w.structures[sid] as Structure).progress < 1.0:
			busy = true
			break
	if busy:
		town.econ["crew_idle_since"] = w.tick
		if builder_count(w, town.id) >= crew_target(w, town):
			return
		# A camp's crew only takes people without a job (its woodcutter must
		# keep cutting); from 25 residents on workers join it too.
		var p := _crew_recruit(w, town, crew_target(w, town) > SimCatalog.bali("construction.crew.base", 2))
		if p != null:
			take_job(w, p, 0)
			p.profession = "builder"
			w.cache.erase("builders_%d" % town.id)
		return
	var since := int(town.econ.get("crew_idle_since", w.tick))
	if w.tick - since < SimCatalog.bali("construction.crew.idle_hours", 24) * World.TICKS_PER_HOUR:
		return
	if builder_count(w, town.id) <= SimCatalog.bali("construction.crew.base", 2):
		return
	var ids := residents(w, town.id).duplicate()
	ids.sort()
	for i in range(ids.size() - 1, -1, -1):
		var b: Person = w.people[ids[i]]
		if b.profession == "builder" and b.workplace_id == 0:
			b.profession = ""
			w.cache.erase("builders_%d" % town.id)
			return


## An adult without a job, else the newest worker of the fullest workplace
## that keeps at least one worker (no food workplaces while food runs short).
static func _crew_recruit(w: World, town: Town, from_work: bool) -> Person:
	var ids := residents(w, town.id).duplicate()
	ids.sort()
	for pid in ids:
		var p: Person = w.people[pid]
		if p.alive and not p.leaving and p.stage == Person.Stage.ADULT and p.workplace_id == 0 and p.profession != "builder" and p.profession != "hauler":
			return p
	if not from_work:
		return null
	var short := town.food_days < SimEconData.f("economy.alerts.food_warn_days", 3.0)
	var staff: Dictionary = {}   # workplace -> [person ids]
	for pid in ids:
		var p: Person = w.people[pid]
		if p.alive and not p.leaving and p.stage == Person.Stage.ADULT and p.workplace_id != 0 and p.profession != "hauler":
			if not staff.has(p.workplace_id):
				staff[p.workplace_id] = []
			(staff[p.workplace_id] as Array).append(pid)
	var best := 0
	var most := 1
	var keys := staff.keys()
	keys.sort()
	for sid in keys:
		var s: Structure = w.structures.get(sid)
		if s == null or (short and str(SimCatalog.building(s.type).get("produces", "")) == "food"):
			continue
		if (staff[sid] as Array).size() > most:
			most = (staff[sid] as Array).size()
			best = sid
	if best == 0:
		return null
	return w.people[int((staff[best] as Array).back())]


static func update_stats(w: World, town: Town) -> void:
	var pop := 0
	var homeless := 0
	var happy := 0.0
	for pid in residents(w, town.id):
		var p: Person = w.people[pid]
		if not p.alive or p.town_id != town.id:
			continue
		pop += 1
		happy += p.happiness
		var hh: Household = w.households.get(p.household_id)
		if hh == null or hh.home_id == 0:
			homeless += 1
	town.population = pop
	town.homeless = homeless
	var per_day := daily_food_need(w, town)
	var food := float(stock(town, "food"))
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == town.id:
			food += float(hh.pantry.get("food", 0))
			var ms := members(w, hh)
			if not ms.is_empty():
				var m := 0.0
				for p in ms:
					m += p.happiness
				hh.mood = m / float(ms.size())
	town.food_days = food / per_day if per_day > 0.0 else 99.0
	town.stats["happiness"] = happy / float(pop) if pop > 0 else 0.0


## Expected food eaten per day by the town (meals at the balance rates).
static func daily_food_need(w: World, town: Town) -> float:
	var awake_h := 24.0 - (SimCatalog.balf("schedule.wake_hour", 6.0) + 24.0 - SimCatalog.balf("schedule.bed_hour", 21.5))
	var per_person := (SimCatalog.balf("needs.hunger_per_hour", 4.0) * awake_h
		+ SimCatalog.balf("needs.hunger_sleep_per_hour", 1.5) * (24.0 - awake_h)) / SimCatalog.balf("meal.hunger", 38.0)
	var pop := residents(w, town.id).size()
	return per_person * float(pop) * float(SimCatalog.bali("meal.food", 1)) + SimTenants.food_need_per_day(w, town)


## Territory radius at Camp tier: the site's radius, else the balance default.
static func base_radius(w: World, town: Town) -> int:
	if town.site_id >= 0 and town.site_id < w.town_sites.size():
		return int(w.town_sites[town.site_id]["radius"])
	return SimCatalog.bali("territory.base_radius", 22)


## Daily stage check (plans/PROGRESSION_PLAN.md §2; rules in SimProgress).
## Returns true when the stage went up.
static func update_tier(w: World, town: Town) -> bool:
	return SimProgress.update_stage(w, town)
