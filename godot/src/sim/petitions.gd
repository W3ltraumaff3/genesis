class_name SimPetitions
extends RefCounted
## Prayers to answer (faith_and_goals.md §4): the prayer kinds that come from
## people's lives (a partner, a feud, work, grief, a child), the urgency
## order, answering a prayer with a matching miracle, and the villager's
## reaction when it is answered, fulfilled or ignored. SimFaith keeps the
## petition list, its expiry and the original need-based kinds.

## Miracle (command type) that answers each kind; "" = answered by building.
const POWER := {
	"heal": "power_heal", "hunger": "power_provide", "harvest": "power_bless_field", "marriage": "power_inspire",
	"inspire": "power_inspire", "partner": "power_nudge_hearts", "feud": "power_mediate", "work": "power_command",
	"grief": "power_inspire", "child": "power_inspire", "home": "", "bigger_home": "", "water": "",
}
## Kinds that belong to one person (one open prayer per person, not per household).
const PERSONAL: Array[String] = ["partner", "work", "grief"]
## What a prayer asked for, for memories ("The god answered my prayer for a partner").
const WHAT := {
	"heal": "healing", "hunger": "food", "home": "a home", "bigger_home": "a bigger home", "water": "water",
	"harvest": "a better harvest", "marriage": "our marriage", "inspire": "strength", "partner": "a partner",
	"feud": "peace", "work": "work", "grief": "comfort", "child": "a child",
}
const THANKS := {
	"heal": ["I can breathe again. Thank you!", "The fever is gone. Bless you, holy one."],
	"hunger": ["Bread on the table! Bless you.", "The children ate tonight. Thank you."],
	"home": ["A roof at last. Thank you for hearing us.", "Four walls and a hearth. We are grateful."],
	"bigger_home": ["Room for all of us now. Thank you."],
	"water": ["Clean water close by. Thank you."],
	"harvest": ["The field is green again. Thank you."],
	"marriage": ["Our house is full of joy. Thank you."],
	"inspire": ["I feel strong again. Thank you.", "My heart is light. Thank you, holy one."],
	"partner": ["My heart feels lighter already. Thank you.", "Perhaps I will not be alone much longer."],
	"feud": ["Peace at last. Thank you for hearing us.", "No more shouting across the lane. Bless you."],
	"work": ["Thank you for the work. I will do it well.", "Honest work at last. I am grateful."],
	"grief": ["Thank you. The pain is softer now.", "I still miss them, but I can stand again."],
	"child": ["We will hope with all our hearts. Thank you.", "Our hearts are full of hope. Thank you."],
}
const SIGHS: Array[String] = ["I prayed and prayed. Nothing.", "Does the god even hear us?",
	"Nobody listens to the likes of us.", "I suppose we must manage alone."]


static func av(key: String, fallback: float = 0.0) -> float:
	return SimEconData.f("ailife.petitions." + key, fallback)


## Hours between the slots in which prayers fulfilled by life are closed.
const THANKS_EVERY := 2


## True in the prayer's own hour slot (by id): prayers fulfilled by the sim
## close then; a miracle that answers one closes it at once (on_power).
static func thanks_now(w: World, pe: Dictionary) -> bool:
	var hour := (w.tick % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR
	return (hour + int(pe["id"])) % THANKS_EVERY == 0


static func urgency(kind: String) -> int:
	return int(SimEconData.get_value("ailife.petitions.urgency." + kind, 1))


static func power_for(kind: String) -> String:
	return str(POWER.get(kind, ""))


# --- Candidates -----------------------------------------------------------------

## The prayers people's lives raise: [kind, person, household, text, data].
## Only kinds at least `min_urgency` urgent are looked at (new_petition takes
## the most urgent anyway), and everything is gathered in one or two passes
## over the residents so a town of hundreds stays cheap.
static func candidates(w: World, town: Town, min_urgency: int = 0) -> Array:
	var out: Array = []
	var res := SimTowns.residents(w, town.id)
	if urgency("grief") >= min_urgency:
		out.append_array(_grief(w, town))
	if urgency("feud") >= min_urgency:
		out.append_array(_feuds(w, town))
	var want_work := urgency("work") >= min_urgency and not has_open_kind(town, "work")
	var want_partner := urgency("partner") >= min_urgency
	var want_child := urgency("child") >= min_urgency
	if not (want_work or want_partner or want_child):
		return out
	var singles: Array[Person] = []
	var kids := {}     # parent id -> living children in town
	var workers := {}  # workplace id -> workers
	for pid in res:
		var p: Person = w.people[pid]
		for par in p.parent_ids:
			kids[par] = int(kids.get(par, 0)) + 1
		if p.workplace_id != 0:
			workers[p.workplace_id] = int(workers.get(p.workplace_id, 0)) + 1
		if want_partner and SimSocial.can_court(w, p):
			singles.append(p)
	if want_partner:
		for p in singles:
			var c := _partner(w, p, singles)
			if not c.is_empty():
				out.append(c)
	if want_work:
		for pid in res:
			var c := _work(w, town, w.people[pid], workers)
			if not c.is_empty():
				out.append(c)
	if want_child:
		for hh in SimEconomy.households_of(w, town.id):
			var c := _child(w, hh, kids)
			if not c.is_empty():
				out.append(c)
	return out


## `singles`: the town's people free to court (SimSocial.can_court).
static func _partner(w: World, p: Person, singles: Array[Person]) -> Array:
	if float(p.needs.get("social", 60.0)) >= av("partner_social", 70.0) and SimPeople.age_years(w, p) <= av("partner_age", 24.0):
		return []
	for oid in p.relations:
		if int((p.relations[oid] as Dictionary).get("courtship", 0)) > 0:
			return []   # someone is already courting them
	var other := best_match(w, p, singles)
	if other == null:
		return []
	return ["partner", p.id, p.household_id, "Send me someone to share my life with", {"target": p.id, "other": other.id}]


## The person `p` could best marry (SIM's courtship rules, same town): highest
## mutual affection, then lowest id; null when nobody is free. `singles`
## (optional) are the town's people free to court, in id order.
static func best_match(w: World, p: Person, singles: Array[Person] = []) -> Person:
	var pool := singles
	if pool.is_empty():
		for qid in SimTowns.residents(w, p.town_id):
			var q: Person = w.people[qid]
			if SimSocial.can_court(w, q):
				pool.append(q)
	var best: Person = null
	var best_a := -1000.0
	for q in pool:
		if q.id == p.id or q.town_id != p.town_id or SimSocial.are_kin(p, q):
			continue
		var a := (SimSocial.affection(p, q.id) + SimSocial.affection(q, p.id)) * 0.5
		if a > best_a + 0.0001:
			best_a = a
			best = q
	return best


## Work prayers (§4a "Fewer work prayers"): only an adult without a job for a
## whole day (jobless_days) or one whose dream is `trade` / `open_shop`; at
## most one open work prayer per town (candidates).
static func _work(w: World, town: Town, p: Person, workers: Dictionary = {}) -> Array:
	if not SimTowns.can_work(p) or p.stage == Person.Stage.TEEN or p.profession == "builder":
		return []
	var goal := str(p.life_goal.get("id", ""))
	var wanted := 0
	if goal == "trade" or goal == "open_shop":
		wanted = int(p.life_goal.get("target", 0))
		var s: Structure = w.structures.get(wanted)
		if s == null or s.state != Structure.State.DONE or wanted == p.workplace_id:
			wanted = 0
	if wanted == 0 and (p.workplace_id != 0 or jobless_days(w, town, p) < SimPrayers.rule("work_idle_days", 1.0)):
		return []
	if wanted == 0:
		wanted = suggest_workplace(w, town, p, workers)
	if wanted == 0:
		return []
	var name := str(SimCatalog.building((w.structures[wanted] as Structure).type).get("name", "workshop")).to_lower()
	var text := "Let me work at the %s, it is all I want" % name if p.workplace_id != 0 else "Give me honest work at the %s" % name
	return ["work", p.id, p.household_id, text, {"target": p.id, "workplace": wanted, "had": p.workplace_id}]


## Days `p` has been without a job (0 when not tracked: see track_jobless).
static func jobless_days(w: World, town: Town, p: Person) -> float:
	var since: Dictionary = town.econ.get("jobless_since", {})
	if not since.has(str(p.id)):
		return 0.0
	return float(w.tick - int(since[str(p.id)])) / float(World.TICKS_PER_DAY)


## Hourly: when each working-age adult of the town lost (or never had) a job,
## in `Town.econ["jobless_since"]` {str(person id): tick}; rebuilt from the
## residents, so people with a job, gone or dead drop out (bounded).
static func track_jobless(w: World, town: Town) -> void:
	var since: Dictionary = town.econ.get("jobless_since", {})
	var keep := {}
	var cap := int(SimPrayers.rule("person_cap", 200.0))
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if keep.size() >= cap:
			break
		if p.workplace_id == 0 and p.stage >= Person.Stage.ADULT and SimTowns.can_work(p) and p.profession != "builder":
			keep[str(pid)] = int(since.get(str(pid), w.tick))
	if keep.is_empty():
		town.econ.erase("jobless_since")
	else:
		town.econ["jobless_since"] = keep


## A finished workplace of the town for `p`: free slots first, then nearest
## to their home or camp, then lowest id; 0 when the town has none.
static func suggest_workplace(w: World, town: Town, p: Person, workers: Dictionary = {}) -> int:
	var origin := Vector2(p.pos)
	var best := 0
	var best_key := INF
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		if int(sid) == p.workplace_id:
			continue
		var s: Structure = w.structures[sid]
		var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
		var used := int(workers[sid]) if workers.has(sid) else (SimTowns.workers_of(w, sid) if workers.is_empty() else 0)
		var full := used >= slots
		var key := (100000.0 if full else 0.0) + Vector2(s.entrance).distance_to(origin)
		if key < best_key - 0.0001:
			best_key = key
			best = int(sid)
	return best


## `kids`: parent id -> living children in town.
static func _child(w: World, hh: Household, kids: Dictionary) -> Array:
	if hh.home_id == 0:
		return []
	for m in SimTowns.members(w, hh):
		if m.sex != Person.Sex.FEMALE or m.partner_id == 0:
			continue
		var father: Person = w.people.get(m.partner_id)
		if father == null or not father.alive or father.household_id != hh.id:
			continue
		if int(kids.get(m.id, 0)) >= int(av("max_children", 3.0)):
			continue
		if float(SimLife.birth_chance(w, m, father, hh)["p"]) <= 0.0:
			continue
		return ["child", m.id, hh.id, "Bless us with a child", {"target": m.id, "other": father.id}]
	return []


static func children_of(w: World, p: Person) -> int:
	var n := 0
	for pid in SimTowns.residents(w, p.town_id):
		if (w.people[pid] as Person).parent_ids.has(p.id):
			n += 1
	return n


static func _feuds(w: World, town: Town) -> Array:
	var out: Array = []
	for f in w.feuds:
		if float(f.get("heat", 0.0)) < av("feud_heat", 25.0):
			continue
		for side: Array in [["a", "b"], ["b", "a"]]:
			var hh: Household = w.households.get(int(f[side[0]]))
			var other: Household = w.households.get(int(f[side[1]]))
			if hh == null or other == null or hh.town_id != town.id:
				continue
			var rep := eldest_adult(w, hh)
			if rep == null:
				continue
			out.append(["feud", rep.id, hh.id, "End the quarrel between us and the %s family" % other.name,
				{"target": rep.id, "feud": int(f["id"]), "households": [int(f["a"]), int(f["b"])], "other_household": other.id}])
	return out


## The eldest living adult or elder of a household (ties: lowest id), else null.
static func eldest_adult(w: World, hh: Household) -> Person:
	var best: Person = null
	for m in SimTowns.members(w, hh):
		if m.stage < Person.Stage.ADULT:
			continue
		if best == null or m.birth_tick < best.birth_tick or (m.birth_tick == best.birth_tick and m.id < best.id):
			best = m
	return best


static func _grief(w: World, town: Town) -> Array:
	var out: Array = []
	var since := w.tick - int(av("grief_days", 3.0)) * World.TICKS_PER_DAY
	for pid in w.person_ids():
		var d: Person = w.people[pid]
		if d.alive or d.death_tick < since or d.town_id != town.id:
			continue
		var mourner: Person = null
		var partner: Person = w.people.get(d.partner_id)
		if partner != null and partner.alive and partner.town_id == town.id:
			mourner = partner
		if mourner == null:
			for qid in SimTowns.residents(w, town.id):
				var q: Person = w.people[qid]
				if q.parent_ids.has(d.id) and q.stage >= Person.Stage.TEEN:
					mourner = q
					break
		if mourner == null:
			for par in d.parent_ids:
				var q: Person = w.people.get(par)
				if q != null and q.alive and q.town_id == town.id:
					mourner = q
					break
		if mourner != null:
			out.append(["grief", mourner.id, mourner.household_id, "Comfort me, I miss %s" % d.first_name,
				{"target": mourner.id, "lost": d.id}])
	return out


# --- Picking ----------------------------------------------------------------------

## True when `town` already has an open prayer like candidate `c`.
static func has_open(town: Town, c: Array) -> bool:
	var kind := str(c[0])
	for pe in SimFaith.open_petitions(town):
		if str(pe["kind"]) != kind:
			continue
		if PERSONAL.has(kind):
			if int(pe["person"]) == int(c[1]):
				return true
		elif int(pe["household"]) == int(c[2]):
			return true
	return false


## True when `town` has an open prayer of `kind` (anyone's).
static func has_open_kind(town: Town, kind: String) -> bool:
	for pe in SimFaith.open_petitions(town):
		if str(pe["kind"]) == kind:
			return true
	return false


## The most urgent candidates win; a random one among equals (stream `r`).
static func pick(list: Array, r: RandomNumberGenerator) -> Array:
	var top := -1
	for c: Array in list:
		top = maxi(top, urgency(str(c[0])))
	var best: Array = []
	for c: Array in list:
		if urgency(str(c[0])) == top:
			best.append(c)
	if best.is_empty():
		return []
	return best[r.randi_range(0, best.size() - 1)]


# --- Answering ----------------------------------------------------------------------

## Does power command `c` (normalized) answer petition `pe`?
static func matches(w: World, pe: Dictionary, c: Dictionary) -> bool:
	var kind := str(pe["kind"])
	var t := str(c.get("type", ""))
	var d: Dictionary = pe.get("data", {})
	var person := int(c.get("person", 0))
	var asker := int(pe["person"])
	match kind:
		"heal":
			return t == "power_heal" and person == int(d.get("target", asker))
		"hunger":
			return t == "power_provide" and int(c.get("household", 0)) == int(pe["household"])
		"harvest":
			return t == "power_bless_field" and int(c.get("structure", 0)) == int(d.get("target", 0))
		"marriage", "child":
			return t == "power_inspire" and (person == asker or person == int(d.get("target", 0)) or person == int(d.get("other", 0)))
		"inspire":
			return t == "power_inspire" and person == int(d.get("target", asker))
		"grief":
			return (t == "power_inspire" or t == "power_heal") and person == asker
		"partner":
			return t == "power_nudge_hearts" and (person == asker or int(c.get("other", 0)) == asker)
		"work":
			return t == "power_command" and person == asker
		"feud":
			if t != "power_mediate":
				return false
			if int(c.get("feud", 0)) != 0:
				return int(c["feud"]) == int(d.get("feud", -1))
			var pair: Array = d.get("households", [])
			var a: Person = w.people.get(person)
			var b: Person = w.people.get(int(c.get("other", 0)))
			return a != null and b != null and pair.size() == 2 and a.household_id != b.household_id \
				and pair.has(a.household_id) and pair.has(b.household_id)
	return false


## After a successful power: closes the open prayers it answers (the one named
## by `petition` first). Returns the ids of the answered prayers.
static func on_power(w: World, player: int, c: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var wanted := int(c.get("petition", 0))
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		for pe in SimFaith.open_petitions(town):
			if not matches(w, pe, c):
				continue
			if wanted != 0 and int(pe["id"]) != wanted and _answers_wanted(w, wanted, c):
				continue
			SimFaith.close(w, town, pe, "answered", player)
			out.append(int(pe["id"]))
	return out


static func _answers_wanted(w: World, wanted: int, c: Dictionary) -> bool:
	var pe := SimFaith.find_petition(w, wanted)
	return not pe.is_empty() and str(pe["state"]) == "open" and matches(w, pe, c)


## Prayers the world answers without a miracle (deeds, life).
static func fulfilled(w: World, pe: Dictionary) -> bool:
	var d: Dictionary = pe.get("data", {})
	var p: Person = w.people.get(int(pe["person"]))
	match str(pe["kind"]):
		"partner":
			return p != null and p.alive and p.partner_id != 0
		"work":
			if p == null or not p.alive or p.workplace_id == 0:
				return false
			return p.workplace_id == int(d.get("workplace", 0)) or (int(d.get("had", 0)) == 0)
		"feud":
			for f in w.feuds:
				if int(f["id"]) == int(d.get("feud", -1)):
					return false
			return true
		"child":
			if p == null:
				return false
			for qid in SimTowns.residents(w, p.town_id):
				var q: Person = w.people[qid]
				if q.parent_ids.has(p.id) and q.birth_tick >= int(pe["created"]):
					return true
	return false


## The thanks line: the kind's `thanks` bank in prayers.json (THANKS when
## missing), seeded by the petition id.
static func thanks(pe: Dictionary) -> String:
	var list: Array = SimPrayers.bank(str(pe["kind"]), "thanks")
	if list.is_empty():
		list = THANKS.get(str(pe["kind"]), ["Thank you. I will not forget this."])
	return str(list[SimRng.hash_ints(int(pe["id"]), 7) % list.size()])


## The disappointed line: the kind's `sighs` bank (SIGHS when missing).
static func sigh(pe: Dictionary) -> String:
	var list: Array = SimPrayers.bank(str(pe["kind"]), "sighs")
	if list.is_empty():
		list = SIGHS
	return str(list[SimRng.hash_ints(int(pe["id"]), 11) % list.size()])


# --- Themes and voices (§4a; the content and rules live in SimPrayers) ------------

## A theme for a new prayer of `kind` by `person` (see SimPrayers.pick_theme).
static func pick_theme(w: World, town: Town, kind: String, person: Person, rng: RandomNumberGenerator) -> Dictionary:
	return SimPrayers.pick_theme(w, town, kind, person, rng)


## What weighs on `p` right now: {state id: bool} (SimPrayers.STATES).
static func person_state(w: World, p: Person) -> Dictionary:
	return SimPrayers.person_state(w, p)


## Observations about the town for prayers: [{id, text, severe, lines, slots}].
static func town_notes(w: World, town: Town) -> Array[Dictionary]:
	return SimPrayers.town_notes(w, town)


static func what(pe: Dictionary) -> String:
	return str(WHAT.get(str(pe["kind"]), "help"))


## The petitioner's reaction to an answered or fulfilled prayer (after
## SimFaith.close moved devotion): memory, mood, event with the thanks line.
static func on_answered(w: World, town: Town, pe: Dictionary) -> void:
	var p: Person = w.people.get(int(pe["person"]))
	var line := thanks(pe)
	if p != null and p.alive:
		SimEcon.remember(w, p, "The god answered my prayer for %s" % what(pe))
		SimEcon.add_mood(w, p, "Prayer answered", av("answered_mood", 10.0), 24)
	if str(pe["kind"]) == "child" and str(pe["state"]) == "answered":
		var d: Dictionary = pe.get("data", {})
		for id in [int(pe["person"]), int(d.get("other", 0))]:
			var q: Person = w.people.get(id)
			if q != null and q.alive:
				SimEcon.add_mood(w, q, "Hoping for a child", av("child_hope_mood", 8.0), int(av("child_hope_hours", 48.0)))
	var who := (p.first_name + " " + p.family_name) if p != null else "Someone"
	SimEcon.event(w, "petition_answered", town.id, "%s thanks the god: \"%s\"" % [who, line], [int(pe["person"])],
		[int(pe["household"])], {"petition": int(pe["id"]), "kind": str(pe["kind"]), "state": str(pe["state"]), "thanks": line,
			"text": str(pe["text"])})


## The petitioner's disappointment when a prayer expired unanswered.
static func on_expired(w: World, town: Town, pe: Dictionary) -> void:
	var p: Person = w.people.get(int(pe["person"]))
	var line := sigh(pe)
	if p != null and p.alive:
		SimEcon.remember(w, p, "The god did not answer my prayer for %s" % what(pe))
		SimEcon.add_mood(w, p, "Prayer unanswered", av("ignored_mood", -4.0), int(av("ignored_mood_hours", 24.0)))
	var who := (p.first_name + " " + p.family_name) if p != null else "Someone"
	SimEcon.event(w, "petition_expired", town.id, "%s's prayer went unanswered: \"%s\"" % [who, str(pe["text"])],
		[int(pe["person"])], [int(pe["household"])], {"petition": int(pe["id"]), "kind": str(pe["kind"]), "state": "expired",
			"sigh": line, "text": str(pe["text"])})
