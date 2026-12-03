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
## (well, storehouse), the next tier's buildings and room for newcomers.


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
	if (idx["sites"] as Array).size() >= 3:
		return out
	var want := _next_building(w, town, style)
	if want.is_empty():
		return out
	if not _affordable(w, town, want):
		return out
	var near := town.center
	if want == "farm_field" or want == "woodcutter":
		near = town.center + Vector2i(SimRng.hash_ints(town.id, w.tick) % 13 - 6, SimRng.hash_ints(w.tick, town.id) % 13 - 6)
	# A failed search is remembered until something changes (structures,
	# terrain, territory): bots call this every hour.
	var miss_key := "nospot_%d_%s" % [town.id, want]
	var sig := "%d_%d_%d" % [w.structures_revision, w.terrain_revision, town.radius]
	var spot: Dictionary = {"ok": false}
	if str(w.cache.get(miss_key, "")) != sig:
		spot = SimSetup.find_spot(w, town, want, near, town.radius)
		if not bool(spot["ok"]) and want != "farm_field" and want != "woodcutter":
			w.cache[miss_key] = sig
	if bool(spot["ok"]):
		out.append({"type": "place_blueprint", "building": want, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	elif (idx["roads"] as Array).size() < 12 + 2 * ((idx["all"] as Array).size() - (idx["roads"] as Array).size()):
		# No spot near a road: open up new land (bounded, so a town never
		# lays roads forever when something simply can't be built).
		out.append_array(extend_roads(w, town, 8))
	return out


## Accepts waiting settlers who will find a bed (greedy also takes families
## into tents while food is plentiful); lets the others move on.
static func answer_settlers(w: World, town: Town, style: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g: Dictionary in w.pending_settlers.get(town.id, []):
		var fits := SimMigration.group_fits(w, town, g)
		# Greedy also takes people into tents when it can build them a home soon.
		var bold := style == "greedy" and town.homeless == 0 and town.food_days > 4.0 			and SimTowns.stock(town, "wood") >= 20
		if (fits and town.food_days > 1.5) or bold:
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


## Rebuilds a full cottage as a house once the Village can afford it
## (one upgrade at a time).
static func maybe_upgrade(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if town.tier < Town.Tier.VILLAGE or SimTowns.stock(town, "wood") < 60 or SimTowns.stock(town, "stone") < 40:
		return out
	for sid in SimTowns.index(w, town.id)["sites"]:
		if not (w.structures[sid] as Structure).upgrade_from.is_empty():
			return out
	var loads := SimTowns.home_loads(w, town.id)
	for sid in SimTowns.index(w, town.id)["homes"]:
		var s: Structure = w.structures[sid]
		var load: Vector2i = loads.get(sid, Vector2i.ZERO)
		if s.type == "cottage" and load.x >= int(SimCatalog.building("cottage").get("beds", 4)):
			var cmd := {"type": "upgrade", "structure": sid, "building": "house"}
			if bool(SimCommands.validate(w, town.founder_player if town.founder_player != 0 else 1, cmd)["ok"]):
				out.append(cmd)
				return out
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
	if farms == 0:
		return "farm_field"
	if cutters == 0 and in_reach(w, town, "forest"):
		return "woodcutter"
	if town.homeless > homes_planned * 3:
		return "cottage"
	if _count(w, town, "quarry") == 0 and SimTowns.stock(town, "stone") < 60 and in_reach(w, town, "rock"):
		return "quarry"
	if town.food_days < 6.0 and farms < 1 + pop / 6:
		return "farm_field"
	if style == "passive":
		return ""
	if _count(w, town, "workshop") == 0 and SimTowns.stock(town, "tools") < 6:
		return "workshop"
	if SimTowns.stock(town, "wood") < 30 and _count(w, town, "woodcutter") < 1 + pop / 15 and in_reach(w, town, "forest"):
		return "woodcutter"
	if SimTowns.free_beds(w, town) < 2 and town.food_days > 3.0 and SimTowns.stock(town, "wood") >= 40:
		return "cottage"   # room for newcomers
	if pop >= 8 and _count(w, town, "well") == 0:
		return "well"
	if pop >= 8 and _count(w, town, "storehouse") == 0:
		return "storehouse"
	if town.tier >= Town.Tier.VILLAGE:
		# What the Town tier asks for, then services people enjoy.
		for b in ["market", "school", "chapel", "tavern", "healer", "mill_bakery"]:
			if _count(w, town, b) == 0:
				return b
	if town.tier >= Town.Tier.TOWN and _count(w, town, "town_hall") == 0:
		return "town_hall"
	if SimTowns.stock(town, "wood") > 60 and _count(w, town, "garden") < pop / 8:
		return "garden"
	return ""


## Buys stone, wood or tools from a visiting trader when the town runs low
## and has no way to make them (no quarry, woodcutter or workshop), keeping
## half the treasury.
static func buy_materials(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not SimEconomy.trader_present(w, town):
		return out
	var makers := {"stone": "quarry", "wood": "woodcutter", "tools": "workshop"}
	for g in ["stone", "wood", "tools"]:
		if SimTowns.stock(town, g) >= (5 if g == "tools" else 20) or _count(w, town, str(makers[g])) > 0:
			continue
		var n := 5 if g == "tools" else 20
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
static func extend_roads(w: World, town: Town, length: int) -> Array[Dictionary]:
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
		if placed >= 3:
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
