class_name SimPrayers
extends RefCounted
## Individual prayers (faith_and_goals.md §4a): themes per prayer kind and
## era, tones, twists, the person's own troubles and the town's state, and
## the template lines that become `pe.text`. Content lives in
## src/data/prayers.json (read once, like SimEconData). Pure: randomness only
## from the stream passed in (the world's "petitions" stream).
##
## History lives in `Town.econ` (host-only, saved, no new contract fields):
## "prayer_themes" {kind: [last theme ids]}, "prayer_last" {str(person id):
## theme id}, "prayer_twists" [last twist ids].

const PATH := "res://src/data/prayers.json"
const TONES: Array[String] = ["silly", "eerie", "moving", "plain", "bitter", "hopeful", "dramatic", "dark"]
## Kinds that never get a silly or dark tone.
const SOLEMN: Array[String] = ["heal", "hunger", "grief"]
const SLOTS: Array[String] = ["name", "lost", "other", "family", "place", "child", "job", "age", "plenty", "scarce"]
const STATES: Array[String] = ["heartbreak", "gave_up_dream", "empty_nest", "widowed", "old", "broke", "feud", "sick",
	"lonely", "bored", "homeless", "moved_recently", "new_baby", "newlywed", "envious"]
## Keys every voiced prayer carries in `data` (contract with the AI; plus
## `town` when a town note was taken).
const DATA_KEYS: Array[String] = ["theme", "tone", "topic", "twist"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("SimPrayers: cannot parse %s" % PATH)
			_data = {"kinds": {}, "twists": [], "town_notes": [], "rules": {}}
	return _data


static func rule(key: String, fallback: float) -> float:
	var rules: Dictionary = data().get("rules", {})
	return float(rules.get(key, fallback))


static func kind_data(kind: String) -> Dictionary:
	var kinds: Dictionary = data().get("kinds", {})
	var out: Variant = kinds.get(kind, {})
	return out if out is Dictionary else {}


static func themes(kind: String) -> Array:
	return kind_data(kind).get("themes", [])


## The kind's "thanks" or "sighs" bank (plain lines, no slots).
static func bank(kind: String, key: String) -> Array:
	return kind_data(kind).get(key, [])


static func fits_era(entry: Dictionary, era: String) -> bool:
	var eras: Variant = entry.get("eras", "all")
	if eras is String:
		return str(eras) == "all"
	return eras is Array and (eras as Array).has(era)


static func _fits_tone(entry: Dictionary, tone: String) -> bool:
	var tones: Variant = entry.get("tones", "all")
	if tones is String:
		return str(tones) == "all"
	return tones is Array and (tones as Array).has(tone)


# --- Themes ---------------------------------------------------------------------

## Does `theme` fit the era and the context (relation, cause of death, age,
## the person's state for `needs`)?
static func theme_fits(theme: Dictionary, era: String, ctx: Dictionary) -> bool:
	if not fits_era(theme, era):
		return false
	if theme.has("relations") and not (theme["relations"] as Array).has(str(ctx.get("relation", ""))):
		return false
	if theme.has("causes") and not (theme["causes"] as Array).has(str(ctx.get("cause", ""))):
		return false
	if theme.has("ages"):
		var ages: Array = theme["ages"]
		var age := float(ctx.get("age", -1.0))
		if age < float(ages[0]) or age > float(ages[1]):
			return false
	var state: Dictionary = ctx.get("state", {})
	for need in theme.get("needs", []):
		if not bool(state.get(str(need), false)):
			return false
	return true


static func weight(theme: Dictionary) -> float:
	var wt := maxf(0.0, float(theme.get("weight", 1.0)))
	if not (theme.get("needs", []) as Array).is_empty():
		wt *= rule("needs_weight", 3.0)
	return wt


static func eligible(kind: String, era: String, ctx: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in themes(kind):
		if t is Dictionary and theme_fits(t, era, ctx):
			out.append(t)
	return out


## A theme for a new prayer: the town's era and "all", weighted (themes whose
## `needs` hold weigh more), never the person's last theme and not one of the
## town's last few themes of this kind (relaxed when nothing else is left).
## Does not record anything (see remember_theme). {} when the kind has none.
static func pick_theme(w: World, town: Town, kind: String, person: Person, rng: RandomNumberGenerator,
		ctx: Dictionary = {}) -> Dictionary:
	var c := ctx
	if person != null and not c.has("state"):
		c = ctx.duplicate()
		c["state"] = person_state(w, person)
		c["age"] = SimPeople.age_years(w, person)
	var pool := eligible(kind, SimProgress.era(town.tier), c)
	if pool.is_empty():
		return {}
	var last := last_theme(town, person.id if person != null else 0)
	var recent := recent_themes(town, kind)
	var fresh: Array[Dictionary] = []
	for t in pool:
		if str(t["id"]) != last and not recent.has(str(t["id"])):
			fresh.append(t)
	if fresh.is_empty():
		for t in pool:
			if str(t["id"]) != last:
				fresh.append(t)
	if fresh.is_empty():
		fresh = pool
	return _weighted(fresh, rng)


static func _weighted(list: Array[Dictionary], rng: RandomNumberGenerator) -> Dictionary:
	var total := 0.0
	for t in list:
		total += weight(t)
	var x := rng.randf() * total
	for t in list:
		x -= weight(t)
		if x < 0.0:
			return t
	return list[list.size() - 1]


static func last_theme(town: Town, person_id: int) -> String:
	var last: Dictionary = town.econ.get("prayer_last", {})
	return str(last.get(str(person_id), ""))


static func recent_themes(town: Town, kind: String) -> Array:
	var by_kind: Dictionary = town.econ.get("prayer_themes", {})
	return by_kind.get(kind, [])


## Books the theme: the town's last few of this kind and the person's last
## (bounded: the lowest person ids drop out first).
static func remember_theme(town: Town, kind: String, person_id: int, theme_id: String) -> void:
	var by_kind: Dictionary = town.econ.get("prayer_themes", {})
	var list: Array = (by_kind.get(kind, []) as Array).duplicate()
	list.append(theme_id)
	while list.size() > int(rule("town_history", 3.0)):
		list.pop_front()
	by_kind[kind] = list
	town.econ["prayer_themes"] = by_kind
	var last: Dictionary = town.econ.get("prayer_last", {})
	last[str(person_id)] = theme_id
	var cap := int(rule("person_cap", 200.0))
	while last.size() > cap:
		var low := ""
		for k in last:
			if low.is_empty() or str(k).to_int() < low.to_int():
				low = str(k)
		last.erase(low)
	town.econ["prayer_last"] = last


# --- Tone and twist ----------------------------------------------------------------

## A tone of the theme: `dark` only with chance `dark_share` (and never for
## heal, hunger or grief), `silly` never for those either, `dramatic` never
## when grieving a child; otherwise one of the theme's tones at random.
static func pick_tone(kind: String, theme: Dictionary, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> String:
	var tones: Array[String] = []
	for t in theme.get("tones", ["plain"]):
		var s := str(t)
		if not TONES.has(s) or (SOLEMN.has(kind) and (s == "silly" or s == "dark")):
			continue
		if s == "dramatic" and kind == "grief" and str(ctx.get("relation", "")) == "child":
			continue
		tones.append(s)
	var dark_roll := rng.randf()
	if tones.has("dark"):
		if dark_roll < rule("dark_share", 0.07):
			return "dark"
		tones.erase("dark")
	if tones.is_empty():
		return "plain"
	return tones[rng.randi_range(0, tones.size() - 1)]


## The text of a twist fitting the era and tone, not one of the town's last few.
static func pick_twist(town: Town, era: String, tone: String, rng: RandomNumberGenerator) -> String:
	var recent: Array = town.econ.get("prayer_twists", [])
	var fits: Array[Dictionary] = []
	var fresh: Array[Dictionary] = []
	for t in data().get("twists", []):
		var d: Dictionary = t
		if not fits_era(d, era) or not _fits_tone(d, tone):
			continue
		fits.append(d)
		if not recent.has(str(d["id"])):
			fresh.append(d)
	var pool: Array[Dictionary] = fresh if not fresh.is_empty() else fits
	if pool.is_empty():
		return ""
	var tw: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
	var list: Array = recent.duplicate()
	list.append(str(tw["id"]))
	while list.size() > int(rule("twist_history", 6.0)):
		list.pop_front()
	town.econ["prayer_twists"] = list
	return str(tw["text"])


# --- Voicing a prayer ----------------------------------------------------------------

## Picks theme, tone, twist and maybe a town note for a new prayer and writes
## `theme`, `tone`, `topic`, `twist` (and `town` when a note was taken) into
## `d`. Returns the filled open line ("" when nothing fits: the caller keeps
## its template text). Stream: the world's "petitions".
static func voice(w: World, town: Town, kind: String, person_id: int, d: Dictionary) -> String:
	var r := w.rng.stream("petitions")
	var p: Person = w.people.get(person_id)
	var ctx := context(w, town, kind, p, d)
	var theme := pick_theme(w, town, kind, p, r, ctx)
	if theme.is_empty():
		return ""
	var tone := pick_tone(kind, theme, r, ctx)
	d["theme"] = str(theme["id"])
	d["tone"] = tone
	d["topic"] = str(theme.get("topic", ""))
	d["twist"] = pick_twist(town, SimProgress.era(town.tier), tone, r)
	remember_theme(town, kind, person_id, str(theme["id"]))
	var slots: Dictionary = ctx["slots"]
	var line := theme_line(kind, theme, tone, slots, ctx, r)
	var note := pick_note(w, town, r)
	if note.is_empty():
		return line
	d["town"] = str(note["text"])
	var note_slots: Dictionary = note.get("slots", {})
	slots.merge(note_slots, true)
	# Grief keeps its own words: the note reaches the AI, not the template.
	if r.randf() < rule("note_line_chance", 0.5) and kind != "grief":
		var aside := choose_line(note.get("lines", []), slots, r)
		if not aside.is_empty():
			return aside if line.is_empty() else line + " " + aside
	return line


## An open line of the theme for the tone (its `tone_lines` first, then its
## `lines`). Heal for someone else needs a line with {other}; heal for
## oneself a line without it.
static func theme_line(kind: String, theme: Dictionary, tone: String, slots: Dictionary, ctx: Dictionary,
		r: RandomNumberGenerator) -> String:
	var other := 0
	if kind == "heal":
		other = -1 if str(ctx.get("relation", "self")) == "self" else 1
	var by_tone: Dictionary = theme.get("tone_lines", {})
	var line := choose_line(by_tone.get(tone, []), slots, r, other)
	if line.is_empty():
		line = choose_line(theme.get("lines", []), slots, r, other)
	return line


## One of `lines` with every slot filled (seeded); "" when none fits.
## `other`: 1 the line must use {other}, -1 it must not, 0 either.
static func choose_line(lines: Array, slots: Dictionary, r: RandomNumberGenerator, other: int = 0) -> String:
	var ok: Array[String] = []
	for l in lines:
		var s := str(l)
		if (other == 1 and not s.contains("{other}")) or (other == -1 and s.contains("{other}")):
			continue
		var filled := fill(s, slots)
		if not filled.is_empty():
			ok.append(filled)
	if ok.is_empty():
		return ""
	return ok[r.randi_range(0, ok.size() - 1)]


## `line` with its slots filled; "" when a slot has no value.
static func fill(line: String, slots: Dictionary) -> String:
	var out := line
	for s in SLOTS:
		var token := "{" + s + "}"
		if not out.contains(token):
			continue
		var v := str(slots.get(s, ""))
		if v.is_empty():
			return ""
		out = out.replace(token, v)
	return "" if out.contains("{") else out


## Slot values and the facts themes filter on: {slots, state, age,
## relation (heal: to the sick one; grief: to the one lost), cause (grief)}.
## {age} is the petitioner's age, for grief the age the lost one died at;
## {job} their trade, for work the workplace they ask for.
static func context(w: World, town: Town, kind: String, p: Person, d: Dictionary) -> Dictionary:
	var slots := {"place": town.name}
	var ctx := {"slots": slots}
	if p == null:
		return ctx
	slots["name"] = p.first_name
	slots["family"] = p.family_name
	slots["age"] = str(int(SimPeople.age_years(w, p)))
	if not p.profession.is_empty():
		slots["job"] = p.profession
	ctx["age"] = SimPeople.age_years(w, p)
	ctx["state"] = person_state(w, p)
	var kid := youngest_child(w, p)
	if kid != null:
		slots["child"] = kid.first_name
	var other := _other_name(w, kind, p, d)
	if not other.is_empty():
		slots["other"] = other
	if kind == "heal":
		var sick: Person = w.people.get(int(d.get("target", p.id)))
		ctx["relation"] = relation(p, sick) if sick != null else "self"
	if kind == "work":
		var s: Structure = w.structures.get(int(d.get("workplace", 0)))
		if s != null:
			slots["job"] = str(SimCatalog.building(s.type).get("name", s.type)).to_lower()
	var lost: Person = w.people.get(int(d.get("lost", 0)))
	if lost != null:
		slots["lost"] = lost.first_name
		var at := lost.death_tick if lost.death_tick >= 0 else w.tick
		slots["age"] = str(int(float(at - lost.birth_tick) / float(World.TICKS_PER_DAY * World.DAYS_PER_YEAR)))
		ctx["relation"] = relation(p, lost)
		ctx["cause"] = lost.death_cause
	return ctx


static func _other_name(w: World, kind: String, p: Person, d: Dictionary) -> String:
	match kind:
		"feud":
			var hh: Household = w.households.get(int(d.get("other_household", 0)))
			return hh.name if hh != null else ""
		"marriage":
			var q: Person = w.people.get(int(d.get("target", 0)))
			return q.first_name if q != null and q != p else ""
		"heal":
			var q: Person = w.people.get(int(d.get("target", 0)))
			return q.first_name if q != null and q != p else ""
	var o: Person = w.people.get(int(d.get("other", 0)))
	return o.first_name if o != null and o != p else ""


## How `q` stands to `p`: self, partner, child, parent, sibling or other.
static func relation(p: Person, q: Person) -> String:
	if p == q or p.id == q.id:
		return "self"
	if p.partner_id == q.id or q.partner_id == p.id:
		return "partner"
	if q.parent_ids.has(p.id):
		return "child"
	if p.parent_ids.has(q.id):
		return "parent"
	for par in p.parent_ids:
		if q.parent_ids.has(par):
			return "sibling"
	return "other"


## Living children of `p` in their town (ascending id).
static func children(w: World, p: Person) -> Array[Person]:
	var out: Array[Person] = []
	for qid in SimTowns.residents(w, p.town_id):
		var q: Person = w.people[qid]
		if q.parent_ids.has(p.id):
			out.append(q)
	return out


static func youngest_child(w: World, p: Person) -> Person:
	var best: Person = null
	for q in children(w, p):
		if best == null or q.birth_tick > best.birth_tick:
			best = q
	return best


# --- The person's own troubles ------------------------------------------------------

## What weighs on `p` right now, from real state (§4a "Everything that
## bothers people"): {state id: bool} for every id in STATES.
static func person_state(w: World, p: Person) -> Dictionary:
	var days := int(rule("state_recent_days", 6.0))
	var since := w.tick - days * World.TICKS_PER_DAY
	var hh: Household = w.households.get(p.household_id)
	var town: Town = w.towns.get(p.town_id)
	var market := town != null and SimEconomy.market_on(w, town)
	var kids := children(w, p)
	var s := {}
	s["heartbreak"] = recent_memory(w, p, ["My courtship with"], days) or _gave_up(p, "marry", since)
	s["gave_up_dream"] = _gave_up(p, "", since)
	s["empty_nest"] = _empty_nest(p, kids)
	s["widowed"] = _widowed(w, p)
	s["old"] = p.stage == Person.Stage.ELDER
	s["broke"] = market and hh != null and hh.purse <= int(rule("broke_purse", 0.0))
	s["feud"] = hh != null and not SimSocial.feuds_of(w, hh.id).is_empty()
	s["sick"] = float(p.needs.get("health", 100.0)) < rule("sick_health", 50.0)
	s["lonely"] = float(p.needs.get("social", 60.0)) < rule("lonely_social", 30.0) and not _has_friend(p)
	s["bored"] = float(p.needs.get("fun", 60.0)) < rule("bored_fun", 25.0)
	s["homeless"] = hh != null and hh.home_id == 0
	s["moved_recently"] = recent_memory(w, p, ["I moved to", "We arrived in", "I moved out of", "We moved into"], days)
	var baby := false
	for q in kids:
		baby = baby or q.birth_tick >= since
	s["new_baby"] = baby
	s["newlywed"] = recent_memory(w, p, ["I married"], days)
	s["envious"] = market and hh != null and _richer_neighbour(w, hh)
	return s


## True when one of p's memories of the last `days` days begins with a prefix
## (memories read "Day 12: text", newest last).
static func recent_memory(w: World, p: Person, prefixes: Array, days: int) -> bool:
	var first_day := w.day() + 1 - days
	for i in range(p.memories.size() - 1, -1, -1):
		var m := p.memories[i]
		var cut := m.find(": ")
		if not m.begins_with("Day ") or cut < 0:
			continue
		if int(m.substr(4, cut - 4)) < first_day:
			return false
		var text := m.substr(cut + 2)
		for pre in prefixes:
			if text.begins_with(str(pre)):
				return true
	return false


## A dream (`id`, any when "") given up since `since`.
static func _gave_up(p: Person, id: String, since: int) -> bool:
	for e in p.goal_history:
		if str(e.get("state", "")) == "given_up" and int(e.get("tick", -1)) >= since and (id.is_empty() or str(e.get("id", "")) == id):
			return true
	return false


static func _empty_nest(p: Person, kids: Array[Person]) -> bool:
	if p.stage < Person.Stage.ADULT or kids.is_empty():
		return false
	for q in kids:
		if q.household_id == p.household_id:
			return false
	return true


## A partner who died and was not replaced.
static func _widowed(w: World, p: Person) -> bool:
	if p.partner_id != 0 or p.stage < Person.Stage.ADULT:
		return false
	for pid in w.person_ids():
		var q: Person = w.people[pid]
		if not q.alive and q.partner_id == p.id:
			return true
	return false


static func _has_friend(p: Person) -> bool:
	for oid in p.relations:
		if SimSocial.is_friend(p, int(oid)):
			return true
	return false


## Another household of the town with far more coins.
static func _richer_neighbour(w: World, hh: Household) -> bool:
	var need := maxi(hh.purse * int(rule("envy_ratio", 4.0)), hh.purse + int(rule("envy_gap", 60.0)))
	for other in SimEconomy.households_of(w, hh.town_id):
		if other.id != hh.id and other.purse >= need:
			return true
	return false


# --- The town in the prayer ----------------------------------------------------------

## Observations about the town from real state (§4a "The town in the
## prayer"): [{id, text, severe, lines, slots}] for every `town_notes` entry
## of prayers.json whose rule holds, in file order.
static func town_notes(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if town.population <= 0:
		return out
	var era := SimProgress.era(town.tier)
	var facts := town_facts(w, town)
	for n in data().get("town_notes", []):
		var note: Dictionary = n
		if not fits_era(note, era):
			continue
		var hit := SimPrayerRules.check(note.get("when", {}), facts, town)
		if not bool(hit.get("ok", false)):
			continue
		var slots: Dictionary = hit.get("slots", {})
		var text := fill(str(note.get("text", "")), slots)
		if text.is_empty():
			continue
		out.append({"id": str(note["id"]), "text": text, "severe": bool(note.get("severe", false)),
			"lines": note.get("lines", []), "slots": slots})
	return out


## Maybe one note for a new prayer: chance `town_note_chance`, or
## `town_note_chance_severe` when a severe note holds (then a severe one).
static func pick_note(w: World, town: Town, r: RandomNumberGenerator) -> Dictionary:
	var roll := r.randf()
	var notes := town_notes(w, town)
	if notes.is_empty():
		return {}
	var severe: Array[Dictionary] = []
	for n in notes:
		if bool(n["severe"]):
			severe.append(n)
	var chance := rule("town_note_chance_severe", 0.7) if not severe.is_empty() else rule("town_note_chance", 0.35)
	if roll >= chance:
		return {}
	var pool: Array[Dictionary] = severe if not severe.is_empty() else notes
	return pool[r.randi_range(0, pool.size() - 1)]


## The numbers the note rules read, gathered in one pass each.
static func town_facts(w: World, town: Town) -> Dictionary:
	var f := {"tick": w.tick, "food_days": town.food_days, "treasury": town.treasury, "population": town.population,
		"tier": town.tier}
	var adults := 0
	var jobless := 0
	var mood := 0.0
	var res := SimTowns.residents(w, town.id)
	for pid in res:
		var p: Person = w.people[pid]
		mood += p.happiness
		if p.stage >= Person.Stage.ADULT and SimTowns.can_work(p):
			adults += 1
			if p.workplace_id == 0 and p.profession != "builder":
				jobless += 1
	f["adults"] = adults
	f["jobless"] = jobless
	f["happiness"] = mood / float(maxi(1, res.size()))
	var homeless := 0
	for hh in SimEconomy.households_of(w, town.id):
		if hh.home_id == 0:
			homeless += 1
	f["homeless"] = homeless
	var idx := SimTowns.index(w, town.id)
	f["shrines"] = (idx["shrines"] as Array).size()
	var short := {}
	for sid in idx["sites"]:
		var s: Structure = w.structures[sid]
		for g in SimCatalog.GOODS:
			var m := SimConstruction.missing(s, g)
			if m > 0:
				short[g] = int(short.get(g, 0)) + m
	for g in short.keys():
		short[g] = int(short[g]) - SimTowns.stock(town, g)
	f["short"] = short
	f["deaths"] = _deaths(w, town)
	f["fire_tick"] = _last_fire(w, town)
	return f


## Deaths in the town during the last `death_days` days.
static func _deaths(w: World, town: Town) -> int:
	var since := w.tick - int(rule("death_days", 3.0)) * World.TICKS_PER_DAY
	var n := 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive and p.town_id == town.id and p.death_tick >= since:
			n += 1
	return n


static func _last_fire(w: World, town: Town) -> int:
	for i in range(w.events.size() - 1, -1, -1):
		var e: Dictionary = w.events[i]
		if str(e["kind"]) == "fire" and int(e["town"]) == town.id:
			return int(e["tick"])
	return -1
