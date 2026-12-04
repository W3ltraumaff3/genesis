class_name SimProgress
extends RefCounted
## Progression (plans/PROGRESSION_PLAN.md, docs/specs/simulation.md §14):
## the ten stages and their requirements, research (knowledge, techs),
## landmarks with a chosen bonus, and the effect modifiers that techs,
## landmark bonuses and buildings add to the town.
##
## Town.tier holds the stage index (SimCatalog.TIER_IDS). Only the first
## `balance.stages_open` stages can be reached until the content of the
## later ones lands (stream 5).

const TECH_PATH := "res://src/data/tech.json"
const LANDMARKS_PATH := "res://src/data/landmarks.json"
const STAGE_NAMES: Array[String] = ["Camp", "Hamlet", "Village", "Market town", "Town", "City", "Industrial city",
	"Electric city", "Metropolis", "Megacity"]

static var _techs: Dictionary = {}
static var _tech_order: Array[String] = []
static var _landmarks: Dictionary = {}


static func _ensure() -> void:
	if not _techs.is_empty():
		return
	for path in [TECH_PATH, LANDMARKS_PATH]:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not (parsed is Dictionary):
			push_error("SimProgress: cannot parse %s" % path)
			continue
		if path == TECH_PATH:
			for t in (parsed as Dictionary).get("techs", []):
				var e: Dictionary = t
				e["stage_index"] = maxi(0, SimCatalog.TIER_IDS.find(str(e.get("stage", "hamlet"))))
				_techs[str(e["id"])] = e
				_tech_order.append(str(e["id"]))
		else:
			_landmarks = parsed


# --- Stages ---------------------------------------------------------------------

static func stage_count() -> int:
	return SimCatalog.TIER_IDS.size()


## The highest stage a town can reach in this version (index).
static func open_top() -> int:
	return clampi(SimCatalog.bali("stages_open", 6), 1, stage_count()) - 1


static func at_top(town: Town) -> bool:
	return town.tier >= open_top()


static func stage_id(i: int) -> String:
	return SimCatalog.TIER_IDS[clampi(i, 0, stage_count() - 1)]


static func stage_index(id: String) -> int:
	return SimCatalog.TIER_IDS.find(id)


static func stage_name(i: int) -> String:
	return STAGE_NAMES[clampi(i, 0, STAGE_NAMES.size() - 1)]


static func era(i: int) -> String:
	return SimCatalog.ERAS[clampi(i, 0, SimCatalog.ERAS.size() - 1)]


## The requirement data of stage `i` (balance.json stages.<id>).
static func stage_req(i: int) -> Dictionary:
	if i <= 0 or i >= stage_count():
		return {}
	return SimCatalog.bal("stages." + stage_id(i), {})


## People counted for stage targets: named residents plus tenants (stream 5).
static func population(w: World, town: Town) -> int:
	return town.population + tenants(w, town)


## Tenants of dense homes (plan §4, simulation.md §16b).
static func tenants(w: World, town: Town) -> int:
	return SimTenants.total(w, town)


## Territory radius at the town's stage.
static func territory_radius(w: World, town: Town) -> int:
	var per: Array = SimCatalog.bal("territory.per_stage", [])
	var add := int(per[clampi(town.tier, 0, per.size() - 1)]) if not per.is_empty() \
		else SimCatalog.bali("territory.per_tier", 6) * town.tier
	return SimTowns.base_radius(w, town) + add + town.radius_bonus   # merged towns keep their land (economy.md §6b.6)


## The requirements of stage `next` for `town`:
## [{ id, kind, text, have, need, ok }] (kind: people, housed, food, happiness,
## building, landmark, coverage, homes, tech).
static func requirements(w: World, town: Town, next: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var req := stage_req(next)
	if req.is_empty():
		return out
	if req.has("people"):
		out.append(_req("people", "people", "%d people" % int(req["people"]), population(w, town), int(req["people"])))
	if bool(req.get("housed", false)):
		out.append(_req("housed", "housed", "Everyone housed", town.population - town.homeless, town.population))
	if req.has("food_days"):
		out.append(_req("food_days", "food", "%d days of food" % int(req["food_days"]), snappedf(town.food_days, 0.1), float(req["food_days"])))
	if req.has("happiness"):
		out.append(_req("happiness", "happiness", "Happiness %d" % int(req["happiness"]), roundi(SimTenants.mean_happiness(w, town)),
			int(req["happiness"])))
	var have := done_types(w, town)
	for b in req.get("buildings", []):
		var id := str(b)
		out.append(_req("building_" + id, "building", str(SimCatalog.building(id).get("name", id)), 1 if have.has(id) else 0, 1))
	var lm := landmark_for_stage(next - 1)
	if not lm.is_empty():
		out.append(_req("landmark_" + lm, "landmark", str(SimCatalog.building(lm).get("name", lm)), 1 if have.has(lm) else 0, 1))
	var cov: Dictionary = req.get("coverage", {})
	for k in ["water", "running_water", "faith", "health", "school", "transport", "power", "safety"]:
		if not cov.has(k):
			continue
		var share := SimCoverage.homes_share(w, town.id, k)
		var pct := roundi(100.0 * float(share.x) / float(share.y)) if share.y > 0 else 0
		out.append(_req("coverage_" + k, "coverage", "%s for %d%% of homes" % [COVERAGE_NAMES.get(k, k), roundi(float(cov[k]) * 100.0)],
			pct, roundi(float(cov[k]) * 100.0)))
	var levels: Dictionary = req.get("home_levels", {})
	for lv in levels:
		var n := SimHomes.lots_at_level(w, town, int(lv))
		out.append(_req("homes_%s" % lv, "homes", "%d homes at level %d (%s)" % [int(levels[lv]), int(lv), SimHomes.level_name(int(lv), 1)],
			n, int(levels[lv])))
	for t in required_techs(next - 1):
		out.append(_req("tech_" + t, "tech", "Research: %s" % str(tech(t).get("name", t)), 1 if has_tech(town, t) else 0, 1))
	return out


const COVERAGE_NAMES := {"water": "Water", "running_water": "Running water", "faith": "Faith", "health": "Healer",
	"school": "School", "transport": "Transport", "power": "Power", "safety": "Safety", "market": "Market"}


static func _req(id: String, kind: String, text: String, have: Variant, need: Variant) -> Dictionary:
	return {"id": id, "kind": kind, "text": text, "have": have, "need": need, "ok": float(have) >= float(need)}


## Finished structure types of a town: type -> true.
static func done_types(w: World, town: Town) -> Dictionary:
	var have: Dictionary = {}
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE:
			have[s.type] = true
	return have


## Daily stage check (plan §2). Returns true when the stage went up.
static func update_stage(w: World, town: Town) -> bool:
	var next := town.tier + 1
	if next > open_top():
		return false
	var list := requirements(w, town, next)
	if list.is_empty():
		return false
	for r in list:
		if not bool(r["ok"]):
			return false
	set_stage(w, town, next)
	return true


static func set_stage(w: World, town: Town, stage: int) -> void:
	town.tier = clampi(stage, 0, stage_count() - 1)
	town.radius = territory_radius(w, town)
	w.navs.erase(town.id)
	town.stats["tier_up_tick_%d" % town.tier] = w.tick


# --- Unlocks --------------------------------------------------------------------

## Why `town` can't build catalog entry `b` yet: {} when it can, else
## { code, detail } (code: coming_later, locked, needs_tech).
static func unlock_fail(town: Town, b: Dictionary) -> Dictionary:
	if SimCatalog.is_coming_later(b):
		return {"code": "coming_later", "detail": ""}
	# A camp may already build what its hamlet needs (homes, fields, wood).
	if int(b.get("tier_index", 0)) > maxi(town.tier, Town.Tier.HAMLET):
		return {"code": "locked", "detail": stage_name(int(b["tier_index"]))}
	var t := str(b.get("tech", ""))
	if not t.is_empty() and not has_tech(town, t):
		return {"code": "needs_tech", "detail": str(tech(t).get("name", t))}
	return {}


static func is_unlocked(town: Town, b: Dictionary) -> bool:
	return unlock_fail(town, b).is_empty()


## What reaching stage `i` unlocks: { buildings: [ids], techs: [ids], features: [texts] }.
static func unlocks(i: int) -> Dictionary:
	var b: Array[String] = []
	for id in SimCatalog.building_ids():
		var e := SimCatalog.building(id)
		if int(e["tier_index"]) == i and not SimCatalog.is_coming_later(e):
			b.append(id)
	var feats: Array = SimEconData.get_value("goals.features." + stage_id(i), [])
	return {"buildings": b, "techs": techs_of_stage(i), "features": feats.duplicate()}


# --- Research -----------------------------------------------------------------

static func tech_ids() -> Array[String]:
	_ensure()
	return _tech_order


static func tech(id: String) -> Dictionary:
	_ensure()
	return _techs.get(id, {})


static func techs_of_stage(i: int) -> Array[String]:
	var out: Array[String] = []
	for id in tech_ids():
		if int(tech(id)["stage_index"]) == i:
			out.append(id)
	return out


## Techs of stage `i` that must be known to leave it.
static func required_techs(i: int) -> Array[String]:
	var out: Array[String] = []
	for id in techs_of_stage(i):
		if bool(tech(id).get("required", false)):
			out.append(id)
	return out


## The town's research record, read-only (an empty record before the
## first research; reading never changes the world).
static func research(town: Town) -> Dictionary:
	if town.research.has("done"):
		return town.research
	return {"done": [], "current": "", "progress": {}, "bank": 0.0, "rev": 0, "paid": []}


## The town's research record for writing (created on first use).
static func research_rw(town: Town) -> Dictionary:
	if not town.research.has("done"):
		town.research = research(town)
	return town.research


static func has_tech(town: Town, id: String) -> bool:
	return (research(town)["done"] as Array).has(id)


static func techs_known(town: Town) -> int:
	return (research(town)["done"] as Array).size()


## "" when `town` may research `id` now, else a fail code.
static func research_fail(w: World, town: Town, id: String) -> String:
	var t := tech(id)
	if t.is_empty():
		return "unknown_tech"
	if has_tech(town, id):
		return "tech_known"
	if int(t["stage_index"]) > town.tier:
		return "tech_locked"
	if int(t["stage_index"]) > open_top():
		return "coming_later"
	for a in t.get("after", []):
		if not has_tech(town, str(a)):
			return "tech_after"
	var r := research(town)
	if not (r["paid"] as Array).has(id) and coins_for_tech(w, town, id) > town.treasury:
		return "not_enough_coins"
	return ""


## Coins a tech costs to start (0 before the market economy runs).
static func coins_for_tech(w: World, town: Town, id: String) -> int:
	if not SimCoins.active(w, town):
		return 0
	return int(tech(id).get("coins", 0))


## Starts (or switches to) researching `id`; progress per tech is kept.
static func start_research(w: World, town: Town, id: String) -> void:
	var r := research_rw(town)
	if not (r["paid"] as Array).has(id):
		var c := coins_for_tech(w, town, id)
		if c > 0:
			SimEconomy.spend(w, town, "research", c)
		(r["paid"] as Array).append(id)
	r["current"] = id
	r["rev"] = int(r.get("rev", 0)) + 1


## Knowledge per day and its sources: [{ label, value }] (Research panel).
static func knowledge_terms(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append({"label": "Elders' lore", "value": SimCatalog.balf("research.base_per_day", 2.0)})
	var paused := SimCoins.paused(w, town)
	var tenant_staff := SimTenants.sim_staffing(w, town)   # schools and libraries staffed by tenants teach too
	var by_type: Dictionary = {}
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		var b := SimCatalog.building(s.type)
		var k := float(b.get("knowledge", 0.0))
		if k <= 0.0 or (paused and int(b.get("upkeep", 0)) > 0) or SimServices.closed(w, s):
			continue
		var staff := SimTowns.workers_of(w, sid) + int(tenant_staff.get(sid, 0))
		if staff > 0:
			by_type[s.type] = float(by_type.get(s.type, 0.0)) + k * float(staff)
	var keys: Array = by_type.keys()
	keys.sort()
	for k in keys:
		out.append({"label": str(SimCatalog.building(str(k)).get("name", k)), "value": float(by_type[k])})
	var pupils := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage != Person.Stage.CHILD and p.stage != Person.Stage.TEEN:
			continue
		var hh: Household = w.households.get(p.household_id)
		if hh != null and hh.home_id != 0 and bool(SimCoverage.home(w, hh.home_id).get("school", false)) and not paused:
			pupils += 1
	if pupils > 0:
		out.append({"label": "Pupils (%d)" % pupils, "value": float(pupils) * SimCatalog.balf("research.per_pupil_day", 0.25)})
	var bonus := effect(w, town, "research")
	if bonus != 0.0:
		var sum := 0.0
		for t in out:
			sum += float(t["value"])
		out.append({"label": "Research bonuses", "value": sum * bonus})
	return out


static func knowledge_per_day(w: World, town: Town) -> float:
	var sum := 0.0
	for t in knowledge_terms(w, town):
		sum += float(t["value"])
	return maxf(0.0, sum)


## Hourly: knowledge flows into the current research (or the bank).
static func research_hourly(w: World, town: Town) -> void:
	if town.population <= 0:
		return
	var r := research_rw(town)
	var k := knowledge_per_day(w, town) / 24.0
	r["bank"] = float(r.get("bank", 0.0)) + k
	var cur := str(r.get("current", ""))
	if cur.is_empty() or has_tech(town, cur):
		return
	var prog: Dictionary = r["progress"]
	var cost := float(tech(cur).get("cost", 10))
	var p := float(prog.get(cur, 0.0)) + float(r["bank"])
	r["bank"] = 0.0
	if p >= cost:
		r["bank"] = p - cost
		prog.erase(cur)
		(r["done"] as Array).append(cur)
		r["current"] = ""
		r["rev"] = int(r.get("rev", 0)) + 1
		w.structures_revision += 1   # coverage reach may change
		town.stats["techs"] = (r["done"] as Array).size()
		SimEcon.event(w, "research_done", town.id, "%s learned %s" % [town.name, str(tech(cur).get("name", cur))], [], [],
			{"tech": cur})
	else:
		prog[cur] = p


# --- Landmarks ----------------------------------------------------------------

static func landmark_data() -> Dictionary:
	_ensure()
	return _landmarks.get("landmarks", {})


static func landmark_def(id: String) -> Dictionary:
	return landmark_data().get(id, {})


## The landmark of stage `i` ("" = none).
static func landmark_for_stage(i: int) -> String:
	if i < 0:
		return ""
	var sid := stage_id(i)
	var ids: Array = landmark_data().keys()
	ids.sort()
	for id in ids:
		if str((landmark_data()[id] as Dictionary).get("stage", "")) == sid:
			return str(id)
	return ""


static func bonuses(landmark: String) -> Array:
	return landmark_def(landmark).get("bonuses", [])


static func bonus_def(landmark: String, bonus: String) -> Dictionary:
	for b in bonuses(landmark):
		if str(b["id"]) == bonus:
			return b
	return {}


static func change_cost() -> int:
	_ensure()
	return int(_landmarks.get("change_cost", 300))


## Coins a landmark costs at placement (0 before the market economy runs).
static func landmark_coins(w: World, town: Town, id: String) -> int:
	if not SimCoins.active(w, town):
		return 0
	return int(landmark_def(id).get("coins", 0))


static func has_done(w: World, town: Town, type: String) -> bool:
	return done_types(w, town).has(type)


## Finished landmarks of a town whose bonus is still to be chosen.
static func pending_choices(w: World, town: Town) -> Array[String]:
	var out: Array[String] = []
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE and SimCatalog.is_landmark(SimCatalog.building(s.type)) \
				and not town.landmark_bonus.has(s.type) and not out.has(s.type):
			out.append(s.type)
	return out


## Validates choose_landmark_bonus { town, landmark, bonus }.
static func check_choice(w: World, player: int, c: Dictionary) -> Dictionary:
	var town: Town = w.towns.get(int(c.get("town", -1)))
	if town == null:
		return SimCommands.fail("no_town")
	if not SimCommands._may_act(w, player, town):
		return SimCommands.fail("not_your_town")
	var lm := str(c.get("landmark", ""))
	if landmark_def(lm).is_empty():
		return SimCommands.fail("unknown_landmark")
	if not has_done(w, town, lm):
		return SimCommands.fail("landmark_unfinished")
	var bonus := str(c.get("bonus", ""))
	if bonus_def(lm, bonus).is_empty():
		return SimCommands.fail("unknown_bonus")
	var cur := str(town.landmark_bonus.get(lm, ""))
	if cur == bonus:
		return SimCommands.fail("same_bonus")
	if not cur.is_empty() and SimFaith.pool(w, player) < float(change_cost()):
		return SimCommands.fail("not_enough_faith", "%d needed" % change_cost())
	return SimCommands.result(true, "", {"cost": 0 if cur.is_empty() else change_cost()})


static func choose(w: World, player: int, c: Dictionary) -> Dictionary:
	var town: Town = w.towns[int(c["town"])]
	var lm := str(c["landmark"])
	var bonus := str(c["bonus"])
	var changed := town.landmark_bonus.has(lm)
	if changed:
		SimFaith.add_pool(w, player, -float(change_cost()))
		town.stats["faith_spent"] = int(town.stats.get("faith_spent", 0)) + change_cost()
	town.landmark_bonus[lm] = bonus
	research_rw(town)["rev"] = int(research_rw(town).get("rev", 0)) + 1
	w.structures_revision += 1   # coverage reach may change
	var bd := bonus_def(lm, bonus)
	SimEcon.event(w, "landmark_bonus", town.id, "%s chose %s for the %s" % [town.name, str(bd.get("name", bonus)),
		str(SimCatalog.building(lm).get("name", lm)).to_lower()], [], [], {"landmark": lm, "bonus": bonus, "changed": changed})
	return SimCommands.result(true, "", {"bonus": bonus})


# --- Effects ------------------------------------------------------------------

## The sum of an effect over known techs, chosen landmark bonuses and
## finished buildings with `effects` (one per type). Keys: prod.<good>,
## prod.all, build_speed, happiness, faith_income, festival_cost,
## festival_joy, coverage.<kind>, coverage.all, birth, market_income,
## work_energy, attract, health, research, learn, power_cost, bakery,
## tool_bonus, trade_prices (simulation.md §14). Cached per town.
static func effect(w: World, town: Town, key: String) -> float:
	if town == null:
		return 0.0
	return float(effects(w, town).get(key, 0.0))


static func effects(w: World, town: Town) -> Dictionary:
	var ck := "fx_%d" % town.id
	var sig := "%d|%d" % [int(research(town).get("rev", 0)), w.structures_revision]
	var cached: Array = w.cache.get(ck, [])
	if not cached.is_empty() and str(cached[0]) == sig:
		return cached[1]
	var out: Dictionary = {}
	for src in effect_sources(w, town):
		var fx: Dictionary = src["effects"]
		for k in fx:
			out[k] = float(out.get(k, 0.0)) + float(fx[k])
	w.cache[ck] = [sig, out]
	return out


## Where the town's effects come from: [{ kind: tech|landmark|building, id, name, effects }].
static func effect_sources(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in research(town)["done"]:
		var t := tech(str(id))
		if not (t.get("effects", {}) as Dictionary).is_empty():
			out.append({"kind": "tech", "id": str(id), "name": str(t.get("name", id)), "effects": t["effects"]})
	var lms: Array = town.landmark_bonus.keys()
	lms.sort()
	for lm in lms:
		var bd := bonus_def(str(lm), str(town.landmark_bonus[lm]))
		if not bd.is_empty():
			out.append({"kind": "landmark", "id": str(lm), "name": str(bd.get("name", "")), "effects": bd.get("effects", {})})
	var seen: Dictionary = {}
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE or seen.has(s.type):
			continue
		var b := SimCatalog.building(s.type)
		if b.has("effects"):
			seen[s.type] = true
			out.append({"kind": "building", "id": s.type, "name": str(b.get("name", s.type)), "effects": b["effects"]})
	return out


## Production multiplier for a good (1 + prod.<good> + prod.all).
static func prod_factor(w: World, town: Town, good: String) -> float:
	var fx := effects(w, town)
	return maxf(0.1, 1.0 + float(fx.get("prod." + good, 0.0)) + float(fx.get("prod.all", 0.0)))
