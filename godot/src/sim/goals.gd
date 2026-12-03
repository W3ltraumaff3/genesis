class_name SimGoals
extends RefCounted
## Tiers (progress, unlocks, the 3-generations rule) and milestone goals
## with faith rewards (faith_and_goals.md §5).


# --- Tiers --------------------------------------------------------------------

## Extra tier rules beyond SIM's balance requirements (called by
## SimTowns.update_tier through SimHooks.tier_extra_ok).
static func tier_extra_ok(w: World, town: Town, tier: int) -> bool:
	if tier == Town.Tier.TOWN:
		return families_with_generations(w, town) >= SimEconData.i("goals.town_generations.families", 3)
	return true


## Families (by the eldest ancestor's family name) with 3 living
## generations in the town.
static func families_with_generations(w: World, town: Town) -> int:
	var gens := SimEconData.i("goals.town_generations.generations", 3)
	var fams := {}
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		var top := _ancestor(w, p, gens - 1, town.id)
		if top != null:
			fams[top.family_name] = true
	return fams.size()


## A living ancestor `up` generations above p in the same town, else null.
static func _ancestor(w: World, p: Person, up: int, town_id: int) -> Person:
	if up == 0:
		return p
	for par in p.parent_ids:
		var q: Person = w.people.get(par)
		if q != null and q.alive and q.town_id == town_id:
			var a := _ancestor(w, q, up - 1, town_id)
			if a != null:
				return a
	return null


## Requirements of the next tier for the HUD:
## { tier, next, requirements: [{ id, text, have, need, ok }] } (next = -1 at the top).
static func tier_progress(w: World, town: Town) -> Dictionary:
	var next := town.tier + 1
	var out := {"tier": town.tier, "next": next if next <= Town.Tier.TOWN else -1, "requirements": []}
	if next > Town.Tier.TOWN:
		return out
	var req: Dictionary = SimCatalog.bal("tiers." + SimCatalog.TIER_IDS[next], {})
	var list: Array = out["requirements"]
	if req.has("people"):
		list.append(_req("people", "%d people" % int(req["people"]), town.population, int(req["people"])))
	if next == Town.Tier.HAMLET:
		list.append(_req("housed", "Everyone housed", town.population - town.homeless, town.population))
	if req.has("food_days"):
		list.append(_req("food_days", "%d days of food" % int(req["food_days"]), snappedf(town.food_days, 0.1), float(req["food_days"])))
	if req.has("happiness"):
		list.append(_req("happiness", "Happiness %d" % int(req["happiness"]), roundi(float(town.stats.get("happiness", 0.0))), int(req["happiness"])))
	var have: Dictionary = {}
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE:
			have[s.type] = true
	for b in req.get("buildings", []):
		list.append(_req("building_" + str(b), str(SimCatalog.building(str(b)).get("name", b)), 1 if have.has(str(b)) else 0, 1))
	if next == Town.Tier.TOWN:
		var fams := SimEconData.i("goals.town_generations.families", 3)
		list.append(_req("generations", "%d families with 3 generations" % fams, families_with_generations(w, town), fams))
	return out


static func _req(id: String, text: String, have: Variant, need: Variant) -> Dictionary:
	return {"id": id, "text": text, "have": have, "need": need, "ok": float(have) >= float(need)}


## What a tier unlocks: { buildings: [ids], features: [texts] }.
static func unlocks(tier: int) -> Dictionary:
	var b: Array[String] = []
	for id in SimCatalog.building_ids():
		if int(SimCatalog.building(id)["tier_index"]) == tier:
			b.append(id)
	var feats: Array = SimEconData.get_value("goals.features." + SimCatalog.TIER_IDS[clampi(tier, 0, 3)], [])
	return {"buildings": b, "features": feats.duplicate()}


# --- Milestone goals ------------------------------------------------------------

static func goal_list() -> Array:
	return SimEconData.get_value("goals.goals", [])


static func goal_def(id: String) -> Dictionary:
	for g in goal_list():
		if str(g["id"]) == id:
			return g
	return {}


## Current value of a goal metric for a town.
static func metric(w: World, town: Town, m: String) -> float:
	match m:
		"homes_for_all":
			return 1.0 if town.population > 0 and town.homeless == 0 and not (SimTowns.index(w, town.id)["homes"] as Array).is_empty() else 0.0
		"harvest":
			return 1.0 if int(town.stats.get("made_food", 0)) > 0 else 0.0
		"food_days":
			return town.food_days
		"population":
			return float(town.population)
		"weddings":
			return float(maxi(int(town.stats.get("weddings", 0)), _count_events(w, "wedding", town.id)))
		"births":
			return float(maxi(int(town.stats.get("births", 0)), _count_events(w, "birth", town.id)))
		"fed_days":
			return float(town.stats.get("fed_days", 0))
		"household_size":
			var best := 0
			for hh in SimEconomy.households_of(w, town.id):
				best = maxi(best, SimTowns.members(w, hh).size())
			return float(best)
		"feuds_resolved":
			return float(maxi(int(town.stats.get("feuds_resolved", 0)), _count_events(w, "feud_ended", town.id)))
		"water_homes":
			var share := SimCoverage.homes_share(w, town.id, "water")
			return float(share.x) / float(share.y) if share.y > 0 else 0.0
		"beautiful_tiles":
			return float(SimCoverage.beautiful_tiles(w, town.id))
		"petitions_answered":
			return float(town.stats.get("petitions_answered", 0))
		"treasury":
			return float(town.treasury)
		"built":
			return float(town.stats.get("built", 0))
		"market_open":
			return float(town.stats.get("market_open", 0))
		"tier":
			return float(town.tier)
	return 0.0


static func _count_events(w: World, kind: String, town_id: int) -> int:
	var n := 0
	for e in SimEcon.events_since(w, 0, kind):
		if int(e["town"]) == town_id:
			n += 1
	return n


## Goal panel data: [{ id, text, progress, target, reward, done }] for the active goals.
static func active(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var prog: Dictionary = town.goals.get("progress", {})
	for id in town.goals.get("active", []):
		var g := goal_def(str(id))
		out.append({"id": id, "text": g.get("text", id), "progress": float(prog.get(id, 0.0)), "target": float(g.get("target", 1)),
			"reward": int(g.get("reward", 0)), "done": false})
	return out


## Hourly: progress, completion with faith rewards, the next active goals,
## tier-up rewards.
static func hourly(w: World, town: Town) -> void:
	if not town.goals.has("done"):
		town.goals = {"active": [], "done": [], "progress": {}}
	var done: Array = town.goals["done"]
	var prog: Dictionary = town.goals["progress"]
	for id in (town.goals["active"] as Array).duplicate():
		var g := goal_def(str(id))
		var v := metric(w, town, str(g.get("metric", "")))
		prog[id] = maxf(float(prog.get(id, 0.0)), v) if str(g.get("metric", "")) != "food_days" else v
		if v >= float(g.get("target", 1)):
			done.append(id)
			prog[id] = float(g.get("target", 1))
			var reward := float(g.get("reward", 0))
			reward_gods(w, town, reward)
			SimEcon.event(w, "goal", town.id, "Goal reached: %s (+%d faith)" % [str(g.get("text", id)), int(reward)])
	var act: Array = []
	for g in goal_list():
		if act.size() >= SimEconData.i("goals.active", 3):
			break
		var id := str(g["id"])
		if done.has(id) or int(g.get("min_tier", 0)) > town.tier:
			continue
		act.append(id)
		if not prog.has(id):
			prog[id] = metric(w, town, str(g.get("metric", "")))
	town.goals["active"] = act
	var seen := int(town.econ.get("tier_seen", town.tier))
	if town.tier > seen:
		for t in range(seen + 1, town.tier + 1):
			var rewards: Array = SimEconData.get_value("goals.tier_reward", [])
			var r := float(rewards[t]) if t < rewards.size() else 0.0
			reward_gods(w, town, r)
			var un := unlocks(t)
			var feats: Array = un["features"]
			SimEcon.event(w, "tier_up", town.id, "%s is now a %s! %s(+%d faith)" % [town.name, SimCatalog.TIER_IDS[t].capitalize(),
				("Unlocked: " + ", ".join(feats) + " ") if not feats.is_empty() else "", int(r)], [], [], {"tier": t, "unlocks": un})
	town.econ["tier_seen"] = town.tier


static func daily(_w: World, _town: Town) -> void:
	pass


## Pays faith to the town's gods: the founder (solo, rival gods), or split
## by the residents' devotion in co-op.
static func reward_gods(w: World, town: Town, amount: float) -> void:
	if amount <= 0.0:
		return
	var all := SimFaith.gods(w)
	if w.mode != "coop" or all.size() <= 1:
		var g := town.founder_player
		if not all.has(g) and not all.is_empty():
			g = all[0]
		SimFaith.add_reward(w, g, amount)
		return
	var sums := {}
	var total := 0.0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		for g in all:
			var d := SimFaith.devotion(p, g)
			sums[g] = float(sums.get(g, 0.0)) + d
			total += d
	for g in all:
		var share := float(sums.get(g, 0.0)) / total if total > 0.0 else 1.0 / float(all.size())
		SimFaith.add_reward(w, g, amount * share)
