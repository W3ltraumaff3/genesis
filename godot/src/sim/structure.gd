class_name Structure
extends RefCounted
## A building, road tile, field or decoration, from blueprint to finished.

enum State { PLANNED, BUILDING, DONE, RUIN }

var id: int = 0
var type: String = ""           ## id from res://src/data/buildings.json
var town_id: int = 0
var owner_player: int = 0       ## Session player id that placed it (0 = world/none)
var tile: Vector2i = Vector2i.ZERO   ## top-left tile of the footprint (unrotated)
var rotation: int = 0           ## quarter turns 0..3
var footprint: Vector2i = Vector2i.ONE  ## in tiles, after rotation
var state: int = State.PLANNED
var progress: float = 0.0       ## 0..1 construction progress while BUILDING
var stage: int = 0              ## visual stage: 0 stakes, 1 foundation, 2 frame, 3 done
var level: int = 1              ## home level 1..8 (simulation.md §14); 1 for other buildings
var variant_seed: int = 0       ## look variation for VIEW
var condition: float = 100.0    ## 0..100 wear
var delivered: Dictionary = {}  ## good id -> int delivered to the site

## --- SIM additions ----------------------------------------------------------

## Host-only bookkeeping NET must not sync (changes every work tick).
const NET_SKIP: Array[String] = ["work_accum"]

var entrance: Vector2i = Vector2i.ZERO  ## tile in front of the door (outside the footprint)
## ECON: materials this structure costs (difficulty-scaled at placement; {} =
## the catalog cost) and the end of a field blessing (tick, 0 = none).
var cost: Dictionary = {}
var blessed_until: int = 0
## ECON: consecrated by a god (shrine, chapel, or a garden/fountain made a holy site).
var consecrated: bool = false
var incoming: Dictionary = {}   ## good id -> int on the way to this site (reserved by haulers)
var priority: int = 0           ## higher builds first; prioritize_blueprint bumps it
var placed_tick: int = 0
var finished_tick: int = -1
var work_accum: float = 0.0     ## fractional production not yet added to the town stock
var graves: PackedInt32Array = PackedInt32Array()
## While an upgrade is being built: the type it was before ("" otherwise).
## Cancelling the upgrade restores it; residents stay throughout.
var upgrade_from: String = ""  ## cemetery: buried person ids in plot order
## --- Progression (simulation.md §14) -----------------------------------------
## Landmarks: the phase being built (0-based; buildings.json `phases`).
var phase: int = 0
## Joined homes: the original lots [[x, y, w, h], ...] (tiles, after
## rotation) that make up `footprint`; empty for a single lot.
var lots: Array = []
## Coins paid at placement (refunded when the blueprint is cancelled).
var fee_paid: int = 0
## Dense homes (level 5+, simulation.md §16b): tenants counted by number,
## not as Person objects, and their aggregate mood 0..100 (0 = none yet).
var tenants: int = 0
var tenant_mood: float = 0.0
## The Great Work (sky_spire, simulation.md §16f): faith offered for the
## current phase and the contributions per town and god:
## { faith: float, by_town: { town id: { good: n } }, faith_by: { player: n } }.
var great_work: Dictionary = {}
## CO-OP (economy.md §6b): a service building serves linked neighbour towns
## too while true (set_sharing); materials other towns sent: { town id: { good: n } }.
var shared: bool = true
var contributions: Dictionary = {}
