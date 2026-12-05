class_name SimMerge
extends RefCounted
## Growing together (economy.md §6b.6): two towns whose territories touch
## and that are linked by road may become one, when the gods of both agree.
## The town with the higher stage stays; everything of the other moves in.


static func cv(key: String, fallback: Variant) -> Variant:
	return SimEconData.get_value("economy.coop.merge." + key, fallback)


## Territories touch (with coop.merge.slack tiles to spare).
static func touching(a: Town, b: Town) -> bool:
	return Vector2(a.center - b.center).length() <= float(a.radius + b.radius + int(cv("slack", 2)))


## "" when the two towns may merge now, else a code.
static func merge_code(w: World, a: Town, b: Town) -> String:
	if a == null or b == null:
		return "no_town"
	if a.id == b.id:
		return "same_town"
	if not touching(a, b):
		return "not_touching"
	if not SimTrade.connected(w, a, b):
		return "not_linked"
	return ""


static func find(w: World, id: int) -> Dictionary:
	for m in w.merges:
		if int(m["id"]) == id:
			return m
	return {}


static func pending(w: World, a: int, b: int) -> Dictionary:
	for m in w.merges:
		if (int(m["town"]) == a and int(m["other"]) == b) or (int(m["town"]) == b and int(m["other"]) == a):
			return m
	return {}


## Validation of propose_merge.
static func check_propose(w: World, player: int, c: Dictionary) -> Dictionary:
	var a: Town = w.towns.get(int(c.get("town", 0)))
	var b: Town = w.towns.get(int(c.get("other", 0)))
	if a == null or b == null:
		return SimCoop.fail("no_town")
	if not SimDeals.may_deal(w, player, a):
		return SimCoop.fail("not_your_town")
	var code := merge_code(w, a, b)
	if not code.is_empty():
		return SimCoop.fail(code)
	if not pending(w, a.id, b.id).is_empty():
		return SimCoop.fail("merge_pending")
	if str(c.get("name", "")).strip_edges().length() > SimCommands.MAX_NAME:
		return SimCoop.fail("bad_name")
	return SimCommands.result(true)


static func propose(w: World, player: int, c: Dictionary) -> Dictionary:
	var a: Town = w.towns[int(c["town"])]
	var b: Town = w.towns[int(c["other"])]
	var name := str(c.get("name", "")).strip_edges()
	if SimDeals.may_deal(w, player, b):
		var kept := merge(w, a, b, name)
		return SimCommands.result(true, "", {"id": 0, "town": kept.id, "merged": true})
	var m := {"id": SimEcon.next_id(w), "town": a.id, "other": b.id, "by": player, "name": name, "created": w.tick,
		"expires": w.tick + int(cv("days", 3)) * World.TICKS_PER_DAY}
	w.merges.append(m)
	SimEcon.event(w, "merge_proposed", b.id, "%s proposes to grow together with %s%s" % [a.name, b.name,
		(" as %s" % name) if not name.is_empty() else ""], [], [], {"merge": m["id"], "town": a.id, "other": b.id})
	return SimCommands.result(true, "", {"id": m["id"], "merged": false})


## Validation of accept_merge / cancel_merge.
static func check_answer(w: World, player: int, c: Dictionary, how: String) -> Dictionary:
	var m := find(w, int(c.get("merge", 0)))
	if m.is_empty():
		return SimCoop.fail("no_merge")
	var a: Town = w.towns.get(int(m["town"]))
	var b: Town = w.towns.get(int(m["other"]))
	if how == "accept":
		if not SimDeals.may_deal(w, player, b):
			return SimCoop.fail("not_your_town")
		var code := merge_code(w, a, b)
		if not code.is_empty():
			return SimCoop.fail(code)
		return SimCommands.result(true)
	if not SimDeals.may_deal(w, player, a) and not SimDeals.may_deal(w, player, b):
		return SimCoop.fail("not_yours")
	return SimCommands.result(true)


static func answer(w: World, c: Dictionary, how: String) -> Dictionary:
	var m := find(w, int(c["merge"]))
	w.merges.erase(m)
	var a: Town = w.towns.get(int(m["town"]))
	var b: Town = w.towns.get(int(m["other"]))
	if how == "accept":
		var kept := merge(w, a, b, str(m.get("name", "")))
		return SimCommands.result(true, "", {"town": kept.id, "merged": true})
	if a != null and b != null:
		SimEcon.event(w, "merge_declined", a.id, "%s and %s stay apart for now" % [a.name, b.name], [], [], {"merge": m["id"]})
	return SimCommands.result(true, "", {"merged": false})


## Daily: proposals nobody answered expire.
static func expire(w: World) -> void:
	for m in w.merges.duplicate():
		if int(m["expires"]) <= w.tick or not w.towns.has(int(m["town"])) or not w.towns.has(int(m["other"])):
			w.merges.erase(m)


## The town that stays: the higher stage, ties the lower id.
static func keeper(a: Town, b: Town) -> Town:
	if a.tier != b.tier:
		return a if a.tier > b.tier else b
	return a if a.id < b.id else b


## Merges two towns into one and returns the town that stays.
static func merge(w: World, a: Town, b: Town, name: String = "") -> Town:
	var keep := keeper(a, b)
	var gone := b if keep == a else a
	var old_names := "%s and %s" % [a.name, b.name]
	SimEconomy.reconcile(w)
	# People, households, structures.
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.town_id == gone.id:
			p.town_id = keep.id
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == gone.id:
			hh.town_id = keep.id
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.town_id == gone.id:
			s.town_id = keep.id
		# Contributions from the absorbed town now come from within.
		if s.contributions.has(str(gone.id)):
			var into: Dictionary = s.contributions.get(str(keep.id), {})
			var from: Dictionary = s.contributions[str(gone.id)]
			for g in from:
				into[g] = int(into.get(g, 0)) + int(from[g])
			s.contributions.erase(str(gone.id))
			if s.town_id != keep.id:
				s.contributions[str(keep.id)] = into
	# Stores, coins, faith and books.
	for g in gone.stock:
		SimTowns.add_stock(keep, str(g), int(gone.stock[g]), "")
	keep.treasury += gone.treasury
	gone.treasury = 0
	keep.faith += gone.faith
	for k in gone.ledger:
		keep.ledger[k] = int(keep.ledger.get(k, 0)) + int(gone.ledger[k])
	for k in gone.stats:
		var v: Variant = gone.stats[k]
		if not keep.stats.has(k):
			keep.stats[k] = v
		elif typeof(v) == TYPE_INT and typeof(keep.stats[k]) == TYPE_INT and not str(k).begins_with("tier_up_tick"):
			keep.stats[k] = int(keep.stats[k]) + int(v)
	keep.immigration_progress += gone.immigration_progress
	keep.festival_until = maxi(keep.festival_until, gone.festival_until)
	keep.last_festival_tick = maxi(keep.last_festival_tick, gone.last_festival_tick)
	keep.petitions.append_array(gone.petitions)
	var done: Array = keep.goals.get("done", [])
	for gid in gone.goals.get("done", []):
		if not done.has(gid):
			done.append(gid)
	if not keep.goals.is_empty():
		keep.goals["done"] = done
	# Gods: both keep acting here and keep their faith rules.
	for g in SimDeals.gods_of(gone):
		if g != keep.founder_player and not keep.co_gods.has(g):
			keep.co_gods.append(g)
	keep.co_gods.sort()
	# Territory covering both.
	var d := Vector2(gone.center - keep.center).length()
	var want := mini(int(cv("max_radius", 70)), int(ceil(d)) + gone.radius)
	if want > keep.radius:
		keep.radius_bonus += want - keep.radius
		keep.radius = want
	keep.merged_from.append({"id": gone.id, "name": gone.name, "site": gone.site_id, "tick": w.tick})
	keep.merged_from.append_array(gone.merged_from)
	if not name.is_empty():
		keep.name = name
	_remap_world(w, keep, gone)
	w.towns.erase(gone.id)
	w.navs.erase(gone.id)
	w.navs.erase(keep.id)
	w.cache.clear()
	w.structures_revision += 1
	w.mark_people_changed()
	SimEconomy._money(w)["expected"] = SimEconomy.money_total(w)
	SimTowns.hourly(w, keep)
	SimEcon.event(w, "towns_merged", keep.id, "%s grew together into one town: %s" % [old_names, keep.name], [], [],
		{"town": keep.id, "gone": gone.id})
	return keep


## Every other reference to the absorbed town follows it.
static func _remap_world(w: World, keep: Town, gone: Town) -> void:
	for f in w.feuds:
		if int(f.get("town", 0)) == gone.id:
			f["town"] = keep.id
	if w.pending_settlers.has(gone.id):
		var list: Array = w.pending_settlers.get(keep.id, [])
		for g in w.pending_settlers[gone.id]:
			g["town"] = keep.id
			list.append(g)
		w.pending_settlers[keep.id] = list
		w.pending_settlers.erase(gone.id)
	for pid in w.player_homes.keys():
		if int(w.player_homes[pid]) == gone.id:
			w.player_homes[pid] = keep.id
	if int(w.scenario.get("town", 0)) == gone.id:
		w.scenario["town"] = keep.id
	# Caravans: between the two they arrive at once; others follow.
	var keep_c: Array[Dictionary] = []
	for c in w.caravans:
		if int(c["from"]) == gone.id:
			c["from"] = keep.id
		if int(c["to"]) == gone.id:
			c["to"] = keep.id
		if int(c.get("pay_to", 0)) == gone.id:
			c["pay_to"] = keep.id
		if int(c["from"]) == keep.id and int(c["to"]) == keep.id:
			if not str(c["good"]).is_empty() and int(c["amount"]) > 0:
				if c.has("structure"):
					SimContrib.arrive(w, c, keep)
				else:
					SimTowns.add_stock(keep, str(c["good"]), int(c["amount"]), "")
			keep.treasury += int(c["coins"])
			continue
		keep_c.append(c)
	w.caravans = keep_c
	# Deals and contracts: between the two they end; others follow.
	for list: Array[Dictionary] in [w.deals, w.contracts]:
		for d in list.duplicate():
			for k in ["from", "to", "side"]:
				if int(d.get(k, 0)) == gone.id:
					d[k] = keep.id
			if int(d["from"]) == int(d["to"]):
				list.erase(d)
	for m in w.merges.duplicate():
		if int(m["town"]) == gone.id or int(m["other"]) == gone.id:
			w.merges.erase(m)
	for tid in w.towns:
		var t: Town = w.towns[tid]
		t.shared_cut.erase(gone.id)


## A site whose town grew into another (it counts as taken).
static func site_absorbed(w: World, site_id: int) -> bool:
	for tid in w.towns:
		for m in (w.towns[tid] as Town).merged_from:
			if int(m.get("site", -1)) == site_id:
				return true
	return false
