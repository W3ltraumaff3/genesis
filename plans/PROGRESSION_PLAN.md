# GENESIS progression, living villagers and co-op (plan)

Decided by the product owner on 2026-12-03 after playing a long save (stuck at Village around day 170: everything unlocks at Village, Town only adds a road and the townhouse, and the "families with 3 generations" gate is pure waiting). This plan extends `CITY_BUILDER_PLAN.md` §4.6 (tiers), §4.7 (AI) and §4.8 / §6.5 (several towns, modes). Where they disagree, this plan wins.

## 1. Owner decisions

| Topic | Decision |
|---|---|
| Stages | **10 stages**, SimCity-style, from a camp to a megacity with skyscrapers |
| Era span | **Medieval to modern**: medieval (stages 1-5), early modern (6), industrial (7), electric (8), modern (9-10) |
| Tech | **Stages plus a small research tree**: reaching a stage unlocks its era; inside each stage, knowledge (schools, libraries, university) buys 3-4 techs in the order the player chooses |
| Big populations | **Hybrid**: named families stay full Sims (register, family tree, miracles); dense homes (stage 7+) add *tenants* counted in numbers (taxes, workers, stage targets), only a sample of them walks |
| Generations gate | Removed as a stage gate; "a family with 3 living generations" becomes an optional milestone with a reward |
| Homes | **Upgrade in place**, like SimCity: the family stays, the building grows when the street has the services and goods it needs |
| End goal | **One landmark per stage** that must be built to finish the stage (it is a requirement of the next stage); on completion the player **chooses one of three bonuses**. Stage 10's landmark is the **Great Work** (`sky_spire`): a valley megaproject built in phases from every production chain plus faith; finishing it shows an AI-written *Book of the Valley* epilogue; play continues afterwards |
| AI | **Prayers to answer** (specific requests become cards whose Answer button opens the right miracle, already targeted), **life goals** (ambitions with small story arcs, shown in the register), **bubbles on the map** (gossip, flirting, feuds flaring, reactions to miracles) |
| Co-op | **Resource sites + player trade**, **shared Great Work**, **cross-town families**, **shared services** between connected towns, and towns that **grow towards each other and merge** through the stages |
| Building art | **Procedural `BuildingKit` for every regular building** (construction stages, light/smoke anchors, home levels growing in height, shared materials for frame rate, LOD for dense districts). **Flux** makes the new facade textures (brick, glass, concrete, office windows). **Pixal3D models only for the ten stage landmarks** (procedural scaffolding while they are built) |
| Targeting | Select a person in the register or inspector, open Miracles, pick the power; second targets (partner, feud, workplace) come from a list (branch `godot/targeting`) |

## 2. The ten stages

Population numbers count named residents plus tenants. Days are pacing targets at normal play (1 year = 6 days), not hard rules; balance in `balance.json`.

| # | id | Era | ~Pop | Target day | Unlocks (building ids) | New chain / service |
|---|---|---|---|---|---|---|
| 1 | `camp` | medieval | start | 1 | wagon, `stockpile`, `tent`, `campfire`, `cemetery`, landmark `founders_totem` | - |
| 2 | `hamlet` | medieval | 12 | ~3 | `cottage`, `farm_field`, `woodcutter`, `well`, `shrine`, `road_dirt`, `garden`, `bench`, `lantern`, `flower_bed`, `quarry`, `workshop` (moved from the village after the 0.3.0 playtest), landmark `stone_circle` | food, water, stone, tools |
| 3 | `village` | medieval | 30 | ~12 | `storehouse`, `healer`, `bridge`, landmark `bell_tower` | health |
| 4 | `market_town` | medieval | 60 | ~30 | `house` (home lv2), `mill_bakery`, `market`, `tavern`, `school`, `fountain`, landmark `clock_tower` | bread, trade, schooling, knowledge |
| 5 | `town` | medieval | 100 | ~60 | `townhouse` (lv3), `town_hall`, `chapel`, `road_paved`, `clay_pit`, `brickworks`, `iron_mine`, `smithy`, landmark `cathedral` | bricks, better tools |
| 6 | `city` | early modern | 180 | ~100 | `rowhouse` (lv4), `guild_hall`, `library`, `aqueduct`, `sand_pit`, `glassworks`, `sheep_farm`, `weaver`, landmark `observatory` | goods (cloth, glass), running water |
| 7 | `industrial_city` | industrial | 300 | ~150 | `tenement` (lv5, tenants), `factory`, `coal_mine`, `steel_mill`, `rail_station`, `rail`, `hospital`, landmark `crystal_palace` | steel, rail transport |
| 8 | `electric_city` | electric | 500 | ~210 | `apartment` (lv6), `power_plant`, `power_line`, `tram_stop`, `department_store`, `fire_station`, `police_station`, landmark `radio_tower` | electricity, safety |
| 9 | `metropolis` | modern | 800 | ~280 | `highrise` (lv7), `office`, `cement_works`, `university`, `stadium`, `road_avenue`, landmark `grand_opera` | concrete, higher education |
| 10 | `megacity` | modern | 1200 | ~360 | `skyscraper` (lv8), `monorail`, `park_plaza`, landmark and Great Work `sky_spire` | - |

Old ids keep their meaning. Existing buildings move to the stage in the table (e.g. `house`, `school`, `market` now need stage 4; `chapel` needs stage 5).

**Stage requirements** (data-driven per stage): population, average happiness, a few key buildings, and from stage 4 on **service coverage** (share of homes covered by water, health, education, faith; later transport, power, safety; `coverage.gd` exists). No requirement may be "just wait".

**Goods budget (owner: no clutter).** The player manages **at most 8 materials, ever**: Food, Goods, Wood, Stone, Tools, Bricks (stage 5), Steel (stage 7), Concrete (stage 9). Each era adds at most one.
- **Intermediates stay inside their chain**: clay, iron ore, coal, sand, wool (and glass) are carried between the chain's buildings but never appear in the HUD materials bar, the trader, player trade or build costs. They show only in the chain buildings' panels.
- **Goods** is one consumer good whose look rises with the eras (cloth → glassware → furniture → appliances); the weaver, glassworks and factory all produce Goods. Higher home levels need a Goods supply.
- **Electricity and running water are coverage services**, not stockpiled goods. **Knowledge** is a research currency shown only in the Research panel. Bread stays a food bonus, not a good.
- Chains: bricks = `clay_pit` → `brickworks`; tools = `iron_mine` → `smithy` (better tools); goods = `sheep_farm` → `weaver`, `sand_pit` → `glassworks`, later `factory`; steel = `iron_mine` + `coal_mine` → `steel_mill`; concrete = `quarry` + `coal_mine` → `cement_works`.
- Co-op trade moves finished materials only; a town's deposits decide which finished materials it can make.

**Coins (owner: they must matter).** Today coins only pay wages/rent/market and the trader, so the treasury piles up. From now on: **construction costs coins** (builders' pay) on top of materials, rising with the stages; **service and chain buildings cost daily upkeep** from the treasury (school, healer, chapel, library, aqueduct, hospital, power plant, rail…), so the tax and rent policy becomes a real trade-off between happiness and income; **landmarks and research cost coins** as the big things to save for. An empty treasury pauses upkeep-dependent services (with a clear alert) instead of a game over. Homes are still paid with materials only; tithes are not planned. Co-op player trade may pay in coins.

**Save migration:** old tiers map to new stages so no unlocked building is lost: camp→`camp`, hamlet→`hamlet`, village→`market_town`, town→`town`.

## 3. Research

- Knowledge is produced by `school` (stage 4), `library` (6), `university` (9), scaled by teachers and pupils.
- Each stage has 3-4 techs (data file `src/data/tech.json`): unlock a chain building or a home level, or an efficiency bonus (e.g. crop rotation, iron ploughs, steam pumps, electric light). The player picks the order. Required techs for the next stage are marked, so research always has a short-term goal.
- UI: a Research panel next to the stage progress in the HUD; the build bar shows locked buildings with the tech or stage that unlocks them.

## 4. Homes and population

- **Home levels** 1-8 (`cottage` → `house` → `townhouse` → `rowhouse` → `tenement` → `apartment` → `highrise` → `skyscraper`). **An upgrade never changes the footprint**: a home keeps exactly the tiles it was placed on at every level and grows only in height, detail and beds, so the player never has to move or demolish anything. Every home footprint (2x2 cottage lots, 2x3 lots) can reach every level its stage allows. An upgrade needs the stage or tech, the services covering the lot, building materials (bricks, glass, steel, concrete) and goods for living there, then the player's click, or happens automatically when "auto-upgrade homes" is on.
- **Joining homes.** Neighbouring homes whose lots together form a rectangle (sharing a full edge, same level) can be **joined into one multi-family building** on the combined footprint: two cottages → a double house, a row of three or four → row houses, a 2x2 block of lots → an apartment block, and so on up the levels. All households keep living there; beds = the sum plus a joining bonus; the joined building upgrades as one. Joining is a player command (preview of the result first) and is offered by auto-upgrade too. No tiles outside the existing lots are ever used.
- **Hybrid population:** levels 1-4 hold named households only. From level 5 a home also holds tenants (`Structure.tenants`), counted for population, taxes, the workforce of industrial and office jobs and stage targets. Tenants have aggregate happiness per building (from services, goods, jobs, pollution), not individual needs. A small sample of tenants is spawned as walkers for life on the streets. Named families can still live in dense homes.
- Grown children keep moving out when a home is free (exists: `life.leave_home_*`); dense homes give them room.

## 5. Landmarks and the end goal

- **One landmark per stage**, unlocked with the stage and **required for the next stage** (stage N's landmark is part of stage N+1's requirements). Each is a big, multi-phase build (several material deliveries, the later ones need goods from the stage's new chains) and a Pixal3D model; while it is being built it shows procedural scaffolding with the model revealed bottom-up.

| Stage | id | Landmark | Footprint |
|---|---|---|---|
| 1 | `founders_totem` | Founders' Totem: carved pole and fire ring with the god's sign | 3x3 |
| 2 | `stone_circle` | Stone Circle | 5x5 |
| 3 | `bell_tower` | Timber Bell Tower | 3x3 |
| 4 | `clock_tower` | Market Clock Tower | 4x4 |
| 5 | `cathedral` | Cathedral | 6x8 |
| 6 | `observatory` | Observatory | 5x5 |
| 7 | `crystal_palace` | Crystal Palace: cast-iron and glass exhibition hall | 8x5 |
| 8 | `radio_tower` | Radio Tower | 4x4 |
| 9 | `grand_opera` | Grand Opera | 7x6 |
| 10 | `sky_spire` | Sky Spire, the Great Work | 8x8 |

- **Chosen bonus.** When a landmark is finished, the player picks **one of three permanent town bonuses**, one each from economy, people and faith (e.g. Stone Circle: richer harvests / happier people nearby / more faith per day; Clock Tower: more market income / nobody late to work / market days become festivals; Radio Tower: wider service coverage / faster research / sermons that reach every town). Data in `src/data/landmarks.json`; a choice is a sim command (works in multiplayer; in a shared co-op town any god may choose, first come). It can be changed later for a large faith cost.
- **The Great Work** (`sky_spire`, stage 10): phases that each need goods from every chain plus faith. In co-op every active town supplies parts (§7). Completion: victory screen, valley statistics and the *Book of the Valley*, an AI-written chronicle of the founding families, their feuds, weddings and miracles (deterministic fallback from the event log). Play continues.
- Milestones keep coming between stages (`goals.json`), including "a family with 3 living generations".

## 6. Living villagers (AI)

All features keep the AI rules in `godot/docs/specs/ai.md`: host only, bounded scheduler, deterministic fallback, model output never mutates state.

1. **Prayers to answer.** The SIM decides *that* someone prays and *what for* (a typed request: partner, feud, sickness, food, job, home, a lost loved one). The AI words it. The card's **Answer** opens the matching miracle with the targets filled in (uses the targeting flow); afterwards the villager reacts (thanks, or disappointment if ignored), and devotion moves.
2. **Life goals.** The SIM offers a whitelist of ambitions (open a shop, marry, learn a trade, have children, leave for another town, build a bigger home, make peace with a family); the AI picks and phrases them for a villager (`strategy` purpose). Goals show in the register and the inspector and resolve with an event and a memory.
3. **Bubbles on the map.** Short speech and thought bubbles above villagers for things that actually happen (gossip, flirting, an insult, a feud flaring, reacting to a miracle they saw). Lines come from the AI in the background with template fallbacks; frequency is capped and they never block.

## 7. Co-op: reasons to play together

1. **Resource sites.** Worldgen places deposits (clay, ore, coal, sand, fertile soil, river power) unevenly; every town site is strong in some and lacks others. From stage 5 the new chains need materials a single site rarely has.
2. **Player trade.** Offers ("40 bricks for 10 steel") and standing contracts ("20 food every 5 days") between players. Goods travel as real caravans on roads, later rail. Automatic caravans between one player's own towns stay.
3. **Shared Great Work and valley stage.** Wonders and the Great Work accept contributions from every town; the finale needs a part from each active town. A shared valley stage sits on top of each town's own stage.
4. **Cross-town families.** Villagers court and marry across towns and move between them; a cross-town wedding blesses both towns; Nudge hearts works across towns.
5. **Shared services.** A hospital, university, aqueduct, power plant or rail station serves connected neighbour towns (coverage over roads and rail), with upkeep shared.
6. **Growing together.** Territory grows with each stage; when two towns' territories touch and they are connected, the players may merge them into one city (agreement of both; shared register, the merged town keeps both founders' gods). Rival gods keep these systems as competition.

## 8. Work streams and release

Everything in this plan ships in **0.3.0** (owner, 2026-12-03): all ten stages playable, landmarks with chosen bonuses, research, home levels and joining, the goods budget, coins, living villagers and all co-op features. The unreleased 0.2.1-beta content (Ko-fi entry, bridges, register-targeted miracles, pacing, windmill sails) is folded into 0.3.0. Integration branch: `release/0.3.0`; streams merge into it in dependency order after a green suite.

| # | Stream | Branch | Owns | Depends on |
|---|---|---|---|---|
| 1 | Register-targeted miracles (merged) | `godot/targeting` | `src/ui/register`, `src/ui/hud/powers_panel.gd`, `miracle_targets.gd` | - |
| 1b | Daily rules spread over the day, paced cards/toasts | `godot/pacing` | `src/sim/sim.gd` schedule, `src/ui/cards`, toasts | - |
| 2 | Stages, research, home levels and joining, chains, coins, landmarks + bonuses (stages 1-6 content, data for 7-10) | `godot/progression` | `src/sim`, `src/data`, HUD stage/research UI, build bar | - |
| 3 | Era buildings in `BuildingKit` (all ids, home levels, joined homes, modern materials, LOD, landmark scaffolding + model loading, windmill sails) | `godot/eras` | `src/view` | ids in §2 |
| 3b | Landmark models (Flux → Pixal3D) | `godot/landmarks` | `godot/assets/models/landmarks/` | §5 |
| 3c | Textures, icons, cards, loading art, era portraits | `godot/gpuassets` | `godot/assets/` (except landmarks) | §2 |
| 4 | Living villagers (prayers, life goals, bubbles) | `godot/ailife` | `src/ai`, `src/autoload/ai.gd`, petitions, goals module, bubbles | 1 |
| 5 | Stages 7-10 playable: tenants, power, rail, transport, safety, the Great Work phases, *Book of the Valley*, levels 5-8 | `godot/modern` | `src/sim`, `src/data` (after 2 lands) | 2, 3 |
| 6 | Co-op: resource sites, player trade, cross-town families, shared services, growing together and merging towns | `godot/coopplay` | `src/sim/trade.gd`, worldgen deposits, social cross-town, trade UI, `src/net` codec | 2 for services/merging |

GPU work is coordinated through the shared queue `wt/GPU_QUEUE.md` (one GPU job at a time under the lock). Every stream updates its spec in `godot/docs/specs/`, adds headless tests and is merged by the coordinator.

## 9. Later (owner-noted, not scheduled)

- **Visible intercity railway (transport option C, noted 2026-12-05).** Transport became radius-only in the 0.3.1 playtest (option A): no rail, power line or monorail tiles; rail stations with a tunnel mouth, tram stops on the roads, metro stations; two towns with a rail station trade three times faster ("the line runs underground"). Option C adds, on top of that, a railway the game lays itself: when two linked towns both have an open rail station, a visible line runs between them along the valley trail (no player track building, no territory conflicts) and trains travel it between the two stations. View-heavy (a route across terrain and rivers, bridges/cuttings, trains leaving one station's tunnel and arriving at the other's); about a day of work on top of A. Option B (player-built networks with ridership and commute times) was rejected as too big and off-focus.
