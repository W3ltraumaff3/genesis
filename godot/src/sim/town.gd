class_name Town
extends RefCounted
## A settlement. Several per world (plan §4.8).

## Stages (plans/PROGRESSION_PLAN.md §2); ids in SimCatalog.TIER_IDS.
enum Tier { CAMP, HAMLET, VILLAGE, MARKET_TOWN, TOWN, CITY, INDUSTRIAL_CITY, ELECTRIC_CITY, METROPOLIS, MEGACITY }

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
const NET_SKIP: Array[String] = ["immigration_progress", "lod", "econ"]

var site_id: int = 0            ## index into World.town_sites (-1 = none)
var radius: int = 22            ## territory radius in tiles around `center`
var faith: float = 0.0          ## faith pool earned in this town (faith economy, plan §4.5)
## --- ECON additions (docs/specs/economy.md, faith_and_goals.md) ---
## Readable shortage chains, most severe first:
## [{ id, level: "info"|"warn"|"danger", text, causes: [String], fix }].
var alerts: Array[Dictionary] = []
## Prayers to the gods: [{ id, kind, text, person, household, god, created, expires, state, cost, power }].
var petitions: Array[Dictionary] = []
## Milestone goals: { active: [ids], done: [ids], progress: { id: value } }.
var goals: Dictionary = {}
## Policies: { tax: "low"|"normal"|"high", auto_trade: bool, trade_open: bool }.
var policies: Dictionary = {"tax": "normal", "auto_trade": true, "trade_open": true, "auto_upgrade_homes": false}
## Cumulative coin flows of this town (wages, rent, tax, market, trader_in, trader_out, ...).
var ledger: Dictionary = {}
## Traveling trader while present: { until, sells: {good: price}, buys: {good: price}, stock: {good: n} }.
var trader: Dictionary = {}
## Faith earned in this town over the last day (all gods), for UI.
var faith_per_day: float = 0.0
## ECON bookkeeping (market economy on, carries, counters).
var econ: Dictionary = {}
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
## --- Progression (plans/PROGRESSION_PLAN.md, simulation.md §14) ---------------
## Intermediate goods inside production chains (clay, ore, sand, wool):
## good id -> int. Never in costs, the materials bar, traders or trade.
var chain: Dictionary = {}
## The goods record (SimFlows, economy.md §3c): per day what each good came
## from and went to, workshops waiting for inputs, demand left unmet.
var flows: Dictionary = {}
## Research: { done: [tech ids], current: String, progress: { tech: float },
## bank: float (knowledge not yet spent), rev: int (bumped on changes) }.
var research: Dictionary = {}
## Chosen landmark bonuses: landmark id -> bonus id.
var landmark_bonus: Dictionary = {}
## --- CO-OP additions (economy.md §6b) ---
## Further gods of this town besides `founder_player` (after a merge): they act and decide here too.
var co_gods: Array[int] = []
## Extra territory radius from merges (kept when the stage changes the radius).
var radius_bonus: int = 0
## Towns merged into this one: [{ id, name, site, tick }] (their sites count as taken).
var merged_from: Array[Dictionary] = []
## Towns cut off from this town's shared services for a day (unpaid fees, SimShared).
var shared_cut: Array[int] = []
