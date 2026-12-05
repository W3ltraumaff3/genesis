class_name SimScenarios
extends RefCounted
## Scenarios (faith_and_goals.md §6): start configurations with win and
## fail checks. The sandbox (no scenario) never ends.

static func ids() -> Array:
	return (SimEconData.d("scenarios.scenarios")).keys()


static func def(id: String) -> Dictionary:
	return SimEconData.d("scenarios.scenarios." + id)


static func running(w: World) -> bool:
	return not w.scenario.is_empty() and str(w.scenario.get("state", "")) == "running"


## Sets a scenario up on a fresh world (its start tick, after the towns exist).
static func setup(w: World, id: String) -> bool:
	var d := def(id)
	if d.is_empty() or w.towns.is_empty():
		return false
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	w.scenario = {"id": id, "name": str(d.get("name", id)), "text": str(d.get("text", "")), "state": "running",
		"day_limit": int(d.get("day_limit", 0)), "start_tick": w.tick, "town": town.id, "result": ""}
	match id:
		"refugees":
			var hh_count := int(d.get("refugee_households", 5))
			var total := int(d.get("refugees", 20))
			var per := total / hh_count
			for k in hh_count:
				var adults := 2
				var kids := per - adults + (1 if k < total % hh_count else 0)
				var hh := SimSetup._add_family(w, town, adults, kids)
				for p in SimTowns.members(w, hh):
					p.needs["hunger"] = float(d.get("refugee_hunger", 25.0))
					p.happiness = 45.0
			var cart: Dictionary = d.get("cart", {})
			for g in cart:
				SimTowns.add_stock(town, str(g), int(cart[g]), "")
			SimTowns.hourly(w, town)
		"old_grudge":
			var hhs := SimEconomy.households_of(w, town.id)
			if hhs.size() >= 2:
				var a: Household = hhs[0]
				var b: Household = hhs[1]
				SimEcon.start_feud(w, a.id, b.id, "an old grudge", float(d.get("feud_heat", 80.0)))
				w.scenario["households"] = [a.id, b.id]
				for p in SimTowns.members(w, a):
					for q in SimTowns.members(w, b):
						_set_resentment(p, q, float(d.get("resentment", 60.0)))
						_set_resentment(q, p, float(d.get("resentment", 60.0)))
		"faithless":
			w.scenario["devotion"] = float(d.get("devotion", 10.0))
			for sid in World.sorted_ids(w.structures):
				var s: Structure = w.structures[sid]
				if s.town_id == town.id and (SimCatalog.building(s.type).get("coverage", {}) as Dictionary).has("faith"):
					w.set_occupancy(s, 0)
					w.structures.erase(sid)
					w.structures_revision += 1
			for pid in w.person_ids():
				var p: Person = w.people[pid]
				p.devotion.clear()
				p.needs["faith"] = 20.0
			for g in w.faith_pools.keys():
				w.faith_pools[g] = 0.0
	SimEcon.event(w, "scenario", town.id, "%s: %s" % [w.scenario["name"], w.scenario["text"]])
	return true


static func _set_resentment(p: Person, q: Person, value: float) -> void:
	var rel: Variant = p.get("relations")
	if rel is Dictionary:
		var e: Dictionary = (rel as Dictionary).get(q.id, {})
		if e.is_empty():
			e = {"affection": 0.0, "trust": 0.0, "respect": 0.0, "resentment": 0.0, "courtship": 0.0}
			(rel as Dictionary)[q.id] = e
		e["resentment"] = value
		e["affection"] = -value / 2.0


## Win checks (hourly) and the day limit / fail checks (daily).
static func check(w: World, daily: bool) -> void:
	if not running(w):
		return
	var id := str(w.scenario["id"])
	var d := def(id)
	var win: Dictionary = d.get("win", {})
	var town: Town = w.towns.get(int(w.scenario.get("town", 0)))
	if town == null:
		_end(w, "lost", "The town is gone")
		return
	match id:
		"refugees":
			if town.population > 0 and town.homeless <= int(win.get("homeless", 0)) and town.food_days >= float(win.get("food_days", 3.0)):
				_end(w, "won", "Everyone has a roof and food for %d days" % int(win.get("food_days", 3.0)))
				return
		"old_grudge":
			var hhs: Array = w.scenario.get("households", [])
			for hid in hhs:
				var hh: Household = w.households.get(int(hid))
				if hh == null or hh.town_id != town.id or SimTowns.members(w, hh).is_empty():
					_end(w, "lost", "A founding family left the valley")
					return
			if hhs.size() >= 2 and SimEcon.find_feud(w, int(hhs[0]), int(hhs[1])).is_empty() and town.tier >= int(win.get("tier", 1)):
				_end(w, "won", "The families made peace and %s became a hamlet" % town.name)
				return
		"faithless":
			var god := town.founder_player
			var all := SimFaith.gods(w)
			if not all.has(god) and not all.is_empty():
				god = all[0]
			var has_shrine := false
			for sid in SimTowns.index(w, town.id)["all"]:
				var s: Structure = w.structures[sid]
				if s.type == str(win.get("building", "shrine")) and s.state == Structure.State.DONE:
					has_shrine = true
			if has_shrine and mean_devotion(w, town, god) >= float(win.get("devotion", 30.0)):
				_end(w, "won", "Faith returned to the valley")
				return
	if daily:
		var limit := int(w.scenario.get("day_limit", 0))
		if limit > 0 and (w.tick - int(w.scenario.get("start_tick", 0))) >= limit * World.TICKS_PER_DAY:
			_end(w, "lost", "Time ran out after %d days" % limit)


static func _end(w: World, state: String, result: String) -> void:
	w.scenario["state"] = state
	w.scenario["result"] = result
	w.scenario["end_tick"] = w.tick
	SimEcon.event(w, "scenario_" + state, int(w.scenario.get("town", 0)), "%s %s: %s" % [w.scenario.get("name", ""),
		"won" if state == "won" else "lost", result])


## Progress lines for the UI: [{ text, ok }].
static func objectives(w: World) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w.scenario.is_empty():
		return out
	var d := def(str(w.scenario["id"]))
	var town: Town = w.towns.get(int(w.scenario.get("town", 0)))
	if town == null:
		return out
	var win: Dictionary = d.get("win", {})
	var days_left := int(w.scenario.get("day_limit", 0)) - (w.tick - int(w.scenario.get("start_tick", 0))) / World.TICKS_PER_DAY
	match str(w.scenario["id"]):
		"refugees":
			out.append({"text": "Everyone housed (%d homeless)" % town.homeless, "ok": town.homeless == 0})
			out.append({"text": "Food for %d days (%.1f)" % [int(win.get("food_days", 3.0)), town.food_days], "ok": town.food_days >= float(win.get("food_days", 3.0))})
		"old_grudge":
			var hhs: Array = w.scenario.get("households", [])
			var feud := hhs.size() >= 2 and not SimEcon.find_feud(w, int(hhs[0]), int(hhs[1])).is_empty()
			out.append({"text": "End the feud", "ok": not feud})
			out.append({"text": "Reach Hamlet tier", "ok": town.tier >= int(win.get("tier", 1))})
		"faithless":
			var god := town.founder_player
			var shrine := not (SimTowns.index(w, town.id)["shrines"] as Array).is_empty()
			out.append({"text": "Build a shrine", "ok": shrine})
			var dev := mean_devotion(w, town, god)
			out.append({"text": "Average devotion %d (%d)" % [int(win.get("devotion", 30.0)), roundi(dev)], "ok": dev >= float(win.get("devotion", 30.0))})
	out.append({"text": "%d days left" % maxi(0, days_left), "ok": true})
	return out


## Mean devotion of the town's living people to a god.
static func mean_devotion(w: World, town: Town, god: int) -> float:
	var sum := 0.0
	var n := 0
	for pid in SimTowns.residents(w, town.id):
		sum += SimFaith.devotion(w.people[pid], god)
		n += 1
	return sum / float(n) if n > 0 else 0.0
