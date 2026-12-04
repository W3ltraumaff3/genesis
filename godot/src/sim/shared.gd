class_name SimShared
extends RefCounted
## Services shared with linked neighbour towns (economy.md §6b.5): a
## healer, school or chapel (later hospital, university, aqueduct, power,
## rail) also covers the homes of road-linked towns within its radius x
## `coop.shared.reach`, while its town allows it (Structure.shared). The
## served towns pay a share of the upkeep every day. Derived data lives in
## World.cache (transient); clients compute the same from synced state.


static func cv(key: String, fallback: Variant) -> Variant:
	return SimEconData.get_value("economy.coop.shared." + key, fallback)


## Catalog ids whose coverage may be shared.
static func buildings() -> Array[String]:
	var out: Array[String] = []
	for b in cv("buildings", ["healer", "school", "chapel"]):
		out.append(str(b))
	return out


static func is_shareable(s: Structure) -> bool:
	return s != null and buildings().has(s.type) and not (SimCatalog.building(s.type).get("coverage", {}) as Dictionary).is_empty()


## True when `b`'s homes may use `a`'s shared services: linked by a road of
## at most coop.shared.max_route tiles, borders open between rival gods, and
## `b` not cut off by `a` for unpaid fees.
static func serves(w: World, a: Town, b: Town) -> bool:
	if a == null or b == null or a.id == b.id or a.shared_cut.has(b.id):
		return false
	if w.mode == "rivals" and SimDeals.route_code(w, a, b) == "border_closed":
		return false
	var r := SimTrade.route(w, a, b)
	return bool(r["ok"]) and int(r["length"]) <= int(cv("max_route", 120))


## State the shared coverage depends on besides structures and roads.
static func _sig(w: World) -> String:
	var parts: Array[String] = ["%d|%d|%s" % [w.structures_revision, w.road_revision, w.mode]]
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		parts.append("%d:%s:%s:%d" % [tid, t.shared_cut, t.policies.get("trade_open", true), t.co_gods.size()])
	return ",".join(parts)


## { home id: { kind: provider town id } } for every home served from a
## neighbour town (cached until structures, roads or cuts change).
static func _table(w: World) -> Dictionary:
	if w.towns.size() < 2:
		return {}
	var cached: Dictionary = w.cache.get("shared_cov", {})
	# Cheap check first: the full signature is built at most once per tick.
	var cuts := 0
	for tid in w.towns:
		var t: Town = w.towns[tid]
		cuts = cuts * 31 + t.shared_cut.size() * 7 + (1 if bool(t.policies.get("trade_open", true)) else 0)
		for c in t.shared_cut:
			cuts = cuts * 31 + c
	var quick := "%d|%d|%d|%d" % [w.tick, w.structures_revision, w.road_revision, cuts]
	if not cached.is_empty() and str(cached["quick"]) == quick:
		return cached["homes"]
	var sig := _sig(w)
	if not cached.is_empty() and str(cached["sig"]) == sig:
		cached["quick"] = quick
		return cached["homes"]
	var homes := {}
	var reach := float(cv("reach", 1.5))
	var ids := World.sorted_ids(w.towns)
	for aid in ids:
		var a: Town = w.towns[aid]
		var providers: Array[Structure] = []
		for sid in SimTowns.index(w, aid)["all"]:
			var s: Structure = w.structures[sid]
			if s.state == Structure.State.DONE and s.shared and is_shareable(s):
				providers.append(s)
		if providers.is_empty():
			continue
		for bid in ids:
			var b: Town = w.towns[bid]
			if not serves(w, a, b):
				continue
			for hid in SimTowns.index(w, bid)["homes"]:
				var h: Structure = w.structures[hid]
				var mid := Vector2(h.tile + h.footprint / 2)
				for s in providers:
					var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5)
					var cov: Dictionary = SimCatalog.building(s.type).get("coverage", {})
					for k in cov:
						var r := float(cov[k]) * reach
						if c.distance_to(mid) <= r or c.distance_to(Vector2(h.entrance)) <= r:
							var e: Dictionary = homes.get(hid, {})
							if not e.has(k):
								e[k] = aid
								homes[hid] = e
	w.cache["shared_cov"] = {"sig": sig, "quick": quick, "homes": homes}
	return homes


## Kinds a home gets from neighbour towns: { kind: provider town id }.
static func extra(w: World, home_id: int) -> Dictionary:
	return _table(w).get(home_id, {})


## The home's own coverage plus what neighbours share (a copy only when it changes).
static func apply(w: World, home_id: int, own: Dictionary) -> Dictionary:
	var ex := extra(w, home_id)
	if ex.is_empty():
		return own
	var out := own.duplicate()
	for k in ex:
		out[k] = true
	return out


## Homes of town `b` a single provider covers (any shared kind).
static func _served_by(w: World, s: Structure, b: Town) -> int:
	var n := 0
	var reach := float(cv("reach", 1.5))
	var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5)
	var cov: Dictionary = SimCatalog.building(s.type).get("coverage", {})
	var r := 0.0
	for k in cov:
		r = maxf(r, float(cov[k]))
	if b.id != s.town_id:
		r *= reach
	for hid in SimTowns.index(w, b.id)["homes"]:
		var h: Structure = w.structures[hid]
		if c.distance_to(Vector2(h.tile + h.footprint / 2)) <= r or c.distance_to(Vector2(h.entrance)) <= r:
			n += 1
	return n


## Every provider town's fees at once (tests, old saves' first day).
static func daily(w: World) -> void:
	for aid in World.sorted_ids(w.towns):
		bill(w, w.towns[aid])


## Once a day per provider town `a` (its own minute): the towns its shared
## buildings serve pay their share of the upkeep. A town that can't pay in
## full pays what it has and is cut off from `a`'s services for a day.
static func bill(w: World, a: Town) -> void:
	if w.towns.size() < 2 or a == null:
		return
	a.shared_cut.clear()
	SimEconomy.reconcile(w)
	var ids := World.sorted_ids(w.towns)
	var per_home := int(cv("fee_per_home", 1))
	var fees := {}
	for sid in SimTowns.index(w, a.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE or not s.shared or not is_shareable(s):
			continue
		var others := {}
		var total := 0
		for bid in ids:
			var b: Town = w.towns[bid]
			if bid != a.id and not serves(w, a, b):
				continue
			var n := _served_by(w, s, b)
			total += n
			if bid != a.id and n > 0:
				others[bid] = n
		if others.is_empty():
			continue
		var upkeep := int(SimCatalog.building(s.type).get("upkeep", 0))
		for bid in others:
			var fee := 0
			if upkeep > 0:
				fee = int(ceil(float(upkeep) * float(others[bid]) / float(maxi(1, total))))
			else:
				fee = per_home * int(others[bid])
			fees[bid] = int(fees.get(bid, 0)) + fee
	for bid in World.sorted_ids(fees):
		var b: Town = w.towns[bid]
		var fee := int(fees[bid])
		var paid := mini(fee, b.treasury)
		if paid > 0:
			b.treasury -= paid
			a.treasury += paid
			SimEconomy.book(b, "service_fee_out", paid)
			SimEconomy.book(a, "service_fee_in", paid)
		if paid < fee:
			a.shared_cut.append(b.id)
			SimEcon.event(w, "service_cut", b.id, "%s could not pay %d coins for %s's services and is cut off for a day" % [b.name,
				fee, a.name], [], [], {"from": a.id, "to": b.id, "fee": fee})
	SimEconomy._money(w)["expected"] = SimEconomy.money_total(w)


## Towns a shared building serves now (besides its own): [town id].
static func served_towns(w: World, s: Structure) -> Array[int]:
	var out: Array[int] = []
	if s == null or not s.shared or not is_shareable(s) or s.state != Structure.State.DONE:
		return out
	var a: Town = w.towns.get(s.town_id)
	for bid in World.sorted_ids(w.towns):
		var b: Town = w.towns[bid]
		if bid != s.town_id and serves(w, a, b) and _served_by(w, s, b) > 0:
			out.append(bid)
	return out


## Validation of set_sharing.
static func check(w: World, player: int, c: Dictionary) -> Dictionary:
	var s: Structure = w.structures.get(int(c.get("structure", 0)))
	if s == null:
		return SimCoop.fail("no_structure")
	if not is_shareable(s):
		return SimCoop.fail("not_service")
	if not SimDeals.may_deal(w, player, w.towns.get(s.town_id)):
		return SimCoop.fail("not_your_town")
	return SimCommands.result(true)


static func set_sharing(w: World, c: Dictionary) -> Dictionary:
	var s: Structure = w.structures[int(c["structure"])]
	s.shared = bool(c.get("enabled", true))
	w.structures_revision += 1
	return SimCommands.result(true, "", {"enabled": s.shared})
