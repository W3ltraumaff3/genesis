class_name SimTrade
extends RefCounted
## Several towns (economy.md §6): road routes, prices by scarcity,
## caravans, migration desirability and founding new towns.

const NEAR := 8
const PATH_STEP := 4
const JUMP := 1   ## 8-neighbourhood: rivers are crossed on bridges


# --- Routes -----------------------------------------------------------------------

static func _is_road(w: World, i: int) -> bool:
	var g := w.ground[i]
	if g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
		return true
	# Bridges carry roads over water; railways carry caravans too (§16d).
	if w.occupancy.size() == w.ground.size() and w.occupancy[i] != 0:
		var s: Structure = w.structures.get(w.occupancy[i])
		if s == null or s.state != Structure.State.DONE:
			return false
		if g == World.Ground.WATER:
			return s.type == "bridge"
		return SimCatalog.track_kind(SimCatalog.building(s.type)) == "rail"
	return false


static func _is_rail(w: World, i: int) -> bool:
	if w.occupancy.size() != w.ground.size() or w.occupancy[i] == 0:
		return false
	var s: Structure = w.structures.get(w.occupancy[i])
	return s != null and s.state == Structure.State.DONE and SimCatalog.track_kind(SimCatalog.building(s.type)) == "rail"


## Road route between two towns: { ok, length, path: PackedVector2Array }
## (BFS over road ground, gaps up to JUMP tiles for fords and diagonal
## trails; cached per terrain revision).
static func route(w: World, a: Town, b: Town) -> Dictionary:
	var key := "route_%d_%d" % [mini(a.id, b.id), maxi(a.id, b.id)]
	var cached: Dictionary = w.cache.get(key, {})
	if not cached.is_empty() and int(cached["rev"]) == w.road_revision:
		return cached
	var out := _bfs(w, a.center, b.center)
	out["rev"] = w.road_revision
	w.cache[key] = out
	return out


static func _bfs(w: World, from: Vector2i, to: Vector2i) -> Dictionary:
	var parent := {}
	var queue: Array[int] = []
	for y in range(from.y - NEAR, from.y + NEAR + 1):
		for x in range(from.x - NEAR, from.x + NEAR + 1):
			if w.in_bounds(x, y) and _is_road(w, w.index(x, y)):
				var i := w.index(x, y)
				parent[i] = -1
				queue.append(i)
	var head := 0
	var goal := -1
	# Trails run diagonally and cross rivers at fords: neighbours within
	# JUMP tiles count as linked.
	var dirs: Array[Vector2i] = []
	for dy in range(-JUMP, JUMP + 1):
		for dx in range(-JUMP, JUMP + 1):
			if dx != 0 or dy != 0:
				dirs.append(Vector2i(dx, dy))
	dirs.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.length_squared() < b.length_squared())
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % w.size
		var y := i / w.size
		if absi(x - to.x) <= NEAR and absi(y - to.y) <= NEAR:
			goal = i
			break
		for d in dirs:
			var nx := x + d.x
			var ny := y + d.y
			if not w.in_bounds(nx, ny):
				continue
			var ni := w.index(nx, ny)
			if parent.has(ni) or not _is_road(w, ni):
				continue
			parent[ni] = i
			queue.append(ni)
	if goal < 0:
		return {"ok": false, "length": 0, "path": PackedVector2Array()}
	var tiles: Array[int] = []
	var cur := goal
	while cur >= 0:
		tiles.append(cur)
		cur = int(parent[cur])
	tiles.reverse()
	# Travel length: rail tiles count at 1 / rail_speed (economy.md §6).
	var rail := 0
	for t in tiles:
		if _is_rail(w, t):
			rail += 1
	var travel := float(tiles.size() - rail) + float(rail) / maxf(1.0, SimEconData.f("economy.trade.rail_speed", 3.0))
	var path := PackedVector2Array([Vector2(from)])
	for k in range(0, tiles.size(), PATH_STEP):
		path.append(Vector2(tiles[k] % w.size, tiles[k] / w.size))
	path.append(Vector2(to))
	return {"ok": true, "length": tiles.size(), "path": path, "rail": rail, "travel": roundi(travel)}


static func connected(w: World, a: Town, b: Town) -> bool:
	return bool(route(w, a, b)["ok"])


# --- Prices and caravans ---------------------------------------------------------

## Target stock of a good (5 days of food, or trade.target).
static func target(w: World, town: Town, good: String) -> int:
	if good == "food":
		return int(SimEconomy.food_need_per_day(w, town) * SimEconData.f("economy.trade.food_target_days", 5.0))
	return SimEconData.i("economy.trade.target." + good, 50)


## Local price: scarce goods are dear, plentiful ones cheap.
static func price(w: World, town: Town, good: String) -> float:
	var base := SimEconData.f("economy.prices." + good, 1.0)
	var t := float(maxi(1, target(w, town, good)))
	return base * clampf(t / float(maxi(1, SimTowns.stock(town, good))), 0.5, 2.5)


## 09:00: at most one caravan per connected pair, along the best price gap.
static func dispatch(w: World) -> void:
	var ids := World.sorted_ids(w.towns)
	if ids.size() < 2:
		return
	var min_gap := SimEconData.f("economy.trade.min_gap", 0.6)
	var size := SimEconData.i("economy.trade.caravan_size", 30)
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Town = w.towns[ids[i]]
			var b: Town = w.towns[ids[j]]
			if a.population == 0 or b.population == 0:
				continue
			if not bool(a.policies.get("trade_open", true)) or not bool(b.policies.get("trade_open", true)):
				continue
			var r := route(w, a, b)
			if not bool(r["ok"]):
				continue
			var best_gap := min_gap
			var best: Array = []
			for g in SimEconomy.GOODS:
				for pair: Array in [[a, b], [b, a]]:
					var src: Town = pair[0]
					var dst: Town = pair[1]
					var ps := price(w, src, g)
					var pd := price(w, dst, g)
					var gap := pd / maxf(0.01, ps) - 1.0
					var spare := SimTowns.stock(src, g) - target(w, src, g)
					var want := target(w, dst, g) - SimTowns.stock(dst, g)
					if gap > best_gap and spare > 0 and want > 0:
						best_gap = gap
						best = [src, dst, g, mini(size, mini(spare, want)), (ps + pd) * 0.5]
			if best.is_empty():
				continue
			_send(w, best[0], best[1], str(best[2]), int(best[3]), float(best[4]), int(r.get("travel", r["length"])))


static func _send(w: World, src: Town, dst: Town, good: String, amount: int, unit: float, length: int) -> void:
	SimEconomy.reconcile(w)
	while amount > 0 and int(ceil(float(amount) * unit)) > dst.treasury:
		amount -= 1
	if amount <= 0:
		return
	var coins := int(ceil(float(amount) * unit))
	var got := SimTowns.take_stock(src, good, amount)
	dst.treasury -= coins
	SimEconomy.book(dst, "trade_out", coins)
	var hours := maxf(1.0, float(length) / SimEconData.f("economy.trade.tiles_per_hour", 60.0))
	var c := {"id": SimEcon.next_id(w), "from": src.id, "to": dst.id, "good": good, "amount": got, "coins": coins,
		"depart": w.tick, "arrive": w.tick + int(hours * World.TICKS_PER_HOUR)}
	w.caravans.append(c)
	SimEcon.event(w, "caravan", src.id, "A caravan left %s for %s with %d %s" % [src.name, dst.name, got, good])
	SimEconomy._money(w)["expected"] = SimEconomy.money_total(w)


## Every 10 ticks: caravans that reached their destination unload and pay.
static func fine(w: World) -> void:
	if w.caravans.is_empty():
		return
	var keep: Array[Dictionary] = []
	for c in w.caravans:
		if w.tick < int(c["arrive"]):
			keep.append(c)
			continue
		var src: Town = w.towns.get(int(c["from"]))
		var dst: Town = w.towns.get(int(c["to"]))
		var kind := str(c.get("kind", "auto"))
		var good := str(c["good"])
		if dst != null and not good.is_empty() and int(c["amount"]) > 0:
			if c.has("structure"):
				SimContrib.arrive(w, c, dst)   # materials for a site (economy.md §6b.4)
			else:
				SimTowns.add_stock(dst, good, int(c["amount"]))
			dst.stats["imported_" + good] = int(dst.stats.get("imported_" + good, 0)) + int(c["amount"])
		# Coins go to `pay_to` (player deals), else to the seller (automatic trade).
		var payee: Town = w.towns.get(int(c.get("pay_to", 0)))
		if payee == null:
			payee = src if src != null else dst
		if payee != null:
			payee.treasury += int(c["coins"])
			SimEconomy.book(payee, "trade_in" if kind == "auto" else "deal_earned", int(c["coins"]))
		if src != null and kind == "auto":
			src.stats["exported_" + good] = int(src.stats.get("exported_" + good, 0)) + int(c["amount"])
	w.caravans = keep


## Caravan position in tile coordinates for VIEW (along the route).
static func caravan_pos(w: World, c: Dictionary) -> Vector2:
	var a: Town = w.towns.get(int(c["from"]))
	var b: Town = w.towns.get(int(c["to"]))
	if a == null or b == null:
		return Vector2.ZERO
	var path: PackedVector2Array = route(w, a, b)["path"]
	if path.size() < 2:
		return Vector2(a.center)
	if a.id > b.id:
		path.reverse()
	var t := clampf(float(w.tick - int(c["depart"])) / float(maxi(1, int(c["arrive"]) - int(c["depart"]))), 0.0, 1.0)
	var f := t * float(path.size() - 1)
	var k := mini(int(f), path.size() - 2)
	return path[k].lerp(path[k + 1], f - float(k))


# --- Migration ------------------------------------------------------------------

## 0..100: how good a place to live a town is (for migration choices).
static func desirability(w: World, town: Town) -> float:
	if town.population == 0:
		return 0.0
	var v := town.attractiveness * 0.4
	v += minf(15.0, float(SimEconomy.free_beds(w, town)) * 2.0)
	v += minf(10.0, float(SimEconomy.open_jobs(w, town)) * 1.5)
	v += clampf(town.food_days, 0.0, 10.0)
	v += float(town.stats.get("happiness", 50.0)) * 0.2
	var water := SimCoverage.homes_share(w, town.id, "water")
	if water.y > 0:
		v += 5.0 * float(water.x) / float(water.y)
	v += (SimCoverage.mean_home_beauty(w, town.id) - 50.0) * 0.1
	return clampf(v, 0.0, 100.0)


## A connected town clearly better for this household (0 = stay).
static func migration_target(w: World, from: Town, hh: Household) -> int:
	var here := desirability(w, from)
	var margin := SimEconData.f("economy.trade.migration_margin", 10.0)
	var best := 0
	var best_v := here + margin
	var size := SimTowns.members(w, hh).size()
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if t.id == from.id or (w.mode == "rivals" and t.founder_player != from.founder_player and not bool(t.policies.get("trade_open", true))):
			continue
		if SimEconomy.free_beds(w, t) < size or not connected(w, from, t):
			continue
		var v := desirability(w, t)
		if v > best_v:
			best_v = v
			best = tid
	return best


# --- Founding ----------------------------------------------------------------------

## Daughter towns (send_founders) are off since the 0.3.0 playtest: one
## settlement per player, its land grows with the stages (economy.md §6).
static func daughter_towns() -> bool:
	return bool(SimEconData.get_value("economy.found.daughter_towns", false))


static func check_founders(w: World, player: int, c: Dictionary) -> Dictionary:
	if not daughter_towns():
		return SimEconCommands.fail("one_settlement")
	var town: Town = w.towns.get(int(c.get("town", 0)))
	if town == null:
		return SimCommands.fail("no_town")
	if not SimCommands._may_act(w, player, town):
		return SimCommands.fail("not_your_town")
	if town.tier < SimEconData.i("economy.found.min_tier", 1):
		return SimEconCommands.fail("tier_too_low")
	var site := int(c.get("site", -1))
	if site < 0 or site >= w.town_sites.size():
		return SimCommands.fail("no_site")
	if SimSetup.is_reserved(w, site):
		return SimCommands.fail("site_reserved")
	if SimMerge.site_absorbed(w, site):
		return SimCommands.fail("site_taken")
	if SimSetup.town_spots_full(w):
		return SimCommands.fail("valley_full")
	var tile: Vector2i = w.town_sites[site]["tile"]
	for tid in w.towns:
		var t: Town = w.towns[tid]
		if t.site_id == site:
			return SimCommands.fail("site_taken")
		if Vector2(t.center - tile).length() < float(SimEconData.i("economy.found.min_distance", 30)):
			return SimCommands.fail("site_taken")
	var name := str(c.get("name", "")).strip_edges()
	if name.length() > SimCommands.MAX_NAME:
		return SimCommands.fail("bad_name")
	var hhs: Array = c.get("households", [])
	if hhs.is_empty():
		return SimEconCommands.fail("no_households")
	var people := 0
	for hid in hhs:
		var hh: Household = w.households.get(int(hid))
		if hh == null or hh.town_id != town.id:
			return SimEconCommands.fail("other_household")
		people += SimTowns.members(w, hh).size()
	if people == 0 or people >= town.population:
		return SimEconCommands.fail("no_households")
	var cart: Dictionary = c.get("cart", {})
	var need := SimEconData.d("economy.found.min_cart")
	for g in need:
		if int(cart.get(g, 0)) < int(need[g]):
			return SimEconCommands.fail("cart_too_small", "%d %s" % [int(need[g]), g])
	for g in cart:
		if not SimEconomy.GOODS.has(str(g)) or int(cart[g]) < 0:
			return SimEconCommands.fail("bad_good")
		if SimTowns.stock(town, str(g)) < int(cart[g]):
			return SimEconCommands.fail("not_enough_goods", "%s" % g)
	return SimCommands.result(true)


## Founds a new town at `site` with the households and the cart.
static func send_founders(w: World, player: int, c: Dictionary) -> Town:
	var from: Town = w.towns[int(c["town"])]
	SimSetup.ensure_player(w, player)
	var town := SimSetup._new_town(w, int(c["site"]), str(c.get("name", "")).strip_edges(), player)
	town.econ["init"] = true
	town.econ["meals_seen"] = 0
	town.econ["tier_seen"] = town.tier
	var cart: Dictionary = c["cart"]
	for g in cart:
		SimTowns.add_stock(town, str(g), SimTowns.take_stock(from, str(g), int(cart[g])))
	SimSetup.place_done(w, town, "stockpile", town.center, 8)
	for hid in c["households"]:
		relocate(w, w.households[int(hid)], town)
	# At least one builder in the new town.
	var has_builder := false
	for pid in SimTowns.residents(w, town.id):
		if (w.people[pid] as Person).profession == "builder":
			has_builder = true
	if not has_builder:
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			if p.stage == Person.Stage.ADULT:
				p.profession = "builder"
				break
	SimTowns.hourly(w, from)
	SimTowns.hourly(w, town)
	SimEcon.event(w, "founded", town.id, "Settlers from %s founded %s" % [from.name, town.name])
	return town


## Moves a household to another town at once: jobs and home are left
## behind (builders stay builders), members camp at the new town.
static func relocate(w: World, hh: Household, to: Town) -> void:
	hh.town_id = to.id
	hh.home_id = 0
	hh.tent = false
	hh.leaving_tick = -1
	hh.low_mood_days = 0
	hh.leave_reasons.clear()
	for pid in hh.member_ids:
		var p: Person = w.people.get(pid)
		if p == null or not p.alive:
			continue
		SimPeople.abort_action(w, p)
		var builder := p.profession == "builder" or p.profession == "hauler"
		SimTowns.take_job(w, p, 0)
		p.profession = "builder" if builder else ""
		p.town_id = to.id
		var t := SimSetup.camp_tile(w, to)
		p.pos = Vector2(t)
		p.prev_pos = p.pos
		p.camp_tile = t
		p.target_id = 0
		p.leaving = false
		p.status_note = ""
	SimSocial.end_feuds_of(w, hh.id)
	w.mark_people_changed()


## Instead of leaving the valley, an unhappy household moves to a clearly
## better town connected by road. Returns true when it moved.
static func try_move_instead_of_leaving(w: World, hh: Household) -> bool:
	var from: Town = w.towns.get(hh.town_id)
	if from == null:
		return false
	var dest := migration_target(w, from, hh)
	if dest == 0:
		return false
	var to: Town = w.towns[dest]
	var ids: Array = []
	for pid in hh.member_ids:
		ids.append(pid)
	relocate(w, hh, to)
	from.stats["moved_out"] = int(from.stats.get("moved_out", 0)) + ids.size()
	to.stats["moved_in"] = int(to.stats.get("moved_in", 0)) + ids.size()
	SimTowns.hourly(w, from)
	SimTowns.hourly(w, to)
	SimEcon.event(w, "moved_town", to.id, "The %s family moved from %s to %s" % [hh.name, from.name, to.name], ids, [hh.id],
		{"from": from.id, "to": to.id})
	return true
