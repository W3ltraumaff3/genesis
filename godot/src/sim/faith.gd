class_name SimFaith
extends RefCounted
## Devotion, faith pools per god, witnesses and petitions
## (faith_and_goals.md §1, §2, §4).

const GRANT_KINDS := {"heal": "power_heal", "hunger": "power_provide", "harvest": "power_bless_field",
	"marriage": "power_inspire", "inspire": "power_inspire"}
const DEED_KINDS: Array[String] = ["home", "bigger_home", "water"]
const HUNGER_FOOD := 6


static func fv(key: String, fallback: float = 0.0) -> float:
	return SimEconData.f("powers.faith." + key, fallback)


## Player ids of the gods in this world (ascending). Without players the
## town founders (0 on a fresh dedicated co-op server).
static func gods(w: World) -> Array[int]:
	var out: Array[int] = []
	for pl in w.players:
		var id := int(pl.get("id", 0))
		if not out.has(id):
			out.append(id)
	if out.is_empty():
		for tid in World.sorted_ids(w.towns):
			var f := (w.towns[tid] as Town).founder_player
			if not out.has(f):
				out.append(f)
	out.sort()
	return out


static func pool(w: World, player: int) -> float:
	return float(w.faith_pools.get(player, 0.0))


static func add_pool(w: World, player: int, amount: float) -> void:
	w.faith_pools[player] = maxf(0.0, pool(w, player) + amount)


## Prayer income of a god over the last 24 hours (World.faith_income, synced):
## only faith that people's prayers raised, after the crowd, reservoir and
## difficulty factors. Goal and tier rewards, refunds and anything put
## straight into a town's prayer buffer are not income. This is the value
## the HUD shows as "Faith +N/day".
static func prayer_income_per_day(w: World, god: int) -> float:
	return float(w.faith_income.get(god, 0.0))


## Same as prayer_income_per_day (older name).
static func income_per_day(w: World, player: int) -> float:
	return prayer_income_per_day(w, player)


## A goal or tier reward: paid in full into the pool, booked in
## World.econ.faith_rewards[god] (cumulative), never counted as income.
static func add_reward(w: World, god: int, amount: float) -> void:
	add_pool(w, god, amount)
	var r: Dictionary = w.econ.get("faith_rewards", {})
	r[god] = float(r.get(god, 0.0)) + amount
	w.econ["faith_rewards"] = r


# --- The reservoir: a soft cap on each pool (faith_and_goals.md §1b) ----------

static func rv(key: String, fallback: float = 0.0) -> float:
	return SimEconData.f("powers.reservoir." + key, fallback)


## Soft cap of a god's pool (recomputed hourly; base value before the first hour).
static func cap(w: World, player: int) -> float:
	return float(w.faith_caps.get(player, rv("base", 100.0)))


## Devotees (people with devotion >= devotee_devotion count fully, less
## devout ones in part) and holy buildings set each god's cap:
## base + per_devotee x devotees + per_holy x holy weight.
static func compute_caps(w: World) -> Dictionary:
	var all_gods := gods(w)
	var full := maxf(1.0, rv("devotee_devotion", 50.0))
	var devotees := {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive:
			continue
		for g in p.devotion:
			devotees[g] = float(devotees.get(g, 0.0)) + clampf(float(p.devotion[g]) / full, 0.0, 1.0)
	var holy_w: Dictionary = SimEconData.d("powers.reservoir.holy")
	var holy := {}
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		var weight := 0.0
		for sid in SimTowns.index(w, tid)["all"]:
			var s: Structure = w.structures[sid]
			if s.state != Structure.State.DONE:
				continue
			if s.type == "shrine" or s.type == "chapel":
				weight += float(holy_w.get(s.type, 1.0)) + (float(holy_w.get("consecrated", 2.0)) if s.consecrated else 0.0)
			elif s.consecrated:
				weight += float(holy_w.get("holy_site", 4.0))
		if weight <= 0.0:
			continue
		# A town's holy places serve its founder; shared (co-op, solo) towns serve every god.
		for g in all_gods:
			if w.mode != "rivals" or town.founder_player == g or town.co_gods.has(g):
				holy[g] = float(holy.get(g, 0.0)) + weight
	var out := {}
	for g in all_gods:
		out[g] = rv("base", 100.0) + rv("per_devotee", 4.0) * float(devotees.get(g, 0.0)) + rv("per_holy", 40.0) * float(holy.get(g, 0.0))
	return out


## Share of new faith that still reaches a pool at this fill level: full
## below 60 % of the cap, falling to 25 % at the cap, 10 % above it.
static func income_factor(w: World, player: int) -> float:
	var c := maxf(1.0, cap(w, player))
	var fill := pool(w, player) / c
	var lo := rv("full_income_below", 0.6)
	if fill <= lo:
		return 1.0
	if fill >= 1.0:
		return rv("income_over_cap", 0.1)
	var at_cap := rv("income_at_cap", 0.25)
	return lerpf(1.0, at_cap, (fill - lo) / maxf(0.001, 1.0 - lo))


## A town's prayers yield less per head as it grows past `crowd_full`
## people: income grows with the square root of the population beyond it.
static func crowd_factor(population: int) -> float:
	var full := rv("crowd_full", 30.0)
	if float(population) <= full:
		return 1.0
	return pow(full / float(population), rv("crowd_exponent", 0.5))


## Hourly: unspent faith above 80 % of the cap slowly fades (1 % of the
## excess per hour). Returns the faith lost.
static func fade(w: World, player: int) -> float:
	var thr := cap(w, player) * rv("decay_above", 0.8)
	var p := pool(w, player)
	if p <= thr:
		return 0.0
	var lost := (p - thr) * rv("decay_per_hour", 0.01)
	w.faith_pools[player] = p - lost
	return lost


# --- Devotion -----------------------------------------------------------------

static func devotion(p: Person, god: int) -> float:
	return float(p.devotion.get(god, 0.0))


static func change(p: Person, field: String, god: int, amount: float) -> void:
	var d: Dictionary = p.get(field)
	d[god] = clampf(float(d.get(god, 0.0)) + amount, 0.0, 100.0)


static func _initial(w: World, p: Person, god: int, all_gods: Array[int]) -> float:
	if not w.scenario.is_empty() and w.scenario.has("devotion"):
		return float(w.scenario["devotion"])
	var base := fv("start_devotion", 35.0) + SimEcon.temper(p, "pious") / 4.0
	if w.mode == "rivals":
		var town: Town = w.towns.get(p.town_id)
		if town != null and not town.co_gods.is_empty() and (town.founder_player == god or town.co_gods.has(god)):
			return base / float(town.co_gods.size() + 1)   # a merged town: its gods share it like co-op
		return base if town != null and town.founder_player == god else fv("rival_start", 8.0)
	if w.mode == "coop" and all_gods.size() > 1:
		return base / float(all_gods.size())
	return base


static func ensure_person(w: World, p: Person, all_gods: Array[int]) -> void:
	if p.devotion.size() >= all_gods.size():
		return
	for g in all_gods:
		if not p.devotion.has(g):
			p.devotion[g] = _initial(w, p, g, all_gods)


## The god a person follows most (ties: lower id), 0 below the threshold.
static func congregation(w: World, p: Person) -> int:
	var best := 0
	var best_v := fv("min_congregation", 20.0) - 0.001
	var keys: Array = p.devotion.keys()
	keys.sort()
	for g in keys:
		var v := float(p.devotion[g])
		if v > best_v:
			best_v = v
			best = int(g)
	return best


## Yield factor of one person's prayer for a god (fear counts less).
static func yield_of(p: Person, god: int) -> float:
	return devotion(p, god) / 100.0 + float(p.fear.get(god, 0.0)) / 100.0 * fv("fear_yield", 0.4)


# --- Income -------------------------------------------------------------------

## Every 10 ticks: drains the towns' prayer buffers into the god pools.
static func fine(w: World) -> void:
	var all_gods := gods(w)
	var mult0 := fv("prayer_yield", 3.0) * SimDifficulty.mult(w, "faith")
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		var res := SimTowns.residents(w, tid)
		var mult := mult0 * crowd_factor(res.size()) * maxf(0.0, 1.0 + SimProgress.effect(w, town, "faith_income"))
		for pid in res:
			ensure_person(w, w.people[pid], all_gods)
		var raw := town.faith
		# The part of the buffer people prayed for counts as income; anything
		# else put there (tools, tests) still reaches the pool but is not income.
		var prayed := minf(raw, float(town.econ.get("prayed", 0.0)))
		town.econ["prayed"] = 0.0
		if raw <= 0.0:
			continue
		var income_share := prayed / raw
		town.faith = 0.0
		var sum_w := 0.0
		var per_god := {}
		for pid in res:
			var p: Person = w.people[pid]
			if p.steps.is_empty() or str(p.steps[0].get("fx", "")) != "pray":
				continue
			var wi := 0.5 + SimEcon.temper(p, "pious") / 100.0
			var bonus := 1.0
			var shrine: Structure = w.structures.get(p.target_id)
			if shrine != null:
				bonus = float(SimCatalog.building(shrine.type).get("faith_bonus", 1.0)) * (2.0 if shrine.consecrated else 1.0)
			sum_w += wi
			for g in all_gods:
				per_god[g] = float(per_god.get(g, 0.0)) + wi * bonus * yield_of(p, g)
			# Worship deepens belief a little.
			var mine := congregation(w, p)
			if mine == 0:
				mine = town.founder_player if all_gods.size() != 1 else all_gods[0]
			change(p, "devotion", mine, fv("pray_devotion", 0.15))
		if sum_w <= 0.0:
			# Nobody is praying this moment: the town's mean devotion.
			for pid in res:
				var p: Person = w.people[pid]
				sum_w += 1.0
				for g in all_gods:
					per_god[g] = float(per_god.get(g, 0.0)) + yield_of(p, g)
		if sum_w <= 0.0:
			continue
		for g in all_gods:
			var gain := raw * float(per_god.get(g, 0.0)) / sum_w * mult * income_factor(w, g)
			if gain <= 0.0:
				continue
			add_pool(w, g, gain)
			var earned := gain * income_share
			if earned <= 0.0:
				continue
			town.econ["faith_hour"] = float(town.econ.get("faith_hour", 0.0)) + earned
			var fh: Dictionary = w.econ.get("faith_hour", {})
			fh[g] = float(fh.get(g, 0.0)) + earned
			w.econ["faith_hour"] = fh


## Hourly: rolling income, petition upkeep, a new petition once a day at the
## town's petition_hour.
static func hourly(w: World, town: Town, hour: int) -> void:
	var buckets: Array = town.econ.get("faith_hours", [])
	buckets.append(float(town.econ.get("faith_hour", 0.0)))
	while buckets.size() > 24:
		buckets.pop_front()
	town.econ["faith_hours"] = buckets
	town.econ["faith_hour"] = 0.0
	var sum := 0.0
	for v in buckets:
		sum += float(v)
	town.faith_per_day = sum
	update_petitions(w, town)
	SimPetitions.track_jobless(w, town)
	if hour == petition_hour(w, town):
		new_petition(w, town)


## The hour a town's people may bring a new petition today: 08-17, by town and
## day, so prayers (and their expiry two days later) do not all land in the
## same morning hour. 07:00 on the day an old save is loaded on.
static func petition_hour(w: World, town: Town) -> int:
	if not Sim.spread_day(w):
		return 7
	return 8 + SimRng.hash_ints(town.id, w.day(), 7177) % 10


## Once per hour for the whole world (per-god income buckets).
static func world_hourly(w: World) -> void:
	var hours: Dictionary = w.econ.get("faith_hours", {})
	var fh: Dictionary = w.econ.get("faith_hour", {})
	w.faith_caps = compute_caps(w)
	for g in gods(w):
		var lost := fade(w, g)
		if lost > 0.0:
			w.econ["faith_faded"] = float(w.econ.get("faith_faded", 0.0)) + lost
		var list: Array = hours.get(g, [])
		list.append(float(fh.get(g, 0.0)))
		while list.size() > 24:
			list.pop_front()
		hours[g] = list
		var sum := 0.0
		for v in list:
			sum += float(v)
		w.faith_income[g] = sum
	w.econ["faith_hours"] = hours
	w.econ["faith_hour"] = {}


## Once a day per person (Sim's life slots, spread over the day): devotion
## drift with faith coverage, fear and resentment fade.
static func daily(w: World, slice: int = 0, slices: int = 1) -> void:
	var all_gods := gods(w)
	var served := fv("drift_served", 1.0)
	var neglect := fv("drift_neglect", 1.0)
	var fear_decay := fv("fear_decay", 3.0)
	var res_decay := fv("resentment_decay", 1.5)
	for pid in Sim.slot_ids(w, w.people, slice, slices):   # the tick loop spreads the drift over slices
		var p: Person = w.people[pid]
		if not p.alive:
			continue
		var g := congregation(w, p)
		if g == 0 and all_gods.size() == 1:
			g = all_gods[0]
		if g != 0 or all_gods.has(0):
			var hh: Household = w.households.get(p.household_id)
			var covered := false
			if hh != null and hh.home_id != 0:
				covered = bool(SimCoverage.home(w, hh.home_id).get("faith", false))
			else:
				covered = SimCoverage.covered(w, p.town_id, "faith", p.camp_tile)
			if not covered and hh != null and hh.home_id != 0:
				# Radio sermons reach every home (landmark bonus sermon_global).
				covered = SimProgress.effect(w, w.towns.get(p.town_id), "sermon_global") > 0.0
			if covered and float(p.needs.get("faith", 0.0)) > fv("drift_need", 25.0):
				change(p, "devotion", g, served * (1.0 - devotion(p, g) / 100.0))
			elif not covered:
				change(p, "devotion", g, -neglect)
		_gossip(w, p, all_gods)
		for k in p.fear.keys():
			p.fear[k] = maxf(0.0, float(p.fear[k]) - fear_decay)
		for k in p.god_resentment.keys():
			p.god_resentment[k] = maxf(0.0, float(p.god_resentment[k]) - res_decay)


## Opinions about the gods spread among friends: devotion drifts toward the
## friends' mean by `faith.gossip` per day.
static func _gossip(w: World, p: Person, all_gods: Array[int]) -> void:
	var k := fv("gossip", 0.05)
	if k <= 0.0 or p.relations.is_empty():
		return
	var friend := SimCatalog.balf("social.friend_affection", 60.0)
	var sums := {}
	var n := 0
	var ids: Array = p.relations.keys()
	ids.sort()
	for oid in ids:
		if float((p.relations[oid] as Dictionary).get("affection", 0.0)) < friend:
			continue
		var q: Person = w.people.get(int(oid))
		if q == null or not q.alive:
			continue
		n += 1
		for g in all_gods:
			sums[g] = float(sums.get(g, 0.0)) + devotion(q, g)
	if n == 0:
		return
	for g in all_gods:
		var mean := float(sums[g]) / float(n)
		change(p, "devotion", g, (mean - devotion(p, g)) * k)


# --- Witnesses ----------------------------------------------------------------

## People awake within the witness radius of `tile` react to a miracle.
## kind "benevolent" or "fearful"; returns the number of witnesses.
static func witness(w: World, tile: Vector2i, god: int, kind: String, strength: float, text: String = "") -> int:
	var r := float(fv("witness_radius", 12.0))
	var n := 0
	var towns_hit: Dictionary = {}
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		if Vector2(town.center - tile).length() > r + float(town.radius) + 4.0:
			continue
		for pid in SimTowns.residents(w, tid):
			var p: Person = w.people[pid]
			if p.action == "sleep" and p.inside != 0:
				continue
			if p.pos.distance_to(Vector2(tile)) > r:
				continue
			n += 1
			towns_hit[tid] = true
			var own := w.mode != "rivals" or congregation(w, p) == god
			if kind == "benevolent":
				change(p, "devotion", god, fv("witness_devotion", 6.0) * strength * (1.0 if own else 0.5))
				if not text.is_empty() and strength >= 1.0:
					SimEcon.remember(w, p, text)
			else:
				change(p, "devotion", god, -fv("witness_devotion", 6.0) * strength)
				change(p, "fear", god, fv("witness_fear", 12.0) * strength)
				change(p, "god_resentment", god, fv("witness_resentment", 8.0) * strength)
				if not text.is_empty():
					SimEcon.remember(w, p, text)
	for tid in towns_hit:
		var town: Town = w.towns[tid]
		town.stats["miracle_tick" if kind == "benevolent" else "smite_tick"] = w.tick
	return n


# --- Petitions ----------------------------------------------------------------

static func open_petitions(town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pe in town.petitions:
		if str(pe["state"]) == "open":
			out.append(pe)
	return out


static func find_petition(w: World, petition_id: int) -> Dictionary:
	for tid in World.sorted_ids(w.towns):
		for pe in (w.towns[tid] as Town).petitions:
			if int(pe["id"]) == petition_id:
				return pe
	return {}


static func _has_open(town: Town, kind: String, household: int) -> bool:
	for pe in open_petitions(town):
		if str(pe["kind"]) == kind and int(pe["household"]) == household:
			return true
	return false


## Candidate petitions from real needs: [kind, person, household, text, data].
## With `lazy` (new_petition), the kinds from people's lives are only looked
## at when they could beat the most urgent need-based candidate.
static func candidates(w: World, town: Town, lazy: bool = false) -> Array:
	var out: Array = []
	var hhs := SimEconomy.households_of(w, town.id)
	for hh in hhs:
		var ms := SimTowns.members(w, hh)
		if ms.is_empty():
			continue
		var speaker: Person = ms[0]
		for p in ms:
			if float(p.needs.get("health", 100.0)) < 50.0:
				var asker := speaker if speaker != p else (ms[1] if ms.size() > 1 else p)
				out.append(["heal", asker.id, hh.id, "Heal %s, please" % p.first_name if asker != p else "Please heal me", {"target": p.id}])
				break
		if int(hh.pantry.get("food", 0)) == 0 and town.food_days < 2.0:
			out.append(["hunger", speaker.id, hh.id, "Our family is hungry", {}])
		if hh.home_id == 0:
			out.append(["home", speaker.id, hh.id, "We need a roof over our heads", {}])
		else:
			var home: Structure = w.structures.get(hh.home_id)
			if home != null and ms.size() >= SimHomes.beds(home):
				out.append(["bigger_home", speaker.id, hh.id, "Our family needs a bigger home", {}])
			if town.population >= 8 and not bool(SimCoverage.home(w, hh.home_id).get("water", false)):
				out.append(["water", speaker.id, hh.id, "Bring water closer to our home", {}])
		if speaker.partner_id != 0 and w.people.has(speaker.partner_id) and (w.people[speaker.partner_id] as Person).alive:
			var partner: Person = w.people[speaker.partner_id]
			out.append(["marriage", speaker.id, hh.id, "Bless the marriage of %s and %s" % [speaker.first_name, partner.first_name],
				{"target": partner.id}])
		for p in ms:
			if p.happiness < 40.0 and p.stage != Person.Stage.BABY:
				out.append(["inspire", p.id, hh.id, "Give me strength, I am losing heart", {"target": p.id}])
				break
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == "farm_field" and SimPeople.field_fertility(w, s) < 0.5 and s.blessed_until <= w.tick:
			var asker := 0
			var hid := 0
			for pid in SimTowns.residents(w, town.id):
				var p: Person = w.people[pid]
				if p.workplace_id == sid:
					asker = p.id
					hid = p.household_id
					break
			if asker != 0:
				out.append(["harvest", asker, hid, "Let our field grow", {"target": sid}])
	var top := 0
	if lazy:
		for c: Array in out:
			if not SimPetitions.has_open(town, c):
				top = maxi(top, SimPetitions.urgency(str(c[0])))
	out.append_array(SimPetitions.candidates(w, town, top))
	return out


## Cost of granting a petition (faith).
static func petition_cost(kind: String) -> int:
	match kind:
		"heal":
			return SimEconData.i("powers.powers.power_heal.cost", 10)
		"hunger":
			return HUNGER_FOOD * SimEconData.i("powers.powers.power_provide.per_food", 2)
		"harvest":
			return SimEconData.i("powers.powers.power_bless_field.cost", 15)
		"marriage", "inspire":
			return SimEconData.i("powers.powers.power_inspire.cost", 15)
	return 0


## Once a day (petition_hour): maybe one new petition per town (stream
## "faith"), the most urgent candidate (SimPetitions.pick).
static func new_petition(w: World, town: Town) -> Dictionary:
	if open_petitions(town).size() >= SimEconData.i("powers.faith.max_petitions", 3) or town.population == 0:
		return {}
	var r := w.rng.stream("faith")
	var chance := fv("petition_chance", 0.55) + float(town.population) / 60.0
	if r.randf() >= chance:
		return {}
	var list: Array = []
	for c: Array in candidates(w, town, true):
		if not SimPetitions.has_open(town, c):
			list.append(c)
	if list.is_empty():
		return {}
	var c: Array = SimPetitions.pick(list, r)
	return add_petition(w, town, str(c[0]), int(c[1]), int(c[2]), str(c[3]), c[4], true)


## Adds an open prayer. Every prayer gets a theme, tone, topic and twist in
## `data` (and maybe a town note, `data.town`; SimPrayers.voice, §4a); with
## `own_words` (the daily new prayer) `text` becomes the theme's filled line,
## otherwise the caller's text stays (tests, tools, the tutorial).
static func add_petition(w: World, town: Town, kind: String, person: int, household: int, text: String,
		data: Dictionary = {}, own_words: bool = false) -> Dictionary:
	var d := data.duplicate()
	# A caller that already chose the voice (tests, tools) keeps it.
	var line := ""
	if not (d.has("theme") or d.has("tone") or d.has("topic") or d.has("twist")):
		line = SimPrayers.voice(w, town, kind, person, d)
	if own_words and not line.is_empty():
		text = line
	var p: Person = w.people.get(person)
	var god := congregation(w, p) if p != null else 0
	if god == 0:
		god = town.founder_player if w.mode == "rivals" else (gods(w)[0] if not gods(w).is_empty() else 0)
	var pe := {"id": SimEcon.next_id(w), "kind": kind, "text": text, "person": person, "household": household, "god": god,
		"created": w.tick, "expires": w.tick + SimEconData.i("powers.faith.petition_days", 2) * World.TICKS_PER_DAY,
		"state": "open", "cost": petition_cost(kind), "power": str(GRANT_KINDS.get(kind, SimPetitions.power_for(kind))),
		"urgency": SimPetitions.urgency(kind), "data": d}
	town.petitions.append(pe)
	var who := (p.first_name + " " + p.family_name) if p != null else "Someone"
	SimEcon.event(w, "petition", town.id, "%s prays: \"%s\"" % [who, text], [person], [household])
	return pe


## Hourly: deed petitions fulfilled, expiry, pruning of old entries.
static func update_petitions(w: World, town: Town) -> void:
	var keep: Array[Dictionary] = []
	var closed := 0
	for k in range(town.petitions.size() - 1, -1, -1):
		var pe: Dictionary = town.petitions[k]
		if str(pe["state"]) == "open":
			if _fulfilled(w, town, pe):
				# Life answered it: the thanks come in the prayer's own hour
				# slot, so a big moment doesn't pile its cards up (pacing).
				if SimPetitions.thanks_now(w, pe):
					close(w, town, pe, "fulfilled", int(pe["god"]))
			elif w.tick >= int(pe["expires"]):
				pe["state"] = "expired"
				var god := int(pe["god"])
				for p in _petitioners(w, pe):
					change(p, "devotion", god, -fv("petition_ignored", 5.0))
					change(p, "god_resentment", god, 3.0)
				town.stats["petitions_ignored"] = int(town.stats.get("petitions_ignored", 0)) + 1
				SimPetitions.on_expired(w, town, pe)
		if str(pe["state"]) == "open" or (closed < 8 and w.tick - int(pe.get("closed", pe["created"])) < World.TICKS_PER_DAY):
			keep.push_front(pe)
			if str(pe["state"]) != "open":
				closed += 1
	town.petitions = keep


static func _fulfilled(w: World, _town: Town, pe: Dictionary) -> bool:
	var hh: Household = w.households.get(int(pe["household"]))
	match str(pe["kind"]):
		"home":
			return hh != null and hh.home_id != 0
		"bigger_home":
			if hh == null or hh.home_id == 0:
				return false
			var home: Structure = w.structures.get(hh.home_id)
			return home != null and SimTowns.members(w, hh).size() < SimHomes.beds(home)
		"water":
			return hh != null and hh.home_id != 0 and bool(SimCoverage.home(w, hh.home_id).get("water", false))
	return SimPetitions.fulfilled(w, pe)


## The petitioner and their household members (alive).
static func _petitioners(w: World, pe: Dictionary) -> Array[Person]:
	var out: Array[Person] = []
	var hh: Household = w.households.get(int(pe["household"]))
	if hh != null:
		out = SimTowns.members(w, hh)
	var p: Person = w.people.get(int(pe["person"]))
	if p != null and p.alive and not out.has(p):
		out.append(p)
	return out


## Closes a petition as answered/fulfilled (devotion to `god`) or declined.
static func close(w: World, town: Town, pe: Dictionary, state: String, god: int) -> void:
	pe["state"] = state
	pe["closed"] = w.tick
	pe["answered_by"] = god
	if state == "declined":
		for p in _petitioners(w, pe):
			change(p, "devotion", god, -3.0)
		return
	for p in _petitioners(w, pe):
		var main := p.id == int(pe["person"])
		change(p, "devotion", god, fv("petition_devotion", 15.0) if main else fv("petition_household", 6.0))
	town.stats["petitions_answered"] = int(town.stats.get("petitions_answered", 0)) + 1
	SimPetitions.on_answered(w, town, pe)
