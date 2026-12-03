class_name SimHooks
extends RefCounted
## Extension points for other systems (ECON: coverage, beauty, faith,
## miracles, goals). SIM calls these; the defaults are neutral so the life
## simulation runs on its own. Keep them pure and deterministic, return
## plain data, and keep them cheap: happiness_modifiers runs hourly per
## person, attractiveness_terms daily per town.


## Extra happiness terms for one person: [{ "label": String, "value": float }]
## (e.g. "+8 lovely garden nearby", "-15 no water within reach").
static func happiness_modifiers(_world: World, _person: Person) -> Array[Dictionary]:
	return []


## Extra attractiveness terms for a town (0..100 scale contributions):
## [{ "label": String, "value": float }] (coverage, beauty, recent miracles).
static func attractiveness_terms(_world: World, _town: Town) -> Array[Dictionary]:
	return []


## Whether `tile` is served by a building with `coverage[kind]` (e.g.
## "health" for the healer). Default: any finished building of the town whose
## coverage radius reaches the tile. ECON may replace it with coverage grids.
static func has_coverage(world: World, town_id: int, tile: Vector2i, kind: String) -> bool:
	for sid in SimTowns.index(world, town_id)["all"]:
		var s: Structure = world.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		var cov: Dictionary = SimCatalog.building(s.type).get("coverage", {})
		if cov.has(kind):
			var r := float(cov[kind])
			if Vector2(s.tile + s.footprint / 2 - tile).length_squared() <= r * r:
				return true
	return false
