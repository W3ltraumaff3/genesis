class_name KitEras
extends RefCounted
## Dispatch for the non-home buildings of the later eras (graphics.md §8):
## production chains and camp (KitWorks), services and civic buildings
## (KitCivic, also the substation and metro station), linear networks
## (KitLines: avenues).

const WORKS := ["tent", "campfire", "clay_pit", "brickworks", "iron_mine", "smithy", "sand_pit", "glassworks", "sheep_farm",
	"weaver", "factory", "coal_mine", "steel_mill", "power_plant", "cement_works"]
const CIVIC := ["guild_hall", "library", "aqueduct", "rail_station", "hospital", "tram_stop", "department_store", "fire_station",
	"police_station", "office", "university", "stadium", "park_plaza", "substation", "metro_station"]
const LINES := ["road_avenue"]
const IDS := WORKS + CIVIC + LINES


static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, opts: Dictionary) -> void:
	if WORKS.has(type):
		KitWorks.build(c, type, w, d, stage, opts)
	elif CIVIC.has(type):
		KitCivic.build(c, type, w, d, stage, opts)
	else:
		KitLines.build(c, type, w, d, stage, int(opts.get("links", -1)))
