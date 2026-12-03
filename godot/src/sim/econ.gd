class_name SimEcon
extends RefCounted
## ECON orchestrator (economy.md §1): `SimEcon.step(w)` runs once per tick
## from `Sim.step`, after the hourly town bookkeeping and before people.
## Also small helpers that use SIM-LIFE's systems (events, mood effects,
## memories, relations, feuds) when they exist and fall back otherwise, so
## ECON works on its own and with the life simulation.

const FINE := 10
const EVENTS_PATH := "res://src/sim/events.gd"
const MAX_OWN_EVENTS := 100

static var _events_script: Variant = null
static var _events_checked := false


static func step(w: World) -> void:
	var t := w.tick
	if t % FINE == 0:
		for tid in World.sorted_ids(w.towns):
			SimEconomy.ensure_town(w, w.towns[tid])
		SimFaith.fine(w)
		SimEconomy.fine(w)
		SimTrade.fine(w)
	if t % World.TICKS_PER_HOUR != 0:
		return
	var hour := (t % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR
	if hour == 6:
		daily(w)
	SimFaith.world_hourly(w)
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		SimEconomy.hourly(w, town, hour)
		SimFaith.hourly(w, town, hour)
		SimGoals.hourly(w, town)
	if hour == 9:
		SimTrade.dispatch(w)
	SimScenarios.check(w, false)


## Once per day at 06:00 (after SIM's daily rules: stages and tiers).
static func daily(w: World) -> void:
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		SimEconomy.daily(w, town)
		SimGoals.daily(w, town)
	SimFaith.daily(w)
	SimRivals.daily(w)
	SimScenarios.check(w, true)


# --- Ids, events, moods, memories -----------------------------------------

static func next_id(w: World) -> int:
	var n := int(w.econ.get("next_id", 1))
	w.econ["next_id"] = n + 1
	return n


static func _events() -> Variant:
	if not _events_checked:
		_events_checked = true
		if ResourceLoader.exists(EVENTS_PATH):
			_events_script = load(EVENTS_PATH)
	return _events_script


## An event for UI cards and the chronicle: SIM-LIFE's World.events when the
## life simulation is present, else ECON's own list in World.econ.events.
static func event(w: World, kind: String, town_id: int, text: String, people: Array = [], households: Array = [],
		data: Dictionary = {}) -> void:
	var ev: Variant = _events()
	if ev != null and w.get("events") is Array:
		ev.call("add", w, kind, town_id, text, people, households, data)
		return
	var list: Array = w.econ.get("events", [])
	var id := int(w.econ.get("next_event", 1))
	w.econ["next_event"] = id + 1
	list.append({"id": id, "tick": w.tick, "kind": kind, "town": town_id, "text": text, "people": people.duplicate(),
		"households": households.duplicate(), "data": data.duplicate(true)})
	if list.size() > MAX_OWN_EVENTS:
		list = list.slice(list.size() - MAX_OWN_EVENTS)
	w.econ["events"] = list


## Events after `since_id` (both sources), for tests and UI.
static func events_since(w: World, since_id: int = 0, kind: String = "") -> Array:
	var src: Variant = w.get("events")
	var list: Array = src if src is Array else w.econ.get("events", [])
	var out: Array = []
	for e in list:
		if int(e["id"]) > since_id and (kind.is_empty() or str(e["kind"]) == kind):
			out.append(e)
	return out


## A temporary happiness modifier: SIM-LIFE's `mood_effects` when present
## (same label refreshes), else an immediate change of `happiness`.
static func add_mood(w: World, p: Person, label: String, value: float, hours: int) -> void:
	var until := w.tick + hours * World.TICKS_PER_HOUR
	var fx: Variant = p.get("mood_effects")
	if fx is Array:
		for e in fx:
			if str(e["label"]) == label:
				e["value"] = value
				e["until"] = maxi(int(e["until"]), until)
				return
		(fx as Array).append({"label": label, "value": value, "until": until})
		return
	p.happiness = clampf(p.happiness + value, 0.0, 100.0)


## A memory line on a person (SIM-LIFE stores strings, the base contract
## dictionaries; both are bounded to 12).
static func remember(w: World, p: Person, text: String) -> void:
	var mem: Array = p.memories
	if mem.is_typed() and mem.get_typed_builtin() == TYPE_STRING:
		mem.append("Day %d: %s" % [w.day() + 1, text])
	else:
		mem.append({"tick": w.tick, "kind": "god", "text": text, "who": 0})
	while mem.size() > 12:
		mem.pop_front()


## A 0..100 temperament value (SIM-LIFE `temperament`, else `traits`).
static func temper(p: Person, key: String) -> float:
	var t: Variant = p.get("temperament")
	if t is Dictionary and (t as Dictionary).has(key):
		return float(t[key])
	var tr: Variant = p.get("traits")
	if tr is Dictionary and (tr as Dictionary).has(key):
		return float(tr[key])
	return 50.0


## Adds affection between two people (SIM-LIFE `relations`; fallback in
## World.econ.bonds so the effect is still visible and testable).
static func add_affection(w: World, a: Person, b: Person, amount: float) -> void:
	for pair: Array in [[a, b], [b, a]]:
		var me: Person = pair[0]
		var other: Person = pair[1]
		var rel: Variant = me.get("relations")
		if rel is Dictionary:
			var e: Dictionary = (rel as Dictionary).get(other.id, {})
			if e.is_empty():
				e = {"affection": 0.0, "trust": 0.0, "respect": 0.0, "resentment": 0.0, "courtship": 0.0}
				(rel as Dictionary)[other.id] = e
			e["affection"] = clampf(float(e.get("affection", 0.0)) + amount, -100.0, 100.0)
		else:
			var bonds: Dictionary = w.econ.get("bonds", {})
			var key := "%d_%d" % [me.id, other.id]
			bonds[key] = clampf(float(bonds.get(key, 0.0)) + amount, -100.0, 100.0)
			w.econ["bonds"] = bonds


static func affection(w: World, a: Person, b: Person) -> float:
	var rel: Variant = a.get("relations")
	if rel is Dictionary:
		return float(((rel as Dictionary).get(b.id, {}) as Dictionary).get("affection", 0.0))
	return float((w.econ.get("bonds", {}) as Dictionary).get("%d_%d" % [a.id, b.id], 0.0))


## Feuds between households: SIM-LIFE's World.feuds, else World.econ.feuds.
## Entries { id, a, b, cause, started, heat }.
static func feuds(w: World) -> Array:
	var f: Variant = w.get("feuds")
	if f is Array:
		return f
	return w.econ.get("feuds", [])


static func start_feud(w: World, a: int, b: int, cause: String, heat: float) -> int:
	if not (w.get("feuds") is Array) and not w.econ.has("feuds"):
		w.econ["feuds"] = []
	var list := feuds(w)
	var id := next_id(w)
	list.append({"id": id, "a": mini(a, b), "b": maxi(a, b), "cause": cause, "started": w.tick, "heat": heat})
	return id


static func find_feud(w: World, hh_a: int, hh_b: int) -> Dictionary:
	for f in feuds(w):
		if (int(f["a"]) == hh_a and int(f["b"]) == hh_b) or (int(f["a"]) == hh_b and int(f["b"]) == hh_a):
			return f
	return {}


static func end_feud(w: World, feud_id: int, how: String) -> bool:
	var list := feuds(w)
	for k in list.size():
		var f: Dictionary = list[k]
		if int(f["id"]) == feud_id:
			list.remove_at(k)
			var hh: Household = w.households.get(int(f["a"]))
			var town_id := hh.town_id if hh != null else 0
			var town: Town = w.towns.get(town_id)
			if town != null:
				town.stats["feuds_resolved"] = int(town.stats.get("feuds_resolved", 0)) + 1
			var names: Array[String] = []
			for key in ["a", "b"]:
				var h: Household = w.households.get(int(f[key]))
				names.append(h.name if h != null else "?")
			event(w, "feud_ended", town_id, "The %s and %s families made peace (%s)" % [names[0], names[1], how], [],
				[int(f["a"]), int(f["b"])])
			return true
	return false
