class_name VehicleEra
extends RefCounted
## Era of a town for the view's vehicles (graphics.md §8): the ten stages
## (plans/PROGRESSION_PLAN.md §2, stage index in `Town.tier`) map to an era by
## `SimCatalog.ERAS`; the traffic code only ever asks for an era index.
##
##   stage 0-4  medieval (camp .. town)
##   stage 5    early modern (city)
##   stage 6    industrial (industrial city: rail)
##   stage 7    electric (electric city: trams, first cars)
##   stage 8-9  modern (metropolis, megacity: buses, monorail)

enum { MEDIEVAL, EARLY_MODERN, INDUSTRIAL, ELECTRIC, MODERN }

const NAMES := ["medieval", "early_modern", "industrial", "electric", "modern"]
const MAX_STAGE := 9


## The stage -> era mapping is the progression's (`SimCatalog.ERAS`, the same
## table as `VillagerEra.era_for_stage`); this only turns its name into an index.
static func of_stage(stage: int) -> int:
	var eras: Array[String] = SimCatalog.ERAS
	return maxi(0, NAMES.find(eras[clampi(stage, 0, eras.size() - 1)]))


## The town's stage index (`Town.tier` holds it; a later `Town.stage` field wins).
static func town_stage(town: Object) -> int:
	if town == null:
		return 0
	var s: Variant = town.get("stage")
	if s is int:
		return clampi(int(s), 0, MAX_STAGE)
	var t: Variant = town.get("tier")
	return clampi(int(t), 0, MAX_STAGE) if t is int else 0


static func of_town(town: Object) -> int:
	return of_stage(town_stage(town))


static func name_of(era: int) -> String:
	return NAMES[clampi(era, 0, NAMES.size() - 1)]


# --- what drives on the roads ------------------------------------------------------

## Ambient road vehicles per era: kind -> weight. `min_stage` rows below gate
## a few medieval kinds (no covered wagons in a camp).
const ROAD_MIX := [
	{"hand_cart": 5.0, "ox_cart": 2.0, "horse_cart": 2.0, "covered_wagon": 1.0},
	{"hand_cart": 2.0, "horse_cart": 3.0, "carriage": 3.0, "coach": 2.0, "covered_wagon": 1.0},
	{"hand_cart": 1.0, "horse_cart": 2.0, "carriage": 2.0, "coach": 1.5, "dray": 3.0, "bicycle": 0.5},
	{"bicycle": 3.0, "early_car": 4.0, "early_lorry": 2.0, "dray": 1.0, "carriage": 0.7},
	{"car": 10.0, "van": 2.0, "bus": 0.6, "lorry": 0.8, "bicycle": 2.0},
]
const MIN_STAGE := {"horse_cart": 2, "covered_wagon": 3, "ox_cart": 1}

## Vehicles per resident, per era (a medieval town has a few carts, a
## megacity streets full of cars).
const PER_CAPITA := [0.07, 0.09, 0.11, 0.15, 0.2]
## At most one vehicle per this many road tiles of the town.
const TILES_PER_VEHICLE := [12.0, 10.0, 9.0, 8.0, 7.0]
## Per-town cap at quality 1.0 (High).
const TOWN_CAP := [8, 14, 24, 48, 110]
## Share of vehicles that start parked at a kerb.
const PARKED_SHARE := [0.1, 0.12, 0.15, 0.25, 0.3]


static func road_mix(stage: int) -> Dictionary:
	var era := of_stage(stage)
	var out := {}
	var mix: Dictionary = ROAD_MIX[era]
	for k in mix:
		if era == MEDIEVAL and stage < int(MIN_STAGE.get(k, 0)):
			continue
		out[k] = mix[k]
	return out


## How many ambient vehicles a town gets.
static func target_count(stage: int, population: int, road_tiles: int, quality_mult: float) -> int:
	var era := of_stage(stage)
	var by_pop := roundi(float(population) * PER_CAPITA[era] * quality_mult)
	var by_road := int(float(road_tiles) / TILES_PER_VEHICLE[era])
	var cap := roundi(float(TOWN_CAP[era]) * quality_mult)
	return maxi(0, mini(by_pop, mini(by_road, cap)))


## What a caravan of this town looks like: cart -> wagon -> dray -> lorry.
static func caravan_kind(stage: int) -> String:
	match of_stage(stage):
		MEDIEVAL:
			return "ox_cart" if stage < 2 else "covered_wagon"
		EARLY_MODERN:
			return "covered_wagon"
		INDUSTRIAL:
			return "dray"
		ELECTRIC:
			return "early_lorry"
	return "lorry"


## Consist of a train on a rail line: [locomotive, car, car, ...].
static func train_consist(stage: int, seed_v: int) -> Array[String]:
	var era := of_stage(stage)
	var goods := (seed_v & 1) == 1
	var out: Array[String] = []
	if era >= MODERN:
		out.assign(["emu_cab", "emu_car", "emu_car", "emu_cab_rear"])
	elif goods:
		out.assign(["steam_loco", "tender", "goods_wagon", "goods_wagon", "goods_wagon"])
	else:
		out.assign(["steam_loco", "tender", "rail_coach", "rail_coach"])
	return out


static func tram_consist(stage: int) -> Array[String]:
	var out: Array[String] = []
	if of_stage(stage) >= MODERN:
		out.assign(["tram_modern", "tram_modern_rear"])
	else:
		out.assign(["tram"])
	return out


static func monorail_consist() -> Array[String]:
	var out: Array[String] = []
	out.assign(["monorail_cab", "monorail_car", "monorail_cab_rear"])
	return out


## Lamps light up at night from this era on (medieval carts carry a lantern).
static func has_headlights(era: int) -> bool:
	return era >= ELECTRIC
