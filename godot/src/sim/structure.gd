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
var level: int = 1              ## upgrades (cottage -> house)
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
## CO-OP (economy.md §6b): a service building serves linked neighbour towns
## too while true (set_sharing); materials other towns sent: { town id: { good: n } }.
var shared: bool = true
var contributions: Dictionary = {}
