class_name SimAutoPlayer
extends RefCounted
## A simple rule-based town planner that issues the same commands a player
## would. Used by balance bots and tests today; a base for computer-run rival
## gods later. It never touches the world directly: `think` returns commands.
##
## Styles: "greedy" builds whatever the town lacks as soon as it can afford
## it and uses the god's powers; "passive" only houses people and grows food;
## "neglect" does nothing.
##
## Opening (plan §3): a roof for the founders, then a farm field and a
## woodcutter, then the homes still missing; later stone and tools, services
## (well, storehouse), then whatever the next stage asks for: its buildings,
## the stage's landmark, services where homes lack coverage, research, the
## production chains of stages 5-6 and home upgrades (auto-upgrade policy).


## Commands for this moment (usually 0 or 1). Call about once per game hour.
static func think(w: World, town: Town, style: String = "greedy") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if style == "neglect":
		return out
	var idx := SimTowns.index(w, town.id)
	out.append_array(staff(w, town))
	out.append_array(answer_settlers(w, town, style))
	if style == "greedy":
		out.append_array(maybe_festival(w, town))
		out.append_array(use_powers(w, town))
		out.append_array(buy_materials(w, town))
		out.append_array(maybe_upgrade(w, town))
		out.append_array(progress_moves(w, town))
	var famine := town.food_days < 2.0 and town.population > 0 and not _site_of(w, town, "farm_field")
	# Open sites at once: three, five in a modern town (more builders, and the
	# last coverage gaps must not wait behind homes and woodcutters).
	var site_cap := 3 if town.tier < Town.Tier.INDUSTRIAL_CITY else 5
	var open_sites := 0   # (road tiles don't count: an access road is many tiles;
	var road_sites := 0   # in a modern town nor homes: services must not queue behind them)
	var home_sites := 0
	for sid in idx["sites"]:
		var sb := SimCatalog.building((w.structures[sid] as Structure).type)
		if SimCatalog.is_road(sb):
			road_sites += 1
		elif not (SimCatalog.is_home(sb) and town.tier >= Town.Tier.INDUSTRIAL_CITY):
			open_sites += 1
		if SimCatalog.is_home(sb):
			home_sites += 1
	if open_sites >= site_cap and not famine:
		return out
	var want := _next_building(w, town, style)
	if SimCatalog.is_home(SimCatalog.building(want)) and home_sites >= HOME_SITES_MAX:
		# (homes outside the cap, but not without end: unbuilt homes wait for
		# the same builders and fill the land the services need)
		_skip_today(w, town, want)
		want = _next_building(w, town, style)
		if SimCatalog.is_home(SimCatalog.building(want)):
			return out
	if open_sites >= site_cap and want != "farm_field":
		return out
	if want.is_empty():
		return out
	if not _affordable(w, town, want):
		return out
	var near := town.center
	var near_key := "ap_near_%d" % town.id
	var reach := town.radius
	if w.cache.has(near_key):
		near = w.cache[near_key]
		w.cache.erase(near_key)
		# A service for an uncovered home must land within its reach.
		var cov: Dictionary = SimCatalog.building(want).get("coverage", {})
		for k in cov:
			reach = mini(reach, maxi(4, int(float(cov[k]) * 0.6)))
	if want == "farm_field" or want == "woodcutter" or want == "sheep_farm":
		near = town.center + Vector2i(SimRng.hash_ints(town.id, w.tick) % 13 - 6, SimRng.hash_ints(w.tick, town.id) % 13 - 6)
	# A failed search is remembered until something changes (structures,
	# terrain, territory): bots call this every hour.
	var miss_key := "nospot_%d_%s_%d_%d" % [town.id, want, near.x, near.y]
	var sig := "%d_%d_%d" % [w.structures_revision, w.terrain_revision, town.radius]
	var spot: Dictionary = {"ok": false}
	if str(w.cache.get(miss_key, "")) != sig:
		spot = SimSetup.find_spot(w, town, want, near, reach)
		if not bool(spot["ok"]) and want != "farm_field" and want != "woodcutter":
			w.cache[miss_key] = sig
	if bool(spot["ok"]):
		out.append({"type": "place_blueprint", "building": want, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	else:
		# A crowded town: clear a garden or field where the service (or the
		# deposit building) has to stand, then place it there next hour.
		var clear := _make_room(w, town, want, near, reach)
		if not clear.is_empty():
			out.append(clear)
			return out
		# Free land that only lacks a road: lay an access road to it (one
		# road at a time: unbuilt road tiles wait for the same builders).
		var access: Array[Dictionary] = []
		if road_sites < 12:
			access = access_road(w, town, want, near, reach)
		if not access.is_empty():
			out.append_array(access)
			return out
		var roads: Array[Dictionary] = []
		if road_sites < 12 and (idx["roads"] as Array).size() < 12 + 2 * ((idx["all"] as Array).size() - (idx["roads"] as Array).size()):
			# No spot near a road: open up new land (bounded, so a town never
			# lays roads forever when something simply can't be built).
			roads = extend_roads(w, town, 8, near if near != town.center else Vector2i(-1, -1))
		out.append_array(roads)
		if roads.is_empty():
			# Nowhere to put it and no land to open: try the other wants
			# until tomorrow (one stuck want must not stall the town).
			_skip_today(w, town, want)
	return out


## Accepts waiting settlers who will find a bed (greedy also takes families
## into tents while food is plentiful); lets the others move on.
static func answer_settlers(w: World, town: Town, style: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pop_now := SimTowns.residents(w, town.id).size()
	for g: Dictionary in w.pending_settlers.get(town.id, []):
		var fits := SimMigration.group_fits(w, town, g)
		# Greedy also takes people into tents when it can build them a home soon.
		var bold := style == "greedy" and town.homeless == 0 and town.food_days > 4.0 			and SimTowns.stock(town, "wood") >= int(SimCatalog.building("cottage")["cost_int"].get("wood", 16))
		# (a grown town takes newcomers only with food in store: every named
		# villager eats about two meals a day, and famines empty cities)
		var fed := town.food_days > (1.5 if pop_now < 60 else 8.0)
		if (fits and fed) or (bold and fed):
			out.append({"type": "accept_settlers", "town": town.id, "group": g["id"]})
			break   # one group per think: the next answer sees the new beds
	return out


## A festival when feuds simmer or spirits sag, if the town can afford it.
static func maybe_festival(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var feuding := false
	for f in w.feuds:
		if int(f["town"]) == town.id:
			feuding = true
	if not feuding and float(town.stats.get("happiness", 60.0)) >= 50.0:
		return out
	var cmd := {"type": "hold_festival", "town": town.id}
	if bool(SimCommands.validate(w, town.founder_player, cmd)["ok"]) and town.food_days > 4.0:
		out.append(cmd)
	return out


## The god at work (greedy): answers prayers it can afford, blesses fields
## when food runs short, mediates feuds and hastens homes for the homeless.
## Every command is validated first, so the bot never wastes a turn.
static func use_powers(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var god := town.founder_player if town.founder_player != 0 else 1
	var pool := SimFaith.pool(w, god)
	var reserve := 20.0   # keep a little for emergencies
	var tries: Array[Dictionary] = []
	for pe in SimFaith.open_petitions(town):
		if float(pe.get("cost", 0)) <= pool - reserve:
			tries.append({"type": "answer_petition", "petition": pe["id"]})
	if town.food_days < 3.0:
		for sid in SimTowns.index(w, town.id)["all"]:
			var s: Structure = w.structures[sid]
			if s.type == "farm_field" and s.state == Structure.State.DONE and s.blessed_until <= w.tick:
				tries.append({"type": "power_bless_field", "structure": sid})
				break
	for f in w.feuds:
		if int(f["town"]) == town.id:
			tries.append({"type": "power_mediate", "feud": f["id"]})
	if town.homeless > 0 and pool > 80.0:
		for sid in SimTowns.index(w, town.id)["sites"]:
			var s: Structure = w.structures[sid]
			if SimCatalog.is_home(SimCatalog.building(s.type)):
				tries.append({"type": "power_hasten", "structure": sid})
				break
	# A full reservoir is faith going to waste: spend it on the big works
	# (ECON late-game sinks, faith_and_goals.md §3b).
	if pool > 0.7 * SimFaith.cap(w, god):
		for sid in SimTowns.index(w, town.id)["shrines"]:
			if not (w.structures[sid] as Structure).consecrated:
				tries.append({"type": "power_consecrate", "structure": sid})
		tries.append({"type": "power_bless_town", "town": town.id})
		for sid in SimTowns.index(w, town.id)["all"]:
			var s: Structure = w.structures[sid]
			if SimPowers.HOLY_SITE_TYPES.has(s.type) and not s.consecrated:
				tries.append({"type": "power_consecrate", "structure": sid})
				break
		if w.mode == "rivals":
			for tid in World.sorted_ids(w.towns):
				if (w.towns[tid] as Town).founder_player != god:
					tries.append({"type": "power_convert", "town": tid})
	for cmd in tries:
		if bool(SimCommands.validate(w, god, cmd)["ok"]):
			out.append(cmd)
			break   # one miracle per hour at most
	return out


## Homes go up a level through the town's auto-upgrade policy (turned on
## once the market town can afford houses).
static func maybe_upgrade(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if town.tier < Town.Tier.MARKET_TOWN or bool(town.policies.get("auto_upgrade_homes", false)):
		return out
	var cmd := {"type": "set_policy", "town": town.id, "policy": "auto_upgrade_homes", "value": true}
	if bool(SimCommands.validate(w, _god(town), cmd)["ok"]):
		out.append(cmd)
	return out


static func _god(town: Town) -> int:
	return town.founder_player if town.founder_player != 0 else 1


## Research and landmark choices: the next required tech of the stage (else
## any open one), and a landmark bonus as soon as one waits (by turns
## economy, people, faith so bots try them all).
static func progress_moves(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Saving up for the stage's landmark: high taxes until its coins are there.
	if SimCoins.active(w, town) and _count(w, town, "town_hall") > 0:
		var lm := SimProgress.landmark_for_stage(town.tier)
		var saving := not lm.is_empty() and _count(w, town, lm) == 0 and _can_build(town, lm) 			and SimCoins.build_fee(w, town, lm) > town.treasury
		# ...and while the treasury can't carry three days of upkeep (closed
		# services lose their coverage).
		var thin := town.treasury < 3 * SimCoins.upkeep_per_day(w, town)
		var want := "high" if saving or thin else "normal"
		if str(town.policies.get("tax", "normal")) != want:
			out.append({"type": "set_policy", "town": town.id, "policy": "tax", "value": want})
	var r := SimProgress.research(town)
	if str(r.get("current", "")).is_empty():
		var pick := ""
		for st in range(0, town.tier + 1):
			for t in SimProgress.required_techs(st):
				if pick.is_empty() and SimProgress.research_fail(w, town, t).is_empty():
					pick = t
				elif pick.is_empty() and SimProgress.research_fail(w, town, t) == "tech_after":
					for a in SimProgress.tech(t).get("after", []):
						if pick.is_empty() and SimProgress.research_fail(w, town, str(a)).is_empty():
							pick = str(a)
		# Then what unlocks the homes and buildings of the stage (dense homes first).
		if pick.is_empty():
			for t in ["steelmaking", "railways", "electricity", "trams", "fire_brigades", "reinforced_concrete", "steel_frames",
					"higher_learning", "skyscraper_design", "aqueducts", "stone_paving"]:
				if pick.is_empty() and SimProgress.research_fail(w, town, t).is_empty():
					pick = t
		if pick.is_empty():
			for t in SimProgress.tech_ids():
				if pick.is_empty() and SimProgress.research_fail(w, town, t).is_empty():
					pick = t
		if not pick.is_empty():
			out.append({"type": "research", "town": town.id, "tech": pick})
	var gw := SimGreatWork.site(w, town.id)
	if gw != null and gw.state != Structure.State.DONE and SimGreatWork.faith_missing(gw) > 0.0:
		var pool := SimFaith.pool(w, _god(town)) - 20.0
		var n := mini(int(pool), ceili(SimGreatWork.faith_missing(gw)))
		if n >= mini(50, ceili(SimGreatWork.faith_missing(gw))):
			var cmd := {"type": "offer_faith", "structure": gw.id, "amount": n}
			if bool(SimCommands.validate(w, _god(town), cmd)["ok"]):
				out.append(cmd)
	for lm in SimProgress.pending_choices(w, town):
		var opts := SimProgress.bonuses(lm)
		if opts.is_empty():
			continue
		var k := (town.id + SimProgress.stage_index(str(SimProgress.landmark_def(lm).get("stage", "camp")))) % opts.size()
		out.append({"type": "choose_landmark_bonus", "town": town.id, "landmark": lm, "bonus": str(opts[k]["id"])})
		break
	return out


## Moves a builder into an empty workplace while nothing is being built
## (a small town can't afford idle hands).
static func staff(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (SimTowns.index(w, town.id)["sites"] as Array).is_empty():
		return out
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		if SimTowns.workers_of(w, sid) > 0:
			continue
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			if p.profession == "builder" and p.workplace_id == 0:
				out.append({"type": "assign_job", "person": pid, "workplace": sid})
				return out
	return out


static func _count(w: World, town: Town, building_id: String) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["all"]:
		if (w.structures[sid] as Structure).type == building_id:
			n += 1
	return n


static func _next_building(w: World, town: Town, style: String) -> String:
	var pop := SimTowns.residents(w, town.id).size()
	var homes_planned := 0
	for sid in SimTowns.index(w, town.id)["sites"]:
		if SimCatalog.is_home(SimCatalog.building((w.structures[sid] as Structure).type)):
			homes_planned += 1
	SimTowns.update_stats(w, town)
	var farms := _count(w, town, "farm_field")
	var cutters := _count(w, town, "woodcutter")
	# A roof for the founders first (at most two cottages at once)...
	if town.homeless > homes_planned * 3 and homes_planned < 2 and (farms == 0 or cutters == 0) \
			and _count(w, town, "cottage") + _count(w, town, "house") < 2:
		return "cottage"
	# ...then food and wood: the wagon's goods are finite.
	if (farms == 0) and not _skipped(w, town, "farm_field"):
		return "farm_field"
	if (cutters == 0 and in_reach(w, town, "forest")) and not _skipped(w, town, "woodcutter"):
		return "woodcutter"
	if (town.homeless > homes_planned * 3) and not _skipped(w, town, "cottage"):
		# (a grown town meets the next stage's needs first once it has the
		# people for it: new homes would only fill the land the services need)
		var need := int(SimProgress.stage_req(mini(town.tier + 1, SimProgress.open_top())).get("people", 0))
		if pop < 40 or SimProgress.population(w, town) < need or _skipped(w, town, "_stage") or _stage_wants(w, town).is_empty():
			return "cottage"
	# (more fields in a famine: fields far out yield less, and people leave)
	# (a field feeds about four to five villagers; idle hands go to new fields)
	var farm_cap := 2 + pop / 4 if town.food_days >= 2.0 else 4 + pop / 2
	var food_aim := 6.0 if pop < 60 else 10.0   # a city keeps a bigger store
	if town.food_days < food_aim and farms < farm_cap and not _skipped(w, town, "farm_field"):
		return "farm_field"
	if style == "passive":
		return ""
	if (_count(w, town, "quarry") == 0 and SimTowns.stock(town, "stone") < 60 and in_reach(w, town, "rock") and _can_build(town, "quarry")) and not _skipped(w, town, "quarry"):
		return "quarry"
	if (_count(w, town, "workshop") == 0 and SimTowns.stock(town, "tools") < 6 and _can_build(town, "workshop")) and not _skipped(w, town, "workshop"):
		return "workshop"
	# The stage's landmark: the next stage needs it, so it starts early
	# (after the first quarry and workshop: its phases want stone and tools).
	var lm := SimProgress.landmark_for_stage(town.tier)
	if pop >= 6 and not lm.is_empty() and _count(w, town, lm) == 0 and _can_build(town, lm) and _affordable(w, town, lm) and not _skipped(w, town, lm):
		return lm
	# A second (third) quarry while stone runs short: landmarks and services eat stone.
	if (SimTowns.stock(town, "stone") < 20 and _count(w, town, "quarry") in [1, 2] and _count(w, town, "quarry") < 1 + pop / 40 			and in_reach(w, town, "rock") and _can_build(town, "quarry")) and not _skipped(w, town, "quarry"):
		return "quarry"
	if (SimTowns.stock(town, "wood") < 30 and _count(w, town, "woodcutter") < 1 + pop / 15 and in_reach(w, town, "forest")) and not _skipped(w, town, "woodcutter"):
		return "woodcutter"
	if (pop >= 8 and _count(w, town, "well") == 0) and not _skipped(w, town, "well"):
		return "well"
	# The next stage's needs first once there are people enough for it (a
	# town that only grows sprawls cottages before its services).
	var stage_next := _stage_wants(w, town)
	var need_pop := int(SimProgress.stage_req(mini(town.tier + 1, SimProgress.open_top())).get("people", 0))
	if _skipped(w, town, stage_next):
		stage_next = ""
	if not stage_next.is_empty() and SimProgress.population(w, town) >= need_pop:
		return stage_next
	if SimTowns.free_beds(w, town) < 2 and town.food_days > 3.0 and SimTowns.stock(town, "wood") >= 40 			and SimTowns.residents(w, town.id).size() < SimMigration.max_population(town) and _affordable(w, town, "cottage") 			and not _skipped(w, town, "cottage"):
		w.cache.erase("ap_near_%d" % town.id)
		return "cottage"   # room for newcomers (else the stage's needs come first)
	if not stage_next.is_empty():
		return stage_next
	if (pop >= 8 and _count(w, town, "storehouse") == 0 and _can_build(town, "storehouse")) and not _skipped(w, town, "storehouse"):
		return "storehouse"
	for b in ["healer", "market", "school", "tavern", "mill_bakery", "chapel", "town_hall"]:
		if _count(w, town, b) == 0 and _can_build(town, b) and not _skipped(w, town, b):
			return b
	var crowded := (w.cache.get("ap_skip_%d" % town.id, {}) as Dictionary).size() > 1   # (land for the services first)
	if (SimTowns.stock(town, "wood") > 60 and _count(w, town, "garden") < pop / 8) and not crowded and not _skipped(w, town, "garden"):
		return "garden"
	return ""


## Clears room for a want that found no spot: the nearest finished garden or
## farm field within `reach` of `near` (for deposit buildings, one standing
## on the deposit) is demolished; at most one a day per town, and fields only
## while food lasts. Returns the demolish command or {}.
static func _make_room(w: World, town: Town, want: String, near: Vector2i, reach: int) -> Dictionary:
	if want in ["cottage", "farm_field", "woodcutter", "garden", "road_dirt"]:
		return {}
	var b := SimCatalog.building(want)
	if b.is_empty() or SimCatalog.is_home(b):
		return {}
	var key := "ap_clear_%d" % town.id
	if int(w.cache.get(key, -1)) == w.day():
		return {}
	var kind := str(b.get("needs_nearby", ""))
	var deposit := kind in SimDeposits.KINDS
	var fp := Vector2i(int(b["size"][0]), int(b["size"][1]))
	var best_id := 0
	var best_d := INF
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE or not (s.type == "garden" or (s.type == "farm_field" and town.food_days > 8.0)):
			continue
		var d := Vector2(s.tile - near).length()
		if deposit:
			if not SimDeposits.site_ok(w, kind, s.tile, fp):
				continue
		elif d > float(reach):
			continue
		# Off the roads it costs a little more: an access road follows.
		if not _road_near(w, s.tile, s.footprint, 2):
			d += 6.0
		if d < best_d:
			best_d = d
			best_id = sid
	if best_id == 0:
		return {}
	w.cache[key] = w.day()
	return {"type": "demolish", "structure": best_id}


## Unbuilt homes at once (outside the site cap of a modern town).
const HOME_SITES_MAX := 4

## An access road to the nearest free spot for `id` within `reach` of
## `near` that only lacks a road (a deposit building's spot must also sit on
## its deposit): the shortest dirt road from the existing roads to the spot's
## edge, at most `ACCESS_MAX` tiles. Returns the place commands or [].
const ACCESS_MAX := 60
## Path cost of a garden or field tile (cleared for the road).
const ACCESS_FIELD_COST := 2


## A finished garden, or a farm field while food lasts, the bot may clear.
static func _clearable(w: World, town: Town, s: Structure) -> bool:
	if s == null or s.town_id != town.id or s.state != Structure.State.DONE:
		return false
	return s.type == "garden" or (s.type == "farm_field" and town.food_days > 8.0)

static func access_road(w: World, town: Town, id: String, near: Vector2i, reach: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var key := "ap_access_%d_%s_%d_%d" % [town.id, id, near.x, near.y]
	var sig := "%d_%d_%d" % [w.structures_revision, w.terrain_revision, town.radius]
	if str(w.cache.get(key, "")) == sig:
		return out   # nothing found since the last change
	w.cache[key] = sig
	var b := SimCatalog.building(id)
	if b.is_empty() or SimCatalog.is_road(b):
		return out
	var fp := Vector2i(int(b["size"][0]), int(b["size"][1]))
	var need := str(b.get("needs_nearby", ""))
	var costs := _road_costs(w, town)
	var came: Dictionary = costs["came"]
	var dist: Dictionary = costs["dist"]
	# The spot (only lacking a road) with the shortest road to it.
	var best := Vector2i(-1, -1)
	var best_score := INF
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var t := near + Vector2i(dx, dy)
			var r := maxi(absi(dx), absi(dy))
			if float(r) * 0.5 >= best_score:
				continue
			var end := Vector2i(-1, -1)
			var plen := 1 << 20
			for y in range(t.y - 1, t.y + fp.y + 1):
				for x in range(t.x - 1, t.x + fp.x + 1):
					var e := Vector2i(x, y)
					if dist.has(e) and int(dist[e]) > 0 and int(dist[e]) < plen 							and not Rect2i(t, fp).has_point(e):
						plen = int(dist[e])
						end = e
			if end.x < 0 or float(plen) + float(r) * 0.5 >= best_score:
				continue
			var res := SimCommands.check_placement(w, town, id, t, 0)
			if str(res.get("code", "")) != "no_road":
				continue
			if SimDeposits.KINDS.has(need) and not SimDeposits.site_ok(w, need, t, fp):
				continue
			if need == "rock" and SimCommands.count_rock_nearby(w, t, fp, SimCatalog.bali("nearby.rock_radius", 8)) < SimCatalog.bali("nearby.rock_min_tiles", 3):
				continue
			if need == "forest" and SimCommands.count_nearby(w, w.tree_mask(), t, fp, SimCatalog.bali("nearby.forest_radius", 8)) < SimCatalog.bali("nearby.forest_min_trees", 6):
				continue
			best_score = float(plen) + float(r) * 0.5
			best = end
	if best.x < 0:
		return _road_stub(w, town, id, near, reach)
	var c := best
	var cleared := {}
	var roads: Array[Dictionary] = []
	while int(dist[c]) > 0:
		var on := w.structure_at(c.x, c.y)
		if on != null and not cleared.has(on.id):
			cleared[on.id] = true
			out.append({"type": "demolish", "structure": on.id})
		roads.append({"type": "place_blueprint", "building": "road_dirt", "tile": c, "rotation": 0, "town": town.id})
		c = came[c]
	if cleared.size() > 3:
		out.clear()
		return out
	out.append_array(roads)
	w.cache.erase(key)
	return out


## Cheapest new roads from every road of the town (cached per change):
## {came: {tile: previous tile}, dist: {tile: cost}}; see access_road.
static func _road_costs(w: World, town: Town) -> Dictionary:
	var key := "ap_roadcost_%d" % town.id
	var sig := "%d_%d_%d" % [w.structures_revision, w.terrain_revision, town.radius]
	var hit: Array = w.cache.get(key, [])
	if hit.size() == 2 and str(hit[0]) == sig:
		return hit[1]
	# Cheapest roads from every road of the town over land a road may take;
	# a garden or field in the way costs more (it is cleared for the road).
	var came := {}
	var dist := {}
	var buckets: Array = []
	buckets.resize(ACCESS_MAX + 1)
	for k in buckets.size():
		buckets[k] = []
	for y in range(town.center.y - town.radius, town.center.y + town.radius + 1):
		for x in range(town.center.x - town.radius, town.center.x + town.radius + 1):
			var t := Vector2i(x, y)
			if _is_road(w, t) and Vector2(t - town.center).length() <= float(town.radius):
				came[t] = t
				dist[t] = 0
				buckets[0].append(t)
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
	var placeable := {}
	for cost in buckets.size():
		for t: Vector2i in buckets[cost]:
			if int(dist[t]) != cost:
				continue
			for d in dirs:
				var n := t + d
				if Vector2(n - town.center).length() > float(town.radius):
					continue
				if not placeable.has(n):
					var ok := bool(SimCommands.check_placement(w, town, "road_dirt", n, 0)["ok"])
					placeable[n] = 1 if ok else (ACCESS_FIELD_COST if _clearable(w, town, w.structure_at(n.x, n.y)) else 0)
				var step := int(placeable[n])
				if step == 0:
					continue
				var nd := cost + step
				if nd > ACCESS_MAX or (dist.has(n) and int(dist[n]) <= nd):
					continue
				came[n] = t
				dist[n] = nd
				buckets[nd].append(n)
	var out := {"came": came, "dist": dist}
	w.cache[key] = [sig, out]
	return out


## No road can reach any spot (the old village core walled in by homes): a
## lane of up to three road tiles along the nearest spot that only lacks a
## road (placement asks for a road nearby, not a connected one).
static func _road_stub(w: World, town: Town, id: String, near: Vector2i, reach: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var b := SimCatalog.building(id)
	var fp := Vector2i(int(b["size"][0]), int(b["size"][1]))
	var need := str(b.get("needs_nearby", ""))
	for r in range(0, reach + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := near + Vector2i(dx, dy)
				if str(SimCommands.check_placement(w, town, id, t, 0).get("code", "")) != "no_road":
					continue
				if SimDeposits.KINDS.has(need) and not SimDeposits.site_ok(w, need, t, fp):
					continue
				# Along the side in front of the door (rotation 0), else any side.
				for side: Array in [[Vector2i(0, fp.y), Vector2i(1, 0)], [Vector2i(0, -1), Vector2i(1, 0)],
						[Vector2i(-1, 0), Vector2i(0, 1)], [Vector2i(fp.x, 0), Vector2i(0, 1)]]:
					var lane: Array[Dictionary] = []
					for k in 3:
						var rt: Vector2i = t + (side[0] as Vector2i) + (side[1] as Vector2i) * k
						if bool(SimCommands.check_placement(w, town, "road_dirt", rt, 0)["ok"]):
							lane.append({"type": "place_blueprint", "building": "road_dirt", "tile": rt, "rotation": 0, "town": town.id})
						else:
							break
					if not lane.is_empty():
						return lane
	return out


## Whether a road could reach the edge of a footprint at `t` (see _road_costs).
static func _road_reachable(w: World, town: Town, t: Vector2i, fp: Vector2i) -> bool:
	var dist: Dictionary = _road_costs(w, town)["dist"]
	for y in range(t.y - 1, t.y + fp.y + 1):
		for x in range(t.x - 1, t.x + fp.x + 1):
			if dist.has(Vector2i(x, y)) and not Rect2i(t, fp).has_point(Vector2i(x, y)):
				return true
	return false


static func _road_near(w: World, tile: Vector2i, fp: Vector2i, dist: int) -> bool:
	for y in range(tile.y - dist, tile.y + fp.y + dist):
		for x in range(tile.x - dist, tile.x + fp.x + dist):
			if _is_road(w, Vector2i(x, y)):
				return true
	return false


## A want that found no spot today (think() marks it).
static func _skip_today(w: World, town: Town, id: String) -> void:
	var sk: Dictionary = w.cache.get("ap_skip_%d" % town.id, {})
	if int(sk.get("day", -1)) != w.day():
		sk = {"day": w.day()}
	sk[id] = true
	w.cache["ap_skip_%d" % town.id] = sk


static func _skipped(w: World, town: Town, id: String) -> bool:
	var sk: Dictionary = w.cache.get("ap_skip_%d" % town.id, {})
	return int(sk.get("day", -1)) == w.day() and sk.has(id)


static func _can_build(town: Town, id: String) -> bool:
	return SimProgress.is_unlocked(town, SimCatalog.building(id))


## The provider the autoplayer builds for a coverage kind.
const COVERAGE_PROVIDER := {"water": "well", "faith": "shrine", "health": "healer", "school": "school",
	"running_water": "aqueduct", "market": "market", "power": "power_plant", "transport": "rail_station", "safety": "fire_station"}


## What the next stage still lacks that a building fixes: listed buildings,
## the stage's landmark, chain buildings for bricks and goods, services where
## homes lack coverage (placed near an uncovered home), then more homes.
static func _stage_wants(w: World, town: Town) -> String:
	var next := town.tier + 1
	if next > SimProgress.open_top():
		next = town.tier
	var req := SimProgress.stage_req(next)
	for b in req.get("buildings", []):
		var id := str(b)
		if _count(w, town, id) == 0 and _can_build(town, id) and _chain_ready(w, town, id) and _affordable(w, town, id) 				and not _skipped(w, town, id):
			return id
	var lm := SimProgress.landmark_for_stage(town.tier)
	if not lm.is_empty() and _count(w, town, lm) == 0 and _can_build(town, lm) and _affordable(w, town, lm) and not _skipped(w, town, lm):
		return lm   # (its coins first: an unaffordable want must not block the others)
	# Chains of stages 5-10: raw material first, then the workshop.
	for pair: Array in CHAINS:
		for id in pair:
			if _count(w, town, str(id)) == 0 and _can_build(town, str(id)) and _chain_ready(w, town, str(id)) 					and _deposit_in_reach(w, town, str(id)) and _affordable(w, town, str(id)) and not _skipped(w, town, str(id)):
				return str(id)
	# More of a chain while its material runs short (late stages eat bricks,
	# steel and concrete by the cartload).
	for row: Array in MORE_WHEN_SHORT:
		var good := str(row[0])
		var id := str(row[1])
		var have := _count(w, town, id)
		if have > 0 and have < int(row[2]) and SimTowns.stock(town, good) < int(row[3]) and _can_build(town, id) \
				and _chain_ready(w, town, id) and _affordable(w, town, id) and not _site_of(w, town, id) and not _skipped(w, town, id):
			return id
	var cov: Dictionary = (req.get("coverage", {}) as Dictionary).duplicate()
	# Homes upgrade to the stage's required level only where they have its
	# services (rowhouses want running water, market, healer and school).
	var hl: Dictionary = req.get("home_levels", {})
	for lv in hl:
		if SimHomes.lots_at_level(w, town, int(lv)) < int(hl[lv]):
			for k in SimHomes.level_def(int(lv)).get("coverage", []):
				cov[str(k)] = maxf(float(cov.get(str(k), 0.0)), 0.5)
	# Dense homes need these services to grow (and their tenants to stay).
	if town.tier >= Town.Tier.INDUSTRIAL_CITY:
		for k in ["running_water", "market", "health", "school"]:
			cov[k] = maxf(float(cov.get(k, 0.0)), 0.8)
	if town.tier >= Town.Tier.ELECTRIC_CITY:
		cov["power"] = maxf(float(cov.get("power", 0.0)), 0.85)
	if town.tier >= Town.Tier.METROPOLIS:
		cov["transport"] = maxf(float(cov.get("transport", 0.0)), 0.7)
		cov["safety"] = maxf(float(cov.get("safety", 0.0)), 0.7)
	for k in ["water", "faith", "health", "school", "running_water", "market", "power", "transport", "safety"]:
		if not cov.has(k) or not COVERAGE_PROVIDER.has(k):
			continue
		var share := SimCoverage.homes_share(w, town.id, k)
		if share.y == 0 or float(share.x) / float(share.y) >= float(cov[k]):
			continue
		var id := _provider(w, town, k)
		# (one site at a time: it covers the homes once done; two for the
		# late networks, which cover a whole district each but build slowly)
		var max_sites := 2 if k in ["power", "transport", "safety"] and town.treasury > 1000 else 1
		if not _can_build(town, id) or not _affordable(w, town, id) or _skipped(w, town, id) or _sites_of(w, town, id) >= max_sites:
			continue
		if not _providers_working(w, town, id):
			continue   # closed or unstaffed ones first (more would only add upkeep)
		# Near an uncovered home, a different one each day: a crowded corner
		# with no free spot must not block the others.
		var open: Array = []
		for sid in SimTowns.index(w, town.id)["homes"]:
			if not bool(SimCoverage.home(w, sid).get(k, false)):
				open.append(sid)
		# An uncovered home with room for the service within its reach (a few
		# tries a day, rotating, so a crowded corner never blocks the rest).
		var reach := 4
		for kk in SimCatalog.building(id).get("coverage", {}):
			reach = maxi(reach, int(float(SimCatalog.building(id)["coverage"][kk]) * 0.6))
		var start := absi(SimRng.hash_ints(town.id, w.tick / World.TICKS_PER_DAY, k.hash()))
		# The free spot (or one that only lacks a road) covering the most
		# uncovered homes, once a day.
		var best := _service_spot(w, town, id, k, open)
		if best.x >= 0:
			w.cache["ap_near_%d" % town.id] = best
			return id
		for n in mini(6, open.size()):
			var pick: int = open[(start + n * 7) % open.size()]
			var at := (w.structures[pick] as Structure).entrance
			var tried_key := "ap_tried_%d_%s_%d_%d" % [town.id, id, at.x, at.y]
			if int(w.cache.get(tried_key, -1)) == w.structures_revision:
				continue
			if bool(SimSetup.find_spot(w, town, id, at, reach)["ok"]):
				w.cache["ap_near_%d" % town.id] = at
				return id
			w.cache[tried_key] = w.structures_revision
		# No room near any of them: ask for it anyway, so think() opens up
		# land with a side street (the requirement must not stall).
		if req.get("coverage", {}).has(k):
			w.cache["ap_near_%d" % town.id] = (w.structures[open[start % open.size()]] as Structure).entrance
			return id
	# Work for the tenants (they leave when there is none).
	if town.tier >= Town.Tier.INDUSTRIAL_CITY and SimTenants.total(w, town) > 0 and SimTenants.employment(w, town) < 0.6:
		for row: Array in [["office", 6], ["factory", 4], ["department_store", 3]]:
			var id := str(row[0])
			if _count(w, town, id) < int(row[1]) and _can_build(town, id) and _chain_ready(w, town, id) 					and _affordable(w, town, id) and not _site_of(w, town, id):
				return id
	return _dense_home(w, town, req)


## False while the town's services are closed (upkeep unpaid) or a finished
## `id` stands without workers: building more would only add upkeep.
static func _providers_working(w: World, town: Town, id: String) -> bool:
	if SimCoins.paused(w, town):
		return false
	# `jobs` is a {job: slots} dictionary in buildings.json (e.g. {"healer": 1}).
	var jobs := 0
	var raw: Variant = SimCatalog.building(id).get("jobs", {})
	if raw is Dictionary:
		for k in raw:
			jobs += int(raw[k])
	elif raw is int or raw is float:
		jobs = int(raw)
	if jobs <= 0:
		return true
	var tenants := SimTenants.sim_staffing(w, town)
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.type == id and s.state == Structure.State.DONE and SimTowns.workers_of(w, sid) + int(tenants.get(sid, 0)) == 0:
			return false
	return true


## The spot for service `id` that covers the most of the `open` (uncovered
## for `kind`) homes: placeable now, or only lacking a road (an access road
## follows). Scans the town's land on a 2-tile grid once a day per service.
static func _service_spot(w: World, town: Town, id: String, kind: String, open: Array) -> Vector2i:
	var key := "ap_svc_%d_%s" % [town.id, id]
	var hit: Array = w.cache.get(key, [])
	if hit.size() == 2 and int(hit[0]) == w.day():
		return hit[1]
	var b := SimCatalog.building(id)
	var r := float((b.get("coverage", {}) as Dictionary).get(kind, 8)) * 0.85
	var homes: Array[Vector2i] = []
	for sid in open:
		homes.append((w.structures[sid] as Structure).entrance)
	var fp := Vector2(int(b["size"][0]), int(b["size"][1])) * 0.5
	var best := Vector2i(-1, -1)
	var best_score := 0
	var c := town.center
	for y in range(c.y - town.radius, c.y + town.radius + 1, 2):
		for x in range(c.x - town.radius, c.x + town.radius + 1, 2):
			var t := Vector2i(x, y)
			if Vector2(t - c).length() > float(town.radius):
				continue
			var n := 0
			var mid := Vector2(t) + fp
			for h in homes:
				if mid.distance_to(Vector2(h)) <= r:
					n += 1
			if n * 2 <= best_score:
				continue
			var res := SimCommands.check_placement(w, town, id, t, 0)
			var ok := bool(res["ok"])
			if not ok and str(res.get("code", "")) != "no_road":
				continue
			var score := n * 2
			if not ok:
				score -= 1   # an access road (or a lane) first
			if score <= best_score:
				continue
			if score > best_score:
				best_score = score
				best = t
	w.cache[key] = [w.day(), best]
	return best


## Chains the bot builds once unlocked, raw material first.
const CHAINS: Array = [["clay_pit", "brickworks"], ["iron_mine", "smithy"], ["sheep_farm", "weaver"], ["sand_pit", "glassworks"],
	["iron_mine", "coal_mine", "steel_mill"], ["coal_mine", "factory"], ["coal_mine", "cement_works"]]
## [good, building, at most, build another below this stock].
const MORE_WHEN_SHORT: Array = [["bricks", "clay_pit", 3, 60], ["bricks", "brickworks", 3, 60], ["stone", "quarry", 4, 40],
	["steel", "iron_mine", 3, 40], ["steel", "coal_mine", 3, 40], ["steel", "steel_mill", 3, 40], ["concrete", "cement_works", 3, 60],
	["goods", "factory", 2, 20], ["wood", "woodcutter", 6, 40],
	# (coal feeds steel, concrete and goods at once: one mine per consumer)
	["concrete", "coal_mine", 5, 60], ["goods", "coal_mine", 6, 20]]


static func _sites_of(w: World, town: Town, id: String) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["sites"]:
		if (w.structures[sid] as Structure).type == id:
			n += 1
	return n


static func _site_of(w: World, town: Town, id: String) -> bool:
	for sid in SimTowns.index(w, town.id)["sites"]:
		if (w.structures[sid] as Structure).type == id:
			return true
	return false


## The provider for a coverage kind at the town's stage (hospitals and
## stations where the small early services no longer reach far enough).
static func _provider(w: World, town: Town, kind: String) -> String:
	match kind:
		"health":
			if _can_build(town, "hospital") and _count(w, town, "hospital") > 0:
				return "hospital"
		"market":
			if _can_build(town, "department_store") and _count(w, town, "power_plant") > 0:
				return "department_store"
		"transport":
			if _can_build(town, "tram_stop") and SimCoverage.homes_share(w, town.id, "power").x > 0 and _count(w, town, "rail_station") > 0:
				return "tram_stop"
		"safety":
			return "police_station" if _count(w, town, "police_station") < _count(w, town, "fire_station") else "fire_station"
	return str(COVERAGE_PROVIDER[kind])


## Dense homes when the next stage needs people or home levels the named
## residents can't give (stage 7+): a new tenement / apartment block /
## highrise / skyscraper of the best unlocked kind.
static func _dense_home(w: World, town: Town, req: Dictionary) -> String:
	if town.tier < Town.Tier.INDUSTRIAL_CITY:
		return ""
	var need_people := int(req.get("people", 0)) > SimProgress.population(w, town)
	var short_levels := false
	var levels: Dictionary = req.get("home_levels", {})
	for lv in levels:
		if SimHomes.lots_at_level(w, town, int(lv)) < int(levels[lv]):
			short_levels = true
	if not need_people and not short_levels:
		return ""
	for sid in SimTowns.index(w, town.id)["sites"]:
		if SimCatalog.is_home(SimCatalog.building((w.structures[sid] as Structure).type)):
			return ""   # one new home at a time
	for id in ["skyscraper", "highrise", "apartment", "tenement"]:
		if _can_build(town, id) and _affordable(w, town, id):
			return id
	return ""


## A chain workshop only after its raw material is dug (deposits exist).
static func _chain_ready(w: World, town: Town, id: String) -> bool:
	var raw := {"brickworks": ["clay_pit"], "smithy": ["iron_mine"], "weaver": ["sheep_farm"], "glassworks": ["sand_pit"],
		"steel_mill": ["iron_mine", "coal_mine"], "factory": ["coal_mine"], "cement_works": ["coal_mine", "quarry"]}
	for r in raw.get(id, []):
		# (a site without that deposit buys the material from traders)
		# (nor wait while the raw building finds no land today: the workshop
		# the next stage asks for comes first, its material is bought)
		if _count(w, town, str(r)) == 0 and _deposit_in_reach(w, town, str(r)) and not _skipped(w, town, str(r)):
			return false
	return true


## Whether a raw-material building's deposit (economy.md §6b.1) lies on the
## town's land; true for buildings that need none.
static func _deposit_in_reach(w: World, town: Town, id: String) -> bool:
	var kind := str(SimCatalog.building(id).get("needs_nearby", ""))
	if not SimDeposits.KINDS.has(kind):
		return true
	for d in w.deposits:
		if str(d["kind"]) == kind and Vector2((d["tile"] as Vector2i) - town.center).length() <= float(town.radius + int(d["radius"])):
			return true
	return false


## Buys stone, wood or tools from a visiting trader when the town runs low
## and has no way to make them (no quarry, woodcutter or workshop), keeping
## half the treasury.
static func buy_materials(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not SimEconomy.trader_present(w, town):
		return out
	var makers := {"stone": "quarry", "wood": "woodcutter", "tools": "workshop", "bricks": "brickworks", "steel": "steel_mill",
		"concrete": "cement_works"}
	var short := SimEconomy.site_shortfall(w, town)
	makers["food"] = ""
	# Materials of the home level the next stage asks for (upgrades wait for stock).
	var upgrade_goods := {}
	var hl: Dictionary = SimProgress.stage_req(mini(town.tier + 1, SimProgress.open_top())).get("home_levels", {})
	for lv in hl:
		if SimHomes.lots_at_level(w, town, int(lv)) < int(hl[lv]):
			var d := SimHomes.level_def(int(lv))
			for g in (d.get("upgrade_per_tile", {}) as Dictionary).keys() + (d.get("upgrade_per_lot", {}) as Dictionary).keys():
				upgrade_goods[str(g)] = true
	for g in ["food", "stone", "wood", "tools", "bricks", "steel", "concrete", "goods"]:
		# Food whenever it runs out (a famine empties a city in weeks).
		if g == "food":
			if town.food_days >= 3.0 or town.population == 0:
				continue
		# The later materials only for a site that waits for them (even with
		# a workshop of their own: a slow chain must not stall a landmark).
		elif g in ["bricks", "steel", "concrete", "goods"]:
			var need := int(short.get(g, 0))
			if upgrade_goods.has(g):
				need = maxi(need, 30)   # home upgrades the next stage needs
			if need <= 0 or SimTowns.stock(town, g) >= need:
				continue
		elif SimTowns.stock(town, g) >= (5 if g == "tools" else 20) 				or (_count(w, town, str(makers[g])) > 0 and town.treasury < 2000):
			continue   # (a rich town buys even what it makes: its makers fall behind)
		var n := 5 if g == "tools" else (30 if g == "food" else 20)
		# (what the trader carries: a trader with 10 steel sells no 20)
		n = mini(n, int((town.trader.get("stock", {}) as Dictionary).get(g, 0)))
		if g != "food" and town.treasury < 3 * SimCoins.upkeep_per_day(w, town):
			continue   # the upkeep first (closed services lose their coverage)
		while n > 0 and SimEconomy.trade_quote(town, g, n) > town.treasury / 2:
			n -= 1
		if n <= 0:
			continue
		var cmd := {"type": "trade", "town": town.id, "good": g, "amount": n}
		if bool(SimCommands.validate(w, town.founder_player if town.founder_player != 0 else 1, cmd)["ok"]):
			out.append(cmd)
			return out
	return out


## Whether the town's land has enough trees ("forest") or rock ("rock") for
## a woodcutter or quarry somewhere (cached per nature revision).
static func in_reach(w: World, town: Town, kind: String) -> bool:
	var key := "reach_%s_%d" % [kind, town.id]
	var sig := "%d_%d_%d" % [town.radius, w.nature_revision, w.terrain_revision]
	var hit: Array = w.cache.get(key, [])
	if not hit.is_empty() and str(hit[0]) == sig:
		return bool(hit[1])
	var need := SimCatalog.bali("nearby.forest_min_trees", 6) if kind == "forest" else SimCatalog.bali("nearby.rock_min_tiles", 3)
	var n := 0
	var trees := w.tree_mask()
	var rocks := w.rock_mask()
	var r := town.radius + SimCatalog.bali("nearby.%s_radius" % kind, 8)
	for y in range(town.center.y - r, town.center.y + r + 1):
		for x in range(town.center.x - r, town.center.x + r + 1):
			if not w.in_bounds(x, y):
				continue
			var i := w.index(x, y)
			if kind == "forest" and trees[i] != 0:
				n += 1
			elif kind == "rock" and (rocks[i] != 0 or w.ground[i] == World.Ground.ROCK):
				n += 1
	var ok := n >= need * 2
	w.cache[key] = [sig, ok]
	return ok


## Stock minus what open sites still need must cover the cost (at the
## difficulty's prices). The first woodcutter is always worth staking out:
## its wood and stone can be gathered by hand when a site waits for them
## (deadlock gathering, economy.md §4), so a start that spent its wood
## never stays stuck.
static func _affordable(w: World, town: Town, building_id: String) -> bool:
	if building_id == "woodcutter" and _count(w, town, building_id) == 0:
		return true
	var fee := SimCoins.build_fee(w, town, building_id)
	if fee > town.treasury:
		return false
	if SimCatalog.is_landmark(SimCatalog.building(building_id)):
		return true   # built phase by phase: materials come as they are made
	# Saving up for the stage's landmark (its coins grow with the stages):
	# only the bare necessities and the stage's own buildings meanwhile.
	var lm := SimProgress.landmark_for_stage(town.tier)
	var lm_fee := SimCoins.build_fee(w, town, lm) if not lm.is_empty() else 0
	if fee > lm_fee / 20 and not lm.is_empty() and _count(w, town, lm) == 0 and _can_build(town, lm) \
			and lm_fee > town.treasury - fee \
			and not building_id in ["farm_field", "cottage", "woodcutter", "well", "quarry"] \
			and not (SimProgress.stage_req(town.tier + 1).get("buildings", []) as Array).has(building_id):
		return false
	# A rich town stakes the site out and buys what it lacks from traders
	# (buy_materials serves waiting sites).
	if town.treasury >= 2000:
		return true
	# Buildings the next stage asks for are staked out early: the waiting
	# site gets its stone gathered by hand before quarries exist.
	if (SimProgress.stage_req(town.tier + 1).get("buildings", []) as Array).has(building_id) and _count(w, town, building_id) == 0:
		return true
	var cost: Dictionary = SimDifficulty.scaled_cost(w, building_id)
	for g in cost:
		var reserved := 0
		for sid in SimTowns.index(w, town.id)["sites"]:
			var s: Structure = w.structures[sid]
			reserved += int(SimConstruction.cost_of(s).get(g, 0)) - int(s.delivered.get(g, 0))
		if SimTowns.stock(town, str(g)) - reserved < int(cost[g]):
			return false
	return true


## Lays a straight road from the town centre outward in the least-built
## direction, starting where the existing road ends. Returns the commands.
static func extend_roads(w: World, town: Town, length: int, near := Vector2i(-1, -1)) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]
	var start := SimRng.hash_ints(town.id, w.tick / 60) % dirs.size()
	for k in dirs.size():
		var d := dirs[(start + k) % dirs.size()]
		var t := town.center
		var step := 0
		# Walk along existing road.
		while step < town.radius and _is_road(w, t + d):
			t += d
			step += 1
		var placed := 0
		while placed < length and step < town.radius:
			var nt := t + d
			if not bool(SimCommands.check_placement(w, town, "road_dirt", nt, 0)["ok"]):
				break
			out.append({"type": "place_blueprint", "building": "road_dirt", "tile": nt, "rotation": 0, "town": town.id})
			t = nt
			step += 1
			placed += 1
			# Cross streets every 7 tiles on straight streets, so the land
			# between them stays reachable once homes line the roads.
			if step % 7 == 0 and (d.x == 0 or d.y == 0):
				for side: Vector2i in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
					var c := nt
					for i in 6:
						c += side
						if Vector2(c - town.center).length() > float(town.radius) 								or not bool(SimCommands.check_placement(w, town, "road_dirt", c, 0)["ok"]):
							break
						out.append({"type": "place_blueprint", "building": "road_dirt", "tile": c, "rotation": 0, "town": town.id})
		if placed >= 3:
			return out
		out.clear()
	# Every radial street reached the edge: side streets off the existing
	# roads open the land between them (balance pass, stream modern).
	# Every road tile of the town's land (laid roads and the old trails).
	var roads: Array[Vector2i] = []
	for y in range(town.center.y - town.radius, town.center.y + town.radius + 1):
		for x in range(town.center.x - town.radius, town.center.x + town.radius + 1):
			if w.in_bounds(x, y) and _is_road(w, Vector2i(x, y)) and Vector2(Vector2i(x, y) - town.center).length() <= float(town.radius):
				roads.append(Vector2i(x, y))
	if roads.is_empty():
		return out
	if near.x >= 0:
		# Side streets where a service is wanted: the nearest roads first.
		roads.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var da := Vector2(a - near).length_squared()
			var db := Vector2(b - near).length_squared()
			return da < db if da != db else (a.y < b.y or (a.y == b.y and a.x < b.x)))
	# Every road tile gets a try (cottages line the old trails, so the
	# nearest ones are often walled in), nearest to the want first.
	var off := 0 if near.x >= 0 else absi(SimRng.hash_ints(town.id, w.tick / 60))
	for k in mini(roads.size(), 400):
		var rt: Vector2i = roads[(k + off) % roads.size()]
		for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			# Leave a lot's depth (3 tiles) along the road before turning off.
			if _is_road(w, rt + d) or _is_road(w, rt - d):
				continue
			var t := rt
			var placed := 0
			while placed < length:
				var nt := t + d
				if Vector2(nt - town.center).length() > float(town.radius) \
						or not bool(SimCommands.check_placement(w, town, "road_dirt", nt, 0)["ok"]):
					break
				out.append({"type": "place_blueprint", "building": "road_dirt", "tile": nt, "rotation": 0, "town": town.id})
				t = nt
				placed += 1
			if placed >= 4:
				return out
			out.clear()
	return out


static func _is_road(w: World, t: Vector2i) -> bool:
	if not w.in_bounds(t.x, t.y):
		return false
	var g := w.ground[w.index(t.x, t.y)]
	if g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
		return true
	var s := w.structure_at(t.x, t.y)
	return s != null and SimCatalog.is_road(SimCatalog.building(s.type))
