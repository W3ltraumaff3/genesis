# Simulation (stream SIM)

Source of truth for `src/sim/**`, `src/autoload/game.gd`, `src/autoload/save.gd` and `src/data/*.json`.
Plan: `plans/CITY_BUILDER_PLAN.md` §3, §4, §6.3.

## 1. Files

| File | Class | Role |
|---|---|---|
| `world.gd`, `town.gd`, `household.gd`, `person.gd`, `structure.gd` | contract | Data (README §3) plus SIM additions at the end of each class |
| `rng.gd` | `SimRng` | Seeded streams per system (`worldgen`, `people`, `names`, `ai`); saved and hashed |
| `catalog.gd` | `SimCatalog` | `buildings.json`, `balance.json`, `names.json` (cached) |
| `worldgen.gd` | `WorldGen` | Terrain, rivers, ponds, forests, rocks, fertility, town sites, trails |
| `commands.gd` | `SimCommands` | Validation with reasons, execution, replay log |
| `construction.gd` | `SimConstruction` | Blueprints, hauling reservations, stages, cancel/demolish |
| `people.gd` | `SimPeople` | Creation, needs, utility AI, action steps, walking |
| `towns.gd` | `SimTowns` | Per-town indexes, housing, jobs, stats, tiers |
| `nav.gd` | `SimNav` | Per-town `AStarGrid2D`, incremental structure overlay, path cache |
| `setup.gd` | `SimSetup` | New worlds, wagon start, `big_valley`, `find_spot` |
| `autoplayer.gd` | `SimAutoPlayer` | Rule-based planner issuing commands (bots, tests, future AI gods) |
| `codec.gd` | `SimCodec` | World to plain data, compressed bytes, `state_hash` |
| `sim.gd` | `Sim` | `Sim.step(world)`: one tick |

## 2. Time and the tick

1 tick = 1 game minute, 1440 per day, 6 days per year. `Game` runs 5 ticks per real second at 1x (speeds 0, 1, 2, 5, 10, see §2a; at most 40 steps per frame).
**New worlds begin at 07:00 of day 1** (`balance.json time.start_hour`; `SimSetup.new_world_tick()` = 420), so the first look at a valley is in morning light: solo, co-op, rival gods, dedicated servers, wagon and big_valley starts alike (all go through `SimSetup.start_new_world`). Day numbers stay `tick / 1440`, so day 1 is 17 hours long. The world's first tick is kept host-side in `World.econ.start_tick` (`SimSetup.start_tick(w)`; 0 for worlds made without `start_new_world` and saves from before): the difficulty's starting materials apply, the start difficulty is logged for replays and scenarios may be chosen on that tick. Tests and tools measure time from it, never from tick 0.
Order inside `Sim.step`: per-town hourly bookkeeping, the daily schedule, ECON's tick (`SimEcon.step`), then every person by ascending id, then `tick += 1`. Commands are applied by `Game` before the step.

### 2a. Game speed, auto slow-down, lock, skip to morning

Speed is host state in the `Game` autoload, never simulation state (no command, not hashed, replays unaffected).

- **Speeds** `Game.SPEEDS = [0, 1, 2, 5, 10]` (0 = pause), the only list (HUD reads it). `Game.normalize_speed(v)`: a listed value stays, anything above 10 (old saves, settings, clients or scripts asking for 20) becomes 10, anything else is rejected (-1). `set_speed(index_or_value)` still takes an index 0..4.
- **Auto slow-down.** After every tick the host's Game reads the new `World.events` (by id). An event whose kind is marked in `balance.json speed.slow_down` (kind -> true/false; unknown kinds false) drops a speed above 1x to 1x, emits `slowed_down(text)` and records the reason in the clock (`why`, `slow_n` counter) so clients can show the same toast: "Slowed down: settlers at the gate". Slowing kinds: `settlers_waiting` (settler card), `player_arrived`, `player_joined_town`, `petition`, `birth`, `death`, `wedding`, `feud_started`, `emigration_warning`, `first_built` (the first finished building of a type in a town; roads, bridges and fields excepted), `tier_up`, `goal`, `trader`, `market_open`, `scenario_won`, `scenario_lost`, `rivals_won`, `valley_complete`, and `fire`, `disaster`, `outbreak` for later disasters. The toast text comes from `speed.reasons[kind]` (fallback: the event text). At most one slow-down per tick.
- **Lock speed** (`Game.speed_locked`, default off): no auto slow-down and no skip cancel while locked. Stored per world in the clock (`locked`), which the Session saves with the world; `load_saved` restores it from the save's session state (`Save.last_session.clock.locked`), a new world starts unlocked.
- **Skip to morning** (`Game.skip_to_morning()`): only at night (`speed.skip_from_hour` 20:00 to `speed.skip_until_hour` 05:00; otherwise `{ok: false, code: "not_night"}`, also `no_world`, `waiting`, `already_skipping`). It runs ticks as fast as the machine allows, time-sliced (`speed.skip_budget_ms` 12 ms of simulation per frame, view and input stay live; `tick_advanced` still fires per tick, the view only renders per frame) until `speed.wake_hour` 07:00 (the hour a new world begins), then restores the speed it had before (1x if it was paused). An auto slow-down event cancels it (speed 1x, toast "Skip stopped: ...") unless the speed is locked. `cancel_skip()` stops it by hand (previous speed). `Game.skipping` is in the clock (`skipping`).
- **Multiplayer:** only the host (Session role with `admin`; dedicated servers: the admin role) controls speed, lock and skip: clock commands `set_speed`, `pause`, `resume`, `start_game`, `set_speed_lock {locked}`, `skip_to_morning`, `cancel_skip` (`Game.control_command`). Clients mirror `{speed, waiting, by, locked, skipping, why, slow_n}`.

**No spikes (wave 3).** Work that used to land on one tick is spread, always on the same minutes (deterministic):
- Towns do their hourly work (homes, jobs, stats, social contacts, settler expiry, ECON's `town_hourly`) at minute `3 * i` of every hour (town `i` in id order; `Sim.TOWN_STAGGER`).
- **The day's rules are spread over the waking day, 06:00-20:00** (owner: "turns where a lot of stuff plopped up": until 0.2.x every daily rule ran 06:01-06:50, about 10 real seconds at 1x, so most of a day's cards appeared at once). Each rule has fixed minutes (`Sim._daily_schedule`):
  - **Life and faith drift, per person:** 280 slots (`Sim.LIFE_SLOTS`), one every 3 minutes from 06:01 to 19:58. Person or household id `i` has slot `(i * 97) % 280` (`Sim.life_minute(i)`; the multiplier spreads a young world's low ids over the whole day): aging and stages (`coming_of_age`), natural death, births (by household id), leaving home (in the daytime), devotion drift, fear and resentment fading.
  - **Weddings in the afternoon:** 80 slots every 3 minutes from 14:02 to 17:59 (`Sim.wedding_minute(i)`, `(i * 33) % 80`, from the lower id of the pair).
  - **Migration per town** (attractiveness, settler groups, emigration) at the town's own minute between 08:02 and 16:59 (`Sim.migration_minute(town_id)` = 08:02 + 3 x `(id * 37) % 180`: towns 1, 2, 3 ... about two hours apart).
  - **Tiers and ECON's `daily_late`** (economy, goals, rival standings and wins, scenarios) at 12:49 (`Sim.LATE_MINUTE`); a tier-up card shows with the town's next hourly goals pass (13:xx). **Feuds cool** (and end, "made peace") at 18:01 (`Sim.FEUD_MINUTE`); feuds still *start* when people meet (hourly contacts).
  - Life slots fall on minutes = 1 (mod 3), the other rules on minutes = 2 (mod 3) or single minutes, never on a town's hourly minute (`3 i`). The night (20:00-06:00, skip to morning) has no daily rules. A slot steps through its ids (`Sim.slot_ids`), so it costs about a 280th of the people (609 people, measured alone: a life slot well under 1 ms, the busiest minute is the late rules at 12:49 with about 3 ms, the day about 50 ms in all; the old 06:01-06:20 slices took up to 3.5 ms each; `test_sim_pacing` allows at most 3 minutes over 10 ms).
  - **Exactly once per day:** every rule runs on fixed minutes, so a save loaded mid-day continues where it stopped. `World.econ.day_plan_from` (`Sim.PLAN_KEY`) is the first day planned this way; a world without it (a save from before, or one that never ticked) sets it on its first step: loaded at or before 06:00 the spread plan starts that day, later it starts the next day and the rest of that day finishes the old morning schedule (`Sim._legacy_schedule`: slices `id % 20` at 06:01-06:20, migration from 06:21, feuds, tiers and `daily_late` at 06:50), so nobody's day runs twice or not at all. New worlds (07:00) run their first daily rules on day 2, as before.
  - `Sim.daily(w)` runs all of it at once for tests and tools. `tools/balance_events.gd -- days=30 [seed= players= size=]` plays the greedy bot and prints when the cards land (hour histogram, busiest minutes, bursts within 10 s at 1x).
  - Measured (cards the first town's player sees, without the ones the bot's own hourly commands caused): before, 06:00-07:59 held 64-72 % of all cards (wagon seed 1, 30 days: 54 of 84; 4 rival towns: 76 of 112; seed 3, 80 days: 187 of 259), at 07:00 alone up to 106 (prayers, expired prayers, tier-ups, goals) and at 06:21 up to 60 (settlers); after, 06:00-07:59 holds 1-5 % (06:00-06:59 1-3 %), the cards spread over 08:00-18:00, the most within 10 s at 1x fell from 4-5 to 3, and the stretches with 3 or more cards within 10 s from 7 / 15 / 35 to 2 / 4 / 10 (what remains is one kind per minute: the town's settler group, the trader at 10:00, the prayers of one hour; the event cards pace those).
- Pathfinding grids refresh only the cells a construction or cleared trees touched (`World.note_terrain_change`); unknown changes rebuild the grid. Trade routes are cached per `World.road_revision` (roads and bridges only).
- Measured with `tools/balance_perf.gd` (worst ticks of a replayed day, minimum of 3 runs, warm caches): 609 people in 4 towns, mean 3.3-4.3 ms per tick, worst 9.6-13.7 ms (target < 16 ms; the higher numbers with weather, upgrades and the final auto player, measured while a soak ran alongside). One-off rebuilds: a town's pathfinding grid about 18 ms (after load or a tier change), coverage about 8 ms per town (ECON, when buildings finish), a trade route 2-5 ms.

**Coarse stepping (plan §4.8):** `Town.lod = N > 1` updates that town's people every N ticks with N-tick steps. The host sets it for towns no player watches. Deterministic for a given setting history (the setting is part of the state).

## 3. Terrain (WorldGen)

- Heights 0.5..40 m; mountains frame the map, valleys inside. `water_level` is the lowest water surface (river mouth).
- **Water:** `ground == WATER` marks water; `water_surface[i]` is the surface height there (rivers descend, ponds are flat). Draw water at that height.
- Trees: `tree_tiles`/`tree_kinds` (0 oak, 1 birch, 2 pine, 3 fruit); rocks: `rock_tiles`. Construction removes nature under a footprint and bumps `nature_revision`.
- Finished roads and fields change `ground` (ROAD_DIRT/ROAD_PAVED/FIELD) and bump `terrain_revision`.
- `town_sites`: `{id, tile, radius, score (0..1, sites sorted by score), parts {flat, water, forest, rock, fertility, shelter}}`. Counts 3-4 / 6-8 / 10-12 for 192/384/512.
- **Forests** are clumpy woods (forest noise above 0.2) with glades (a second, finer noise opens meadows inside them) and few loose trees in open land, so the valley reads as meadows with woods (about 2 500-4 000 trees on a 192 map). Town sites sit in open land: no trees within 55 % of the site radius, the next 5 tiles thinned by half, forest floor turned to grass and meadow, loose rocks cleared from the centre; the woods that made the site attractive stay in reach. Every site is guaranteed stone and timber in its land: a rock outcrop (at 70 % of the radius) when fewer than 8 rock tiles lie within it, a grove (at 80 %) when fewer than 40 trees do.
- Old trails (`ROAD_DIRT` ground) link all sites and leave the map from site 0. Where a trail crosses water, worldgen builds finished `bridge` structures (town 0, owner 0; rotation 0 = deck east-west, 1 = north-south); every crossing is a **straight, one-tile-wide bridge across the river** (`WorldGen._straight_crossings`): where a trail route meets water (a water tile, or a diagonal step between two water corners) it walks along its bank to the narrowest straight row or column of water within 8 tiles that has land on both ends, one on each bank (spans up to 14 tiles; a span another trail already uses wins, so routes share bridges), crosses it and walks back to its course; detours stay on land. No corner tiles or 2D blobs; only a crossing without such a span keeps its walked route (then a diagonal step between two water corners bridges one corner). This changed worldgen output after v0.2.0-beta: the same seed gives the same terrain but straight bridges and slightly different trails near crossings than before; saves keep their stored world. No test pins a worldgen hash. Trails stay walkable on any slope. `WorldGen.sites_connected(w)` checks that every site is reachable on foot with the pathfinding rules (tested over many seeds and all sizes).
- **Bridges** (catalog `bridge`, Village tier, 4 wood + 6 stone): players build them on water next to a bank, a road or another bridge (codes `needs_water`, `bridge_unanchored`). The water stays below; pathfinding and trade routes cross them like roads. Rendering: graphics.md §6 (stone arch bridge, one deck height per connected bridge, end pieces only at the banks).

## 4. Commands

Dictionaries with `type`; the acting player (Session id, 0 = world) is passed separately. Results `{ok, code, reason, ...}` are plain data.

| type | fields | effect |
|---|---|---|
| `found_town` | `site`, `name`? | Town at a free site with the wagon (one town per player for now) |
| `join_player` | `player`, `name`? | World only (acting player 0, else `system_only`; NET: `admin`): a player's own start in an own-town world (§11a) |
| `place_blueprint` | `building`, `tile` (top-left of the rotated footprint; Vector2i, `[x, y]` or `{x, y}`), `rotation` 0..3, `town` | New PLANNED structure, returns `id` |
| `cancel_blueprint` | `structure` | Removes a site, refunds delivered materials |
| `demolish` | `structure` | Removes a finished building, refunds half the cost, evicts |
| `prioritize_blueprint` | `structure`, `priority`? | Builds this site first |
| `assign_job` | `person`, `workplace` (0 = none), `profession`? (`"builder"`) | Job or builder duty |

| `upgrade` | `structure`, `building` (the catalog entry whose `upgrade_of` is the structure's type: cottage -> house; or road_dirt -> road_paved) | Rebuilds in place as a construction: the old materials count as delivered (only the difference is hauled), the old work share counts as progress (stage 1-2), residents and workers stay; `cancel_blueprint` on it restores the old building and refunds the extra materials. `Structure.upgrade_from` holds the old type meanwhile. Events `upgrade_started`, `upgraded`. Codes `cannot_upgrade`, `busy_upgrading`, `not_finished` plus placement codes for the new footprint |
| `move_household` | `household`, `home` | The family moves into another finished home of its town with a free household slot and enough beds. Codes `no_household`, `not_a_home`, `other_town`, `same_home`, `no_room`, `leaving`. Event `moved_home` |

NET permissions (`session.gd`): `upgrade` and `move_household` need `build`.

Placement codes: `unknown_building, bad_rotation, locked, out_of_bounds, outside_territory, other_territory, reserved_site, water, rock, occupied, on_road, slope, blocks_door, door_blocked, no_road, needs_forest, needs_rock, too_many_sites`. Others: `bad_command, unknown_type, unknown_player, no_world, no_site, site_taken, site_reserved, already_founded, bad_name, no_town, not_your_town, no_structure, not_blueprint, not_finished, no_person, too_young, not_workplace, other_town, no_free_slot, bad_profession`. Texts in `SimCommands.REASONS` (wrap in `tr()`).
Permissions: solo/co-op any player in any town; `rivals` only in the player's own town (or the town they joined as a builder when the valley was full, `World.player_homes`). NET checks Session roles before.

## 5. Construction

PLANNED (stage 0, stakes) -> BUILDING on the first delivery or work (stage 1 foundation, stage 2 frame from 45 %) -> DONE (stage 3).
Haulers reserve `incoming` and carry at most 8 units from the nearest storage (stockpile/storehouse) entrance. Work progress never exceeds the delivered share of materials (`status_text` gives "Waiting for 8 stone"). Builders work at full rate, idle adults at half; when a town has no builders, workers take turns on the sites. Haulers (storehouse jobs) only carry materials. Exactly the catalog cost leaves the stock.

## 6. People

`Person.action` is the current plan (`sleep, eat, work, haul, build, socialize, pray, play, rest, stock_pantry, wander, idle`), executed as steps (walk, then act). People re-plan only when an action ends. View fields every tick: `pos`/`prev_pos` (tile coords, integer = tile centre), `facing`, `anim`, `activity`, `inside` (structure id when indoors: hide or dim the person).
Needs 0..100 decay per hour (`balance.json` `needs`); happiness follows a weighted target. Meals take 1 food from the home pantry or the town stock. Production per worker-hour lands in `Town.stock` (fields scale with fertility; the workshop uses 2 wood per tool).

## 7. Determinism, hashing, saves

- All randomness from `World.rng` streams; iteration by ascending id; caches are transient (`World.cache`, `navs`, `occupancy`).
- `World.state_hash()` / `SimCodec.state_hash(world)`: MD5-based 64-bit hash of entities, meta, rng states and a cached terrain hash. The replay log is not hashed.
- `Game.replay(size, seed, mode, players, preset, log, until_tick, own_towns=false, max_players=0)` reproduces a run from `World.command_log` (joins are `join_player` commands, so late starts replay too).
- Saves: `user://worlds/<slug>.genesis` = `GNSW`, u32 version (1), u32 + Session state, `SimCodec.encode` (zstd). Loading restores the Session state.
- NET: fields listed in each class's `NET_SKIP` are host-only.

## 8. Game autoload API

```text
signals world_started, world_closed, tick_advanced(tick), command_applied(cmd, result), speed_changed(speed), clock_changed
world: World, world_name, speed, simulating, tick_ms, waiting, paused_by, resume_speed, autostart_players
start_new_world(size, seed, mode="solo", players=[1], preset="wagon", name="", difficulty="normal", own_towns=false,
                max_players=0) -> World      max_players > 0: reserve own-town sites (§11a)
                                             mode "big_valley" = solo preset
submit_command(player_id, cmd) -> {ok, code, reason}   validated now, applied at the next tick (at once while
                                             paused or waiting: that is a tick boundary too)
set_speed(v, by=0)   by = who paused; v > 0 also ends waiting; 20 (old) -> 10 (§2a)
SPEEDS, normalize_speed(v), speed_locked, set_speed_lock(on), skipping, skip_to_morning() -> {ok, code, reason},
cancel_skip(), can_skip() -> {ok, code, reason}; signals slowed_down(text), skip_changed(skipping)
begin_waiting(), start_play(by=0), is_running(), clock_state() -> {speed, waiting, by, locked, skipping, why, slow_n}
tick_fraction(), advance(n), step_tick(), state_hash()
save_current(name=""), load_saved(name) -> bool (Start then runs at 1x), close_world()
adopt_remote_world(world), apply_remote_clock(state)  (NET client)
host_world(opts)  (dedicated server: towns own|shared, preset, start_when, max_players; a new own-town world
                   grows to size_for_players(max_players))
player_joined(id, {name, role, connected}) (NET host: own start, autostart)
control_command(id, cmd) (NET host: set_speed / pause / resume / start_game / set_speed_lock / skip_to_morning /
                          cancel_skip after the Session admin check)
is_authority() -> false on Net clients: they never tick
```

## 9. Performance (headless, this dev PC)

Worldgen 192/384/512: 0.25-0.3 / 0.9-1.2 / 1.7-2.7 s (budget 5 s). Ticks per second (10x needs 50; the old 20x needed 100): wagon ~25 000-40 000, big_valley ~5 000-7 000, one town of 150 people ~1 000-1 300, 4 towns with 612 people ~250-330 (~360 with 3 towns at `lod` 4). Ranges: the machine was shared with other jobs.
Tools: `tools/balance_perf.gd`, `tools/balance_bot.gd` (styles greedy/passive/neglect), `tools/balance_worldmap.gd` (PNG maps).

## 10. Life, society and migration (wave 2, plan §4.2, §4.4)

Files: `life.gd` (`SimLife`), `social.gd` (`SimSocial`), `migration.gd` (`SimMigration`), `events.gd` (`SimEvents`), `hooks.gd` (`SimHooks`). Balance in `balance.json` sections `life`, `social`, `migration`, `festival`. Randomness: streams `life`, `social`, `migration`.

**Schedule.** Hourly per town: relationship contacts, gossip, insults, crime, rival-at-work effects, settler expiry, departures, relationship decay (a 24th of the residents each hour). Daily, spread over the day (§2): aging and stages (event `coming_of_age`), natural death, births, young adults leaving home (each person at their own minute, 06:01-19:58), weddings (14:02-17:59), attractiveness, immigration and emigration (each town at its own minute, 08:02-16:59), feud cooling (18:01).

**Life cycle.** Stages by age (6 days per year): baby 0-2 (stays home), child 3-12 (plays; learns at a school), teen 13-17 (apprentice at half output), adult, elder 60+ (works mornings only, half output). Death hazard per year rises from age 62 (table in `life.death_hazard`), x3 when health < 30, x0.6 with healer coverage; starving people (health at the floor) may die. The dead stay in `World.people` with `alive = false`, `death_tick`, `death_cause` (family tree) and lie in a `cemetery` plot (created at the first death, `Structure.graves`). Relatives get grief (`mood_effects`, memories). Inheritance: a household that dies out passes purse and pantry to the eldest adult child's household, else to the town.

**Relationships.** `Person.relations[other_id] = {affection -100..100, trust, respect, resentment 0..100, courtship hours}`; at most `social.max_relations` entries (weakest pruned), decaying daily. Contacts happen in groups each hour: same workplace or site, same social spot, same home. Compatibility comes from `temperament` (sociable, kind, temper, diligent, pious, curious; 0..100). Friends: affection >= 60; rivals: resentment >= 50 and affection < 20.

**Courtship and marriage.** Unmarried adults (18-60, not close kin) with mutual affection >= `social.court_affection` gain courtship hours when together. With enough hours and affection >= `social.marry_affection` they marry if a home has room: the independent partner's home, or a free home for a new household. Otherwise both get `status_note` "Waiting for a home with room to marry X" and a `wedding_delayed` event.

**Births.** Daily chance per couple (mother 18-45) from age, health, free beds (none: no birth, status note), food security, happiness, children already born, healer coverage. The baby gets parents' blended temperament with noise, a family first name not used by siblings, the household name.

**Character shows as people grow.** `temperament` exists from birth (it drives compatibility, work and prayer), but the trait words in `Person.traits` (cards, register, inspector, AI dialogue) are revealed by stage: `SimLife.traits_shown(stage)` from `balance.json life.traits_shown` = baby 0, child 1 (the strongest leaning), teen 2, adult and elder 3. `SimLife.traits_for(temperament, stage)` returns the first N of `trait_words`, so growing up only adds words. Set at creation, birth and arrival, refreshed by the daily aging rule on every stage change (and daily for anyone under adult, which also clears adult traits from babies in older saves). Settler card members carry the traits of their age's stage. UI: an empty `traits` list means "too young to tell"; the raw `temperament` should not be shown for babies either (`SimLife.traits_shown(p.stage) == 0`).

**Leaving home.** Unmarried adult children may leave their parents' household (more likely when a home is free), forming a new household: demand for housing.

**Immigration.** Daily `Town.attractiveness` 0..100 with `Town.attractiveness_terms` [{label, value}]: free beds, open jobs, food days, happiness, homeless penalty, plus `SimHooks.attractiveness_terms` (coverage, beauty, miracles from ECON). Groups per day = tier cap (1/1/2/3) x (attractiveness/100)^1.5, accumulated in `Town.immigration_progress`; at most 150 people per town. A group (single, couple, family, elder pair) waits in `World.pending_settlers[town_id]` for a day: `accept_settlers` / `decline_settlers`; `set_auto_accept` accepts automatically when a free home fits them. Accepted settlers walk in from the town's entry point; without a home they live in tents (`Household.tent`) and leave after 2 days.

**Emigration.** A household with mood < `migration.emigration_mood` for 3 days announces it will leave (`leaving_tick`, `leave_reasons`, event `emigration_warning`); it stays if mood recovers within the day, else leaves (`left_town`): members walk to the entry point and are removed.

**Society.** Feuds `World.feuds` [{id, a, b, cause, started, heat}] between households start from theft, insults (resentment >= 60 in company) and broken courtships; heat cools daily, festivals cool it a lot; members get a mood malus. Desperate people (hunger < 15, no food in stock) steal from a neighbour's pantry (`crime`). Gossip at the tavern or market pulls listeners' opinions toward the speaker's. `hold_festival` (food per resident + coins) gathers the town for 6 hours: social, fun, relationships up, feuds cool.

**Happiness.** Recomputed hourly per person: a target from needs, housing, `mood_effects` [{label, value, until}], feuds, rivals and `SimHooks.happiness_modifiers`; `Person.happiness_reasons` [{label, value}] explains it (largest first). Happiness eases toward the target.

**Events.** `World.events` (newest last, at most 200; ids from `World.next_event_id`, so peers can sync by id): `{id, tick, kind, town, text, people: [ids], households: [ids], data}`. Kinds: `birth, death, wedding, wedding_delayed, coming_of_age, left_home, settlers_waiting, settlers_arrived, settlers_declined, settlers_moved_on, emigration_warning, emigration_cancelled, left_town, feud_started, feud_ended, insult, crime, festival, cemetery, first_built` (the first finished building of a type in a town, not roads, bridges or fields, not at founding; `data {structure, type}`). Helpers: `SimEvents.since(world, id, kind)`, `SimEvents.count(world, kind, town)`.
Settler group (UI card): `{id, town, kind, family_name, arrived_tick, expires_tick, backstory_seed, members: [{first_name, sex, age, temperament, traits, skills, appearance_seed}]}`. Important events also go to `Person.memories` (text lines, newest last, at most 12).

**Balance notes.** Quarry and workshop are available at Hamlet tier (stone and tools otherwise run out before Village). Skills scale output by `0.8 + skill/200`. Balance bot (greedy, 60 days): wagon start grows from 5 to about 34 people and reaches Village around day 50; big_valley grows from 30 to about 100.

**Commands (new).** `accept_settlers {town, group}`, `decline_settlers {town, group}`, `set_auto_accept {enabled}` (per player), `hold_festival {town}`. Codes: `no_group, festival_running, festival_too_soon, not_enough_food, not_enough_coins`.

## 11. Presets, auto player, pacing (wave 3)

**Wagon start** (plan §3 "first 20 minutes" = 6000 ticks at 1x): 2 households (5-6 people), 80 wood, 30 stone, 10 tools, 80 food, 50 coins, a shrine and a stockpile. With an ordinary player (the greedy auto player) everyone has a roof within two days, the first harvest lands on day 2-3, and the **first settler family** asks to join as soon as the founders are housed and the first harvest is in (`SimMigration._first_settlers`, once per town, `Town.stats.first_settlers`). The first prayer (ECON petition) arrives at 07:00 within the first days.

**big_valley**: 30 people in households built first (including one clan of three generations: grandparents, their grown child's family), then streets (main, cross and two side streets), a cottage per household (everyone housed on day one), one farm field per 6 people, two woodcutters, quarry, workshop, well, storehouse, shrine, stockpile.

**SimAutoPlayer** (greedy): founders' roof (at most two cottages) → farm field → woodcutter → homes for anyone still homeless → quarry, more fields while food is short, workshop, more woodcutters while wood is short, room for newcomers, well, storehouse, then at Village the Town tier's needs (market, school, chapel) and services (tavern, healer, mill and bakery), the town hall at Town tier, gardens. It buys stone, wood or tools from a visiting trader when it has no way to make them (keeping half the treasury), skips a woodcutter or quarry when no forest or rock is in reach, lays new roads only within a bound (12 + 2 per building), rebuilds full cottages as houses at Village tier, and answers settlers (accept when a home fits, or into tents while food and wood are plenty), holds festivals when feuds simmer or spirits sag, and uses powers through `use_powers`: answers affordable petitions (keeping 20 faith), blesses a field when food is short, mediates feuds, hastens a home for the homeless when rich in faith. All commands are validated first; it never issues a rejected command (tested).

**Catalog changes for pacing:** school and chapel are Village-tier buildings (they are requirements of the Town tier, which made Town unreachable when they unlocked only at Town). Wood output 1.0 per worker-hour; wagon wood 80; tents for 3 days; immigration `tier_caps` 1.5/1.5/2/3 with exponent `migration.rate_exponent` 1.25.

**Settler clans.** Besides singles, couples, families and elder pairs (`migration.group_kinds`), a few groups are **clans**: grandparents in one household and their grown child's family in another, linked by `parent_ids`, so a town can gain a three-generation family by immigration.

**Tier pacing (Normal, greedy bot, wagon start, 1x = 5 ticks/s, 1 hour = 12.5 game days; `tools/balance_pacing.gd`).** Targets: Hamlet within about 1 hour, Village in 3-4 hours, Town by 8-10 hours. Rules: Hamlet 12 people, everyone housed, 3 days of food; Village 30 people, happiness 55, shrine, well and storehouse, 5 days of food; Town **80** people (plan: 70), happiness 60, chapel, market and school, and **2** families with three living generations (`goals.json town_generations.families`, was 3).

Measured (greedy bot, wagon, Normal; days, and hours at 1x): first settlers day 2 (0.2 h); Hamlet day 11-16 (0.9-1.3 h); Village day 33-39 (2.6-3.1 h); Town with 2 families and 70 people day 55-82 (4.4-6.6 h). With 3 families Town came on day 76 in one seed and never within 170 days in another (grandparents die before enough grandchildren are born), so 2 families it is; the 80-person rule adds roughly another week of growth toward the 8-10 hour target. Population levels off at the 150-person town cap around day 90-100.

## 11a. Multiplayer starts and waiting for players

**Own start per player.** `SimSetup.start_new_world(..., own_towns)`: in rival gods (always) and co-op with "Own town per player" (`World.own_towns`, the New World default; `false` = "One shared town", the old behaviour: one town founded by the first player, or by the world on a dedicated server) every player gets their own start of the world's preset (`World.start_preset`: `wagon` or `big_valley`, the full village for everyone) at their own site. `SimSetup.start_sites(w, n)` picks fair sites: free sites (no town) of the best, most similar value (`town_sites` score, best first; ids are in score order) whose territory does not overlap a town or an earlier pick (overlapping ones only when nothing else is left); never one site twice. World sizes bound the count: Valley 3-4 sites, Region 6-8, Highlands 10-12.

**Reserved sites (one per player slot).** An own-town world created for `max_players` (`SimSetup.start_new_world(..., own_towns, max_players)`, `World.max_players`) picks `start_sites(w, max_players)` at creation: the first ones go to the players already there, the rest are stored in `World.reserved_sites` (site ids, best first) for the players still to come, so every joiner up to `max_players` gets their own start even after hours of play. A reserved site is world state (saved, hashed, synced like `player_homes`) and is protected until its slot's player arrives:
- **Placement** (`check_placement`, so player blueprints, the auto player, presets and the big valley's streets alike): a footprint corner inside a reserved site's radius fails with `reserved_site` ("This land is kept for a player who has not arrived yet") unless the building town's centre is nearer (the same rule as overlapping territories, so a site picked next to a town in the overlap fallback does not take that town's own land).
- **Founding:** `found_town` and ECON's `send_founders` (daughter towns, migration of households to a new site) fail with `site_reserved` on a reserved site; `start_sites` (fallback picks for joiners beyond the reserve) skips reserved sites.
- **Release:** `join_player` takes the first reserved site (removing it from the list) before anything else; nothing else releases one. Solo worlds, shared-town worlds and `max_players` 0 (internal calls, old saves) reserve nothing. Reservations are made only when a world is created; a loaded world keeps the ones saved with it.

**World size per player count.** `SimSetup.PLAYER_CAPACITY` = {192: 3, 384: 6, 512: 8} own towns per size (worldgen gives 4 / 8 / 12 sites, all apart (measured over seeds 1-12), so at least one site stays free for daughter towns; the spec minimum is 3 / 6 / 10). `SimSetup.size_for_players(n, size)` returns the smallest size >= `size` that fits `n` own towns; the dedicated server uses it for a new own-town world, the New World dialog picks or suggests it (ui.md §2.3). When a world still has fewer free sites than requested, the reserve is as large as the free sites allow.

**Joining later.** `SimSetup.join_player(w, player, name)` (command `join_player`, issued by Game for the world, player 0): a player who already has a home keeps it (returning players: no second start); otherwise their reserved site (the first of `reserved_sites`), else the best free unreserved site gets their start; for the wagon preset the families stand on the old trail at the town's edge (`SimMigration.entry_point`) and walk in. Event `player_arrived` (town, the new people, `data {player, site, preset}`, text "Ben's wagon arrives at Willowbrook"). No free site left (only possible beyond `max_players`, or in worlds without reservations): the player's home becomes the host's town (the lowest player id with a town), event `player_joined_town` (`data {player, reason: "world_full"}`); in rival gods they may act in that town. Shared-town worlds: nothing changes. `World.player_homes` (player id -> town id) records every player's town; `SimSetup.home_town_id(w, player)`, `town_of_player`, `host_town_id`. A player's town stays when they leave and keeps being simulated. `start_preset`, `own_towns`, `player_homes`, `max_players` and `reserved_sites` are saved, hashed and synced.

**Waiting for players and pause (Game).** A new or loaded multiplayer world that is hosted waits (`Game.waiting`): nothing ticks, but joins and commands apply at once (between ticks, so replays match). The host starts with `start_play()` at any time, alone or with others (`n/max` is information only); a speed above 0 starts too. `autostart_players` N > 0 starts it once N players are connected (dedicated `--start-when=N`, also a host's command line). The dedicated server without `--start-when` runs at once. `set_speed(0, by)` records who paused (`paused_by`). `clock_state()` = `{speed, waiting, by}` goes through Net into `Session.clock`, which is saved with the world (a loaded multiplayer save waits again; **a new or loaded world always starts at 1x** after Start, never at its saved speed, and players raise it afterwards) and sent to clients, whose Game mirrors it (`apply_remote_clock`). Solo is unchanged.

## 12. Weather and miracle data (wave 3)

`World.weather` (synced; `SimWeather`, stream `weather`): `{kind: clear|cloudy|overcast|drizzle|rain|storm, intensity 0..1, wind 0..1, wet 0..1, until, local: [{tile, radius, until}]}`. Updated at the start of every hour; a Markov chain picks the next spell when `until` passes (clear 6-24 h, cloudy 3-12, overcast 3-10, drizzle 2-6, rain 2-8, storm 1-3; storms follow only overcast or rain and are rare, about 2 % of hours). `wet` is soil moisture: rain raises it, dry spells lower it. Effects: farm output x (1 + 0.1 wet); outdoor work (farmers, woodcutters, miners, builders) x0.95 in drizzle, x0.9 in rain, x0.75 in storms. ECON's `power_rain` adds a local shower for `powers.power_rain.hours` (2) around the tile (`local`) and wets the soil.

**Miracle events** (`kind == "miracle"`) carry `data: {power, tile, structure? | person? | household?, radius?}` so clients can play the effect (inspire, which only changes NET_SKIP mood effects, now raises a miracle event too).

## 13. Long soak (wave 3, `tools/balance_soak.gd`)

200 game days, 4 rival towns played by the greedy auto player on a 384 map (seed 2), every system on, invariants (`SimInvariants.check`) every day: **no violations**. Town tier first reached on day 73 (God 1; the "first to Town tier" win was detected, the result kept); all four towns at Town tier by day 180; 564 living people (64 graves) at the 150-per-town cap. Memory: 45 MB (day 20) -> 68 MB (day 100, population growth) -> +35 MB for the save/load copy the tool keeps from day 101 -> flat 103-107 MB to day 200. Logs stay bounded (200 events; relations about 20 per person; caches about 160 entries); only the replay log grows (about 7 commands per day). Save/load on day 101 gave an identical state hash, and the loaded copy replayed from the command log reaches the identical hash on day 200.

## 14. Stages, research, landmarks, home levels (plans/PROGRESSION_PLAN.md)

Code: `SimProgress` (`src/sim/progress.gd`: stages, research, landmarks, effects), `SimHomes` (`homes.gd`: levels, upgrades, joining), `SimCoins` (`coins.gd`, economy.md §3a), `SimDeposits` (`deposits.gd`). Data: `balance.json` `stages`, `stages_open`, `research`, `homes`, `territory.per_stage`, `migration.max_population_per_stage`; `tech.json`; `landmarks.json`; `buildings.json` (`tier` = stage id, `tech`, `home_level`, `landmark`, `phases`, `recipe`, `knowledge`, `upkeep`, `effects`, `coming_later`).

**Ten stages.** `Town.tier` (contract name kept) is the stage index into `SimCatalog.TIER_IDS` (camp, hamlet, village, market_town, town, city, industrial_city, electric_city, metropolis, megacity; `Town.Tier` enum, eras in `SimCatalog.ERAS`). `balance.json stages_open` (6) is the highest reachable stage in this version: stages 7-10 and their buildings, levels 5-8 and landmarks 7-10 are complete data flagged `coming_later` (the catalog loads them, the build bar hides them, placement fails `coming_later`); a later stream lifts the flag and `stages_open`. The daily check (`SimTowns.update_tier` -> `SimProgress.update_stage`, 06:50) raises the stage when every requirement of `balance.json stages.<next>` holds:

| Kind | Requirement | Hamlet | Village | Market town | Town | City |
|---|---|---|---|---|---|---|
| people | named residents + tenants (`SimProgress.population`) | 12 | 28 | 50 | 90 | 150 |
| housed / food / happiness | everyone housed; food days; mean happiness | housed, 3 d | 4 d, 52 | 4 d, 55 | 4 d, 57 | 4 d, 58 |
| building | finished buildings | - | well, shrine | storehouse, quarry, workshop, healer | market, school, tavern, mill and bakery | town hall, chapel, brickworks, smithy |
| landmark | the previous stage's landmark finished | Founders' Totem | Stone Circle | Bell Tower | Clock Tower | Cathedral |
| tech | the previous stage's `required` techs | - | crop rotation | masonry | timber framing | brick kilns, smelting |
| coverage | share of homes served (`SimCoverage.homes_share`) | - | - | water 80 %, faith 60 %, healer 50 % | + school 50 % (85/65/60) | 90/70/70/60 % |
| homes | lots at a home level or higher | - | - | - | 6 at level 2 | 8 at level 3 |

`SimProgress.requirements(w, town, stage)` returns `[{id, kind, text, have, need, ok}]` (also for the HUD through `SimGoals.tier_progress`). No requirement is "just wait"; the 3-generations rule is a milestone goal (faith_and_goals.md §5). Territory: `SimTowns.base_radius + territory.per_stage[stage]` (0, 6, 12, 18, 23, 28, ...). Immigration: `migration.tier_caps` and `max_population_per_stage` (150 up to the market town, 170 town, 220 city). A camp may already build hamlet buildings (homes, fields, wood). Building stages follow plan §2 (house, school, market, tavern, mill and bakery, fountain: market town; chapel, town hall, paved road, townhouse: town; quarry, workshop, storehouse, healer, bridge: village).

**Unlocks** (`SimProgress.unlock_fail(town, b)` -> `{code, detail}`; used by placement, the build bar and the bots): `coming_later`, `locked` (stage), `needs_tech` (`buildings.json tech`: brickworks and clay pit need brick kilns, iron mine and smithy smelting, glassworks, sand pit and rowhouse glassblowing, sheep farm and weaver weaving, aqueduct aqueducts, paved road stone paving, house timber framing, townhouse brick kilns).

**Research** (`tech.json`, 3-4 techs per stage 2-10, 7-10 as data): `Town.research = {done, current, progress: {tech: knowledge}, bank, rev, paid}` (saved, synced; read with `SimProgress.research`, written only by the simulation through `research_rw`). Knowledge per day (`SimProgress.knowledge_terms`): the elders' lore `research.base_per_day` (2) + `knowledge` x staffed workers of finished buildings (school 6 per teacher, library 10, observatory 8) + `research.per_pupil_day` (0.25) per child or teen whose home has school coverage, times `1 + effect research`; closed (unpaid) buildings give none. Hourly it flows into the current tech (or the bank when none is chosen, so nothing is lost); completion: event `research_done`, `Town.stats.techs`, the tech's effects apply. Command `research {town, tech}` fails with `unknown_tech`, `tech_known`, `tech_locked` (stage), `tech_after` (its `after` techs), `not_enough_coins`; switching keeps the progress per tech; coins are paid once per tech when it is started (economy.md §3a).

**Effects** (`SimProgress.effect(w, town, key)`, cached per research/bonus revision and structures revision): the sum over known techs, chosen landmark bonuses and finished buildings with `effects` (one per type, e.g. the guild hall). Keys used by stages 1-6: `prod.<good>`, `prod.all` (production rate), `build_speed`, `happiness` (a "Pride in the town" happiness term), `faith_income` (prayer faith), `festival_cost`, `festival_joy`, `coverage.<kind>`, `coverage.all` (coverage reach), `birth`, `health` (death hazard), `market_income` (minted on payday), `work_energy` (tiring at work), `attract` (attractiveness term), `research`, `learn` (skill gain), `power_cost` (miracle prices), `bakery`, `tool_bonus`, `trade_prices` (what traders pay). Data-only key for later stages: `sermon_global`.

**Landmarks** (one per stage; `buildings.json landmark: true`, category `landmarks`, one per town: `landmark_built`): multi-phase builds. `phases: [{name, cost, work_hours, faith?}]`; `Structure.phase` is the phase being built and `Structure.cost` its materials (difficulty-scaled), so hauling, the material cap and hastening work per phase; a finished phase starts the next (event `landmark_phase`), the last one finishes the building (`landmark_done`). Cancelling refunds the current phase's deliveries. Bonus choice and table: faith_and_goals.md §5. The Sky Spire (stage 10) is the Great Work: its phases carry `faith` as data for stream 5.

### 14c. Home levels and joined homes

`Structure.level` is the home level (1 cottage, 2 house, 3 townhouse, 4 rowhouse; 5-8 tenement, apartment, highrise, skyscraper as `coming_later` data with `tenants_per_tile`). The type keeps naming the lot it was placed as; **the footprint never changes**. A new `house` / `townhouse` / `rowhouse` starts at its `home_level`. Capacity (`SimHomes.capacity(s) -> Vector2i(beds, households)`, used everywhere instead of the catalog beds): per lot `floor(area x beds_per_tile)` beds (1.0 / 1.25 / 1.5 / 2.0) and `max(1, round(area x households_per_tile))` households (0.2 / 0.2 / 0.4 / 0.5), summed over the lots, plus `join_bonus_beds_per_lot` (1) per lot when joined.

**Upgrade** (command `upgrade {structure}` on a home; `SimHomes.upgrade_fail` gives `locked` (stage), `needs_tech`, `needs_services` (the level's `coverage` kinds at the home: level 2 water; 3 water, market, faith; 4 running water, market, healer, school), `busy_upgrading`, `top_level`): the home becomes a site for `upgrade_per_tile x area + upgrade_per_lot x lots` materials (level 2: 3 wood + 2 stone per tile, 1 tool per lot; 3: 3 bricks + 1 wood per tile; 4: 3 bricks + 1 stone per tile, 2 tools per lot) and `work_hours_per_tile x area` hours; `level` already holds the new level, `upgrade_from == type` marks a level upgrade; households stay and keep their home. Cancelling returns the delivered materials and the old level. Finished: event `upgraded`, `Town.stats.home_upgrades`. Level 4 homes also use `goods_per_day` per lot (economy.md §3b). Policy `auto_upgrade_homes` (`set_policy`): every morning up to `auto_upgrades_at_once` (2) upgrades whose materials are in stock, and, while families have no home, one join of two neighbouring level-2+ homes.

**Joining** (command `join_homes {structures: [ids]}`; `SimHomes.join_preview(w, ids)` returns `{ok, code, tile, footprint, level, lots, beds, households, name, cost}` for the UI): finished homes of one town and the same level whose footprints fill their bounding rectangle exactly (`join_shape` for gaps, overlaps and L shapes; `join_levels`; `join_too_big` above `join_max_lots` (4); `join_needs_two`); costs `join_cost_per_lot` (4 wood, 2 stone) from the stock. The lowest id stays and takes the combined footprint (`tile`, `footprint`), keeping its type, rotation and door; `Structure.lots` lists the original lots `[[x, y, w, h], ...]` so the view can draw a double house, row houses or a 2x2 block (`SimHomes.is_block`); the other structures are removed and their households move in. Names: `SimHomes.name_of` (Cottage, Double cottage, ..., Apartment block). Joined homes can't be lifted by the move miracle. Event `homes_joined`, `Town.stats.joined_homes`. Until the eras stream draws joined homes from `lots` and `level`, the view shows the surviving lot's model centred on the joined footprint.

**Tenants hook (stream 5).** `Structure.tenants` (int, always 0 now) counts the tenants of level 5+ homes; `SimProgress.population` already adds them for stage targets.

**Saves.** `SimCodec.FORMAT` 2. A format-1 world is migrated by `SimCodec.migrate_v1`: tiers camp/hamlet/village/town become the stages camp/hamlet/market town/town (no unlocked building is lost), `tier_seen` and `stats.tier_up_tick_N` follow, the required techs of the passed stages count as known, the territory follows the stage, home levels are at least their type's `home_level` (old houses level 2, townhouses 3). Tested in `test_sim_progression.gd`.

**Pacing** (`tools/balance_pacing.gd`: greedy bot, wagon start, Normal; it prints the day of every stage, techs, landmarks and the treasury). Targets: hamlet about day 3, village 12, market town 30, town 60, city 100. Measured (seed 1, size 192, after the release/0.3.0 day schedule): first settlers day 2, hamlet day 7, village 27, market town 45, town 68; the city was not reached by day 140 (cathedral coins and health/school coverage; the treasury hovered at 15-90 coins after the market opened, upkeep 5/day at the market town rising to 22/day at the town). The cathedral (300 -> 160 coins), observatory (500 -> 260) and the city's health/school coverage (0.7/0.6 -> 0.6/0.5) were lowered after that run. The early stages are slower than the targets mainly because stone before the first quarry (village) only comes from hand gathering for waiting sites.

## 15. History and the finale (stream EPILOGUE, `history.gd`, `book.gd`)

The game's ending (plan PROGRESSION_PLAN §5): finishing the stage-10 Great Work (`sky_spire`) completes the valley, shows a victory screen and the *Book of the Valley* (ui.md §11, ai.md §12); play continues. The book needs a record of the whole game, but `World.events` keeps only the last 200 entries, so the simulation keeps a separate, compact, **bounded** history.

**`World.history: Dictionary`** (SIM addition; saved and hashed, host only: `World.NET_SKIP`). Only ints, strings, arrays and dictionaries. Written only by `SimHistory`. Clients get **`World.history_view`**, a copy `SimHistory.publish` makes when the chapters change (`rev`: stage, landmark, prose, the finale) and on the first event of each game day, so the network resends it rarely (a world meta field, `NetCodec` protocol 8; not saved, not hashed). Readers use `SimHistory.record(w)` (the record on the host, the copy on a client).

```text
{ v: 1, rev: int,                                   # rev: bumped when chapters change (stage, landmark, completion, prose)
  peak: int, peak_tick: int,                        # valley population peak (sum of the towns)
  towns: { town id: { name, founded (tick), player (founding god), founders: [{id, name}] (<= 8),
                      stage, peak, peak_tick, stage_tick (last stage-up),
                      ms: [{t, k, x, d}],           # milestones: founding, stage, landmark, first, milestone, complete (<= 60)
                      eras: [{s, from, to (-1 open), pop, peak, n: {category: count},
                              lines: [{t, k, x, p: [person ids]}]}] } },  # one era per stage
  folk: { person id: [insults, feuds started, feuds ended] },  # <= 300 entries
  last_insult: [tick, person id],
  prose: { chapter key: {x: text, t: tick} },        # chronicle prose from the book_chapter command
  done: {} | {t, town, by, stats},                   # the finale, once
  pub: [rev, day] }                                  # last publish to history_view
```

- **Recording.** `SimEvents.add` hands every new event to `SimHistory.observe(w, e)` (the one hook; host only, clients read `history_view`). `src/data/history.json` maps event kinds to categories: `birth, death, wedding, feud (feud_started), peace (feud_ended), insult, miracle, wrath (smite), prayer (petition_answered), settlers (settlers_arrived, moved_town), departure (left_town), festival, goal, founding (founded, player_arrived), stage (tier_up, stage_up; the stage from `data.tier`, else `data.stage` as an index or a stage id), landmark (landmark_done, landmark_complete, landmark_built), bonus (landmark_bonus: the chosen landmark bonus), research (research_done), first (first_built, market_open), milestone (scenario_won, rivals_won), complete (valley_complete)`. Unknown kinds are ignored, so other streams add a kind by data only. A town is added on its first event (founders: its people who arrived within a day of `Town.founded_tick`, oldest ids first).
- **Bounds.** Milestone categories go to `ms` (at most `max_milestones` per town, `first` lines at most `max_first`, research at most `max_research`); stage, landmark, founding and complete always fit (stages and landmarks are at most ten per town). Every other category is **counted** in the current era (`n`) and keeps a line only while the era's per-category quota (`era_quota`) has room: the first weddings, births, deaths, feuds of an era are the ones the book tells. A stage event closes the current era (`to`) and opens the next one. `folk` keeps insult and feud counts for the feud-starters and peacemakers (the insulter of the same tick starts a feud; the household heads, eldest adult, end it), capped at `max_folk` (the entry with the smallest total and then the highest id goes). Lines are cut to `max_text` characters. A 200-day, 4-town soak stays under 60 KB of history.
- **Peaks.** Every observed event updates the town's peak (`Town.population`) and the valley peak (sum over towns).
- **The finale.** `SimHistory.valley_complete(w, town_id, by_player = 0) -> {ok, code, reason, stats}` completes the valley **once** (`already_complete` afterwards): closes every open era, writes `done = {t, town, by, stats}` where `stats = SimBook.valley_stats(w)` at that tick (per-player miracles from the host's replay log), adds a `complete` milestone and raises the event `valley_complete` (`data {town, by}`), which the UI listens for. **The Great Work stream calls this (or `SimHooks.valley_complete(w, town, by)`, the same) when `sky_spire` is finished; raising its own event of kind `valley_complete` (`data {by}`) completes the valley the same way, once, without a second event.** Command `complete_valley {town}` (system only: acting player 0; codes `system_only`, `no_town`, `already_complete`) is the same path for QA and tools.
- **Command `book_chapter {key, text}`** (system only): stores chapter prose written on the host (ai.md §12). `key` must be a chapter key of `SimBook.chapter_keys(w)`; the text is sanitized (control and bidi characters removed, `[`/`]` -> parentheses, at most two newlines in a row) and cut to `prose_max_chars`; empty text is refused (`bad_text`). Prose is replayed from the command log like any command.
- **Book assembly** (`SimBook`, pure, deterministic, also on clients): `assemble(w) -> {title, subtitle, complete, stats, chapters: [...]}`. Chapter: `{key, kind, town, title, subtitle, facts: [String], fallback, prose, source ("chronicle" | "written"), art, portraits: [person ids], stale}`. Order: the valley (prologue), then per town by founding: one chapter per era (`era:<town>:<stage>`; the first is the founding), its families (`family:<town>:<surname>`, the founders' surnames first, then the largest lineages, at most `families_per_town`), then `lives` (notable lives: longest-lived, most children, most devoted, the feud-starter, the peacemaker; from `World.people`, whose dead stay in the world), `miracles` (when the gods worked any) and, once complete, `epilogue` (the Great Work). `fallback` is templated prose from the facts (stable phrase choice by an MD5 hash of the key, never the RNG); `prose` is the stored chronicle text when there is one, else the fallback. `valley_stats(w)`: `{days, years, towns, population, peak, peak_tick, people_ever, generations, births, deaths, weddings, feuds, peace, landmarks, stages: {town: stage}, miracles, prayers, players: [{id, name, towns, devotees, faith, miracles}]}`. `pending_prose(w)` lists chapters that need chronicle prose: closed eras without prose, families whose prose is older than their town's last stage-up, and after the finale the epilogue, lives, miracles and the valley. `to_markdown(book)` renders the book as Markdown (export).
- Tests: `test_sim_history.gd` (recording by category, era quotas and closing, milestone and folk bounds, a long run stays bounded, determinism with the same seed, save/load and `SimCodec` round trip, the published copy on a client and how rarely it changes, `book_chapter` validation and sanitizing, trigger once only, solo and co-op assembly, fallback prose).
