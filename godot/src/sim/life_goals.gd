class_name SimLifeGoals
extends RefCounted
## Life goals (faith_and_goals.md §8): every adult may hold one ambition from
## a whitelist the SIM offers from their situation. The host's AI may choose
## among the offered ids (command choose_life_goal, player 0); otherwise the
## SIM takes the best utility when the offer runs out. Goals nudge behaviour
## lightly where the SIM has hooks (courting, births, taking a job, feuds
## cooling, moving town) and end fulfilled or given up with an event, a
## memory and a mood. Pure and deterministic: chances come from SimRng.hash01.

const IDS: Array[String] = ["marry", "child", "trade", "own_home", "make_peace", "open_shop", "move_town", "town_stage"]
const MERCHANT_TYPES: Array[String] = ["market", "tavern"]


static func gv(key: String, fallback: float = 0.0) -> float:
	return SimEconData.f("ailife.goals." + key, fallback)


static func _t(p: Person, key: String) -> float:
	return float(p.temperament.get(key, 50)) / 100.0


static func has_goal(p: Person) -> bool:
	return not p.life_goal.is_empty() and str(p.life_goal.get("id", "")) != ""


static func goal_id(p: Person) -> String:
	return str(p.life_goal.get("id", "")) if p != null else ""


# --- Whitelist ------------------------------------------------------------------

## The ambitions that fit `p` right now: [{id, target, score, other?}], in IDS order.
static func options(w: World, p: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p == null or not p.alive or p.leaving or p.stage < Person.Stage.ADULT:
		return out
	var town: Town = w.towns.get(p.town_id)
	if town == null:
		return out
	var hh: Household = w.households.get(p.household_id)
	var base: Dictionary = SimEconData.d("ailife.goals.scores")
	# marry
	if SimSocial.can_court(w, p):
		var crush := SimSocial.crush_of(w, p)
		out.append({"id": "marry", "target": crush.id if crush != null else 0,
			"score": float(base.get("marry", 3.0)) + _t(p, "sociable") + (1.0 if crush != null else 0.0)})
	# child
	var partner: Person = w.people.get(p.partner_id)
	if partner != null and partner.alive and partner.household_id == p.household_id and hh != null:
		var mother := p if p.sex == Person.Sex.FEMALE else partner
		var age := SimPeople.age_years(w, mother)
		if age >= SimCatalog.balf("life.fertile_min", 18) and age <= SimCatalog.balf("life.fertile_max", 45) \
				and SimPetitions.children_of(w, mother) < int(SimPetitions.av("max_children", 3.0)):
			out.append({"id": "child", "target": partner.id,
				"score": float(base.get("child", 2.5)) + _t(p, "kind") - 0.3 * float(SimPetitions.children_of(w, mother))})
	# trade (learn a trade / change job)
	if SimTowns.can_work(p) and p.profession != "builder":
		var target := _other_workplace(w, town, p, [])
		if target != 0:
			out.append({"id": "trade", "target": target,
				"score": float(base.get("trade", 1.5)) + _t(p, "diligent") + (1.5 if p.workplace_id == 0 else 0.0)})
	# own_home
	if hh != null:
		var camping := hh.home_id == 0
		var with_parents := false
		for par in p.parent_ids:
			if hh.member_ids.has(par):
				with_parents = true
		if camping or (with_parents and p.partner_id == 0 and SimPeople.age_years(w, p) >= gv("own_home_age", 20.0)):
			out.append({"id": "own_home", "target": 0, "score": float(base.get("own_home", 2.0)) + (1.5 if camping else 0.0)})
	# make_peace
	if hh != null:
		var feuds := SimSocial.feuds_of(w, hh.id)
		if not feuds.is_empty():
			var f: Dictionary = feuds[0]
			for g in feuds:
				if float(g["heat"]) > float(f["heat"]):
					f = g
			var other := int(f["b"]) if int(f["a"]) == hh.id else int(f["a"])
			out.append({"id": "make_peace", "target": int(f["id"]), "other": other,
				"score": float(base.get("make_peace", 2.5)) + _t(p, "kind")})
	# open_shop: only once the market runs (village stage, a finished market
	# with a merchant: SimEconomy.market_on).
	if SimTowns.can_work(p) and p.profession != "merchant" and p.profession != "builder" and SimEconomy.market_on(w, town):
		var shop := _other_workplace(w, town, p, MERCHANT_TYPES)
		if shop != 0:
			out.append({"id": "open_shop", "target": shop,
				"score": float(base.get("open_shop", 1.2)) + _t(p, "curious") + float(p.skills.get("trade", 0.0)) / 50.0})
	# move_town
	if hh != null and SimPetitions.eldest_adult(w, hh) == p:
		var dest := _move_target(w, town, hh)
		if dest != 0:
			out.append({"id": "move_town", "target": dest, "score": float(base.get("move_town", 0.6)) + _t(p, "curious")})
	# town_stage: while a next stage is open (SimGoals.tier_progress).
	if int(SimGoals.tier_progress(w, town)["next"]) >= 0:
		out.append({"id": "town_stage", "target": town.id,
			"score": float(base.get("town_stage", 1.0)) + (0.5 if p.stage == Person.Stage.ELDER else 0.0)})
	return out


## A finished workplace of another kind than p's current one (of `types`
## when given): free slots first, then lowest id; 0 when none.
static func _other_workplace(w: World, town: Town, p: Person, types: Array[String]) -> int:
	var cur: Structure = w.structures.get(p.workplace_id)
	var cur_type := cur.type if cur != null else ""
	var best := 0
	var best_full := true
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == cur_type or (not types.is_empty() and not types.has(s.type)):
			continue
		var full := SimTowns.workers_of(w, sid) >= SimCatalog.job_slots(SimCatalog.building(s.type))
		if best == 0 or (best_full and not full):
			best = int(sid)
			best_full = full
	return best


## Another town the household could move to: connected by road, open to them
## (rivals: same god or trade open), free beds for everyone; best desirability.
static func _move_target(w: World, town: Town, hh: Household) -> int:
	var size := SimTowns.members(w, hh).size()
	var best := 0
	var best_v := -INF
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if t.id == town.id or t.population == 0:
			continue
		if w.mode == "rivals" and t.founder_player != town.founder_player and not bool(t.policies.get("trade_open", true)):
			continue
		if SimEconomy.free_beds(w, t) < size or not SimTrade.connected(w, town, t):
			continue
		var v := SimTrade.desirability(w, t)
		if v > best_v:
			best_v = v
			best = tid
	return best


# --- Choosing ---------------------------------------------------------------------

## Opens a choice for `p` (no-op without options). Returns the offer.
static func offer(w: World, p: Person) -> Dictionary:
	var opts := options(w, p)
	if opts.is_empty():
		return {}
	p.goal_offer = {"options": opts, "until": w.tick + int(gv("offer_hours", 4.0)) * World.TICKS_PER_HOUR}
	return p.goal_offer


## The SIM's utility pick of an offer (highest score; ties: list order).
static func utility_pick(p: Person) -> String:
	var best := ""
	var best_s := -INF
	for o in p.goal_offer.get("options", []):
		if float(o["score"]) > best_s + 0.0001:
			best_s = float(o["score"])
			best = str(o["id"])
	return best


static func _option(p: Person, id: String) -> Dictionary:
	for o in p.goal_offer.get("options", []):
		if str(o["id"]) == id:
			return o
	return {}


## Validation of choose_life_goal {person, goal} (player 0 only).
static func validate_choice(w: World, player: int, c: Dictionary) -> Dictionary:
	if player != 0:
		return SimCommands.fail("system_only")
	var p: Person = w.people.get(int(c.get("person", 0)))
	if p == null or not p.alive:
		return SimCommands.fail("no_person")
	if p.goal_offer.is_empty():
		return SimCommands.fail("no_offer")
	if _option(p, str(c.get("goal", ""))).is_empty():
		return SimCommands.fail("not_offered")
	return SimCommands.result(true)


## Takes offered goal `id` for `p` (by "sim" or "ai").
static func choose(w: World, p: Person, id: String, by: String) -> bool:
	var o := _option(p, id)
	p.goal_offer = {}
	if o.is_empty():
		return false
	var g := {"id": id, "target": int(o.get("target", 0)), "since": w.tick,
		"until": w.tick + int(gv("days", 8.0)) * World.TICKS_PER_DAY, "by": by, "base": 0}
	if o.has("other"):
		g["other"] = int(o["other"])
	match id:
		"trade", "open_shop":
			var cur: Structure = w.structures.get(p.workplace_id)
			g["from"] = cur.type if cur != null else ""
		"move_town":
			g["base"] = p.town_id
		"town_stage":
			var town: Town = w.towns.get(p.town_id)
			g["base"] = town.tier if town != null else 0
	p.life_goal = g
	SimEcon.remember(w, p, "I dream of %s" % dream(w, p))
	SimEcon.event(w, "goal_set", p.town_id, "%s dreams of %s" % [SimEvents.full_name(p), dream(w, p)], [p.id], [p.household_id],
		{"goal": id, "by": by})
	return true


# --- Hourly -----------------------------------------------------------------------

static func hourly(w: World, town: Town, hour: int) -> void:
	var res := SimTowns.residents(w, town.id)
	for pid in res:
		var p: Person = w.people[pid]
		if not p.goal_offer.is_empty() and w.tick >= int(p.goal_offer.get("until", 0)):
			var pick := utility_pick(p)
			if pick == "":
				p.goal_offer = {}
			else:
				choose(w, p, pick, "sim")
		if has_goal(p):
			_resolve(w, p, hour)
	if hour == int(gv("offer_hour", 8.0)):
		_nudges(w, town)
		_offers(w, town)


static func _offers(w: World, town: Town) -> void:
	var res := SimTowns.residents(w, town.id)
	if res.is_empty():
		return
	var cool := int(gv("cooldown_days", 2.0)) * World.TICKS_PER_DAY
	var left := int(gv("offers_per_day", 3.0))
	var start := SimRng.hash_ints(w.day(), town.id) % res.size()
	for k in res.size():
		if left <= 0:
			break
		var p: Person = w.people[res[(start + k) % res.size()]]
		if p.stage < Person.Stage.ADULT or p.leaving or has_goal(p) or not p.goal_offer.is_empty():
			continue
		if not p.goal_history.is_empty() and w.tick - int(p.goal_history[-1].get("tick", -cool)) < cool:
			continue
		if not offer(w, p).is_empty():
			left -= 1


## Daily (at the offer hour) light nudges: take the wanted job, move town,
## cool the feud they want to end.
static func _nudges(w: World, town: Town) -> void:
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people.get(pid)
		if p == null or not p.alive or p.town_id != town.id or not has_goal(p):
			continue
		var g := p.life_goal
		match str(g["id"]):
			"trade", "open_shop":
				var sid := int(g.get("target", 0))
				var s: Structure = w.structures.get(sid)
				if s == null or s.state != Structure.State.DONE or sid == p.workplace_id or not SimTowns.can_work(p):
					continue
				if SimTowns.workers_of(w, sid) >= SimCatalog.job_slots(SimCatalog.building(s.type)):
					continue
				if p.workplace_id != 0 and SimTowns.workers_of(w, p.workplace_id) <= 1:
					continue   # never leave a workplace empty for a dream
				if SimRng.hash01(p.id, w.day(), 31) < gv("switch_chance", 0.35):
					SimTowns.take_job(w, p, sid)
			"make_peace":
				for f in w.feuds:
					if int(f["id"]) == int(g.get("target", 0)):
						f["heat"] = float(f["heat"]) - gv("peace_cooling", 3.0)
			"move_town":
				var hh: Household = w.households.get(p.household_id)
				var to: Town = w.towns.get(int(g.get("target", 0)))
				if hh == null or to == null or SimPetitions.eldest_adult(w, hh) != p:
					continue
				if SimEconomy.free_beds(w, to) < SimTowns.members(w, hh).size() or not SimTrade.connected(w, town, to):
					continue
				if SimRng.hash01(p.id, w.day(), 37) < gv("move_chance", 0.25):
					_move(w, town, to, hh)


static func _move(w: World, from: Town, to: Town, hh: Household) -> void:
	var ids: Array = []
	for pid in hh.member_ids:
		ids.append(pid)
	SimTrade.relocate(w, hh, to)
	from.stats["moved_out"] = int(from.stats.get("moved_out", 0)) + ids.size()
	to.stats["moved_in"] = int(to.stats.get("moved_in", 0)) + ids.size()
	SimTowns.hourly(w, from)
	SimTowns.hourly(w, to)
	SimEcon.event(w, "moved_town", to.id, "The %s family moved from %s to %s" % [hh.name, from.name, to.name], ids, [hh.id],
		{"from": from.id, "to": to.id, "reason": "dream"})


# --- Resolution ---------------------------------------------------------------------

## "fulfilled", "impossible" or "" (still open) for p's goal.
static func state(w: World, p: Person) -> String:
	var g := p.life_goal
	var hh: Household = w.households.get(p.household_id)
	match str(g.get("id", "")):
		"marry":
			if p.partner_id != 0:
				return "fulfilled"
			return "" if SimSocial.can_court(w, p) else "impossible"
		"child":
			for qid in SimTowns.residents(w, p.town_id):
				var q: Person = w.people[qid]
				if q.parent_ids.has(p.id) and q.birth_tick >= int(g.get("since", 0)):
					return "fulfilled"
			var partner: Person = w.people.get(p.partner_id)
			return "" if partner != null and partner.alive else "impossible"
		"trade":
			if p.workplace_id != 0:
				var s: Structure = w.structures.get(p.workplace_id)
				if s != null and s.type != str(g.get("from", "")):
					return "fulfilled"
			return "" if SimTowns.can_work(p) else "impossible"
		"open_shop":
			if p.profession == "merchant":
				return "fulfilled"
			var s: Structure = w.structures.get(int(g.get("target", 0)))
			return "" if s != null and SimTowns.can_work(p) else "impossible"
		"own_home":
			if hh == null:
				return "impossible"
			if hh.home_id != 0:
				for par in p.parent_ids:
					if hh.member_ids.has(par):
						return ""
				return "fulfilled"
			return ""
		"make_peace":
			for f in w.feuds:
				if int(f["id"]) == int(g.get("target", 0)):
					return ""
			return "fulfilled" if hh != null and w.households.has(int(g.get("other", 0))) else "impossible"
		"move_town":
			if p.town_id != int(g.get("base", 0)):
				return "fulfilled"
			var to: Town = w.towns.get(int(g.get("target", 0)))
			return "" if to != null and to.population > 0 else "impossible"
		"town_stage":
			var town: Town = w.towns.get(p.town_id)
			if town == null:
				return "impossible"
			return "fulfilled" if town.tier > int(g.get("base", 0)) else ""
	return "impossible"


## A fulfilled dream is announced in the person's own hour slot (every
## RESOLVE_EVERY hours, offset by id), so a wedding or birth that fulfils
## several dreams doesn't pile its cards into one moment (pacing).
const RESOLVE_EVERY := 3


static func resolves_at(p: Person, hour: int) -> bool:
	return (hour + p.id) % RESOLVE_EVERY == 0


static func _resolve(w: World, p: Person, hour: int) -> void:
	var st := state(w, p)
	if st == "fulfilled":
		if resolves_at(p, hour):
			fulfil(w, p)
	elif st == "impossible" or w.tick >= int(p.life_goal.get("until", 0)) or p.leaving:
		give_up(w, p)


static func _close(w: World, p: Person, how: String) -> void:
	p.goal_history.append({"id": goal_id(p), "state": how, "tick": w.tick})
	var keep := int(gv("history", 6.0))
	if p.goal_history.size() > keep:
		p.goal_history = p.goal_history.slice(p.goal_history.size() - keep)
	p.life_goal = {}


## Fulfils p's dream. A partner who dreamed the same (marry, child) and is
## fulfilled by the same happening shares the one event.
static func fulfil(w: World, p: Person) -> void:
	var what := done_text(w, p)
	var id := goal_id(p)
	var q: Person = w.people.get(p.partner_id)
	var shared := q != null and q.alive and id in ["marry", "child"] and goal_id(q) == id and state(w, q) == "fulfilled"
	var people: Array[int] = [p.id]
	var households: Array[int] = [p.household_id]
	var text := "%s's dream came true: %s" % [SimEvents.full_name(p), what]
	if shared:
		people.append(q.id)
		if not households.has(q.household_id):
			households.append(q.household_id)
		text += ". %s dreamed it too." % q.first_name
	for x: Person in ([p, q] if shared else [p]):
		SimEcon.remember(w, x, "My dream came true: %s" % done_text(w, x))
		SimEcon.add_mood(w, x, "A dream come true", gv("fulfilled_mood", 12.0), int(gv("fulfilled_hours", 48.0)))
		var god := SimFaith.congregation(w, x)
		if god != 0:
			SimFaith.change(x, "devotion", god, gv("fulfilled_devotion", 3.0))
	SimEcon.event(w, "goal_fulfilled", p.town_id, text, people, households, {"goal": id})
	_close(w, p, "fulfilled")
	if shared:
		_close(w, q, "fulfilled")


static func give_up(w: World, p: Person) -> void:
	var what := dream(w, p)
	if p.alive:
		SimEcon.remember(w, p, "I gave up on %s" % what)
		SimEcon.add_mood(w, p, "Gave up a dream", gv("given_up_mood", -5.0), int(gv("given_up_hours", 24.0)))
		SimEcon.event(w, "goal_given_up", p.town_id, "%s gave up on %s" % [SimEvents.full_name(p), what], [p.id],
			[p.household_id], {"goal": goal_id(p)})
	_close(w, p, "given_up")


# --- Nudges used by other systems ----------------------------------------------------

## Extra affection per contact hour for a single who wants to marry.
static func court_bonus(p: Person) -> float:
	return gv("court_bonus", 0.6) if goal_id(p) == "marry" else 0.0


## Birth chance factor for a couple wishing for a child.
static func birth_factor(mother: Person, father: Person) -> float:
	return gv("birth_factor", 1.3) if goal_id(mother) == "child" or goal_id(father) == "child" else 1.0


# --- Text (UI, AI prompts, fallbacks) --------------------------------------------------

static func _name_of_structure(w: World, sid: int) -> String:
	var s: Structure = w.structures.get(sid)
	return str(SimCatalog.building(s.type).get("name", s.type)).to_lower() if s != null else "workshop"


static func _household_name(w: World, hid: int) -> String:
	var hh: Household = w.households.get(hid)
	return hh.name if hh != null else "neighbours"


static func _next_stage(w: World, town_id: int) -> String:
	var town: Town = w.towns.get(town_id)
	if town == null:
		return "something greater"
	return SimProgress.stage_name(mini(int(town.tier) + 1, SimProgress.stage_count() - 1)).to_lower()


## The first stage requirement the town still misses ("Founders' Totem",
## "12 people"), "" when none or no next stage.
static func _stage_missing(w: World, town_id: int) -> String:
	var town: Town = w.towns.get(town_id)
	if town == null:
		return ""
	for r: Dictionary in SimGoals.tier_progress(w, town)["requirements"]:
		if not bool(r.get("ok", false)):
			return str(r.get("text", ""))
	return ""


## The dream as a gerund phrase ("marrying", "working at the bakery").
static func dream(w: World, p: Person) -> String:
	return dream_of(w, p.life_goal)


static func dream_of(w: World, g: Dictionary) -> String:
	var target := int(g.get("target", 0))
	match str(g.get("id", "")):
		"marry":
			var q: Person = w.people.get(target)
			return "marrying %s" % q.first_name if q != null and q.alive else "marrying"
		"child":
			return "having a child"
		"trade":
			return "working at the %s" % _name_of_structure(w, target)
		"own_home":
			return "a home of my own"
		"make_peace":
			return "making peace with the %s family" % _household_name(w, int(g.get("other", 0)))
		"open_shop":
			return "keeping a stall at the %s" % _name_of_structure(w, target)
		"move_town":
			var t: Town = w.towns.get(target)
			return "a new life in %s" % (t.name if t != null else "another town")
		"town_stage":
			return "seeing %s become a %s" % [_town_name(w, target), _next_stage(w, target)]
	return "something better"


static func _town_name(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	return t.name if t != null else "our town"


## What came true ("married Ben", "a child was born").
static func done_text(w: World, p: Person) -> String:
	var g := p.life_goal
	match str(g.get("id", "")):
		"marry":
			var q: Person = w.people.get(p.partner_id)
			return "married %s" % q.first_name if q != null else "married at last"
		"child":
			return "a child was born"
		"trade", "open_shop":
			return "working at the %s" % _name_of_structure(w, p.workplace_id)
		"own_home":
			return "a home of my own"
		"make_peace":
			return "peace with the %s family" % _household_name(w, int(g.get("other", 0)))
		"move_town":
			return "a new life in %s" % _town_name(w, p.town_id)
		"town_stage":
			var t: Town = w.towns.get(p.town_id)
			return "%s became a %s" % [_town_name(w, p.town_id), SimProgress.stage_name(t.tier if t != null else 0).to_lower()]
	return "a dream came true"


## Short register text ("To marry Ben", "A home of their own").
static func short_text(w: World, g: Dictionary) -> String:
	var target := int(g.get("target", 0))
	match str(g.get("id", "")):
		"marry":
			var q: Person = w.people.get(target)
			return "To marry %s" % q.first_name if q != null and q.alive else "To marry"
		"child":
			return "A child"
		"trade":
			return "Work at the %s" % _name_of_structure(w, target)
		"own_home":
			return "A home of their own"
		"make_peace":
			return "Peace with the %s" % _household_name(w, int(g.get("other", 0)))
		"open_shop":
			return "A stall at the %s" % _name_of_structure(w, target)
		"move_town":
			return "Move to %s" % _town_name(w, target)
		"town_stage":
			return "See %s grow" % _town_name(w, target)
	return ""


## A one-line hint on how it is going (inspector).
static func hint(w: World, p: Person) -> String:
	var g := p.life_goal
	var target := int(g.get("target", 0))
	match str(g.get("id", "")):
		"marry":
			var crush := SimSocial.crush_of(w, p)
			if crush != null:
				return "Sweet on %s" % crush.first_name
			return "Looking for someone to court"
		"child":
			return p.status_note if p.status_note != "" else "Hoping every day"
		"trade", "open_shop":
			var s: Structure = w.structures.get(target)
			if s == null:
				return ""
			var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
			var used := SimTowns.workers_of(w, target)
			return ("A job is free at the %s" if used < slots else "The %s has no free job yet") % _name_of_structure(w, target)
		"own_home":
			return "Waiting for a free home"
		"make_peace":
			for f in w.feuds:
				if int(f["id"]) == target:
					return "The feud still burns (heat %d)" % int(round(float(f["heat"])))
			return ""
		"move_town":
			return "Hoping to move to %s" % _town_name(w, target)
		"town_stage":
			var missing := _stage_missing(w, target)
			if missing != "":
				return "%s needs %s to become a %s" % [_town_name(w, target), missing.to_lower(), _next_stage(w, target)]
			return "Waiting for %s to become a %s" % [_town_name(w, target), _next_stage(w, target)]
	return ""


## The last ended goal as text ("Dream came true: ..." / "Gave up: ..."), "" if none.
static func last_outcome(w: World, p: Person) -> String:
	if p.goal_history.is_empty():
		return ""
	var h: Dictionary = p.goal_history[-1]
	var day := int(h.get("tick", 0)) / World.TICKS_PER_DAY + 1
	var what := short_text(w, {"id": h.get("id", "")})
	return "Day %d: %s · %s" % [day, what, "came true" if str(h.get("state", "")) == "fulfilled" else "gave up"]
