# Economy, coverage, trade and difficulty (stream SIM-ECON)

Source of truth for `src/sim/{econ,econ_data,econ_commands,coverage,economy,trade,difficulty}.gd`, the hook implementations in `src/sim/hooks.gd` and the data files `src/data/{economy,difficulty}.json`.
Plan: `plans/CITY_BUILDER_PLAN.md` §4.1, §4.3, §4.6 (difficulty), §4.8. Faith, powers, goals, tiers, scenarios and rival gods: [`faith_and_goals.md`](faith_and_goals.md).

## 1. Files and entry points

| File | Class | Role |
|---|---|---|
| `econ.gd` | `SimEcon` | Orchestrator: `SimEcon.step(w)` once per tick (called by `Sim.step` after the hourly town bookkeeping); event/mood/memory helpers that use SIM-LIFE's `SimEvents` when present |
| `econ_data.gd` | `SimEconData` | Loads `economy.json`, `difficulty.json`, `powers.json`, `goals.json`, `scenarios.json` (cached, dotted-path access) |
| `econ_commands.gd` | `SimEconCommands` | Validation and execution of every command in §7 and in faith_and_goals.md; dispatched from the ECON section at the end of `commands.gd` |
| `coverage.gd` | `SimCoverage` | Coverage and beauty grids per town, per-home lookups (§2) |
| `economy.gd` | `SimEconomy` | Coins, wages, rent, taxes, market, traders, tools, production bonuses, food adjustment, alerts, ledger (§3-§5) |
| `trade.gd` | `SimTrade` | Road routes between towns, caravans, prices, founding towns, migration desirability (§6) |
| `difficulty.gd` | `SimDifficulty` | Presets and multipliers (§8) |
| `hooks.gd` | `SimHooks` | Extension points SIM-LIFE calls (§9) |

**Schedule inside `SimEcon.step(w)`** (all deterministic, iteration by ascending id):

- every tick: nothing unless a pass is due (cost ~0).
- every 10 ticks (`fine pass`): faith drain from prayers into god pools, production bonuses (tools, bakery, blessing) and builder tool bonus, caravan arrivals.
- hourly (`tick % 60 == 0`, after `SimTowns.hourly`): tools hand-out and wear, market purchases, coverage-based food security, alerts, ledger reconciliation, petitions expiry, trader arrival/departure, food-day correction for the difficulty.
- daily at 18:00: wages (market economy only), rent, taxes, household goods purchases.
- daily at 06:00: difficulty food adjustment, devotion drift, petitions, goals, scenario and rival checks, caravans dispatch.

## 2. Coverage and beauty

`SimCoverage.grid(w, town_id, kind) -> {origin: Vector2i, size: Vector2i, data: PackedByteArray}` for kinds `water, faith, market, health, school, bakery, fun` (catalog `coverage` radii) and `beauty`. Grids cover the town's territory window (`center ± radius + 4`, clamped to the world) and are rebuilt only when `structures_revision` (or the territory) changes; they live in `World.cache` (transient, never saved or synced; clients compute their own).

- Coverage value per tile: `0` = not served, else `1..255` = strength `255 * (1 - d / r)` of the strongest finished provider (distance from the footprint centre, Euclidean). Only finished (`DONE`) structures count.
- Beauty 0..100: base 30 + decoration (`beauty` field, falls off linearly over `beauty * 0.6 + 2` tiles), trees within 3 tiles (+2 each, max +12), water within 4 tiles (+8), paved roads (+1), minus industry noise (woodcutter, quarry, workshop, mill: -10 within 4 tiles; fields -2). A tile counts as "beautiful" at >= 70.
- Queries: `at(w, town_id, kind, tile) -> int`, `covered(w, town_id, kind, tile) -> bool`, `home(w, home_id) -> {water: bool, ..., beauty: int}` (sampled at the home entrance and footprint centre, cached per revision), `homes_share(w, town_id, kind) -> Vector2i(covered, total)`, `beautiful_tiles(w, town_id) -> int`, `overlay(w, town_id, kind) -> Image` (L8, for UI overlays).

## 3. Coins, the ledger and the two economies

Money lives in `Town.treasury` and `Household.purse` (ints) plus coins carried by caravans (`World.caravans[].coins`). Nothing creates coins except the explicit sources below; every flow is booked in `Town.ledger` (cumulative per town) and `World.econ.money` (world totals).

| Flow | From -> to | When |
|---|---|---|
| Start endowment (source) | outside -> treasury, purses | First econ pass of a town: `economy.json start.treasury` (if the town has 0) and `start.purse` per household; scaled by difficulty starting materials |
| Wages | treasury -> purse | Daily 18:00, market economy only: `wage_per_hour * hours worked` (work + build minutes since the last payday), minus wage tax |
| Wage tax | (kept by the treasury) | Same moment: `tax_rate[policy]` of the gross wage |
| Rent | purse -> treasury | Daily 18:00, housed households, `rent[policy]` coins |
| Market food | purse -> treasury | Hourly, households in market coverage whose pantry is below `market.pantry_target`: food moves stock -> pantry at `prices.food` |
| Household goods | purse -> treasury | Daily, purse above `market.goods_threshold`: `market.goods_price` coins for a "+4 new things at home" mood effect (2 days) |
| Trader sales/purchases (sink/source) | treasury <-> outside | Trader visits (§4): buying from the trader is a sink at a premium, selling surplus is a source at a discount |
| Caravans | treasury -> treasury | Inter-town trade (§6): coins move with the goods, conserved |
| Life events | `econ.money.life` | Anything else that changed the world's coins between two passes (emigration with the purse, festivals, inheritance by SIM-LIFE) is booked as `life` so the ledger always balances |

**Invariant (tested):** `Σ treasury + Σ purses + Σ caravan coins == money.start + money.trader_in - money.trader_out + money.life`. In the ECON branch alone `money.life` stays 0.

**Communal economy before the market.** Camp and hamlet villages work for the common store: no wages, no rent, people take food from the stock (SIM's `stock_pantry`/eat). The **market economy** switches on per town once a market is finished and staffed (Village tier unlock): wages, taxes, rent and purchases run from then on. Unpaid wages (empty treasury) are booked as `wages_owed` and give "-6 Wages unpaid" to the worker until paid.

**Policies** `Town.policies`: `tax` (`low`/`normal`/`high`: wage tax 10/20/30 %, rent 1/2/3 coins), `auto_trade` (bool, default true), `trade_open` (bool, default true; rival gods' borders). Command `set_policy`.

## 4. Traveling traders and tools

**Traders** visit each town every `trader.interval_days` days (staggered by town id) from 10:00 to 16:00 (`Town.trader = {until, sells: {good: price}, buys: {good: price}, stock: {good: n}}`). Prices: `prices[good] * trader.sell_premium * difficulty.trader_premium` when the town buys, `prices[good] * trader.buy_discount` when it sells. Buying always costs more than selling earns, so a round trip is a loss (no free money). With `auto_trade` the town buys what open sites need beyond the stock (at most `trader.budget_share` of the treasury) and food below 2 days, and sells surplus above `trader.surplus` thresholds (food above 8 days of need). Command `trade` buys or sells explicit amounts while a trader is present.

**Tools.** Every worker (job or builder) takes one tool from the stock (hourly, only stock beyond what open sites still need). A tool has `Person.tool` durability 100 and wears `tools.wear_per_hour` per hour of work or building; at 0 it is gone. Working with a tool is `tools.bonus` (+25 %) more productive.

**Production bonuses** (fine pass; the base output is SIM's `_work_tick`): for each person in a `work` act step the extra output `base_rate * (tool 0.25 + blessing 0.5 + bakery 0.5) * hours` is added to the workplace's `work_accum` (SIM turns it into goods, inputs included). `base_rate` follows SIM's formula (fertility for fields, half for teens/elders). Bakery: a farm field inside the `bakery` coverage of a mill with at least one baker. Builders with a tool add `0.25 * rate * hours` of construction work.

## 5. Food security and alerts

`Town.food_days` (SIM, hourly) is divided by the difficulty food multiplier. Food eaten is scaled by the difficulty daily: `meals today * (food_mult - 1)` is taken from (Hard) or returned to (Gentle) the stock, with a fractional carry.

`Town.alerts: Array[Dictionary]` (hourly, at most 6, most severe first): `{id, level: "info"|"warn"|"danger", text, causes: [String], fix: String}`. Text is the cause chain in one line, for example:

- `food`: "Food for 1.5 days: 2 of 4 farm slots empty; no free home for new settlers" (causes: empty farm slots, no farms, idle builders, low fertility, unhoused people, rations of the difficulty).
- `homeless`: "4 people without a home: build a cottage (waiting for 8 stone)".
- `materials`: "Building stalls: waiting for 12 stone; no quarry".
- `tools`: "No tools: workers produce 20% less; build a workshop".
- `water`: "3 homes without water: build a well".
- `wages`: "Treasury empty: 5 workers unpaid".
- `faith`: "Faith income is low: nobody prayed today".
- `mood`: "Mood is low (32): hunger, no water" (largest happiness reasons).

## 6. Several towns: routes, caravans, migration, founding

- **Routes:** two towns are connected when road ground (dirt or paved, including the old trails) links tiles next to both centres. `SimTrade.route(w, a, b) -> {ok, length, path}` (BFS over road tiles, cached per `terrain_revision`).
- **Prices by scarcity:** `SimTrade.price(w, town, good) = prices[good] * clamp(target / max(1, stock), 0.5, 2.5)`; target = 5 days of food or `trade.target[good]`.
- **Caravans** (daily 09:00, for each connected ordered pair with open trade): the good with the best price gap above `trade.min_gap` moves (up to `trade.caravan_size`, never below the source's own target) at the mean price. The buyer's treasury pays when the caravan leaves (coins travel with it), the seller gets the coins and the buyer the goods on arrival (`length / trade.tiles_per_hour` hours). `World.caravans: [{id, from, to, good, amount, coins, depart, arrive}]`; `SimTrade.caravan_pos(w, c)` interpolates along the route for VIEW.
- **Migration hook:** `SimHooks.town_desirability(w, town)` (0..100: attractiveness, free beds, jobs, food, coverage, beauty) and `SimTrade.migration_target(w, from_town, household) -> town id` (a connected town at least `trade.migration_margin` more desirable, 0 = none). SIM-LIFE performs the move.
- **Founding (`send_founders`)**: from a Hamlet+ town, one or more households and a cart (at least `found.min_cart`) set out to a free site; the new town is founded at once by the acting player with a stockpile, the cart in its stock and the households as its first residents (jobs and homes cleared, people placed at the camp). Rival gods may found more towns this way.

## 7. Commands (economy part)

| type | fields | effect |
|---|---|---|
| `configure_world` | `difficulty`? (`gentle`/`normal`/`hard`), `scenario`? | Difficulty any time (host); scenario and starting-material scaling only at tick 0. Logged, so replays reproduce it |
| `set_policy` | `town`, `policy` (`tax`/`auto_trade`/`trade_open`), `value` | Town policy |
| `trade` | `town`, `good`, `amount` (> 0 buy, < 0 sell) | With the trader present; prices as in §4 |
| `send_founders` | `town`, `site`, `households` [ids], `cart` {good: n}, `name`? | §6 |

Codes: `bad_difficulty, too_late, unknown_scenario, bad_policy, bad_value, no_trader, bad_good, bad_amount, not_enough_coins, not_enough_goods, trader_sold_out, tier_too_low, no_households, other_household, cart_too_small`.

## 8. Difficulty (`difficulty.json`, plan §4.6)

| | Gentle | Normal | Hard |
|---|---|---|---|
| Food consumption | x0.75 | x1 | x1.25 |
| Construction cost | x0.75 | x1 | x1.25 (`Structure.cost` fixed at placement) |
| Faith income | x1.5 | x1 | x0.75 |
| Emigration threshold (`SimHooks.emigration_mood`) | 15 | 25 | 35 |
| Immigration (attractiveness term) | +12 | 0 | -12 |
| Starting materials and coins | x1.5 | x1 | x0.75 |
| Trader premium | x0.85 | x1 | x1.2 |

`World.difficulty` holds the preset id; `SimDifficulty.mult(w, key)`.

## 9. Hooks (`hooks.gd`, called by SIM-LIFE)

- `happiness_modifiers(w, person) -> [{label, value}]`: water (-8 without, once the town has 8 people), faith coverage (+3/-3), market (+3), healer (+2), school for families with children (+3), fun (+3), beauty of the home (-4..+8), food security (-8 below 1 day), unpaid wages (-6), resentment of a god (-resentment/5), recent goods (+4).
- `attractiveness_terms(w, town) -> [{label, value}]`: services coverage share, beauty, recent miracles (+6) or smiting (-10), trade road (+3), difficulty (+12/0/-12).
- `has_coverage(w, town_id, tile, kind) -> bool`: grid lookup.
- `may_work_on(w, person, structure) -> bool`: rival gods only (faith_and_goals.md §6); also used in `SimConstruction.plan_task`.
- `emigration_mood(w) -> float`, `immigration_factor(w, town) -> float`, `town_desirability(w, town) -> float`, `tier_extra_ok(w, town, tier) -> bool` (3 generations for Town tier).

## 10. Balance results

See §11 (filled by `tools/balance_econ.gd`).
