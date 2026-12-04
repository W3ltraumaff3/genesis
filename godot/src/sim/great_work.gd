class_name SimGreatWork
extends RefCounted
## The Great Work (`sky_spire`, stage 10; plans/PROGRESSION_PLAN.md §5, §7.3;
## docs/specs/simulation.md §16f). A landmark whose phases need materials
## from every chain and faith, offered by the gods (`offer_faith`). Other
## towns may feed it: `contribute` takes goods that already left their town
## (the co-op stream's caravans call it on arrival) and `needs` says what is
## still wanted. In co-op the last phase needs a part from every active town.
## Finishing it raises `valley_complete` and calls the epilogue's finale
## through SimHooks.valley_complete.


static func is_site(s: Structure) -> bool:
	return s != null and bool(SimCatalog.building(s.type).get("great_work", false))


## The town's Great Work structure (any state), or null.
static func site(w: World, town_id: int) -> Structure:
	for sid in SimTowns.index(w, town_id)["all"]:
		var s: Structure = w.structures[sid]
		if is_site(s):
			return s
	return null


static func _state(s: Structure) -> Dictionary:
	if not s.great_work.has("faith"):
		s.great_work = {"faith": 0.0, "by_town": {}, "faith_by": {}}
	return s.great_work


## Faith the current phase needs.
static func faith_needed(s: Structure) -> float:
	var ph := SimConstruction.phases(s)
	if ph.is_empty():
		return 0.0
	return float((ph[clampi(s.phase, 0, ph.size() - 1)] as Dictionary).get("faith", 0.0))


static func faith_paid(s: Structure) -> float:
	return float(s.great_work.get("faith", 0.0))


static func faith_missing(s: Structure) -> float:
	return maxf(0.0, faith_needed(s) - faith_paid(s))


## Active towns that must contribute to the finale: in co-op worlds with
## more than one god-led town (people living there), every one of them;
## otherwise none (the host town builds alone).
static func towns_needed(w: World, s: Structure) -> Array[int]:
	var out: Array[int] = []
	if w.mode != "coop":
		return out
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if t.founder_player != 0 and (t.population > 0 or SimTenants.total(w, t) > 0):
			out.append(int(tid))
	if out.size() <= 1:
		out.clear()
	return out


## Towns that have contributed (the host town's own hauling counts).
static func towns_given(s: Structure) -> Array[int]:
	var out: Array[int] = [s.town_id]
	var by: Dictionary = s.great_work.get("by_town", {})
	for k in by:
		var tid := int(k)
		if not out.has(tid):
			out.append(tid)
	out.sort()
	return out


static func towns_missing(w: World, s: Structure) -> Array[int]:
	var out: Array[int] = []
	var given := towns_given(s)
	for tid in towns_needed(w, s):
		if not given.has(tid):
			out.append(tid)
	return out


## How far work may go besides the materials: the faith share of the phase,
## and just short of the end while the finale lacks a town's part.
static func work_cap(w: World, s: Structure) -> float:
	var need := faith_needed(s)
	var cap := 1.0 if need <= 0.0 else clampf(faith_paid(s) / need, 0.0, 1.0)
	if s.phase >= SimConstruction.phases(s).size() - 1 and not towns_missing(w, s).is_empty():
		cap = minf(cap, 0.99)
	return cap


## What the town's Great Work still wants: { ok, structure, phase, phases,
## name, cost, delivered, missing: { good: n }, faith, faith_paid,
## towns_needed, towns_given } (ok false: none being built).
static func needs(w: World, town_id: int) -> Dictionary:
	var s := site(w, town_id)
	if s == null or s.state == Structure.State.DONE:
		return {"ok": false, "code": "no_great_work" if s == null else "finished"}
	var cost := SimConstruction.cost_of(s)
	var miss := {}
	for g in SimCatalog.GOODS:
		var n := int(cost.get(g, 0)) - int(s.delivered.get(g, 0))
		if n > 0:
			miss[g] = n
	var ph := SimConstruction.phases(s)
	return {"ok": true, "code": "", "structure": s.id, "phase": s.phase, "phases": ph.size(),
		"name": str((ph[clampi(s.phase, 0, ph.size() - 1)] as Dictionary).get("name", "")) if not ph.is_empty() else "",
		"cost": cost.duplicate(), "delivered": s.delivered.duplicate(), "missing": miss, "faith": faith_needed(s),
		"faith_paid": faith_paid(s), "towns_needed": towns_needed(w, s), "towns_given": towns_given(s)}


## Goods that already left `from_town_id` (a caravan's load, plain good ->
## amount) go straight into the current phase of `town_id`'s Great Work,
## capped by what the phase still misses (minus what haulers are bringing).
## Returns { ok, code, accepted: { good: n }, rest: { good: n } }; the caller
## gives the rest back. Codes: no_town, no_great_work, finished, bad_goods.
static func contribute(w: World, town_id: int, from_town_id: int, goods: Dictionary) -> Dictionary:
	var out := {"ok": false, "code": "", "accepted": {}, "rest": goods.duplicate()}
	if not w.towns.has(town_id) or not w.towns.has(from_town_id):
		out["code"] = "no_town"
		return out
	var s := site(w, town_id)
	if s == null:
		out["code"] = "no_great_work"
		return out
	if s.state == Structure.State.DONE:
		out["code"] = "finished"
		return out
	var accepted := {}
	var rest := {}
	var by: Dictionary = _state(s)["by_town"]
	var key := str(from_town_id)
	for g in goods:
		var good := str(g)
		var n := int(goods[g])
		if not SimCatalog.GOODS.has(good) or n < 0:
			out["code"] = "bad_goods"
			return out
		var room := maxi(0, int(SimConstruction.cost_of(s).get(good, 0)) - int(s.delivered.get(good, 0)) - int(s.incoming.get(good, 0)))
		var took := mini(n, room)
		if took > 0:
			s.delivered[good] = int(s.delivered.get(good, 0)) + took
			accepted[good] = took
			var mine: Dictionary = by.get(key, {})
			mine[good] = int(mine.get(good, 0)) + took
			by[key] = mine
		if n - took > 0:
			rest[good] = n - took
	if not accepted.is_empty():
		if s.state == Structure.State.PLANNED:
			s.state = Structure.State.BUILDING
		w.structures_revision += 1
		var from: Town = w.towns[from_town_id]
		var parts: Array[String] = []
		for g in SimCatalog.GOODS:
			if accepted.has(g):
				parts.append("%d %s" % [int(accepted[g]), g])
		SimEcon.event(w, "great_work_gift", town_id, "%s sent %s for the Great Work" % [from.name, ", ".join(parts)], [], [],
			{"structure": s.id, "from": from_town_id, "goods": accepted})
	out["ok"] = true
	out["accepted"] = accepted
	out["rest"] = rest
	return out


# --- Faith (command offer_faith) ---------------------------------------------------

## Validates offer_faith { structure, amount } for the acting god.
static func check_offer(w: World, player: int, c: Dictionary) -> Dictionary:
	var s: Structure = w.structures.get(SimCommands.as_int(c.get("structure", 0)))
	if s == null:
		return SimCommands.fail("no_structure")
	if not is_site(s) or s.state == Structure.State.DONE:
		return SimCommands.fail("not_great_work")
	if not SimCommands._may_act(w, player, w.towns.get(s.town_id)):
		return SimCommands.fail("not_your_town")
	var amount := SimCommands.as_int(c.get("amount", 0))
	if amount <= 0:
		return SimCommands.fail("bad_amount")
	if faith_missing(s) <= 0.0:
		return SimCommands.fail("faith_complete")
	if SimFaith.pool(w, player) < float(mini(amount, ceili(faith_missing(s)))):
		return SimCommands.fail("not_enough_faith")
	return SimCommands.result(true, "", {"amount": mini(amount, ceili(faith_missing(s)))})


static func offer_faith(w: World, player: int, c: Dictionary) -> Dictionary:
	var s: Structure = w.structures[SimCommands.as_int(c["structure"])]
	var n := float(mini(SimCommands.as_int(c["amount"]), ceili(faith_missing(s))))
	SimFaith.add_pool(w, player, -n)
	var st := _state(s)
	st["faith"] = float(st["faith"]) + n
	var fb: Dictionary = st["faith_by"]
	fb[str(player)] = float(fb.get(str(player), 0.0)) + n
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		town.stats["faith_spent"] = int(town.stats.get("faith_spent", 0)) + int(n)
	w.structures_revision += 1
	return SimCommands.result(true, "", {"faith": n})


# --- Phases and the finale -----------------------------------------------------------

## A phase was finished (SimConstruction._next_phase): its faith is spent.
static func phase_done(w: World, s: Structure) -> void:
	_state(s)["faith"] = 0.0
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		town.stats["great_work_phases"] = int(town.stats.get("great_work_phases", 0)) + 1
		var ph := SimConstruction.phases(s)
		var done := clampi(s.phase, 0, ph.size() - 1)
		SimEcon.event(w, "great_work_phase", town.id, "%s finished the %s of the %s" % [town.name,
			str((ph[done] as Dictionary).get("name", "phase %d" % (done + 1))).to_lower(), str(SimCatalog.building(s.type).get("name", s.type))],
			[], [], {"structure": s.id, "phase": done + 1, "of": ph.size()})


## The last phase is finished (SimConstruction._complete): the valley's
## Great Work is done: the epilogue's finale (event `valley_complete`).
static func finish(w: World, s: Structure) -> void:
	_state(s)["faith"] = 0.0
	var town: Town = w.towns.get(s.town_id)
	if town == null:
		return
	town.stats["great_work_phases"] = SimConstruction.phases(s).size()
	town.stats["valley_complete_tick"] = w.tick
	if not w.econ.has("valley_complete"):
		w.econ["valley_complete"] = {"town": town.id, "tick": w.tick}
	# The epilogue's finale (simulation.md §15): records the valley as
	# complete once and raises the event `valley_complete {town, by}`.
	SimHooks.valley_complete(w, town.id, town.founder_player)
