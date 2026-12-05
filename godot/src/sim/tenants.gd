class_name SimTenants
extends RefCounted
## Tenants of dense homes (plans/PROGRESSION_PLAN.md §4 hybrid population,
## docs/specs/simulation.md §16b). Homes at level 5-8 hold tenants as a
## number per structure (`Structure.tenants`) with one aggregate mood
## (`Structure.tenant_mood`): no Person objects, so a megacity costs about
## what its named residents cost. Tenants count for the population and stage
## targets, pay rent, buy goods, eat from the stock and staff the free job
## slots of industry and offices.


static func tv(key: String, fallback: float) -> float:
	return SimCatalog.balf("tenants." + key, fallback)


## Tenants a home can hold at its level (0 below level 5).
static func capacity(s: Structure) -> int:
	if s == null or not SimCatalog.is_home(SimCatalog.building(s.type)):
		return 0
	var per := float(SimHomes.level_def(s.level).get("tenants_per_tile", 0.0))
	if per <= 0.0:
		return 0
	var n := 0
	for l: Array in SimHomes.lots_of(s):
		n += int(floor(float(int(l[2]) * int(l[3])) * per + 0.0001))
	return n


## Homes of the town that hold (or may hold) tenants, ascending ids;
## homes being upgraded keep their tenants.
static func dense_homes(w: World, town_id: int) -> Array[int]:
	var out: Array[int] = []
	for sid in SimTowns.index(w, town_id)["all"]:
		var s: Structure = w.structures[sid]
		if (s.level >= 5 or s.tenants > 0) and SimCatalog.is_home(SimCatalog.building(s.type)):
			out.append(sid)
	return out


## Tenants living in the town.
static func total(w: World, town: Town) -> int:
	if town == null:
		return 0
	var n := 0
	for sid in dense_homes(w, town.id):
		n += (w.structures[sid] as Structure).tenants
	return n


## Mean happiness over named residents and tenants (tenants weighted by
## their number), the stage requirement's "happiness".
static func mean_happiness(w: World, town: Town) -> float:
	var named := float(town.population)
	var sum := float(town.stats.get("happiness", 0.0)) * named
	var n := named
	for sid in dense_homes(w, town.id):
		var s: Structure = w.structures[sid]
		if s.tenants > 0:
			sum += s.tenant_mood * float(s.tenants)
			n += float(s.tenants)
	return sum / n if n > 0.0 else 0.0


## Food tenants eat per day (Town.food_days counts it).
static func food_need_per_day(w: World, town: Town) -> float:
	return float(total(w, town)) * tv("food_per_tenant_day", 0.1)


# --- Work ---------------------------------------------------------------------

## Tenant workers: tenants x work_share, at no_transport_work of that for
## homes without transport (jobs are out of reach).
static func workers(w: World, town: Town) -> int:
	var share := tv("work_share", 0.5)
	var far := tv("no_transport_work", 0.6)
	var n := 0.0
	for sid in dense_homes(w, town.id):
		var s: Structure = w.structures[sid]
		if s.tenants <= 0:
			continue
		var k := 1.0 if bool(SimCoverage.home(w, sid).get("transport", false)) else far
		n += float(s.tenants) * share * k
	return int(floor(n))


## Tenant workers per workplace: { sid: n } for open workplaces with
## `tenant_jobs`, filling the slots named workers leave free in ascending id
## order. Cached per tick for readers (UI); the simulation itself always
## computes it fresh (compute_staffing), so what a viewer looks at never
## changes the outcome.
static func staffing(w: World, town: Town) -> Dictionary:
	var key := "tenant_staff_%d" % town.id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.tick and int(cached[1]) == w.structures_revision:
		return cached[2]
	var out := compute_staffing(w, town)
	w.cache[key] = [w.tick, w.structures_revision, out]
	return out


static func compute_staffing(w: World, town: Town) -> Dictionary:
	var out := {}
	var left := workers(w, town)
	if left > 0:
		var named: Dictionary = {}
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			if p.workplace_id != 0:
				named[p.workplace_id] = int(named.get(p.workplace_id, 0)) + 1
		# Services first (healers, schools, stations: coverage and safety),
		# then industry and offices, fields last (first while food runs
		# short); by id within each.
		var order: Array = []
		for sid in SimTowns.index(w, town.id)["workplaces"]:
			var s: Structure = w.structures[sid]
			var b := SimCatalog.building(s.type)
			if not bool(b.get("tenant_jobs", false)) or SimServices.closed(w, s):
				continue
			var prio := 2 if SimCatalog.is_field(b) else (1 if not str(b.get("produces", "")).is_empty() or b.has("business_coins") else 0)
			if prio == 2 and town.food_days < tv("fields_first_below_food_days", 4.0):
				prio = -1   # food runs short: the fields first
			order.append([prio, sid])
		order.sort()
		for row: Array in order:
			if left <= 0:
				break
			var sid := int(row[1])
			var b := SimCatalog.building((w.structures[sid] as Structure).type)
			var free := SimCatalog.job_slots(b) - int(named.get(sid, 0))
			if free <= 0:
				continue
			var n := mini(free, left)
			out[sid] = n
			left -= n
	return out


## Tenant workers per workplace for sim rules ({} when the town has no
## tenants, so the early game pays nothing for it). Computed fresh.
static func sim_staffing(w: World, town: Town) -> Dictionary:
	return compute_staffing(w, town) if total(w, town) > 0 else {}


## Tenant workers on one workplace.
static func staffed(w: World, sid: int) -> int:
	var s: Structure = w.structures.get(sid)
	if s == null:
		return 0
	var town: Town = w.towns.get(s.town_id)
	return int(staffing(w, town).get(sid, 0)) if town != null else 0


## { workers, slots, staffed }: tenant workers, free tenant job slots and
## how many of them are filled (`st`: a staffing map, else the cached one).
static func workforce(w: World, town: Town, st: Dictionary = {}) -> Dictionary:
	if st.is_empty():
		st = staffing(w, town)
	var filled := 0
	for sid in st:
		filled += int(st[sid])
	var slots := 0
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var b := SimCatalog.building((w.structures[sid] as Structure).type)
		if bool(b.get("tenant_jobs", false)):
			slots += SimCatalog.job_slots(b)
	return {"workers": workers(w, town), "slots": slots, "staffed": filled}


## Share of tenant workers with a job (1.0 when there are none).
static func employment(w: World, town: Town, st: Dictionary = {}) -> float:
	var wf := workforce(w, town, st)
	var n := int(wf["workers"])
	return 1.0 if n <= 0 else clampf(float(wf["staffed"]) / float(n), 0.0, 1.0)


## One hour of tenant work in a workplace: output with the recipe's inputs,
## like named workers (SimPeople._work_tick).
static func produce(w: World, town: Town, s: Structure, n: int) -> void:
	var b := SimCatalog.building(s.type)
	var good := str(b.get("produces", ""))
	if good.is_empty() or n <= 0:
		return
	var recipe := SimPeople.production_key(b)
	var rate := SimCatalog.balf("production.%s.per_worker_hour" % recipe, 0.5) * SimProgress.prod_factor(w, town, good)
	s.work_accum += rate * tv("tenant_skill", 0.9) * float(n)
	var inputs: Dictionary = SimCatalog.bal("production.%s.inputs" % recipe, {})
	while s.work_accum >= 1.0:
		for g in inputs:
			if SimEconomy.input_free(w, town, str(g), recipe) < int(inputs[g]):
				s.work_accum = minf(s.work_accum, 1.0)
				SimFlows.wait(town, s.type, str(g), n * World.TICKS_PER_HOUR)
				return
		for g in inputs:
			SimTowns.take_stock(town, str(g), int(inputs[g]), "use:" + s.type)
		s.work_accum -= 1.0
		SimTowns.add_stock(town, good, 1, "make:" + s.type)
		town.stats["made_" + good] = int(town.stats.get("made_" + good, 0)) + 1


# --- Mood ---------------------------------------------------------------------

## The mood terms of a home's tenants: [{ label, value }] (largest first).
## `emp`: the town's tenant employment (computed when < 0).
static func mood_terms(w: World, s: Structure, emp: float = -1.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var town: Town = w.towns.get(s.town_id)
	if town == null:
		return out
	var cov := SimCoverage.home(w, s.id)
	var m: Dictionary = SimCatalog.bal("tenants.mood", {})
	var add := func(label: String, key: String) -> void:
		var v := float(m.get(key, 0.0))
		if v != 0.0:
			out.append({"label": label, "value": v})
	if bool(cov.get("running_water", false)) or bool(cov.get("water", false)):
		add.call("Water", "water")
	else:
		add.call("No water", "no_water")
	for pair: Array in [["market", "Shops"], ["health", "Doctors"], ["school", "Schools"], ["fun", "Fun"], ["transport", "Trains and trams"]]:
		if bool(cov.get(str(pair[0]), false)):
			add.call(str(pair[1]), str(pair[0]))
	if bool(cov.get("power", false)):
		add.call("Electricity", "power")
	elif s.level >= 6:
		add.call("No electricity", "no_power")
	if bool(cov.get("safety", false)):
		add.call("Safe streets", "safety")
	elif town.tier >= int(SimServices.sv("crime_from_stage", 7.0)):
		add.call("Crime in the streets", "no_safety")
	if SimTowns.stock(town, "goods") > 0 and not bool(town.econ.get("tenant_goods_short", false)):
		add.call("Goods in the shops", "goods")
	else:
		add.call("No goods to buy", "no_goods")
	var e := emp if emp >= 0.0 else employment(w, town)
	if e >= 0.9:
		add.call("Work for everyone", "jobs")
	elif e < 0.5:
		add.call("No work", "no_jobs")
	var beauty := float(cov.get("beauty", 40))
	var bv := clampf(roundf((beauty - 40.0) / float(m.get("beauty_div", 5.0))), float(m.get("beauty_min", -6.0)), float(m.get("beauty_max", 6.0)))
	if bv >= 1.0:
		out.append({"label": "Pleasant street", "value": bv})
	elif bv <= -1.0:
		out.append({"label": "Smoke and noise", "value": bv})
	if SimEconomy.market_on(w, town):
		match str(town.policies.get("tax", "normal")):
			"high":
				add.call("Heavy taxes", "tax_high")
			"low":
				add.call("Low taxes", "tax_low")
	var pride := SimProgress.effect(w, town, "happiness")
	if pride != 0.0:
		out.append({"label": "Pride in the town", "value": pride})
	if SimCoins.paused(w, town):
		add.call("Services closed", "closed")
	if town.food_days < 1.0 or bool(town.econ.get("tenant_hungry", false)):
		add.call("Hunger", "no_food")
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va := absf(float(a["value"]))
		var vb := absf(float(b["value"]))
		return va > vb if va != vb else str(a["label"]) < str(b["label"]))
	return out


static func mood_target(w: World, s: Structure, emp: float = -1.0) -> float:
	var t := tv("mood.base", 50.0)
	for e in mood_terms(w, s, emp):
		t += float(e["value"])
	return clampf(t, 0.0, 100.0)


# --- Hourly and payday ---------------------------------------------------------

## Hourly per town (Sim's staggered town minute): moods, moving in and out,
## tenants' work in the day, food.
static func hourly(w: World, town: Town, hour: int) -> void:
	var homes := dense_homes(w, town.id)
	if homes.is_empty():
		return
	var ease := tv("mood_ease", 0.1)
	var grow := tv("growth_per_hour", 0.03)
	var leave := tv("leave_per_hour", 0.02)
	var move_in := tv("move_in_mood", 50.0)
	var move_out := tv("move_out_mood", 35.0)
	var st := compute_staffing(w, town)
	var emp := employment(w, town, st)
	var changed := false
	# A town without food (or without its own people) loses its tenants: they
	# buy their bread in the town and move on when there is none.
	var hungry := town.food_days < 0.5 or bool(town.econ.get("tenant_hungry", false)) or town.population == 0
	for sid in homes:
		var s: Structure = w.structures[sid]
		var cap := capacity(s)
		if s.tenants > cap:
			s.tenants = cap
			changed = true
		if cap <= 0:
			continue
		if s.tenant_mood <= 0.0:
			s.tenant_mood = tv("start_mood", 55.0)
		s.tenant_mood = clampf(s.tenant_mood + (mood_target(w, s, emp) - s.tenant_mood) * ease, 0.0, 100.0)
		if s.tenant_mood >= move_in and s.tenants < cap and not hungry:
			s.tenants = mini(cap, s.tenants + maxi(1, roundi(float(cap) * grow)))
			changed = true
		elif (s.tenant_mood < move_out or hungry) and s.tenants > 0:
			s.tenants = maxi(0, s.tenants - maxi(1, roundi(float(cap) * leave)))
			changed = true
	var n := total(w, town)
	if changed:
		town.stats["tenants"] = n
		town.stats["tenants_peak"] = maxi(n, int(town.stats.get("tenants_peak", 0)))
	if n > 0 and not town.stats.has("tenants_first_tick"):
		town.stats["tenants_first_tick"] = w.tick
		SimEcon.event(w, "tenants_arrived", town.id, "The first tenants moved into %s" % town.name, [], [], {"tenants": n})
	# Food: tenants eat from the town stock (fractional carry).
	var need := float(n) * tv("food_per_tenant_day", 0.1) / 24.0 + float(town.econ.get("tenant_food", 0.0))
	var eat := int(need)
	town.econ["tenant_food"] = need - float(eat)
	if eat > 0:
		var got := SimTowns.take_stock(town, "food", eat, "tenants")
		town.econ["tenant_hungry"] = got < eat
		SimFlows.missed(town, "food", "tenants", eat - got)
	# Work during the day.
	if hour >= int(tv("work_from_hour", 8.0)) and hour < int(tv("work_until_hour", 17.0)):
		var ids: Array = st.keys()
		ids.sort()
		for sid in ids:
			produce(w, town, w.structures[sid], int(st[sid]))


## Payday (18:00, market economy): tenants' rent and goods, offices'
## business coins; all come from outside the valley (minted). Returns the
## rent paid (it counts for the market income bonus).
static func payday(w: World, town: Town) -> int:
	var n := total(w, town)
	var rent := 0
	if n > 0:
		var per := float(SimCatalog.bal("tenants.rent", {}).get(str(town.policies.get("tax", "normal")), 0.5))
		# Taller homes pay more rent (tenants.rent_level by home level):
		# growing tall funds the upkeep of a modern town.
		var levels: Dictionary = SimCatalog.bal("tenants.rent_level", {})
		var weighted := 0.0
		for sid in dense_homes(w, town.id):
			var h: Structure = w.structures[sid]
			weighted += float(h.tenants) * float(levels.get(str(h.level), 1.0))
		var acc := weighted * per + float(town.econ.get("tenant_rent_carry", 0.0))
		rent = int(acc)
		town.econ["tenant_rent_carry"] = acc - float(rent)
		SimEconomy.mint(w, town, "tenant_rent", rent)
		var want_f := float(n) * tv("goods_per_tenant_day", 0.02) + float(town.econ.get("tenant_goods_carry", 0.0))
		var want := int(want_f)
		town.econ["tenant_goods_carry"] = want_f - float(want)
		if want > 0:
			var got := SimTowns.take_stock(town, "goods", mini(want, maxi(0, SimEconomy.input_free(w, town, "goods"))), "tenants")
			town.econ["tenant_goods_short"] = got < want
			SimFlows.missed(town, "goods", "tenants", want - got)
			SimEconomy.mint(w, town, "tenant_goods", got * SimEconData.i("economy.market.goods_price", 6))
	var biz := 0
	var st := compute_staffing(w, town)
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		var per_slot := int(SimCatalog.building(s.type).get("business_coins", 0))
		if per_slot <= 0 or SimServices.closed(w, s):
			continue
		biz += per_slot * (SimTowns.workers_of(w, sid) + int(st.get(sid, 0)))
	SimEconomy.mint(w, town, "business", biz)
	return rent


# --- View hook -------------------------------------------------------------------

## A small deterministic sample of tenants to show as walkers (rendering is
## the view's job): [{ home, tile, seed }], one per `walker_per` tenants of
## each home, at most `max_n`.
static func walker_sample(w: World, town_id: int, max_n: int = -1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if max_n < 0:
		max_n = int(tv("walker_max", 40.0))
	var per := maxi(1, int(tv("walker_per", 25.0)))
	for sid in dense_homes(w, town_id):
		var s: Structure = w.structures[sid]
		for i in s.tenants / per:
			if out.size() >= max_n:
				return out
			out.append({"home": sid, "tile": s.entrance, "seed": SimRng.hash_ints(sid, i, 7919)})
	return out
