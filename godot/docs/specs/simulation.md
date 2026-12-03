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

1 tick = 1 game minute, 1440 per day, 6 days per year. `Game` runs 5 ticks per real second at 1x (speeds 0, 1, 2, 5, 20; at most 40 steps per frame).
Order inside `Sim.step`: hourly town bookkeeping (homes, jobs, stats) at `tick % 60 == 0`, daily rules at 06:00 (life stages, tiers), then every person by ascending id, then `tick += 1`. Commands are applied by `Game` before the step.

**Coarse stepping (plan §4.8):** `Town.lod = N > 1` updates that town's people every N ticks with N-tick steps. The host sets it for towns no player watches. Deterministic for a given setting history (the setting is part of the state).

## 3. Terrain (WorldGen)

- Heights 0.5..40 m; mountains frame the map, valleys inside. `water_level` is the lowest water surface (river mouth).
- **Water:** `ground == WATER` marks water; `water_surface[i]` is the surface height there (rivers descend, ponds are flat). Draw water at that height.
- Trees: `tree_tiles`/`tree_kinds` (0 oak, 1 birch, 2 pine, 3 fruit); rocks: `rock_tiles`. Construction removes nature under a footprint and bumps `nature_revision`.
- Finished roads and fields change `ground` (ROAD_DIRT/ROAD_PAVED/FIELD) and bump `terrain_revision`.
- `town_sites`: `{id, tile, radius, score (0..1, sites sorted by score), parts {flat, water, forest, rock, fertility, shelter}}`. Counts 3-4 / 6-8 / 10-12 for 192/384/512.
- Old trails (`ROAD_DIRT` ground) link all sites and leave the map from site 0.

## 4. Commands

Dictionaries with `type`; the acting player (Session id, 0 = world) is passed separately. Results `{ok, code, reason, ...}` are plain data.

| type | fields | effect |
|---|---|---|
| `found_town` | `site`, `name`? | Town at a free site with the wagon (one town per player for now) |
| `place_blueprint` | `building`, `tile` (top-left of the rotated footprint; Vector2i, `[x, y]` or `{x, y}`), `rotation` 0..3, `town` | New PLANNED structure, returns `id` |
| `cancel_blueprint` | `structure` | Removes a site, refunds delivered materials |
| `demolish` | `structure` | Removes a finished building, refunds half the cost, evicts |
| `prioritize_blueprint` | `structure`, `priority`? | Builds this site first |
| `assign_job` | `person`, `workplace` (0 = none), `profession`? (`"builder"`) | Job or builder duty |

Placement codes: `unknown_building, bad_rotation, locked, out_of_bounds, outside_territory, other_territory, water, rock, occupied, on_road, slope, blocks_door, door_blocked, no_road, needs_forest, needs_rock, too_many_sites`. Others: `bad_command, unknown_type, unknown_player, no_world, no_site, site_taken, already_founded, bad_name, no_town, not_your_town, no_structure, not_blueprint, not_finished, no_person, too_young, not_workplace, other_town, no_free_slot, bad_profession`. Texts in `SimCommands.REASONS` (wrap in `tr()`).
Permissions: solo/co-op any player in any town; `rivals` only in the player's own town. NET checks Session roles before.

## 5. Construction

PLANNED (stage 0, stakes) -> BUILDING on the first delivery or work (stage 1 foundation, stage 2 frame from 45 %) -> DONE (stage 3).
Haulers reserve `incoming` and carry at most 8 units from the nearest storage (stockpile/storehouse) entrance. Work progress never exceeds the delivered share of materials (`status_text` gives "Waiting for 8 stone"). Builders work at full rate, idle adults at half; when a town has no builders, workers take turns on the sites. Exactly the catalog cost leaves the stock.

## 6. People

`Person.action` is the current plan (`sleep, eat, work, haul, build, socialize, pray, play, rest, stock_pantry, wander, idle`), executed as steps (walk, then act). People re-plan only when an action ends. View fields every tick: `pos`/`prev_pos` (tile coords, integer = tile centre), `facing`, `anim`, `activity`, `inside` (structure id when indoors: hide or dim the person).
Needs 0..100 decay per hour (`balance.json` `needs`); happiness follows a weighted target. Meals take 1 food from the home pantry or the town stock. Production per worker-hour lands in `Town.stock` (fields scale with fertility; the workshop uses 2 wood per tool).

## 7. Determinism, hashing, saves

- All randomness from `World.rng` streams; iteration by ascending id; caches are transient (`World.cache`, `navs`, `occupancy`).
- `World.state_hash()` / `SimCodec.state_hash(world)`: MD5-based 64-bit hash of entities, meta, rng states and a cached terrain hash. The replay log is not hashed.
- `Game.replay(size, seed, mode, players, preset, log, until_tick)` reproduces a run from `World.command_log`.
- Saves: `user://worlds/<slug>.genesis` = `GNSW`, u32 version (1), u32 + Session state, `SimCodec.encode` (zstd). Loading restores the Session state.
- NET: fields listed in each class's `NET_SKIP` are host-only.

## 8. Game autoload API

```text
signals world_started, world_closed, tick_advanced(tick), command_applied(cmd, result), speed_changed(speed)
world: World, world_name, speed, simulating, tick_ms
start_new_world(size, seed, mode="solo", players=[1], preset="wagon", name="") -> World   mode "big_valley" = solo preset
submit_command(player_id, cmd) -> {ok, code, reason}   validated now, applied at the next tick
set_speed(v), tick_fraction(), advance(n), step_tick(), state_hash()
save_current(name=""), load_saved(name) -> bool, close_world()
adopt_remote_world(world)  (NET client)    host_world(opts)  (dedicated server)
is_authority() -> false on Net clients: they never tick
```

## 9. Performance (headless, this dev PC)

Worldgen 192/384/512: 0.25-0.3 / 0.9-1.2 / 1.7-2.7 s (budget 5 s). Ticks per second (20x needs 100): wagon ~25 000-40 000, big_valley ~5 000-7 000, one town of 150 people ~1 000-1 300, 4 towns with 612 people ~250-330 (~360 with 3 towns at `lod` 4). Ranges: the machine was shared with other jobs.
Tools: `tools/balance_perf.gd`, `tools/balance_bot.gd` (styles greedy/passive/neglect), `tools/balance_worldmap.gd` (PNG maps).
