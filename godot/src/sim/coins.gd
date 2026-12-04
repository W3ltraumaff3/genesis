class_name SimCoins
extends RefCounted
## Coins that leave the valley (plan §2 "Coins", economy.md §3a): builders'
## fees at placement, daily upkeep of service and chain buildings, research
## and landmarks. All of it starts with the market economy: before the
## first market the settlement works communally (no wages, rent or taxes
## flow), so it pays with materials and labour only.
##
## An unpaid upkeep pauses every building with `upkeep` (no coverage, no
## output, no knowledge) until the next morning's payment succeeds: a clear
## alert, never a game over.


## True once coin costs apply to the town (its market runs).
static func active(w: World, town: Town) -> bool:
	return town != null and SimEconomy.market_on(w, town)


## The builders' fee of a new building (coins), 0 for homes, roads,
## decoration and before the market. Landmarks cost their landmarks.json price.
static func build_fee(w: World, town: Town, building_id: String) -> int:
	if not active(w, town):
		return 0
	var b := SimCatalog.building(building_id)
	if SimCatalog.is_landmark(b):
		return SimProgress.landmark_coins(w, town, building_id)
	var free: Array = SimEconData.get_value("economy.coins.fee_free_categories", ["homes", "roads", "decoration"])
	if free.has(str(b.get("category", ""))) or SimCatalog.is_field(b):
		return 0
	var f: Array = SimEconData.get_value("economy.coins.fee_stage_factor", [1.0])
	var k := float(f[clampi(int(b.get("tier_index", 0)), 0, f.size() - 1)]) if not f.is_empty() else 1.0
	return int(ceil(float(b.get("work_hours", 0.0)) * SimEconData.f("economy.coins.build_fee_per_hour", 0.5) * k))


## Daily upkeep of the town's finished buildings (coins per day).
static func upkeep_per_day(w: World, town: Town) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE:
			n += int(SimCatalog.building(s.type).get("upkeep", 0))
	return n


## Upkeep buildings are closed because the treasury could not pay.
static func paused(_w: World, town: Town) -> bool:
	return town != null and bool(town.econ.get("upkeep_paused", false))


## Whether a finished structure is closed for unpaid upkeep.
static func structure_paused(w: World, s: Structure) -> bool:
	if int(SimCatalog.building(s.type).get("upkeep", 0)) <= 0:
		return false
	return paused(w, w.towns.get(s.town_id))


## 06:50 daily: pays the upkeep. Short of coins: the services close for the
## day (alert), and reopen as soon as a morning's upkeep is paid again.
static func daily(w: World, town: Town) -> void:
	if not active(w, town):
		town.econ.erase("upkeep_paused")
		return
	var due := upkeep_per_day(w, town)
	var was := paused(w, town)
	if due <= 0 or town.treasury >= due:
		if due > 0:
			SimEconomy.spend(w, town, "upkeep", due)
		town.econ.erase("upkeep_paused")
		if was:
			w.structures_revision += 1   # coverage comes back
			SimEcon.event(w, "upkeep_paid", town.id, "%s pays its upkeep again: services reopen" % town.name)
		return
	town.econ["upkeep_paused"] = true
	town.econ["upkeep_due"] = due
	if not was:
		w.structures_revision += 1   # coverage goes away
		SimEcon.event(w, "upkeep_unpaid", town.id, "%s can't pay the upkeep (%d coins): services close until it can" % [town.name, due])
