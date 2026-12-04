# Economy, coverage, trade and difficulty (stream SIM-ECON)

Source of truth for `src/sim/{econ,econ_data,econ_commands,coverage,economy,trade,difficulty}.gd`, the hook implementations in `src/sim/hooks.gd` and the data files `src/data/{economy,difficulty}.json`.
Plan: `plans/CITY_BUILDER_PLAN.md` §4.1, §4.3, §4.6 (difficulty), §4.8. Faith, powers, goals, tiers, scenarios and rival gods: [`faith_and_goals.md`](faith_and_goals.md).

## 1. Files and entry points

| File | Class | Role |
|---|---|---|
| `econ.gd` | `SimEcon` | Orchestrator: `SimEcon.step(w)` once per tick (called by `Sim.step` after the hourly town bookkeeping); thin helpers over `SimEvents`/`SimSocial` (events, mood effects, memories, affection, feuds) |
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
- hourly (`tick % 60 == 0`, after `SimTowns.hourly`): tool hand-out, market purchases, deadlock gathering, alerts, ledger reconciliation, petitions, goals, trader arrival/departure, food-day correction for the difficulty, scenario win checks.
- daily at 18:00: wages (market economy only), rent, taxes, household goods purchases.
- daily, spread over the day (simulation.md §2): devotion drift and gossip per person with the life slots (06:01-19:58); difficulty food adjustment, scenario fail checks, rival standings and wins at 12:49. Caravans leave at 09:00, petitions appear at the town's petition hour (08:00-17:00).

## 2. Coverage and beauty

`SimCoverage.grid(w, town_id, kind) -> {origin: Vector2i, size: Vector2i, data: PackedByteArray}` for kinds `water, faith, market, health, school, bakery, fun, running_water, transport, power, safety` (catalog `coverage` radii; power lines and monorail tiles stamp `power_reach` / `transport_reach` under the rules of simulation.md §15d; closed buildings (unpaid upkeep, no power) stamp nothing) and `beauty`. Grids cover the town's territory window (`center ± radius + 4`, clamped to the world) and are rebuilt only when `structures_revision` (or the territory) changes; they live in `World.cache` (transient, never saved or synced; clients compute their own).

- Coverage value per tile: `0` = not served, else `1..255` = strength `255 * (1 - d / r)` of the strongest finished provider (distance from the footprint centre, Euclidean). Only finished (`DONE`) structures count.
- Beauty 0..100: base 30 + decoration (`beauty` field, falls off linearly over `beauty * 0.6 + 2` tiles), trees within 3 tiles (+2 each, max +12), water within 4 tiles (+8), paved roads (+1), minus industry noise (woodcutter, quarry, workshop, mill: -10 within 4 tiles; fields -2). A tile counts as "beautiful" at >= 70.
- Queries: `at(w, town_id, kind, tile) -> int`, `covered(w, town_id, kind, tile) -> bool`, `home(w, home_id) -> {water: bool, ..., beauty: int}` (sampled at the home entrance and footprint centre, cached per revision), `homes_share(w, town_id, kind) -> Vector2i(covered, total)`, `beautiful_tiles(w, town_id) -> int`, `overlay(w, town_id, kind) -> Image` (L8, for UI overlays).

## 3. Coins, the ledger and the two economies

Money lives in `Town.treasury` and `Household.purse` (ints) plus coins carried by caravans (`World.caravans[].coins`). Nothing creates coins except the explicit sources below; every flow is booked in `Town.ledger` (cumulative per town) and `World.econ.money` (world totals).

| Flow | From -> to | When |
|---|---|---|
| Start endowment (source) | outside -> treasury, purses | First econ pass of a town: coins SIM already gave it (`wagon.treasury`, `big_valley.treasury`) count as start, else `economy.json start.treasury`; `start.purse` per household with an empty purse, scaled by the difficulty's starting factor |
| Wages | treasury -> purse | Daily 18:00, market economy only: `wage_per_hour` (0.8) x hours worked (work + build minutes since the last payday), minus wage tax; unpaid net wages are owed (`Person.wages_owed`), paid first later and never taxed twice |
| Wage tax | (kept by the treasury) | Same moment: `tax_rate[policy]` of the gross wage |
| Rent | purse -> treasury | Daily 18:00, housed households, `rent[policy]` coins |
| Market food | purse -> treasury | Hourly, households in market coverage whose pantry is below `market.pantry_target`: food moves stock -> pantry at `prices.food` |
| Household goods | purse -> treasury | Daily, purse above `market.goods_threshold` and **goods in the town stock**: one unit of goods leaves the stock for `market.goods_price` coins and a "+4 new things at home" mood effect (2 days). Goods come from the weaver and glassworks (stage 6) or from traders; with a market, auto-trade keeps `market.goods_keep` (8) in stock |
| Builders' fee (sink) | treasury -> outside | Placing a workshop, service, farm building or landmark once the market runs (§3a) |
| Upkeep (sink) | treasury -> outside | Daily 06:50, buildings with `upkeep` (§3a) |
| Research (sink) | treasury -> outside | Starting a tech once the market runs (`tech.json coins`) |
| Market bonus (source) | outside -> treasury | Payday: `market_income` effect (landmark, tech, guild hall) x the day's rent and wage tax, booked `market_bonus` |
| Tenants (source) | outside -> treasury | Payday 18:00 (market economy): tenants' rent `tenant_rent`, their goods purchases `tenant_goods`, offices' `business` coins (simulation.md §15b), booked as `bonus_in` |
| Crime (sink) | treasury -> outside | Daily 12:49 from the electric city on: 3 coins per 100 tenants without safety coverage, booked `crime` |
| Trader sales/purchases (sink/source) | treasury <-> outside | Trader visits (§4): buying from the trader is a sink at a premium, selling surplus is a source at a discount |
| Caravans | treasury -> treasury | Inter-town trade (§6): coins move with the goods, conserved |
| Life events | `econ.money.life` | Anything else that changed the world's coins between two passes (emigration with the purse, festivals, inheritance by SIM-LIFE) is booked as `life` so the ledger always balances |

**Invariant (tested):** `Σ treasury + Σ purses + Σ caravan coins == money.start + money.trader_in - money.trader_out + money.life - money.spent + money.bonus_in`. `SimEconomy.spend(w, town, key, n)` / `mint` / `refund` book the sinks and sources (town ledger keys are negative for spending: `construction`, `upkeep`, `research`). In the ECON branch alone `money.life` stays 0.

**Communal economy before the market.** Camp, hamlet and village work for the common store: no wages, no rent, people take food from the stock (SIM's `stock_pantry`/eat). The **market economy** switches on per town once a market is finished and staffed (a market town unlock, stage 4): wages, taxes, rent and purchases run from then on. Unpaid wages (empty treasury) are booked as `wages_owed` and give "-6 Wages unpaid" to the worker until paid.

**Policies** `Town.policies`: `tax` (`low`/`normal`/`high`: wage tax 10/20/30 %, rent 1/2/3 coins), `auto_trade` (bool, default true), `trade_open` (bool, default true; rival gods' borders). Command `set_policy`.

### 3a. Coins that leave the valley: fees, upkeep, research, landmarks (plan §2 "Coins")

All of it starts **with the market economy** (`SimCoins.active` = `market_on`): before the first market there is no wage, rent or tax flow, so coin costs would only drain the start purse and freeze the communal stages; they pay with materials and labour instead. From the market on, the treasury is what the tax and rent policy fills, and these costs make that policy a real trade-off:

- **Builders' fee** at placement (`SimCoins.build_fee`): `ceil(work_hours x coins.build_fee_per_hour (0.5) x coins.fee_stage_factor[stage of the building])` (factor 1.0 up to stage 4, 1.25 town, 1.5 city, later 2-3.5). Homes, roads, decoration and fields are free (`fee_free_categories`; homes are paid with materials only, also their upgrades). Landmarks cost their `landmarks.json coins` instead (clock tower 120, cathedral 300, observatory 500; later 900-5000). The blueprint fails with `not_enough_coins (N needed)` when the treasury is short; `Structure.fee_paid` is refunded when the blueprint is cancelled.
- **Upkeep** (`buildings.json upkeep`, coins per day; healer, tavern, market, clay pit, iron mine, sand pit, sheep farm 1; school, chapel, town hall, brickworks, smithy, glassworks, weaver 2; aqueduct, guild hall, library, cathedral, observatory 3; stages 7-10: coal mine 2, tram stop 2, department store 3, rail station 4, factory 4, fire and police station 4, office 4, steel mill 5, cement works 5, hospital 6, stadium 6, power plant 8, university 8; landmarks 7-10 4-8). `SimCoins.daily` (06:50) pays the sum. Short of coins: `Town.econ.upkeep_paused` - every building with upkeep closes (no coverage, no production, no knowledge, residents "-4 Services closed"), a danger alert "Treasury can't pay the upkeep", events `upkeep_unpaid` / `upkeep_paid`. The next morning it tries again; no game over.
- **Research** costs `tech.json coins` when the tech is started (once per tech, `Town.research.paid`).

### 3b. Materials, goods and chains (plan §2 "Goods budget")

The player manages at most eight materials (`SimCatalog.GOODS`): food, wood, stone, tools, **goods**, **bricks** (stage 5), steel (7), concrete (9). Prices (`economy.json prices`): goods 4, bricks 5, steel 12, concrete 6; traders stock goods 16 and bricks 20. **Intermediates** (`SimCatalog.CHAIN_GOODS`: clay, ore, sand, wool, coal) live in `Town.chain`, never in `Town.stock`, costs, the trader, caravans or the HUD; `SimTowns.stock/add_stock/take_stock` route them there, and only the chain buildings' panels show them.

| Chain | Raw (deposit) | Workshop | Output |
|---|---|---|---|
| Bricks | `clay_pit` (clay; near water) | `brickworks` (2 clay + 1 wood) | bricks |
| Iron tools | `iron_mine` (ore; near rock) | `smithy` (recipe `smithy_tools`: 2 ore + 1 wood, 0.5 per worker-hour) | tools; tech `smelting` adds `tool_bonus` +0.1 |
| Goods (cloth) | `sheep_farm` (wool) | `weaver` (recipe `cloth`: 2 wool) | goods |
| Goods (glassware) | `sand_pit` (sand; near rivers) | `glassworks` (recipe `glassware`: 2 sand + 1 wood) | goods |
| Steel (stage 7) | `iron_mine` (ore) + `coal_mine` (coal; near rock) | `steel_mill` (recipe `steel`: 1 ore + 1 coal) | steel |
| Goods (factory, stage 7) | `coal_mine` + woodcutters | `factory` (recipe `factory_goods`: 1 coal + 1 wood) | goods |
| Concrete (stage 9) | `quarry` (stone) + `coal_mine` | `cement_works` (recipe `concrete`: 1 stone + 1 coal) | concrete |

Production entries: `balance.json production.<good>` or `production.recipes.<recipe>` for buildings with a `recipe`. Deposits: `SimDeposits.site_ok(w, kind, tile, footprint)` (one replaceable function; co-op resource sites will place uneven deposits). Running water is a coverage service (`aqueduct`, kind `running_water`), not a stock. Level 4 homes use `goods_per_day` (0.25 per lot) from the stock; without it their residents get "-4 No goods for our fine home".

## 4. Traveling traders and tools

**Traders** visit each town every `trader.interval_days` days (staggered by town id) from 10:00 to 16:00 (`Town.trader = {until, sells: {good: price}, buys: {good: price}, stock: {good: n}}`). Prices: `prices[good] * trader.sell_premium * difficulty.trader_premium` when the town buys, `prices[good] * trader.buy_discount` when it sells. Buying always costs more than selling earns, so a round trip is a loss (no free money). With `auto_trade` the town sells surplus above `trader.surplus` thresholds (food above 8 days of need) and buys what open sites need beyond the stock (at most `trader.budget_share` of the treasury). Food is never bought automatically (a neglected town must still feel hunger): the player buys it, or anything else, with `trade` while a trader is present.

**Tools.** Hourly, workers (job or builder, ascending id) are equipped (`Person.has_tool`) with the stock's spare tools (beyond what open sites still need). Tools in use stay in the stock; each hour of work or building with a tool wears `tools.wear_per_hour` (1 %) of a tool, and every whole worn tool leaves the stock (`stats.tools_worn`). Working with a tool is `tools.bonus` (+25 %) more productive.

**Deadlock gathering.** When a site has waited `scavenge.wait_hours` (8) for wood (stone) the town has none of and there is no finished woodcutter (quarry), idle adults and builders gather `scavenge.wood` 0.5 (`scavenge.stone` 0.5) units each per work hour (stream modern's balance pass: fieldstones are the hamlet's only stone until the village's quarry; the hamlet's cottages and woodcutters cost no stone, the well 6, the shrine 10, the Stone Circle 26) until the stock is no longer empty: a way out of a dead start, too slow to replace production.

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

- **Routes:** two towns are connected when road ground (dirt or paved, including the old trails), bridges or finished rail tiles link tiles next to both centres; a caravan's travel time counts rail tiles at a third (`economy.trade.rail_speed` 3), so a railway between towns makes trade faster (simulation.md §15d). `SimTrade.route(w, a, b) -> {ok, length, path}` (BFS over road tiles, cached per `terrain_revision`).
- **Prices by scarcity:** `SimTrade.price(w, town, good) = prices[good] * clamp(target / max(1, stock), 0.5, 2.5)`; target = 5 days of food or `trade.target[good]`.
- **Caravans** (daily 09:00, for each connected ordered pair with open trade): the good with the best price gap above `trade.min_gap` moves (up to `trade.caravan_size`, never below the source's own target) at the mean price. The buyer's treasury pays when the caravan leaves (coins travel with it), the seller gets the coins and the buyer the goods on arrival (`length / trade.tiles_per_hour` hours). `World.caravans: [{id, from, to, good, amount, coins, depart, arrive}]`; `SimTrade.caravan_pos(w, c)` interpolates along the route for VIEW.
- **Migration between towns:** `SimHooks.town_desirability(w, town)` (0..100: attractiveness, free beds, jobs, food, coverage, beauty) and `SimTrade.migration_target(w, from_town, household) -> town id` (a road-connected town at least `trade.migration_margin` more desirable with enough free beds; 0 = none). When SIM-LIFE's emigration makes a household depart, `SimTrade.try_move_instead_of_leaving` moves it there instead (`SimTrade.relocate`: jobs and home left behind, builders stay builders, people camp at the new town; event `moved_town`, stats `moved_out`/`moved_in`).
- **Note on trails:** WorldGen's old trails often leave site pairs unconnected (A* finds no path across some rivers), so many towns need player-built roads first. The route search links road tiles up to 3 tiles apart (diagonal trail steps, fords).
- **Founding (`send_founders`)**: from a Hamlet+ town, one or more households and a cart (at least `found.min_cart`) set out to a free site; the new town is founded at once by the acting player with a stockpile, the cart in its stock and the households as its first residents (jobs and homes cleared, people placed at the camp). Rival gods may found more towns this way.

## 7. Commands (economy part)

| type | fields | effect |
|---|---|---|
| `configure_world` | `difficulty`? (`gentle`/`normal`/`hard`), `scenario`?, `rivals_win`?, `rivals_years`? | Host only (player 0 or the first player; NET permission `admin`). Difficulty any time; scenario only on the world's start tick (`SimSetup.start_tick`, 07:00 of day 1); starting materials scale at the first tick. `SimSetup/Game.start_new_world(..., difficulty)` and a `World.difficulty` set before the first tick are logged as this command at the start tick, so replays reproduce them |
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
| Starting coins (`start`) | x1.5 | x1 | x0.75 |
| Starting materials, the founders' cart (`start_goods`) | x1.5 | x1 | x1 |
| Trader premium | x0.85 | x1 | x1.2 |

`World.difficulty` holds the preset id; `SimDifficulty.mult(w, key)`. Normal's emigration threshold follows `balance.json migration.emigration_mood`.

**Hard is never a dead end.** Hard used to scale the cart by x0.75 as well: 60 wood paid two cottages (25 each) and a field (8), and the first woodcutter (15) was out of reach, so the greedy bot sat at 6 people for 15-30 days. Hard now keeps the cart whole (its costs, food, faith, migration and traders stay harder): two cottages and a field leave 22 wood for the woodcutter. Should a player still spend the cart, a woodcutter site waiting for wood starts deadlock gathering (§4); SimAutoPlayer always stakes out its first woodcutter, affordable or not, and prices its plans at the difficulty's costs (`SimDifficulty.scaled_cost`).

Measured with `tools/balance_pacing.gd -- days=60 difficulty=<d> size=<s> seed=<n>` (greedy bot, wagon; population / tier at day 15, 30, 60; tier 0 Camp, 1 Hamlet, 2 Village), after the Hard cart and the 07:00 start:

| seed 1 | Gentle | Normal | Hard (before: cart x0.75) |
|---|---|---|---|
| 192 | 18/1, 33/1, 66/1 | 11/0, 30/1, 68/2 | 9/0, 15/1, 27/1 (6/0, 7/0, 24/1) |
| 512 | 17/1, 34/1, 64/2 | 12/1, 17/1, 55/2 | 10/0, 17/1, 28/1 (6/0, 12/1, 44/2) |

Hard, seeds 2 and 3: 192 10/0, 26/1, 69/2 and 12/0, 19/1, 52/2; 512 7/0, 23/1, 28/1 and 11/0, 21/1, 45/2. Hard grows from the first days on every seed (it used to sit at 6 people for 15-30 days) and stays slower than Normal; single-seed numbers vary by +-15 people at day 60.

## 9. Hooks (`hooks.gd`, called by SIM-LIFE)

- `happiness_modifiers(w, person) -> [{label, value}]`: water (-8 without, once the town has 8 people), faith coverage (+3/-3), market (+3), healer (+2), school for families with children (+3), tavern (+3), beauty of the home (-4..+8), food security (-8 below 1 day), unpaid wages (-6), resentment of a god (-resentment/5), strong faith (+3), taxes (high -3, low +2). Temporary ECON moods (inspired, prayer answered, new things at home, struck by the god) go through `SimEvents.mood`.
- `attractiveness_terms(w, town) -> [{label, value}]`: services coverage share, beauty, recent miracles (+6) or smiting (-10), trade road (+3), difficulty (+12/0/-12).
- `has_coverage(w, town_id, tile, kind) -> bool`: grid lookup.
- `may_work_on(w, person, structure) -> bool`: rival gods only (faith_and_goals.md §7); used in `SimConstruction.plan_task`.
- `emigration_mood(w) -> float` (used by `SimMigration`), `immigration_factor(w, town) -> float` (1.0; difficulty enters as an attractiveness term), `town_desirability(w, town) -> float`, `tier_extra_ok(w, town, tier) -> bool` (3 generations for Town tier; used by `SimTowns.update_tier`).

## 9b. Saves, NET and other contract notes

- World fields `difficulty, scenario, faith_pools, faith_income, faith_caps, caravans, rivals, econ` are saved and hashed (`SimCodec.ECON_WORLD_FIELDS`); SIM-LIFE's `events, next_event_id, pending_settlers, feuds, auto_accept` are saved too (`LIFE_WORLD_FIELDS`; they were missing from saves).
- Host-only (NET_SKIP): `World.econ`, `Town.econ`, `Person.wage_acc`, `Person.paid_minutes`. Clients read `World.faith_pools`, `World.faith_income`, `Town.alerts/petitions/goals/policies/ledger/trader/faith_per_day`, `Person.devotion/fear/god_resentment/has_tool/wages_owed`, `Structure.cost/blessed_until/consecrated`, `World.faith_caps`.
- Coverage grids are transient (`World.cache`); clients compute them from the synced structures.
- `Save` version 2 writes a header for `Save.world_info(name) -> {title, modified, mode, size, towns, people, tick, difficulty, bytes}` (reads only the header; version 1 saves are decoded once and still load).
- NET permissions (`Session.COMMAND_PERMS`): `configure_world` admin, `trade`/`set_policy` spend, `send_founders` found + spend, `power_*` and `answer_petition` powers.

## 10. Balance results

`tools/balance_econ.gd` plays the wagon start for 60 days per difficulty with three styles: **passive** (SimAutoPlayer "passive": houses and feeds), **greedy** (SimAutoPlayer "greedy" plus a caring god: answers prayers it can afford, blesses fields, provides food to hungry households, buys missing stone/tools/wood from traders) and **neglect** (does nothing). Passive and greedy open with a farm field and a woodcutter and add fields when food runs short (SimAutoPlayer alone houses everyone first, which starves a Hard start). Seeds 1, 2, 3; end population (min food days, min happiness, tier at day 60):

| | Gentle | Normal | Hard |
|---|---|---|---|
| greedy | 85 / 126 / 102 (food >= 6.7, happy >= 53, Village) | 63 / 92 / 73 (food >= 3.8, happy >= 53, Village) | 26 / 60 / 55 (food >= 2.4, happy >= 52, Hamlet-Village) |
| passive | 10 / 12 / 10 (Camp-Hamlet) | 8 / 8 / 6 (Camp) | 9 / 8 / 6 (Camp) |
| neglect | everyone leaves by day ~40 | everyone leaves | everyone leaves |

Reading: Normal is survivable with sensible play (no starvation, mood 53-70, Village by day ~45-50) but not trivial: food dips under 4 days, the treasury hovers near zero once the market economy runs (wages vs. rent, shopping and trader purchases; "wages" alerts appear), and a careless build order deadlocks on materials. Hard needs trading and a food-first opening and grows a third to half as fast. Neglect empties the valley (SIM-LIFE emigration), which is the intended sandbox story, not a game over. Faith: a 6-person camp earns ~2-10 faith/day, a 60-person village ~50-70/day, enough for a power or two a day; goal rewards bridge the early game.

Scenarios with the greedy bot (scenario-aware: shrine first and inspiring the least devout in Faithless, mediation in The Old Grudge), seeds 1-3: Refugees won on Gentle 3/3 (day 5-6), Normal 2/3 (day 13), Hard 0/3; The Old Grudge won (Normal, day 20-25, needs mediation); Faithless won (Normal, day 17-21).

Big valley (Normal, greedy, seed 1): 30 -> 141 people in 60 days, Village, treasury 2600 (market economy loop: wages 7845, rent 2301, market 3707, goods 1692). Town tier needs the chapel, school and three generations, a long-term goal (grandchildren of the founders, roughly 40+ days).

Performance (`tools/balance_perf.gd`, ECON on, shared machine): wagon ~21 000 ticks/s, big_valley ~4 300, 150 people ~830, 4 towns with 609 people 190-290 ticks/s (100 needed at 20x; `test_econ_determinism` asserts >= 100). ECON costs per 600-person world: hourly pass ~3 ms, daily pass ~23 ms (devotion drift and gossip), fine pass every 10 ticks well under 1 ms; SIM-LIFE's daily rules are spread over the day (simulation.md §2).

Tuning changes from the plan's first-pass numbers: wages 0.8 coins per hour, tools wear 1 % per hour of use, prayer yield 2.0, traders every 2 days with a 1.6x premium / 0.6x discount, no automatic food purchases, deadlock gathering after a day without wood or stone.
