class_name SimEcon
extends RefCounted
## ECON orchestrator (economy.md §1): `SimEcon.step(w)` runs once per tick
## from `Sim.step`, after the hourly town bookkeeping and before people.
## Also thin helpers over SIM-LIFE's systems (events, mood effects,
## memories, relations, feuds) used by the ECON systems.

const FINE := 10


static func step(w: World) -> void:
	var t := w.tick
	if t == SimSetup.start_tick(w):
		_log_start_difficulty(w)
	if t % FINE == 0:
		for tid in World.sorted_ids(w.towns):
			SimEconomy.ensure_town(w, w.towns[tid])
		SimFaith.fine(w)
		SimEconomy.fine(w)
		SimTrade.fine(w)
		SimCoop.fine(w)
	if t % World.TICKS_PER_HOUR != 0:
		return
	var hour := (t % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR
	# The daily rules (daily_late, SimFaith.daily) are scheduled by Sim.step
	# over the day so no single tick carries the whole day's work.
	SimFaith.world_hourly(w)
	# Per-town hourly rules run staggered from Sim.step (town_hourly).
	if hour == 9:
		SimTrade.dispatch(w)
	SimScenarios.check(w, false)


## One town's hourly economy, faith and goals. Sim.step staggers towns over
## the hour (town i at minute 3 i) so their work doesn't pile onto one tick.
static func town_hourly(w: World, town: Town, hour: int) -> void:
	SimEconomy.hourly(w, town, hour)
	SimFaith.hourly(w, town, hour)
	SimProgress.research_hourly(w, town)
	SimTenants.hourly(w, town, hour)
	SimGoals.hourly(w, town)
	SimLifeGoals.hourly(w, town, hour)


## All daily rules at once (tests, tools). The tick loop runs them spread
## over the day: SimFaith.daily in slices, daily_late at 12:49 (Sim.step).
static func daily(w: World) -> void:
	SimFaith.daily(w)
	daily_late(w)


## Economy and goals per town, rival standings, scenario checks (after SIM's
## daily rules: stages, tiers, faith drift).
static func daily_late(w: World) -> void:
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		SimEconomy.daily(w, town)
		SimCoins.daily(w, town)
		SimHomes.daily(w, town)
		SimServices.daily(w, town)
		SimGoals.daily(w, town)
	SimRivals.daily(w)
	SimCoop.daily(w)   # co-op: offers, visits, shared services (economy.md §6b.7)
	SimScenarios.check(w, true)


## A difficulty set on the world before the first tick (New World dialog,
## SimSetup param) goes into the replay log like a configure_world command,
## so Game.replay reproduces the run.
static func _log_start_difficulty(w: World) -> void:
	if w.difficulty == "normal":
		return
	var t0 := SimSetup.start_tick(w)
	for e in w.command_log:
		if int(e["tick"]) == t0 and str(e["cmd"].get("type", "")) == "configure_world" and (e["cmd"] as Dictionary).has("difficulty"):
			return
	w.command_log.push_front({"tick": t0, "player": 0, "cmd": {"type": "configure_world", "difficulty": w.difficulty}})


# --- Ids, events, moods, memories -----------------------------------------

static func next_id(w: World) -> int:
	var n := int(w.econ.get("next_id", 1))
	w.econ["next_id"] = n + 1
	return n


## An event for UI cards and the chronicle (World.events via SimEvents).
static func event(w: World, kind: String, town_id: int, text: String, people: Array = [], households: Array = [],
		data: Dictionary = {}) -> void:
	SimEvents.add(w, kind, town_id, text, people, households, data)


static func events_since(w: World, since_id: int = 0, kind: String = "") -> Array[Dictionary]:
	return SimEvents.since(w, since_id, kind)


## A temporary happiness modifier (same label refreshes), applied by
## SIM-LIFE's hourly happiness.
static func add_mood(w: World, p: Person, label: String, value: float, hours: int) -> void:
	SimEvents.mood(p, label, value, w.tick + hours * World.TICKS_PER_HOUR)


static func remember(w: World, p: Person, text: String) -> void:
	SimEvents.remember(w, p, text)


## A 0..100 temperament value.
static func temper(p: Person, key: String) -> float:
	return float(p.temperament.get(key, 50))


## Adds affection both ways (SIM-LIFE relations).
static func add_affection(_w: World, a: Person, b: Person, amount: float) -> void:
	for pair: Array in [[a, b], [b, a]]:
		var e := SimSocial.rel(pair[0], (pair[1] as Person).id)
		e["affection"] = clampf(float(e.get("affection", 0.0)) + amount, -100.0, 100.0)


static func affection(_w: World, a: Person, b: Person) -> float:
	return SimSocial.affection(a, b.id)


## Feuds between households (World.feuds): { id, a, b, cause, started, heat, town }.
static func feuds(w: World) -> Array[Dictionary]:
	return w.feuds


static func start_feud(w: World, a: int, b: int, cause: String, heat: float) -> int:
	SimSocial.start_feud(w, a, b, cause)
	var f := SimSocial.feud_between(w, a, b)
	if f.is_empty():
		return 0
	f["heat"] = heat
	return int(f["id"])


static func find_feud(w: World, hh_a: int, hh_b: int) -> Dictionary:
	return SimSocial.feud_between(w, hh_a, hh_b)


static func end_feud(w: World, feud_id: int, how: String) -> bool:
	for k in w.feuds.size():
		var f: Dictionary = w.feuds[k]
		if int(f["id"]) != feud_id:
			continue
		w.feuds.remove_at(k)
		var ha: Household = w.households.get(int(f["a"]))
		var hb: Household = w.households.get(int(f["b"]))
		var town_id := int(f.get("town", ha.town_id if ha != null else 0))
		var town: Town = w.towns.get(town_id)
		if town != null:
			town.stats["feuds_resolved"] = int(town.stats.get("feuds_resolved", 0)) + 1
		event(w, "feud_ended", town_id, "The %s and %s families made peace (%s)" % [ha.name if ha != null else "?",
			hb.name if hb != null else "?", how], [], [int(f["a"]), int(f["b"])])
		return true
	return false
