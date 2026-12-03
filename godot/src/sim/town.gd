class_name Town
extends RefCounted
## A settlement. Several per world (plan §4.8).

enum Tier { CAMP, HAMLET, VILLAGE, TOWN }

var id: int = 0
var name: String = ""
var founder_player: int = 0     ## Session player id of the founding god (0 = none)
var center: Vector2i = Vector2i.ZERO
var tier: int = Tier.CAMP
var treasury: int = 0           ## coins
var stock: Dictionary = {}      ## good id -> int (food, wood, stone, tools)
var attractiveness: float = 0.0 ## 0..100

## --- SIM additions ----------------------------------------------------------

## Host-only bookkeeping NET must not sync.
const NET_SKIP: Array[String] = ["immigration_progress", "lod"]

var site_id: int = 0            ## index into World.town_sites (-1 = none)
var radius: int = 22            ## territory radius in tiles around `center`
var faith: float = 0.0          ## faith pool earned in this town (faith economy, plan §4.5)
var food_days: float = 0.0      ## food in stock / daily consumption (updated hourly)
var population: int = 0         ## living people (updated hourly)
var homeless: int = 0           ## people whose household has no home (updated hourly)
var founded_tick: int = 0
## Coarse-step hook (plan §4.8): 1 = full detail; N > 1 updates this town's
## people every N ticks with N-scaled time steps. Set by the host for towns
## no player is looking at. Deterministic for a given setting history.
var lod: int = 1
## Milestones and counters for goals (meals eaten, buildings finished, ...).
var stats: Dictionary = {}
## Explanation of `attractiveness`: [{ label, value }].
var attractiveness_terms: Array[Dictionary] = []
var immigration_progress: float = 0.0   ## settler groups owed (arrive at >= 1)
var festival_until: int = -1
var last_festival_tick: int = -100000
