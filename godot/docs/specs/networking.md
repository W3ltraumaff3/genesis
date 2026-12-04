# Spec: Networking, sessions and multiplayer

**Status:** implemented (first version) · **Owner:** stream NET · **Plan:** `plans/CITY_BUILDER_PLAN.md` §4.8, §6.4, §6.5

Files: `src/autoload/net.gd` (transport, handshake, lobby, sync driver, RPCs),
`src/autoload/session.gd` (players, roles, permissions, modes, identities),
`src/net/codec.gd` (world snapshot, entity encoding, hash), `src/net/delta_tracker.gd`
(host baseline and deltas), `src/net/replica.gd` (client apply), `src/net/positions.gd`
(people positions and interest), `src/net/lan.gd` (LAN announcements),
`tools/net_smoke.gd` + `tools/net_smoke.py`, `tests/godot/test_net_*.gd`.

## 1. Goals

- **One code path.** Solo is a local host with one player (`OfflineMultiplayerPeer`, peer 1, no socket). Gameplay asks `Net.is_host()`, never "solo or multiplayer".
- **Non-developers can host.** "Host game" opens the port by UPnP, shows its status, announces itself on the LAN; friends pick it from a list or type `IP:port`.
- **Join any time.** A long-running builder: players drop in and out of a world that keeps going. A joining player gets a compressed full snapshot, then deltas.
- **Persistent identity.** A per-install player key identifies a god across sessions and days; returning players keep their god, faith and permissions.
- **Host-authoritative.** Only the host simulates. Clients render a replica and send commands. Periodic checksums detect divergence and heal it with a fresh snapshot.
- **Budget:** under **50 KB/s per client** with 150 people in view (§7.5).
- **1–8 players** per world (soft cap `Net.max_players`, default 8).

## 2. Hosting modes

| Mode (`Net.Mode`) | How | Notes |
|---|---|---|
| `SOLO` | `Net.start_solo(name)` | Offline peer, id 1, Session mode `solo` |
| `HOST` (listen) | `Net.host(name, opts)` | The host plays too; UPnP + LAN announce |
| `SERVER` (dedicated) | user arg `--server` (`godot --headless -- --server ...`) or `Net.start_dedicated(opts)` | No local player, logs to stdout |
| `CONNECTING` / `CLIENT` / `RECONNECTING` | `Net.join(ip, port, name, password)` | Client states |

Dedicated server flags (user args after `--`, also accepted as plain args):

| Flag | Default | Meaning |
|---|---|---|
| `--server` | - | Start as dedicated server |
| `--port=N` | 24713 | UDP game port (LAN discovery always uses 24714) |
| `--name=TEXT` | `GENESIS server` | Name shown in the LAN browser |
| `--password=TEXT` | none | Join password |
| `--mode=coop\|rivals` | `coop` | Session mode for a new world |
| `--world=NAME` | `server` | World save name, passed to `Game` |
| `--max-players=N` | 8 | 1..8; own-town worlds reserve a site per player slot, and a new one grows to a size that fits them (simulation.md §11a) |
| `--start-when=N` (alias `--autostart=N`) | none | Wait for players until N are connected, then start; without it the server runs at once |
| `--towns=own\|shared` | `own` | Co-op: every player their own start, or one town founded by the world |
| `--preset=wagon\|big_valley` | `wagon` | Start preset of a new world |
| `--no-upnp` | off | Skip router port mapping |
| `--no-lan` | off | Don't announce on the LAN |

On start the server logs one line per event (`[Net] ...`): listening, UPnP result, joins, leaves, rejections with reason, empty/in use.
Net then calls `Game.host_world(opts)` if Game has it (SIM loads or creates the world). The `--server` autostart only happens in a normal game boot; tool scripts run with `-s` (tests, smoke) call `Net.start_dedicated(Net.parse_server_args(args))` themselves.
`host()` / `start_dedicated()` return an `Error`; on failure the UI shows `Net.reason_text("NET_ERR_PORT")`. Hosting again on the same port right after leaving works (the old peer is closed first).

## 3. Connectivity

- **Transport:** `ENetMultiplayerPeer`, UDP **24713** by default (`--port=N`, host dialog), ENet **range-coder compression** both ends. `Net.active_port` is the port in use. Server relay off: clients only talk to the host.
- **Peer timeouts:** lenient (`set_timeout(32, 5000, 15000)`), short lags never disconnect.
- **UPnP:** discover + `add_port_mapping(port, port, "GENESIS", "UDP")` on a worker `Thread`. `Net.upnp_status`: `""` idle, `"pending"` while running, `"ok"`, `"failed: discover|no gateway|mapping (code)"`. Signal `upnp_status_changed(status)`. `Net.external_ip` is filled on success (shown in the host panel so friends can join by IP). The mapping is removed on `leave()` and on quit; a mapping that finishes after the host already left is removed at once.
- **LAN discovery:** the host broadcasts once per second to `255.255.255.255:24714`:
  `GENESIS|<protocol>|<name>|<port>|<players>|<max>|<mode>|<password 0/1>|<world>`
  (`<name>` = host player or server name, `<world>` = the world's name: `host(…, {world_name})`, the dedicated `--world=`, else `Game.world_name`).
  (the plan's minimum `GENESIS|proto|name|port|players|mode` plus max players and a lock flag for the browser).
  `Net.start_lan_discovery()` listens and keeps `Net.lan_games = [{name, world, ip, port, players, max_players, mode, password}]`, deduplicated by `ip:port`, expiring after 4 s, sorted by name. Other magic, other protocol, malformed fields or out-of-range numbers are ignored. `|` in names is replaced by `/`. If 24714 is busy, `Net.lan_listening` stays false; joining by IP still works.
- **Join by IP:** `Net.join(ip, port, name, password)`; `parse_address("host:port")` helper for one text field.

## 4. Handshake

`Net.PROTOCOL_VERSION` is 11 (11: stages 7-10, `Structure.tenant_mood` and `great_work`, command `offer_faith` (simulation.md §16g); 10: co-op state (economy.md §6b): World meta `deposits`, `deals`, `contracts`, `merges`; Town `co_gods`, `radius_bonus`, `merged_from`, `shared_cut`; Structure `shared`, `contributions`; caravan `kind`/`pay_to`/`structure`; the co-op commands (co-op had first claimed 8); 9: `World.history` in the world meta for the book and the finale, hidden from clients who get `World.history_view`, commands `complete_valley` (system) and `book_chapter`; 8: `Person.life_goal` / `goal_offer` / `goal_history` (slow cadence), the host-only command `choose_life_goal`, AI request kind `petition_text`; 7: the clock carries `locked`, `skipping`, `why`, `slow_n`; clock commands `set_speed_lock`, `skip_to_morning`, `cancel_skip`; 20x became 10x; 1: first version; 2: `water_surface` as a terrain array, snapshot and delta format 2; 3: entity parts with cadences, `World.events` by id, snapshot and delta format 3, world name in LAN announcements, `_rpc_set_color`; 4: AI requests; 5: the world clock in the session state, clock commands; 6: `World.max_players` / `reserved_sites` meta fields, `_rpc_player_status` with ping and connection state). Bump it with every wire-format change.

RPCs whose names sort first (`_rpc_00_*`) keep stable RPC ids across versions (Godot numbers RPCs by sorted name), so an old client always gets a readable rejection. Never rename them or change their arguments.

1. ENet connects. Host puts the peer in `pending` (deadline 8 s) and sends `_rpc_00_challenge(nonce, password_required)`.
2. Client answers `_rpc_00_hello(protocol, game_version, name, player_key, proof, token, last_seq)`:
   - `proof = sha256(nonce + password)` hex, or `""` (the password never crosses the wire).
   - `token`: reconnect token from a previous welcome in this host session, else `""`.
   - `last_seq`: last delta the client applied (for a token resume), else -1.
3. Host checks (`Net.check_hello`), in this order, and answers `_rpc_00_reject(reason)` or `_rpc_00_welcome(player_id, token, session_state)`:

| Reason key | When | Player-facing text (`Net.reason_text`) |
|---|---|---|
| `NET_ERR_VERSION` | protocol or game version differs | "The host runs a different version of GENESIS (host x, you y)." |
| `NET_ERR_PASSWORD` | wrong or missing proof | "Wrong password." |
| `NET_ERR_FULL` | `max_players` connected players | "The world is full." |
| `NET_ERR_BANNED` | key kicked with ban | "You can't join this world." |
| `NET_ERR_NAME` | empty name after cleaning | "Please choose a player name." |
| `NET_ERR_KEY` | key malformed | "Your player identity is invalid." |
| `NET_ERR_TIMEOUT` | client: no welcome in 8 s | "The host did not answer." |
| `NET_ERR_CONNECT` | client: ENet could not connect | "Could not reach the host. Check the address and that the port is open." |
| `NET_ERR_LOST` | connection lost and reconnect gave up | "Lost the connection to the host." |
| `NET_ERR_HOST_CLOSED` | host left deliberately | "The host closed the world." |
| `NET_ERR_KICKED` | host kicked us | "The host removed you from the world." |
| `NET_ERR_PORT` | host: the UDP port could not be opened | "Could not open the game port. Is another game already hosting on it?" |
| `PERM_*` | command result: permission missing (§6) | e.g. "You are not allowed to build in this world." |

An unknown reconnect token is not an error: the hello also carries the key, so the player is admitted by identity.

4. Identity: the host's Session maps `player_key -> player id` (§6). A token resume maps to the same player directly. A key already used by a **connected** player:
   - equal to the host's own local key (two instances on one PC) -> a derived identity `sha256(key + ":2")`, deterministic, so it is the same god next time;
   - otherwise the old connection is assumed dead and taken over (it is dropped).
5. On welcome the client stores token and player id, then receives the world (§5).
6. Player names: trimmed, `|`/newlines/tabs replaced, max 24 chars.

Player key: 32 hex chars, created once per install (`Crypto.generate_random_bytes(16)`), stored in `user://net_identity.cfg` (with the last server for a "Rejoin" button). Tests and the smoke tool set `Net.persist = false` and/or `--player-key=HEX`.

## 5. Join any time, sync

### 5.1 Overview
- The host keeps a **baseline**: the per-entity encodings it has broadcast last (`NetDeltaTracker`). It exists only while at least one client is connected (no cost in solo).
- Every `DELTA_INTERVAL` (0.25 s, or the next frame after an applied command) the host diffs the world against the baseline and broadcasts one **delta** (if anything changed), sequence-numbered and stamped with the tick. The baseline advances.
- The diff is **time-sliced**: at most `SLICE_BUDGET_USEC` (2.5 ms) of entity encoding per frame, so a listen host never hitches (a full diff of 600 people and 2000 structures costs about 23 ms). Entities are encoded when visited, so one delta may mix consecutive ticks; the baseline always equals exactly what was sent, which is all the checksum needs. Before a snapshot or a backlog resume the running round is finished at once.
- When the last client leaves, the baseline and backlog are kept for `RECONNECT_S` (60 s), so a quick return gets only the missed deltas.
- A joining client gets the host's **snapshot of the baseline** (after a forced delta step, so baseline = world), chunked, then every later delta. Snapshot and deltas share one reliable ordered channel, so no delta can overtake its snapshot.
- Clients apply deltas strictly in `seq` order. A gap (should not happen) triggers a resync request.
- **Checksums:** every 5 s the host sends `(seq, hash)` of the baseline. A client hashes its replica after applying `seq`; mismatch -> `_rpc_want_snapshot` (rate-limited, 1 per 10 s) -> fresh snapshot. `Net.checksum_checked(ok)` reports it.
- **People positions** go on an unreliable channel at 10 Hz (§5.4), excluded from deltas and from the hash.
- If the host's `Game.world` object is replaced (new or loaded world), every client gets a new snapshot.

### 5.2 Entity encoding (`NetCodec`)
- The codec syncs every **script variable** of `World`, `Town`, `Household`, `Person`, `Structure` by reflection, so SIM can add fields without touching NET. Excluded: names starting with `_`, Object-typed properties, typed arrays of objects, and names listed in a class constant `NET_SKIP: Array[String]` (SIM uses it for host-only data such as RNGs or logs).
- Person's volatile `pos`, `prev_pos`, `facing`, `anim` are **not** in the entity encoding (positions channel), except that a newly added person carries its position once.
- An entity is a list of **parts**, each `var_to_bytes([values])` (`NetCodec.encode_parts`): part 0 = the plain fields that rarely change (identity, `id` first), part 1 = the plain fields in `NetCodec.LIVE` (people: happiness, activity, action, inside, carry ...; structures: state, progress, stage ...; towns: treasury, food_days ...; households: purse, mood ...), then one part per Array/Dictionary field (needs, relations, memories, stock ...). A delta carries `[id, changed part indices, part bytes]`, so a change of a person's needs resends ~200 B, not the whole person with ~3 KB of relationships. The schema (property names per kind) is part of the snapshot and is checked on the client.
- **Cadence** (`NetCodec.CADENCE`, a class may add names in `NET_SLOW`): parts are diffed every round by default; people's `needs` every 2nd round (0.5 s); inspector data (`relations`, `happiness_reasons`, `memories`, `skills`, `stats`, `temperament`, `traits`; town `stats`, `attractiveness_terms`; household `leave_reasons`) every 8th round (2 s). A full `step()` (before a snapshot or backlog resume) diffs everything. The baseline still equals exactly what was sent, so checksums stay exact.
- **Events:** `World.events` is an append-only log (ids grow, `NetCodec.EVENTS_MAX` = 200 = `SimEvents.MAX_EVENTS`). It is not a meta field: deltas carry only the entries with an id above the last sent one; both sides trim to the newest 200. The snapshot carries the window, the hash covers every entry in order. Entries must not change after they were appended.
- **Quantisation** (stops slow floats from re-sending every tick; idempotent, so host and client hash the same bytes): floats snap to 1/64 by default, recursively inside Vector2/Vector3/Array/Dictionary; per field overrides in `NetCodec.QUANT` (Person `needs` 2.0, `happiness` 1.0, `relations`/`skills`/`temperament`/`happiness_reasons` 1.0; Household `mood` 1.0; Town `attractiveness` 0.5, `food_days`/`faith` 0.25; Structure `progress` 1/256, `condition` 1.0).
- **World meta:** the remaining World script variables (seed, size, water_level, revisions, next_id, next_event_id, town_sites, mode, players, pending_settlers, feuds, auto_accept, SIM additions), one encoding per field, sent per changed field. All small (`test_meta_fields_stay_small`).
- **Terrain:** the per-tile arrays `NetCodec.TERRAIN_ARRAYS` = `height`, `ground`, `fertility`, `water_surface` (river surfaces, SIM), exact. They are not meta fields: deltas send only changed 2048-element chunks (compared natively per chunk), plus a resize entry when an array changes length. A world size change forces a snapshot. Every other World field (`mode`, `players`, `nature_revision`, revisions, `town_sites`) is small and stays meta; `test_meta_fields_stay_small` guards that.
- **Client-side caches:** the replica lacks SIM's host-only fields (`occupancy`, `cache`, person order). After a snapshot and after deltas that touch them, `NetReplica.refresh_derived()` calls `World.rebuild_occupancy()` and `World.mark_people_changed()` and clears `World.cache`, so helpers such as `structure_at()` and `SimSetup.find_spot()` work on clients.
- **Nature:** trees as the set of `Vector3(x, y, kind)`, rocks as the set of `Vector2`; deltas send removed and added keys. Clients keep array order of arrival; the hash sorts keys.
- Unknown entity ids on removal are ignored; changed entities that don't exist yet are created.

### 5.3 Formats
All multi-byte numbers little endian. `var_to_bytes` never with objects.

- **Snapshot** (`NetCodec.encode_snapshot`, version 3): `"GNS" + u8 SNAPSHOT_VERSION + u32 raw_size + zstd(var_to_bytes(payload))`, payload `[seq, tick, schemas, meta{name: bytes}, terrain[size, height, ground, fertility, water_surface], nature[tree_tiles, tree_kinds, rock_tiles], entities{kind: [parts]}, positions bytes, events[bytes]]`. Sent as 64 KB chunks `_rpc_snapshot_chunk(id, index, count, bytes)`; `Net.snapshot_progress(done, total)` for a loading bar.
- **Delta**: `u8 DELTA_VERSION + u8 flags(1 = zstd) + [u32 raw_size] + body`, body `var_to_bytes([seq, tick, meta{name: bytes}, terrain_chunks[[array_index, chunk_index, packed] or [array_index, -1, new_length]], nature[trees_removed, trees_added, rocks_removed, rocks_added], kinds{kind: [[[id, part indices (empty = all, for new entities), part bytes]], removed ids, added positions]}, new events[bytes]])` (version 3). Compressed with zstd when the body is over 512 bytes.
- **Hash**: MD5 over meta (sorted names), the terrain arrays, sorted nature keys, every entity's parts by kind and sorted id, and the event window in order; hex string.
- **Positions** go out in packets of at most 150 people (`NetPositions.PER_PACKET`), so an unreliable packet never exceeds the ENet MTU.

### 5.4 People positions and interest
- 10 Hz unreliable-ordered packet per client (`NetPositions`): `u8 version, u32 tick, u8 anim_count, anim strings (u8 len + utf8), u16 count`, per person `varint id delta (ids ascending), u16 x, u16 y, u8 facing, u8 anim index`.
- `x, y` = tile coords × 64, clamped 0..65535 (worlds up to 1024 tiles): **max error 1/128 tile (1.6 cm)**. `facing`: TAU/256 steps, max error TAU/512.
- **Interest:** clients report their camera tile (`Net.set_camera_tile(tile)`, sent at most 4 Hz). People within `INTEREST_RADIUS` = 64 tiles are "near": sent when their quantised state changed, and at least once a second. Everyone else is "far": sent once a second, spread evenly over the ten packets by `id % 10`. Unknown camera = everyone far. Cap 600 entries per packet.
- The client sets `prev_pos = pos`, `pos = received` and emits `positions_applied(tick)`; VIEW interpolates over the 0.1 s packet interval.

### 5.5 Budget

With the **real simulation** (`test_net_real_game.gd`, measured from the host's byte counters with 28 B per message overhead, camera on a town):

| World | Speed | Deltas | Positions | Total per client |
|---|---|---|---|---|
| 150 people after two game days (≈ 21 relations each) | 1x (5 ticks/s) | ≈ 1.7 KB/s | ≈ 1.4 KB/s | **≈ 3 KB/s** |
| same | 20x (100 ticks/s) | ≈ 9 KB/s | ≈ 7 KB/s | **≈ 16 KB/s** |
| 4 towns, 610 people (384 map) | 1x | ≈ 1.7 KB/s | ≈ 4.6 KB/s | **≈ 6 KB/s** |
| same | 20x | ≈ 15 KB/s | ≈ 9 KB/s | **≈ 25 KB/s** |

All under the 50 KB/s budget (asserted for 150 people at 1x and 20x and 610 people at 1x). Before entity parts and cadences, the SIM-LIFE fields (relations, happiness reasons, skills) cost ≈ 17 KB/s at 1x and ≈ 41 KB/s at 20x for 150 people, ≈ 48 KB/s at 20x for 610.

Synthetic baseline (`test_net_codec.gd::test_bandwidth_budget`, demo world, 28-40 B per packet overhead included):
- Positions: 150 people in view, 10 Hz, 7 B each when moving, idle people once a second: **≈ 6 KB/s** (worst case, all 150 walking every packet: ≈ 11 KB/s). Far people add ≈ 0.7 KB/s per 100.
- Deltas: 150 people with drifting needs and happiness, births, deaths, sites in progress, trees cut, roads laid, at 4 Hz: **≈ 5 KB/s** after zstd.
- Total ≈ **10–16 KB/s per client** against the 50 KB/s budget (the test asserts < 50 KB/s). `Net.stats()` reports live numbers per player.
- Snapshot (one-off): Valley world with one town ≈ 100–200 KB; a 256² world with 600 people and 2000 structures ≈ 360 KB, sent as 64 KB chunks.

## 6. Session (`Session` autoload)

- `Session.mode`: `"solo"`, `"coop"`, `"rivals"`.
- `Session.players: {player_id: {id, name, key, color, role, connected, perms: {build, demolish, spend, powers}, data: {}}}`. Player ids are **Session ids** (1, 2, ...; never ENet peer ids), stable per world through the key. Structure `owner_player` and Town `founder_player` refer to them.
- Roles: `host`, `builder`, `visitor`. Default permissions:

| Mode / role | build | demolish | spend shared stock | powers on people |
|---|---|---|---|---|
| solo (host) | ✔ | ✔ | ✔ | ✔ |
| any host | ✔ | ✔ | ✔ | ✔ |
| coop builder | ✔ | ✘ (host can grant) | ✔ | ✔ |
| rivals builder (own god) | ✔ | ✔ (own only, SIM checks ownership) | ✔ (own town) | ✔ |
| visitor | ✘ | ✘ | ✘ | ✘ |

A fifth permission, **found** (found new towns), is ✔ for hosts, solo and rival gods, ✘ for coop builders (the host can grant it) and visitors.

- `Session.check_command(player_id, cmd) -> String`: "" or a reason key (`PERM_BUILD`, `PERM_FOUND`, ...). The permissions a command needs come from `Session.COMMAND_PERMS` (`permissions_for(cmd)`; all must be granted). SIM's command set (`SimCommands.TYPES`):

| SIM command | needs |
|---|---|
| `found_town` | build + found |
| `place_blueprint`, `cancel_blueprint`, `prioritize_blueprint` | build |
| `assign_job` | build (running the town's workforce) |
| `demolish` | demolish |
| `accept_settlers`, `decline_settlers` | build; in rivals also the town's founding god (`PERM_TOWN`; Net passes the world to `check_command`, SIM checks it again) |
| `set_auto_accept` | any player, not visitors (`player`, the player's own setting) |
| `hold_festival` | spend (uses the town's food and coins) |
| `offer_trade`, `accept_trade`, `decline_trade`, `cancel_trade`, `propose_contract`, `accept_contract`, `cancel_contract`, `contribute` | spend (SIM: only a god of the town decides for it, `SimDeals.may_deal`) |
| `set_sharing` | build |
| `propose_merge`, `accept_merge`, `cancel_merge` | build + spend |

  Game speed is host state, not a simulation command: the host's HUD calls `Game.set_speed(v, by)`; through Net the clock commands `set_speed {speed}`, `pause`, `resume`, `start_game`, `set_speed_lock {locked}`, `skip_to_morning`, `cancel_skip` need `admin` (host role only, so clients get `PERM_ADMIN`) and go to `Game.control_command(id, cmd)`, never to the simulation. `join_player` (a player's own start) needs `admin` too and SIM accepts it only from the world (player 0). Future types fall back to prefix rules (`place*`/`build*`/`plan*`/`road*`/`upgrade*` -> build, `found*` -> found, `demolish*`/`remove*` -> demolish, `spend*`/`trade*`/`transfer*`/`set_policy*` -> spend, `power*`/`miracle*` -> powers). Unknown types need no permission (SIM still validates them; in rivals SIM also restricts each god to their own town).
- **Colours:** the local player's colour wish is `ShellPrefs.get_value("player", "color")` (an index into `Session.COLORS`; read only if the class exists). Clients send theirs after the welcome (`_rpc_set_color`); the host grants it when no other player has that colour (`Session.set_color`), else the player keeps an automatic free colour.
- Faith pools and congregations are simulation state and belong in the World (SIM, synced by the codec). `players[id].data` is for small, slow mode data (chosen colour, starting town, etc.).
- Persistence: `Session.export_state()` / `import_state(dict)` (mode, next id, players by key, bans, clock). SIM's Save stores it with the world, so returning keys keep their god.
- Clients receive the player list without keys (`Session.public_state()`, with `clock`), on every change. Signals `players_changed`, `mode_changed`, `clock_changed`.
- **Clock:** `Session.clock = {speed, waiting, by, locked, skipping, why, slow_n}` (waiting = the world waits for players; by = who paused, 0 = nobody/server; locked = speed lock; skipping = skipping to morning; why/slow_n = the last auto slow-down's reason and a counter, simulation.md §2a). The host's Net copies `Game.clock_state()` into it on Game's `clock_changed`; it is broadcast like the player list; a client's Net hands it to `Game.apply_remote_clock` (after the welcome, every session state and after adopting a world), so the client's HUD shows "Waiting for players" or "Paused by <name>". Helpers `is_waiting()`, `is_paused()`.
- Host controls: `Net.set_player_role(id, role)`, `Net.set_permission(id, perm, on)`, `Net.kick(id, ban)`.
- **Player status (ping and connection state).** Every `STATUS_INTERVAL_S` (2 s) and whenever the player list changes, the host builds `{player id: {ping, state}}` for every Session player (`Net.player_status_all()`): `ping` = the ENet round-trip time of their peer in ms (0 for the host's own player, -1 unknown/away), `state` = `connected`, `reconnecting` (lost the connection less than `RECONNECT_S` ago and may still come back with its token) or `away`. It goes to every client on the lobby channel (`_rpc_player_status(dict)`, validated: a Dictionary of int ids to small dicts) and is kept in `Net.player_status`; signal `player_status_changed`. `Net.status_of(id) -> {ping, state}` works on host and client (a client that is reconnecting itself reports `reconnecting` for its own id). The Players panel (ui.md §2.8) shows it.

## 7. Commands

- `Net.submit_command(cmd: Dictionary) -> int` returns a request id; the result comes as `command_result(request_id, result)` (always deferred, also in solo).
- Host or solo: Session permission check, then `Game.submit_command(local_player_id, cmd)`.
- Client: `_rpc_command(request_id, cmd)` on the command channel. The host checks the sender is a welcomed player, the command is a Dictionary under 8 KB with a String `type`, a rate limit (40 per second burst, 20/s sustained), the Session permission, then calls `Game.submit_command(player_id, cmd)` with the **authenticated** player id and answers `_rpc_command_result(request_id, result)`.
- Without a Game exposing `submit_command`, the result is `{ok: false, reason: "NET_ERR_NO_GAME"}`.
- An applied command (Game signal `command_applied`) schedules a delta on the next frame, so its effect reaches clients within one frame plus latency.

## 7a. AI requests from clients (ai.md §2)

- AI runs only on the host. A client's `Ai.dialogue()` / `Ai.group_backstory()` call `Net.request_ai(kind, args) -> int` (request id, -1 when not connected); the answer arrives as signal `ai_result(request_id, {ok, text, source, error})`.
- `_rpc_ai_request(request_id, kind, args)` (any peer, reliable, command channel): the host checks the sender is a welcomed player, `kind` is a String, `args` a Dictionary under 4 KB (`AI_MAX_BYTES`), and a per-peer token bucket (`AI_BURST` 4, `AI_RATE` 0.25/s) separate from the command bucket. It passes the **authenticated** Session id and the host's world to `Ai.serve_remote(world, player_id, kind, args, reply)` (Ai at `/root/Ai`, `ai_override` in tests). Errors: `NET_ERR_BAD_COMMAND`, `NET_ERR_RATE`, `AI_UNAVAILABLE`, and from Ai `AI_BAD_REQUEST`, `Unknown person.`, `Unknown settler group.`.
- `_rpc_ai_result(request_id, result)` (authority, reliable, command channel): text cut to 2000 chars, source and error to 16/200; sent only while the peer is still connected.
- Protocol version 4 (the RPC set changed).

## 8. Channels

| Channel | Mode | Traffic |
|---|---|---|
| 0 `CH_LOBBY` | reliable | handshake, session state, kicks, host closed |
| 1 `CH_WORLD` | reliable | snapshot chunks, deltas, checksums |
| 2 `CH_COMMAND` | reliable | commands and results |
| 3 `CH_LIVE` | unreliable ordered | positions (host->client), camera (client->host) |

## 9. Session lifecycle

- **Client loses the connection** (no bye): the host marks the player disconnected (Session `connected=false`, `player_left(id, "lost")`); the god stays in the Session. The client keeps rendering its replica and tries again every 2 s for up to 60 s (`connection_lost`, `reconnected`), with its token and `last_seq`. The host keeps a backlog of the last 480 deltas (2 min at 4 Hz); if the client's `last_seq` is in it, it gets only the missed deltas, else a fresh snapshot. If the host did not notice the old connection dying yet, the new one replaces it. After 60 s the client gives up (`disconnected("NET_ERR_LOST")`). If the host restarted meanwhile, the token is unknown and the key admits the client as the same god (with a snapshot).
- **Rejoin later** (crash, next day): plain join; the key gives back the same god.
- **Client leaves:** `_rpc_bye`, player marked disconnected at once.
- **Host leaves:** `_rpc_host_closed` to everyone, flush, close; clients get `disconnected("NET_ERR_HOST_CLOSED")` and do not reconnect. Game (SIM) pauses and saves. No host migration.
- **Dedicated server empty:** `server_empty_changed(true)` (Game may pause the world).

### 9a. Own starts and waiting for players

- **Reserved sites.** A new own-town world reserves a site per player slot up to `max_players` (simulation.md §11a), so every joiner up to the cap gets their own start; the host's town as a co-builder is only the last resort beyond the cap (Net already refuses joins above `max_players` connected players) or in shared-town worlds.
- On admit (new or returning player, before the snapshot goes out) and when a listen host starts hosting a running world, Net calls `Game.player_joined(id, {name, role, connected})`. In own-town worlds (simulation.md §11a) Game places the player's start with the `join_player` command: at once while the world waits or is paused (so it is in the joiner's snapshot), else at the next tick (it arrives as a delta). Visitors get no start; returning keys keep their town; a full valley (only beyond `max_players` or in worlds without reservations) makes them a builder in the host's town (event `player_joined_town`). Then `player_joined(id)` is emitted as before.
- A hosted new or loaded multiplayer world starts waiting (`Game.waiting`); the host presses Start any time (even alone); `--start-when=N` starts by itself at N connected players. A dedicated server without the flag starts at once. A new or loaded world always runs at 1x after Start (never at its saved speed).

## 10. Integration points

- **Game (SIM):** Net reads `Game.world`, calls `Game.submit_command(player_id, cmd)`, listens to `world_started`, `command_applied`. On clients Net calls `Game.adopt_remote_world(world)` if present, else sets `Game.world`; then emits `world_received(world)`. Game must only tick when `Net.is_host()`. Optional: `Game.host_world(opts)` for the dedicated server.
- **VIEW:** reads the World (on clients: the replica; contract fields only); listens to `world_received`, `world_delta_applied(tick, changes)` with `changes = {kind: {added, changed, removed}}` plus `terrain`/`nature` flags, and `positions_applied(tick)`; calls `Net.set_camera_tile(tile)`.
- **UI:** `Net.lan_games`, `lan_games_changed`, `upnp_status`, `connection_failed(reason)`, `disconnected(reason)`, `Net.reason_text(reason)`, `Session.players`, `players_changed`, `snapshot_progress`.

## 11. Tests

- `test_net_codec.gd`: snapshot round trip (all kinds, terrain, nature, meta, SIM-added fields), delta round trip (add/change/remove, terrain chunk, nature), hash agreement and mismatch detection, quantisation idempotence, version/garbage rejection, bandwidth budget with 150 people.
- `test_net_positions.gd`: quantisation error bound, encode/decode, interest selection, far-people round robin.
- `test_net_session.gd`: permissions per mode and role, command permission mapping, identity persistence, colours.
- `test_net_handshake.gd`: version mismatch, password proof, full world, LAN announcement parse/ignore other protocol, server args, reason texts, solo command path.
- `test_net_real_game.gd`: the real `Game` and simulation on the host (`SimSetup` world, 192 tiles, coop); a client joins, plans a `place_blueprint` with `SimSetup.find_spot` on its replica, sends it through `Net.submit_command`, sees it replicated with its owner; three checksums agree while people walk; positions match the host within 1/64 tile; bandwidth with 150 real people at 1x and 20x.
- `test_net_loopback.gd`: two Net nodes in one process over real ENet on localhost (manual polling): join, snapshot, command round trip, deltas, checksum agreement, reconnect with token and backlog.
- `test_net_mpstart.gd`: player status (ping, connected / reconnecting / away) on the host and mirrored on a client; reserved sites in the snapshot; the real Game over loopback ENet: a co-op own-town world waits (no ticks), a client joins and its town exists on both sides, the host starts and both advance, the host pauses (the client sees "paused by" and its `set_speed` / `start_game` are refused with `PERM_ADMIN`), a mid-game joiner's wagon arrives, a leaving player's town stays and a returning one gets no second start.
- `tools/net_smoke.py [--real]` runs `tools/net_smoke.gd` as separate headless processes (with `--real`: the real Game and simulation in every process, the dedicated server creating its world through `Game.host_world`): host + client (snapshot, command, matching checksums), a mid-game join, a wrong-version client, a client that drops and reconnects with its token; with `--real` also `host-wait` + `join-wait` (waiting with the joiner's own town at tick 0, Start, pause, the client's speed request refused).

## 12. Public API (what other streams call)

```text
Net (autoload /root/Net)
  start_solo(name, mode="solo", reset_session=true)
  host(name, {port, upnp, lan, password, mode, max_players, reset_session}) -> Error
  start_dedicated(opts) -> Error              opts = Net.parse_server_args(args)
  join(ip, port, name, password="")           -> connected | connection_failed(reason)
  leave(reason="")                            -> session_ended(reason)
  is_host() / is_client() / is_online() / is_reconnecting() / reconnect_time_left()
  player_status {id: {ping, state}}, status_of(id), player_status_all() (host), player_status_changed
  local_player_id() -> int                    Session id of this machine's god (0 on a server)
  submit_command(cmd: Dictionary) -> int      -> command_result(request_id, {ok, reason, ...})
  set_camera_tile(tile: Vector2)              VIEW, every frame is fine
  set_player_role(id, role) / set_permission(id, perm, on) / kick(id, ban=false)   host only
  start_lan_discovery() / stop_lan_discovery(); lan_games, lan_games_changed
  upnp_status, external_ip, upnp_status_changed(status); active_port; server_name
  replica.world (client), stats(), last_server(), reason_text(key), parse_address(text)
  signals: players_changed, connected, connection_failed(reason), disconnected(reason),
    connection_lost, reconnected, player_joined(id), player_left(id, reason),
    world_received(world), world_delta_applied(tick, changes), positions_applied(tick),
    snapshot_progress(done, total), checksum_checked(ok, seq), command_result(request_id, result),
    (stats(): per player world_bps, live_bps, total_world, total_live)
    session_ended(reason), server_empty_changed(empty), lan_games_changed, upnp_status_changed(status)

Session (autoload /root/Session)
  mode, players {id: {id, name, color, role, connected, perms, data}}, players_changed, mode_changed
  can(id, perm), check_command(id, cmd) -> "" | reason, permission_for(cmd)
  role_of(id), player_name(id), player_color(id), data(id), connected_ids()
  export_state() / import_state(dict)         SIM's Save stores this with the world
  then Net.host(name, {reset_session: false}) keeps the imported players

Game (SIM) as Net uses it
  world: World; submit_command(player_id, cmd) -> {ok, reason, ...}
  signals world_started, command_applied(cmd, result); optional adopt_remote_world(world), host_world(opts)
```
