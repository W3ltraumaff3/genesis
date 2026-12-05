class_name SimPowers
extends RefCounted
## God powers as commands (faith_and_goals.md §3) and answering petitions.
## validate() never changes the world; execute() validates again, pays from
## the acting god's pool and applies the effect.

const TYPES: Array[String] = ["power_hasten", "power_bless_field", "power_rain", "power_heal", "power_provide",
	"power_inspire", "power_nudge_hearts", "power_mediate", "power_move_structure", "power_move_person",
	"power_command", "power_smite", "answer_petition", "power_bless_town", "power_consecrate", "power_convert"]
## Decorations that can be consecrated as a holy site (Town tier).
const HOLY_SITE_TYPES: Array[String] = ["garden", "fountain"]


static func pv(power: String, key: String, fallback: float = 0.0) -> float:
	return SimEconData.f("powers.powers.%s.%s" % [power, key], fallback)


static func _fail(code: String, detail: String = "") -> Dictionary:
	return SimEconCommands.fail(code, detail)


static func _ok(extra: Dictionary = {}) -> Dictionary:
	return SimCommands.result(true, "", extra)


static func _person(w: World, c: Dictionary, key: String = "person") -> Person:
	var p: Person = w.people.get(int(c.get(key, 0)))
	return p if p != null and p.alive else null


## Faith cost of a (valid) command; -1 when it can't be priced. Landmark
## bonuses may make miracles cheaper (effect power_cost).
static func cost(w: World, c: Dictionary) -> int:
	var price := _raw_cost(w, c)
	if price <= 0:
		return price
	var town: Town = w.towns.get(target_town(w, c))
	var k := SimProgress.effect(w, town, "power_cost") if town != null else 0.0
	return maxi(1, roundi(float(price) * clampf(1.0 + k, 0.2, 2.0))) if k != 0.0 else price


static func _raw_cost(w: World, c: Dictionary) -> int:
	var t := str(c["type"])
	match t:
		"power_hasten":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return -1
			var hours := (1.0 - s.progress) * SimConstruction.work_hours_of(s)
			return maxi(int(pv(t, "min", 1.0)), int(ceil(hours * pv(t, "per_hour", 1.0) - 0.0001)))
		"power_provide":
			return int(c.get("amount", 0)) * int(pv(t, "per_food", 2.0))
		"answer_petition":
			var pe := SimFaith.find_petition(w, int(c.get("petition", 0)))
			return 0 if pe.is_empty() or bool(c.get("decline", false)) else int(pe["cost"])
		"power_bless_town", "power_convert":
			var town: Town = w.towns.get(int(c.get("town", 0)))
			if town == null:
				return -1
			return maxi(int(pv(t, "min", 80.0)), int(pv(t, "per_person", 6.0)) * town.population)
		"power_consecrate":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return -1
			if s.type == "shrine" or s.type == "chapel":
				return int(pv(t, "cost_" + s.type, 150.0))
			return int(pv(t, "cost_holy_site", 400.0))
	var price := int(pv(t, "cost", 0.0))
	if bool(SimEconData.get_value("powers.powers.%s.tier_scale" % t, false)):
		var town: Town = w.towns.get(target_town(w, c))
		if town != null:
			var scale: Array = SimEconData.get_value("powers.tier_cost", [1.0])
			price = roundi(float(price) * float(scale[clampi(town.tier, 0, scale.size() - 1)]))
	return price


## The town a command acts on (for tier-scaled costs), 0 when unknown.
static func target_town(w: World, c: Dictionary) -> int:
	if c.has("structure"):
		var s: Structure = w.structures.get(int(c["structure"]))
		if s != null:
			return s.town_id
	if c.has("feud") or c.has("other"):
		var f := _feud_of(w, c)
		var hh: Household = w.households.get(int(f.get("a", 0))) if not f.is_empty() else null
		if hh != null:
			return hh.town_id
	if c.has("person"):
		var p: Person = w.people.get(int(c["person"]))
		if p != null:
			return p.town_id
	if c.has("tile"):
		return _town_at(w, SimCommands.to_tile(c["tile"]))
	return int(c.get("town", 0))


static func validate(w: World, player: int, c: Dictionary) -> Dictionary:
	var t := str(c["type"])
	var check := _check(w, player, c)
	if not bool(check["ok"]):
		return check
	var price := cost(w, c)
	if price < 0:
		return _fail("bad_target")
	if SimFaith.pool(w, player) + 0.0001 < float(price):
		return _fail("not_enough_faith", "%d needed, %d available" % [price, int(SimFaith.pool(w, player))])
	check["cost"] = price
	return check


static func _check(w: World, player: int, c: Dictionary) -> Dictionary:
	var t := str(c["type"])
	match t:
		"power_hasten":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return _fail("no_structure")
			if s.state == Structure.State.DONE or s.state == Structure.State.RUIN:
				return _fail("not_site")
			var town: Town = w.towns.get(s.town_id)
			var cost_d := SimConstruction.cost_of(s)
			for g in cost_d:
				var need := int(cost_d[g]) - int(s.delivered.get(g, 0))
				if need > SimTowns.stock(town, str(g)):
					return _fail("no_materials", "%d %s" % [need - SimTowns.stock(town, str(g)), g])
		"power_bless_field":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return _fail("no_structure")
			if not SimCatalog.is_field(SimCatalog.building(s.type)) or s.state != Structure.State.DONE:
				return _fail("not_field")
		"power_rain":
			var tile: Vector2i = SimCommands.to_tile(c.get("tile", null))
			if not w.in_bounds(tile.x, tile.y):
				return _fail("out_of_bounds")
		"power_heal", "power_inspire", "power_smite":
			if _person(w, c) == null:
				return _fail("no_person")
		"power_provide":
			var hh: Household = w.households.get(int(c.get("household", 0)))
			if hh == null or SimTowns.members(w, hh).is_empty():
				return _fail("no_household")
			var n := int(c.get("amount", 0))
			if n < 1 or n > int(pv(t, "max", 50.0)):
				return _fail("bad_amount")
		"power_nudge_hearts":
			var a := _person(w, c)
			var b := _person(w, c, "other")
			if a == null or b == null:
				return _fail("no_person")
			if a == b:
				return _fail("same_person")
		"power_mediate":
			var f := _feud_of(w, c)
			if f.is_empty():
				return _fail("no_feud")
			var trust := pv(t, "trust", SimFaith.fv("mediate_trust", 45.0))
			for key in ["a", "b"]:
				if _household_devotion(w, int(f[key]), player) < trust:
					return _fail("low_trust")
		"power_move_structure":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return _fail("no_structure")
			var b := SimCatalog.building(s.type)
			if s.state != Structure.State.DONE or SimCatalog.is_road(b) or SimCatalog.is_field(b) or s.lots.size() > 1:
				return _fail("cannot_move")
			var town: Town = w.towns.get(s.town_id)
			if not SimCommands._may_act(w, player, town):
				return _fail("not_your_town")
			var tile: Vector2i = SimCommands.to_tile(c.get("tile", null))
			var rot := int(c.get("rotation", s.rotation))
			w.set_occupancy(s, 0)
			var res := SimCommands.check_placement(w, town, s.type, tile, rot, s.id)
			w.set_occupancy(s, s.id)
			if not bool(res["ok"]):
				return res
		"power_move_person":
			var p := _person(w, c)
			if p == null:
				return _fail("no_person")
			if p.carry_amount > 0:
				return _fail("busy")
			var tile: Vector2i = SimCommands.to_tile(c.get("tile", null))
			var town: Town = w.towns.get(p.town_id)
			if not w.in_bounds(tile.x, tile.y) or town == null or Vector2(tile - town.center).length() > float(town.radius):
				return _fail("bad_target")
			var nav := SimNav.for_town(w, p.town_id)
			if nav == null or not nav.is_walkable(w, tile):
				return _fail("bad_target")
		"power_command":
			var p := _person(w, c)
			if p == null:
				return _fail("no_person")
			if not SimTowns.can_work(p):
				return _fail("too_young")
			var s: Structure = w.structures.get(int(c.get("workplace", 0)))
			if s == null:
				return _fail("no_structure")
			if s.town_id != p.town_id:
				return _fail("other_town")
			if SimCatalog.job_slots(SimCatalog.building(s.type)) == 0:
				return _fail("not_workplace")
			if s.state != Structure.State.DONE:
				return _fail("not_finished")
		"power_bless_town":
			var town: Town = w.towns.get(int(c.get("town", 0)))
			if town == null or town.population == 0:
				return _fail("no_town")
			if town.tier < int(pv(t, "min_tier", 2.0)):
				return _fail("tier_too_low_power", SimProgress.stage_name(int(pv(t, "min_tier", 2.0))))
			if int(town.stats.get("blessed_until", 0)) > w.tick:
				return _fail("already_blessed")
		"power_consecrate":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return _fail("no_structure")
			if s.state != Structure.State.DONE:
				return _fail("not_finished")
			if s.consecrated:
				return _fail("already_consecrated")
			var town: Town = w.towns.get(s.town_id)
			var holy := s.type == "shrine" or s.type == "chapel"
			if not holy and not HOLY_SITE_TYPES.has(s.type):
				return _fail("not_holy")
			var need := int(pv(t, "min_tier", 2.0)) if holy else int(pv(t, "holy_site_tier", 3.0))
			if town == null or town.tier < need:
				return _fail("tier_too_low_power", SimProgress.stage_name(need))
			if w.mode == "rivals" and town.founder_player != player:
				return _fail("not_your_town")
		"power_convert":
			if w.mode != "rivals":
				return _fail("not_rivals")
			var town: Town = w.towns.get(int(c.get("town", 0)))
			if town == null or town.population == 0:
				return _fail("no_town")
			if town.founder_player == player:
				return _fail("own_town")
			var last := int(town.stats.get("sermon_%d" % player, -1000000))
			if w.tick - last < int(pv(t, "cooldown_days", 2.0)) * World.TICKS_PER_DAY:
				return _fail("too_soon")
		"answer_petition":
			var pe := SimFaith.find_petition(w, int(c.get("petition", 0)))
			if pe.is_empty():
				return _fail("no_petition")
			if str(pe["state"]) != "open":
				return _fail("petition_closed")
			if not bool(c.get("decline", false)) and not SimFaith.GRANT_KINDS.has(str(pe["kind"])):
				return _fail("use_miracle" if SimPetitions.power_for(str(pe["kind"])) != "" else "needs_deed")
		_:
			return _fail("unknown_type")
	return _ok()


static func execute(w: World, player: int, c: Dictionary) -> Dictionary:
	var v := validate(w, player, c)
	if not bool(v["ok"]):
		return v
	var price := int(v["cost"])
	SimFaith.add_pool(w, player, -float(price))
	var out := _ok({"cost": price})
	var t := str(c["type"])
	var town_id := 0
	match t:
		"power_hasten":
			var s: Structure = w.structures[int(c["structure"])]
			town_id = s.town_id
			hasten(w, player, s)
		"power_bless_field":
			var s: Structure = w.structures[int(c["structure"])]
			town_id = s.town_id
			bless(w, player, s)
		"power_rain":
			var tile: Vector2i = SimCommands.to_tile(c["tile"])
			out["tiles"] = rain(w, player, tile)
			town_id = _town_at(w, tile)
		"power_heal":
			var p := _person(w, c)
			town_id = p.town_id
			heal(w, player, p)
		"power_provide":
			var hh: Household = w.households[int(c["household"])]
			town_id = hh.town_id
			provide(w, player, hh, int(c["amount"]))
		"power_inspire":
			var p := _person(w, c)
			town_id = p.town_id
			inspire(w, player, p)
		"power_nudge_hearts":
			var a := _person(w, c)
			var b := _person(w, c, "other")
			town_id = a.town_id
			var chance := pv(t, "base_accept", 0.35) + (SimFaith.devotion(a, player) + SimFaith.devotion(b, player)) / 400.0 \
				+ (SimEcon.temper(a, "kind") + SimEcon.temper(b, "kind")) / 800.0
			var accepted := w.rng.stream("faith").randf() < chance
			out["accepted"] = accepted
			if accepted:
				SimEcon.add_affection(w, a, b, pv(t, "affection", 15.0))
				SimEcon.event(w, "nudge", a.town_id, "%s and %s feel drawn to each other" % [a.first_name, b.first_name], [a.id, b.id])
			else:
				SimEcon.event(w, "nudge_refused", a.town_id, "%s and %s shrugged off the hint" % [a.first_name, b.first_name], [a.id, b.id])
		"power_mediate":
			var f := _feud_of(w, c)
			var hh: Household = w.households.get(int(f["a"]))
			town_id = hh.town_id if hh != null else 0
			for key in ["a", "b"]:
				var h: Household = w.households.get(int(f[key]))
				if h != null:
					for p in SimTowns.members(w, h):
						SimFaith.change(p, "devotion", player, 5.0)
						SimFaith.change(p, "god_resentment", player, -10.0)
			SimEcon.end_feud(w, int(f["id"]), "the god mediated")
			if hh != null:
				SimFaith.witness(w, _tile_of_household(w, hh), player, "benevolent", 0.5)
		"power_move_structure":
			var s: Structure = w.structures[int(c["structure"])]
			town_id = s.town_id
			move_structure(w, s, SimCommands.to_tile(c["tile"]), int(c.get("rotation", s.rotation)))
			SimFaith.witness(w, s.entrance, player, "benevolent", 0.3)
		"power_move_person":
			var p := _person(w, c)
			town_id = p.town_id
			var tile: Vector2i = SimCommands.to_tile(c["tile"])
			p.steps.clear()
			p.path = PackedVector2Array()
			p.path_i = 0
			p.timer = 0
			p.action = "idle"
			p.inside = 0
			p.pos = Vector2(tile)
			p.prev_pos = p.pos
			p.activity = "Set down by the god's hand"
			SimFaith.change(p, "fear", player, 10.0)
			SimFaith.witness(w, tile, player, "fearful", 0.5, "Saw %s lifted through the air" % p.first_name)
		"power_command":
			var p := _person(w, c)
			town_id = p.town_id
			var wp := int(c["workplace"])
			var slots := SimCatalog.job_slots(SimCatalog.building((w.structures[wp] as Structure).type))
			if p.workplace_id != wp and SimTowns.workers_of(w, wp) >= slots:
				var last: Person = null
				for pid in SimTowns.residents(w, p.town_id):
					var q: Person = w.people[pid]
					if q.workplace_id == wp:
						last = q
				if last != null:
					SimTowns.take_job(w, last, 0)
					out["released"] = last.id
			SimTowns.take_job(w, p, wp)
			SimFaith.change(p, "fear", player, pv(t, "fear", 10.0))
			SimFaith.change(p, "god_resentment", player, maxf(0.0, 10.0 - SimFaith.devotion(p, player) / 10.0))
			out["profession"] = p.profession
		"power_smite":
			var p := _person(w, c)
			town_id = p.town_id
			p.needs["health"] = maxf(1.0, float(p.needs.get("health", 100.0)) - pv(t, "health", 40.0))
			SimEcon.add_mood(w, p, "Struck by the god", pv(t, "mood", -20.0), 48)
			SimFaith.change(p, "god_resentment", player, pv(t, "resentment", 30.0))
			SimFaith.change(p, "fear", player, 20.0)
			SimFaith.witness(w, Vector2i(roundi(p.pos.x), roundi(p.pos.y)), player, "fearful", 1.0,
				"Saw the god strike down %s" % p.first_name)
			SimEcon.event(w, "smite", p.town_id, "The god struck %s %s" % [p.first_name, p.family_name], [p.id])
		"power_bless_town":
			var town: Town = w.towns[int(c["town"])]
			town_id = town.id
			bless_town(w, player, town)
		"power_consecrate":
			var s: Structure = w.structures[int(c["structure"])]
			town_id = s.town_id
			consecrate(w, player, s)
		"power_convert":
			var town: Town = w.towns[int(c["town"])]
			town_id = town.id
			out["moved"] = convert_town(w, player, town)
		"answer_petition":
			var pe := SimFaith.find_petition(w, int(c["petition"]))
			var town: Town = _town_of_petition(w, int(c["petition"]))
			town_id = town.id
			if bool(c.get("decline", false)):
				SimFaith.close(w, town, pe, "declined", player)
			else:
				_grant(w, player, town, pe)
				SimFaith.close(w, town, pe, "answered", player)
			out["state"] = pe["state"]
	if t != "answer_petition":
		# A miracle that matches an open prayer answers it (faith_and_goals.md §4).
		out["answered"] = SimPetitions.on_power(w, player, c)
	var town: Town = w.towns.get(town_id)
	if town != null:
		town.stats["powers_used"] = int(town.stats.get("powers_used", 0)) + 1
		town.stats["faith_spent"] = int(town.stats.get("faith_spent", 0)) + price
	return out


# --- Effects (shared with petitions) -----------------------------------------------

static func hasten(w: World, player: int, s: Structure) -> void:
	var town: Town = w.towns.get(s.town_id)
	var cost_d := SimConstruction.cost_of(s)
	for g in cost_d:
		var need := int(cost_d[g]) - int(s.delivered.get(g, 0))
		if need > 0:
			s.delivered[g] = int(s.delivered.get(g, 0)) + SimTowns.take_stock(town, str(g), need, "sites")
	SimConstruction.add_work(w, s, float(SimCatalog.building(s.type).get("work_hours", 1.0)) + 1.0)
	SimFaith.witness(w, s.entrance, player, "benevolent", 1.0, "Saw a building rise in a golden flash")
	SimEcon.event(w, "miracle", s.town_id, "The %s rose in a golden flash" % str(SimCatalog.building(s.type).get("name", s.type)).to_lower(),
		[], [], {"power": "power_hasten", "structure": s.id, "tile": s.tile + s.footprint / 2})


static func bless(w: World, player: int, s: Structure) -> void:
	s.blessed_until = w.tick + int(pv("power_bless_field", "days", 2.0)) * World.TICKS_PER_DAY
	SimFaith.witness(w, s.tile + s.footprint / 2, player, "benevolent", 1.0, "Saw a field blessed")
	SimEcon.event(w, "miracle", s.town_id, "A field was blessed", [], [], {"power": "power_bless_field", "structure": s.id,
		"tile": s.tile + s.footprint / 2})


## Fertility up on dry land around `tile`; returns the tiles changed.
static func rain(w: World, player: int, tile: Vector2i) -> int:
	var r := int(pv("power_rain", "radius", 6.0))
	var add := int(pv("power_rain", "fertility", 40.0))
	var n := 0
	for y in range(tile.y - r, tile.y + r + 1):
		for x in range(tile.x - r, tile.x + r + 1):
			if not w.in_bounds(x, y) or Vector2(x - tile.x, y - tile.y).length() > float(r):
				continue
			var i := w.index(x, y)
			if w.ground[i] == World.Ground.WATER or w.ground[i] == World.Ground.ROCK:
				continue
			w.fertility[i] = mini(255, int(w.fertility[i]) + add)
			n += 1
	w.terrain_revision += 1
	w.note_terrain_change(Rect2i(tile - Vector2i(r, r), Vector2i(2 * r + 1, 2 * r + 1)), "t")
	for key in w.cache.keys():
		if str(key).begins_with("fert_"):
			w.cache.erase(key)
	SimFaith.witness(w, tile, player, "benevolent", 1.0, "Felt a gentle rain from a clear sky")
	SimWeather.local_rain(w, tile, r, int(pv("power_rain", "hours", 2.0)))
	SimEcon.event(w, "miracle", _town_at(w, tile), "A gentle rain fell on the fields", [], [], {"power": "power_rain", "tile": tile,
		"radius": r})
	return n


static func heal(w: World, player: int, p: Person) -> void:
	p.needs["health"] = 100.0
	SimFaith.change(p, "devotion", player, pv("power_heal", "devotion", 15.0))
	SimEcon.remember(w, p, "The god healed me")
	SimFaith.witness(w, Vector2i(roundi(p.pos.x), roundi(p.pos.y)), player, "benevolent", 1.0, "Saw %s healed by the god" % p.first_name)
	SimEcon.event(w, "miracle", p.town_id, "%s %s was healed" % [p.first_name, p.family_name], [p.id], [],
		{"power": "power_heal", "person": p.id, "tile": Vector2i(roundi(p.pos.x), roundi(p.pos.y))})


static func provide(w: World, player: int, hh: Household, amount: int) -> void:
	var town: Town = w.towns.get(hh.town_id)
	if hh.home_id != 0:
		hh.pantry["food"] = int(hh.pantry.get("food", 0)) + amount
	elif town != null:
		SimTowns.add_stock(town, "food", amount, "miracles")
	for p in SimTowns.members(w, hh):
		SimFaith.change(p, "devotion", player, 4.0)
	SimFaith.witness(w, _tile_of_household(w, hh), player, "benevolent", 0.5)
	SimEcon.event(w, "miracle", hh.town_id, "Food appeared in the %s pantry" % hh.name, [], [hh.id],
		{"power": "power_provide", "household": hh.id, "structure": hh.home_id, "tile": _tile_of_household(w, hh)})


static func inspire(w: World, player: int, p: Person) -> void:
	SimEcon.add_mood(w, p, "Inspired by the god", pv("power_inspire", "mood", 25.0), int(pv("power_inspire", "hours", 24.0)))
	SimFaith.change(p, "devotion", player, 5.0)
	SimFaith.witness(w, Vector2i(roundi(p.pos.x), roundi(p.pos.y)), player, "benevolent", 0.5)
	SimEcon.event(w, "miracle", p.town_id, "%s %s feels inspired" % [p.first_name, p.family_name], [p.id], [],
		{"power": "power_inspire", "person": p.id, "tile": Vector2i(roundi(p.pos.x), roundi(p.pos.y))})


## Lifts a finished building to a new spot (placement already checked).
static func move_structure(w: World, s: Structure, tile: Vector2i, rotation: int) -> void:
	w.set_occupancy(s, 0)
	s.tile = tile
	s.rotation = rotation % 4
	s.footprint = SimCatalog.footprint(SimCatalog.building(s.type), s.rotation)
	s.entrance = SimConstruction.entrance_for(tile, s.footprint, s.rotation)
	w.set_occupancy(s, s.id)
	w.clear_nature(Rect2i(s.tile, s.footprint))
	w.structures_revision += 1
	w.navs.erase(s.town_id)
	for pid in SimTowns.residents(w, s.town_id):
		var p: Person = w.people[pid]
		if p.inside == s.id or p.target_id == s.id:
			p.inside = 0
			p.steps.clear()
			p.action = "idle"
	SimEcon.event(w, "miracle", s.town_id, "The god lifted the %s to a new place" % str(SimCatalog.building(s.type).get("name", s.type)).to_lower(),
		[], [], {"power": "power_move_structure", "structure": s.id, "tile": s.tile + s.footprint / 2})


static func _grant(w: World, player: int, town: Town, pe: Dictionary) -> void:
	var data: Dictionary = pe.get("data", {})
	match str(pe["kind"]):
		"heal":
			var p: Person = w.people.get(int(data.get("target", pe["person"])))
			if p != null and p.alive:
				heal(w, player, p)
		"hunger":
			var hh: Household = w.households.get(int(pe["household"]))
			if hh != null:
				provide(w, player, hh, SimFaith.HUNGER_FOOD)
		"harvest":
			var s: Structure = w.structures.get(int(data.get("target", 0)))
			if s != null:
				bless(w, player, s)
		"marriage":
			for pid in [int(pe["person"]), int(data.get("target", 0))]:
				var p: Person = w.people.get(pid)
				if p != null and p.alive:
					SimEcon.add_mood(w, p, "Blessed marriage", 15.0, 48)
					SimFaith.change(p, "devotion", player, 5.0)
			var a: Person = w.people.get(int(pe["person"]))
			var b: Person = w.people.get(int(data.get("target", 0)))
			if a != null and b != null:
				SimEcon.add_affection(w, a, b, 10.0)
		"inspire":
			var p: Person = w.people.get(int(data.get("target", pe["person"])))
			if p != null and p.alive:
				inspire(w, player, p)


## A blessed season: every finished field of the town yields +50 % for
## `days`, and everyone feels it.
static func bless_town(w: World, player: int, town: Town) -> void:
	var days := int(pv("power_bless_town", "days", 3.0))
	var until := w.tick + days * World.TICKS_PER_DAY
	town.stats["blessed_until"] = until
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if SimCatalog.is_field(SimCatalog.building(s.type)):
			s.blessed_until = maxi(s.blessed_until, until)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		SimEcon.add_mood(w, p, "A blessed season", pv("power_bless_town", "mood", 8.0), days * 24)
		SimFaith.change(p, "devotion", player, 2.0)
	SimFaith.witness(w, town.center, player, "benevolent", 1.0, "Saw the whole valley blessed")
	SimEcon.event(w, "miracle", town.id, "A blessed season came over %s" % town.name, [], [],
		{"power": "power_bless_town", "tile": town.center, "radius": town.radius, "until": until})


## Consecrates a shrine or chapel (prayers there count double, more cap) or
## makes a garden/fountain a holy site (faith coverage, beauty, cap).
static func consecrate(w: World, player: int, s: Structure) -> void:
	s.consecrated = true
	w.structures_revision += 1
	for pid in SimTowns.residents(w, s.town_id):
		SimFaith.change(w.people[pid], "devotion", player, pv("power_consecrate", "devotion", 8.0))
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		town.stats["consecrated"] = int(town.stats.get("consecrated", 0)) + 1
	var name := str(SimCatalog.building(s.type).get("name", s.type)).to_lower()
	var holy := s.type == "shrine" or s.type == "chapel"
	SimFaith.witness(w, s.entrance, player, "benevolent", 1.0, "Saw the %s consecrated" % name)
	SimEcon.event(w, "miracle", s.town_id, ("The %s was consecrated" % name) if holy else ("The %s became a holy site" % name), [], [],
		{"power": "power_consecrate", "structure": s.id, "tile": s.tile + s.footprint / 2})


## A sermon in a rival god's town: people in reach turn toward the preacher.
## Returns how many listened.
static func convert_town(w: World, player: int, town: Town) -> int:
	var r := pv("power_convert", "radius", 14.0)
	var gain := pv("power_convert", "devotion", 10.0)
	var loss := pv("power_convert", "rival_loss", 5.0)
	var n := 0
	# Radio sermons (landmark bonus `sermon_global`, faith_and_goals.md §5):
	# everyone in the target town listens, and the rival's other towns at
	# half strength.
	var radio := false
	for tid in World.sorted_ids(w.towns):
		var own: Town = w.towns[tid]
		if own.founder_player == player and SimProgress.effect(w, own, "sermon_global") > 0.0:
			radio = true
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if not radio and p.pos.distance_to(Vector2(town.center)) > r:
			continue
		var was := SimFaith.congregation(w, p)
		SimFaith.change(p, "devotion", player, gain)
		if was != 0 and was != player:
			SimFaith.change(p, "devotion", was, -loss)
		n += 1
	if radio:
		for tid in World.sorted_ids(w.towns):
			var other: Town = w.towns[tid]
			if other.id == town.id or other.founder_player == player or other.founder_player != town.founder_player:
				continue
			for pid in SimTowns.residents(w, other.id):
				var p: Person = w.people[pid]
				var was := SimFaith.congregation(w, p)
				SimFaith.change(p, "devotion", player, gain * 0.5)
				if was != 0 and was != player:
					SimFaith.change(p, "devotion", was, -loss * 0.5)
				n += 1
	town.stats["sermon_%d" % player] = w.tick
	SimEcon.event(w, "miracle", town.id, "A rival god preached in %s (%d listened)" % [town.name, n], [], [],
		{"power": "power_convert", "tile": town.center, "player": player})
	return n


# --- Helpers ----------------------------------------------------------------------

static func _feud_of(w: World, c: Dictionary) -> Dictionary:
	if c.has("feud"):
		for f in SimEcon.feuds(w):
			if int(f["id"]) == int(c["feud"]):
				return f
		return {}
	var a := _person(w, c)
	var b := _person(w, c, "other")
	if a == null or b == null:
		return {}
	return SimEcon.find_feud(w, a.household_id, b.household_id)


## Mean devotion to `god` of a household's adults (0 when none).
static func _household_devotion(w: World, hid: int, god: int) -> float:
	var hh: Household = w.households.get(hid)
	if hh == null:
		return 0.0
	var sum := 0.0
	var n := 0
	for p in SimTowns.members(w, hh):
		if p.stage == Person.Stage.ADULT or p.stage == Person.Stage.ELDER:
			sum += SimFaith.devotion(p, god)
			n += 1
	return sum / float(n) if n > 0 else 0.0


static func _tile_of_household(w: World, hh: Household) -> Vector2i:
	if hh.home_id != 0 and w.structures.has(hh.home_id):
		return (w.structures[hh.home_id] as Structure).entrance
	var ms := SimTowns.members(w, hh)
	if not ms.is_empty():
		return Vector2i(roundi(ms[0].pos.x), roundi(ms[0].pos.y))
	var town: Town = w.towns.get(hh.town_id)
	return town.center if town != null else Vector2i.ZERO


static func _town_at(w: World, tile: Vector2i) -> int:
	var best := 0
	var best_d := INF
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		var d := Vector2(tile - t.center).length()
		if d <= float(t.radius) and d < best_d:
			best_d = d
			best = tid
	return best


static func _town_of_petition(w: World, petition_id: int) -> Town:
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		for pe in t.petitions:
			if int(pe["id"]) == petition_id:
				return t
	return null
