class_name SimHooks
extends RefCounted
## Extension points between the life simulation (SIM-LIFE) and the economy,
## faith and goals (SIM-ECON); economy.md §9. SIM calls these; ECON fills
## them. Pure, deterministic, plain data, cheap: happiness_modifiers runs
## hourly per person, attractiveness_terms daily per town.


## Extra happiness terms for one person: [{ "label": String, "value": float }]
## (e.g. "+8 lovely garden nearby", "-8 no water within reach").
static func happiness_modifiers(world: World, person: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var town: Town = world.towns.get(person.town_id)
	if town == null or not person.alive:
		return out
	var hh: Household = world.households.get(person.household_id)
	var home_id := hh.home_id if hh != null else 0
	var cov: Dictionary = SimCoverage.home(world, home_id) if home_id != 0 else {}
	if town.population >= 8 and not bool(cov.get("water", false)):
		out.append({"label": "No water within reach", "value": -8.0})
	if bool(cov.get("faith", false)):
		out.append({"label": "A shrine close by", "value": 3.0})
	elif town.population >= 8:
		out.append({"label": "No shrine nearby", "value": -3.0})
	if bool(cov.get("market", false)):
		out.append({"label": "Market nearby", "value": 3.0})
	if bool(cov.get("health", false)):
		out.append({"label": "A healer nearby", "value": 2.0})
	if bool(cov.get("fun", false)):
		out.append({"label": "A tavern nearby", "value": 3.0})
	if bool(cov.get("school", false)) and hh != null:
		for p in SimTowns.members(world, hh):
			if p.stage == Person.Stage.CHILD:
				out.append({"label": "School for the children", "value": 3.0})
				break
	if home_id != 0:
		var b := float(cov.get("beauty", 40))
		var v := clampf(roundf((b - 40.0) / 5.0), -4.0, 8.0)
		if v >= 1.0:
			out.append({"label": "Lovely surroundings", "value": v})
		elif v <= -1.0:
			out.append({"label": "Drab, noisy surroundings", "value": v})
	if town.population > 0 and town.food_days < 1.0:
		out.append({"label": "The stores are nearly empty", "value": -8.0})
	if person.wages_owed > 0:
		out.append({"label": "Wages unpaid", "value": SimEconData.f("economy.unpaid_mood", -6.0)})
	var res := 0.0
	for g in person.god_resentment:
		res = maxf(res, float(person.god_resentment[g]))
	if res >= 10.0:
		out.append({"label": "Resents the god", "value": -roundf(res / 5.0)})
	var dev := 0.0
	for g in person.devotion:
		dev = maxf(dev, float(person.devotion[g]))
	if dev >= 70.0:
		out.append({"label": "Strong faith", "value": 3.0})
	if SimEconomy.market_on(world, town):
		match str(town.policies.get("tax", "normal")):
			"high":
				out.append({"label": "Heavy taxes", "value": -3.0})
			"low":
				out.append({"label": "Low taxes", "value": 2.0})
	var pride := SimProgress.effect(world, town, "happiness")
	if pride != 0.0:
		out.append({"label": "Pride in the town", "value": pride})
	if SimCoins.paused(world, town):
		out.append({"label": "Services closed (no upkeep)", "value": -4.0})
	if home_id != 0:
		out.append_array(SimServices.happiness_terms(world, town, world.structures.get(home_id), cov))
	return out


## Extra attractiveness terms for a town (0..100 scale contributions):
## [{ "label": String, "value": float }] (coverage, beauty, miracles, difficulty).
static func attractiveness_terms(world: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var water := SimCoverage.homes_share(world, town.id, "water")
	if water.y > 0 and water.x > 0:
		out.append({"label": "Water for the homes", "value": roundf(8.0 * float(water.x) / float(water.y))})
	var faith := SimCoverage.homes_share(world, town.id, "faith")
	if faith.y > 0 and faith.x > 0:
		out.append({"label": "Shrine for the homes", "value": roundf(5.0 * float(faith.x) / float(faith.y))})
	var services := {"market": "A market", "healer": "A healer", "school": "A school", "tavern": "A tavern"}
	var have := {}
	for sid in SimTowns.index(world, town.id)["all"]:
		var s: Structure = world.structures[sid]
		if s.state == Structure.State.DONE and services.has(s.type):
			have[s.type] = true
	for k in ["market", "healer", "school", "tavern"]:
		if have.has(k):
			out.append({"label": services[k], "value": 3.0})
	var beauty := clampf(roundf((SimCoverage.mean_home_beauty(world, town.id) - 50.0) * 0.3), -6.0, 8.0)
	if absf(beauty) >= 1.0:
		out.append({"label": "Pretty homes" if beauty > 0.0 else "Drab homes", "value": beauty})
	var days := float(SimEconData.i("powers.faith.miracle_days", 2) * World.TICKS_PER_DAY)
	if town.stats.has("miracle_tick") and float(world.tick - int(town.stats["miracle_tick"])) < days:
		out.append({"label": "Recent miracles", "value": 6.0})
	if town.stats.has("smite_tick") and float(world.tick - int(town.stats["smite_tick"])) < days:
		out.append({"label": "The god's wrath", "value": -10.0})
	for tid in World.sorted_ids(world.towns):
		if tid != town.id and SimTrade.connected(world, town, world.towns[tid]):
			out.append({"label": "On a trade road", "value": 3.0})
			break
	var transit := SimCoverage.homes_share(world, town.id, "transport")
	if transit.y > 0 and transit.x > 0:
		out.append({"label": "Trains and trams", "value": roundf(4.0 * float(transit.x) / float(transit.y))})
	var fame := SimProgress.effect(world, town, "attract")
	if fame != 0.0:
		out.append({"label": "Famous landmark", "value": fame})
	var imm := SimDifficulty.mult(world, "immigration")
	if absf(imm) > 0.0:
		out.append({"label": "Gentle valley" if imm > 0.0 else "Harsh land", "value": imm})
	if SimEconomy.market_on(world, town):
		match str(town.policies.get("tax", "normal")):
			"high":
				out.append({"label": "Heavy taxes", "value": -4.0})
			"low":
				out.append({"label": "Low taxes", "value": 3.0})
	return out


## Whether `tile` is served by a finished building with `coverage[kind]`.
static func has_coverage(world: World, town_id: int, tile: Vector2i, kind: String) -> bool:
	return SimCoverage.covered(world, town_id, kind, tile)


## Whether a person may work on a construction site (rival gods: only the
## blueprints of their own god; roads and markets are shared).
static func may_work_on(world: World, person: Person, structure: Structure) -> bool:
	return SimRivals.may_work_on(world, person, structure)


## Household mood below which emigration starts (difficulty: 15/25/35;
## Normal follows balance.json migration.emigration_mood).
static func emigration_mood(world: World) -> float:
	if world.difficulty == "normal" or not SimDifficulty.is_valid(world.difficulty):
		return SimCatalog.balf("migration.emigration_mood", 25.0)
	return SimDifficulty.mult(world, "emigration_mood")


## Multiplier on settler groups per day (difficulty already enters through
## an attractiveness term; 1.0 keeps SIM-LIFE's formula).
static func immigration_factor(_world: World, _town: Town) -> float:
	return 1.0


## 0..100: how desirable a town is to move to (migration between towns).
static func town_desirability(world: World, town: Town) -> float:
	return SimTrade.desirability(world, town)


## Extra stage rules beyond balance.json stages (none since the ten-stage
## progression; the generations rule became a milestone goal).
static func tier_extra_ok(_world: World, _town: Town, _tier: int) -> bool:
	return true


## The valley's Great Work is finished (SimGreatWork.finish, simulation.md
## §15f). The finale (victory screen, Book of the Valley) belongs to the
## epilogue stream's `SimHistory.valley_complete(w, town)`; it is looked up
## by class name so this compiles before that stream merges, and does
## nothing more than the `valley_complete` event until then. Returns true
## when the epilogue handled it.
static var _history_script: Variant = null


static func valley_complete(world: World, town: Town) -> bool:
	if _history_script == null:
		_history_script = false
		for c in ProjectSettings.get_global_class_list():
			if str(c.get("class", "")) == "SimHistory":
				_history_script = load(str(c.get("path", "")))
				break
	if not (_history_script is Script):
		return false
	var script: Script = _history_script
	for m in script.get_script_method_list():
		if str(m.get("name", "")) == "valley_complete":
			script.call("valley_complete", world, town)
			return true
	return false
