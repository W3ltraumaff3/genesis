# GENESIS 2 — "Sims in SimCity" redesign plan

- Status: **Direction approved** (product owner, 2026-12-03); details open for review
- Date: 2026-12-03
- Supersedes on approval: the "observe and intervene" vision in `docs/01_PRODUCT_DESIGN.md` and product priority #1 in `CLAUDE.md`
- Engine: **full rewrite in Godot 4** (decided 2026-12-03). Carries over the proven ideas: deterministic, command-driven simulation with replay, a bounded AI scheduler with player-first admission (ADR 0006), offline fallbacks, local-first security
- The TypeScript/Babylon game stays playable as "GENESIS classic" until the Godot build reaches parity

## 1. Product owner decisions (2026-12-03)

| Question | Decision |
|---|---|
| How do you build? | **Place individual buildings** on the grid: houses, farms, workshops, roads. People move in, claim homes and take jobs. |
| Who pays and builds? | **Blueprints + faith.** You place blueprints; villagers haul materials and build them over time. Faith from worship pays for miracles, faster construction and direct meddling. |
| What makes it challenging? | **Needs & economy**, **social life**, **goals & progression**. Seasons and disasters are *not* part of the core challenge (weather stays as atmosphere and as a god power). |
| AI priority | Player chats and commands go first and skip background pacing, but never interrupt a running request (done: ADR 0006). |
| Graphics | As pretty as the stack allows. Target the settlement art direction in `references/02-settlement-art-direction.png`. |
| Engine | **Godot 4**, full rewrite, so the game is one executable that non-developers can play, host and join (§6). |
| Multiplayer | Self-hosted, Brandmauer-style (ENet/UDP 24713, UPnP, LAN discovery), extended for a long-running builder: join any time, persistent worlds, dedicated server. Two modes: **Co-op valley** and **Rival gods** (§6.5). |
| World size | Big enough for **several towns**: one or more per player, connected by roads, trade and migration (§4.8). |
| Start | Small wagon start (2 households), plus a "Big valley" preset with 30 people. |
| Settlers | Each group shows a settler card (accept or decline); setting to auto-accept when a free home exists. |
| Assets | Generated locally with **Flux 3 Klein** (textures, portraits, icons, art) and **Pixal3D** (props as 3D models) (§8). |

## 2. Vision

A cozy, small-scale settlement builder with a life-sim heart. You are the valley's god **and** its town planner. You lay out a hamlet, and families arrive, fall in love, have children, grow old, quarrel and make up. You can open the village register at any time and see exactly how everyone is doing and who belongs to which family.

It should feel active: something to decide every minute (where the next cottage goes, whether to accept a newcomer family, whether to spend faith on a hungry household or save it for the chapel), and something to *watch* between decisions (people living in what you built).

### Design pillars

1. **You build, they live.** Every building changes someone's life in a way you can see and read.
2. **Everyone is a person.** Names, families, homes, jobs, moods and memories, all inspectable in the register.
3. **Pressure with a way out.** Shortages and unhappiness build up visibly before they hurt. There is always a readable cause and at least one fix.
4. **A god with a budget.** Faith is earned from your people and spent deliberately. Miracles are powerful, never free.
5. **Pretty enough to just watch.** Warm light, living streets, smoke from chimneys.

### Non-goals (this redesign)

- Large-scale city simulation (traffic, zoning). Towns stay personal: up to ~150 people each, several towns per world.
- Disasters and seasonal survival as a core loop (possible later as an optional mode).
- Direct control of every villager's moment-to-moment action. You influence; they decide.

## 3. The core loop

```
 Plan          Build             Settle            Live                 React
 place     ->  villagers haul -> families move  -> work, eat, love,  -> fix shortages,
 blueprint     & construct       in, take jobs     quarrel, pray        spend faith,
    ^                                                                   chase goals
    |____________________________________________________________________|
```

- **Minute to minute:** place and adjust blueprints, answer petitions, accept or decline settlers, chat with villagers, use small miracles.
- **Day to day (≈5 real minutes at 1x):** watch construction finish, balance food, wood, stone and tools, resolve social trouble, collect faith.
- **Session to session:** reach the next settlement tier, unlock buildings, follow families across generations.

### The first 20 minutes (the hook)

1. A wagon arrives at an empty valley with **2 households (5–6 people)**, a cart of materials (60 wood, 30 stone, 10 tools, 80 food) and a small shrine already standing.
2. Goal card: "Give everyone a roof." You place two cottages. Villagers unload the wagon into a stockpile, haul and build. A cottage takes ~half a game day.
3. Goal card: "Feed the hamlet." Place a farm field and a woodcutter. The first harvest lands; the food bar turns green.
4. The first settler family asks to join. You see their names, ages, skills and a one-line backstory, and choose **accept** or **decline**.
5. The first prayer arrives at the shrine. Answering it costs faith and visibly makes someone grateful (devotion up, faith income up).
6. Hamlet tier reached at 12 people: Village tier unlocks are shown as a teaser.

## 4. Systems

### 4.1 Building and construction

**Placement**
- A build bar with categories: Homes, Food, Industry, Services, Faith, Decoration, Roads.
- A ghost preview follows the cursor: footprint tinted green or red, with the reason when invalid (water, slope, occupied, needs road access, not unlocked, cannot afford). `R` rotates. Roads drag in straight or L-shaped segments.
- Costs and build time show in the tooltip. Placing a blueprint does **not** consume materials; construction does.
- Blueprints can be reordered (priority), paused, cancelled (refund of delivered materials) or **hastened with faith**.
- Tools: demolish (half refund) and upgrade (cottage to house, dirt road to paved).

**Construction**
- Each blueprint becomes a `ConstructionSite` with required materials, delivered materials and work remaining (worker-hours).
- **Builders** (a profession; any idle adult helps at half speed) fetch materials from the storehouse or stockpile to the site, then work. Visible stages: staked outline, foundation, frame, finished. Each stage is a different mesh.
- Materials come from the communal storehouse, which is filled by workers. A shortage shows on the site ("waiting for 8 stone").

**Roads**
- Every building except fields and decorations needs road access within 2 tiles.
- Roads speed walking (dirt ×1.3, paved ×1.6). They are the skeleton of the village layout.

**Building catalog (first pass; numbers are starting balance values)**

| Tier | Building | Size | Cost (wood/stone/tools) | Work h | Function |
|---|---|---|---|---|---|
| Hamlet | Dirt road | 1×1 | 0/0/0 | 0.2 | Access, speed ×1.3 |
| Hamlet | Cottage | 2×2 | 20/8/0 | 12 | 1 household, 4 beds |
| Hamlet | Farm field | 4×4 | 6/0/1 | 6 | 2 farmers, food |
| Hamlet | Woodcutter's lodge | 2×2 | 12/4/0 | 8 | 2 woodcutters, wood (needs forest within 8) |
| Hamlet | Well | 1×1 | 4/10/0 | 6 | Water coverage radius 10 |
| Hamlet | Storehouse | 3×2 | 24/12/0 | 16 | Communal storage, hauling hub |
| Hamlet | Shrine | 2×2 | 8/16/0 | 10 | Prayers, faith, coverage radius 14 |
| Village | Quarry | 3×3 | 16/0/2 | 10 | 2 miners, stone (needs rock) |
| Village | Workshop | 2×2 | 18/10/0 | 12 | 2 craftsmen, wood → tools |
| Village | Mill + bakery | 3×2 | 20/20/2 | 18 | Food from fields ×1.5 within radius 12 |
| Village | Market | 3×3 | 20/16/0 | 16 | Households buy goods, merchants, social |
| Village | Tavern | 3×2 | 30/12/0 | 18 | Social and fun need, gossip hub |
| Village | Healer's hut | 2×2 | 16/8/1 | 10 | Treats sickness, eases births |
| Village | House | 2×3 | 30/20/2 | 20 | Upgrade of cottage: 1 household, 6 beds, comfort +1 |
| Town | Townhouse | 2×3 | 30/30/4 | 24 | 2 households |
| Town | School | 3×3 | 30/24/2 | 24 | Children gain skills, parents happier |
| Town | Chapel | 3×4 | 30/50/4 | 36 | Faith ×2 in radius, weddings and funerals here |
| Town | Town hall | 4×3 | 40/40/6 | 40 | Policies (tax, rations, work hours), tier-3 goal |
| Town | Paved road | 1×1 | 0/1/0 | 0.3 | Speed ×1.6, beauty +1 |
| Any | Garden, fountain, lantern, bench, flower bed | 1×1–2×2 | small | small | Beauty, which raises desirability and happiness |

### 4.2 Settlers, households and families

**People get a life cycle.** New `Character` fields: `sex`, `birthTick`, `lifeStage` (baby, child, teen, adult, elder), `alive`/`deathTick`, `householdId`, `parentIds`, `partnerId`, `childIds`.

- **Time scale:** 1 year = 6 game days (≈29 real minutes at 1x, ≈6 at 5x). Baby 0–2, child 3–12, teen 13–17, adult 18–59, elder 60+. Natural death begins around 65 and becomes likely by 80, modified by health and healer coverage.
- Children don't work; teens can apprentice at half output; elders work part-time and boost others' skills.

**Households** are the unit of housing and money.

- A household has members, a home, a shared purse and pantry.
- Households pay a small rent or tax to the treasury and buy food and goods.
- A household's mood is visible in the register.

**Partnership and births**
- Adults with high mutual affection (≥70) and compatible traits can court. Courtship needs time together (tavern, market, festivals).
- Marriage happens with a small event (chapel later) and the couple merges into one household. They need a home with free beds; **housing pressure delays marriages and births** (a visible reason).
- Births happen with a chance based on age, health, home space, food security and household happiness. The healer improves outcomes. Babies get names from parents' culture lists and inherit trait tendencies (blend + noise, seeded RNG).
- Teens become adults and may **leave home**, forming a new household that needs a house. This is the natural engine of demand for construction.

**Death and inheritance**
- Death creates a grave marker (cemetery plot appears after the first death). Grief memories go to relatives and friends.
- Inheritance: money and the home pass to the partner, otherwise to the eldest adult child in the village, otherwise to the treasury.

**Immigration**
- Every morning the valley has an **attractiveness** score (0–100) from: free beds (weight high), open jobs, food security (days of food in storage), average happiness, service coverage (water, shrine, market, healer), beauty, and recent miracles witnessed.
- Settler groups (single adult, couple, family with kids, elder pair) arrive by the valley road at a rate that rises with attractiveness and the current tier's cap. Each comes with a **settler card**: names, ages, skills, traits, one-line backstory (LLM-written when available, procedural otherwise). You **accept** (they need a free home or they camp in tents for up to 2 days) or **decline**.
- Settings toggle: auto-accept when a free home exists.

**Emigration (the price of neglect)**
- A household whose mood stays below 25 for 3 days announces it will leave, with the top reasons, and gives 1 day to fix it. Then they pack up and walk out of the valley. Their house becomes free.

### 4.3 Needs, happiness and economy

**Personal needs (existing, retuned):** hunger, energy, health, social, fun, comfort, faith. Shown as bars and turned into one **happiness** score with clear modifiers ("+8 lovely garden nearby", "−15 no water within reach").

**Coverage needs (new, per home):** water (well radius), faith (shrine/chapel radius), market access, healer access, school for children, beauty and desirability. A **coverage overlay** shows which homes are served.

**Goods and flows (kept deliberately small)**
- Food: fields → (mill + bakery bonus) → storehouse → market or household pantry.
- Wood: woodcutter → storehouse. Construction consumes it; the workshop turns it into tools.
- Stone: quarry → storehouse → construction.
- Tools: workshop → construction and production bonus (+25% for workers with tools). Tools wear out.
- Coins: wages from the treasury and workplaces, rent and taxes to the treasury, household purchases at the market. The treasury pays builders and buys missing materials from traveling traders at a premium (a money sink, no free money).

**Jobs:** each workplace has slots. People choose jobs by skill, preference and distance (utility, as today). The player can **assign** someone to a job from the register (a "suggestion" by default; with faith it becomes a "command").

**Food security:** the HUD shows "food for N days". Below 2 days, hunger warnings appear; below 0, health declines and emigration risk rises.

**Every shortage is readable:** HUD alerts list the cause chain ("Food for 1.5 days: 2 of 4 farm slots empty; nobody can be hired because there's no free home for new settlers").

### 4.4 Social life

Builds on the existing relationship graph (affection, trust, respect, fear, resentment) and memories.

- **Friendships and rivalries** form from proximity at work, the tavern and the market. Rivals avoid each other and lower each other's mood at shared workplaces.
- **Romance:** courtship, marriage, heartbreak (affection drop after rejection), rare affairs at Town tier (off by default for a gentler game).
- **Feuds** between households can start from theft, insults or broken promises. They show up as an event card and in the family view. Fixes: mediation (an elder or you, with faith), a festival, or separating their workplaces.
- **Minor crime:** a desperate (hungry, poor) person may steal from the storehouse or a neighbour. It is visible, explainable and fixed by fixing the need.
- **Gossip:** opinions about the god and other villagers spread at the tavern and market.
- **Festivals:** a player-triggered event (costs food and coins) that boosts social, fun and relationships village-wide.
- **Grief and joy:** births, weddings and deaths create shared memories that colour relationships for days.

### 4.5 Faith and god powers

**Faith becomes a spendable currency.**
- Income: each villager praying at a shrine or chapel produces faith ∝ devotion. Answered prayers and witnessed benevolent miracles raise devotion. Ignored prayers and fearful acts lower it (fear-based faith yields less and causes resentment).
- The HUD shows the faith balance and income per day.

| Power | Cost | Effect |
|---|---|---|
| Hasten construction | 1 per remaining work-hour | Builds instantly with a golden flash |
| Bless field | 15 | +50% yield for 2 days |
| Gentle rain | 20 | Fertility up, fire out |
| Heal | 10 | Cures sickness, health to 100 |
| Provide | 2 per food | Food appears in a household pantry |
| Inspire | 15 | A person's mood +25 for 1 day |
| Nudge hearts | 20 | +15 affection between two people (suggestion; can be refused) |
| Mediate feud | 25 | Ends a feud if both sides' trust in you is high enough |
| Lift and move (hand) | 0 / 5 for buildings | Moving a building costs faith; moving people is free but causes fear if seen |
| Command | 10 | Turns a suggestion into a command (fear +, resentment risk) |
| Smite / curse | 0 | Free, but fear-based faith and emigration risk |

**Prayers become petitions** tied to the new systems ("Our family needs a bigger home", "Bless the Bakers' marriage", "Heal my mother"). Answering in time gives a devotion bonus.

Existing god powers stay where they still make sense (terrain painting becomes a Town-tier "Shape the land" power that costs faith).

### 4.6 Goals, tiers and difficulty

**Settlement tiers**

| Tier | Requirements | Unlocks | Immigration cap |
|---|---|---|---|
| Camp → Hamlet | 12 people, everyone housed, 3 days of food | Village catalog teaser | +1 group/day |
| Hamlet → Village | 30 people, happiness ≥ 55, shrine + well + storehouse, 5 days of food | Village buildings, festivals, market economy | +2 groups/day |
| Village → Town | 70 people, happiness ≥ 60, 3 families with 3 generations, chapel, market, school | Town buildings, town hall policies, shape the land | +3 groups/day |

**Milestone goals** (a goal panel shows 3 active ones with progress bars and small faith rewards): "First wedding", "First child born in the valley", "Nobody hungry for 5 days", "A household with 6 members", "Two feuds resolved", "Every home has water coverage", "A beautiful street (beauty ≥ 70 on 10 tiles)".

**Scenarios** (optional, with win and fail conditions): "Refugees" (20 hungry people arrive at once), "The Old Grudge" (two feuding founding families), "Faithless" (no shrine, start at zero faith).

**Difficulty presets** (in the existing `DIFFICULTY_PRESETS`):

| | Gentle | Normal | Hard |
|---|---|---|---|
| Food consumption | ×0.75 | ×1 | ×1.25 |
| Construction cost | ×0.75 | ×1 | ×1.25 |
| Faith income | ×1.5 | ×1 | ×0.75 |
| Emigration threshold | mood < 15 | < 25 | < 35 |
| Immigration with free beds | high | medium | low |
| Starting materials | ×1.5 | ×1 | ×0.75 |

**No game over in the sandbox.** A collapsing village is a story you can turn around. Scenarios can fail.

### 4.7 Where the AI fits (optional, never required)

All through the existing scheduler. Player requests are P0 (ADR 0006) and every feature has a procedural fallback.

| Feature | Priority | Fallback |
|---|---|---|
| Chat with any villager (knows family, home, job, recent memories) | P0 | Template replies from state |
| Natural-language build and god commands ("three cottages along the river road"), always previewed | P0 | Local intent parser (exists) |
| Settler card backstories | P1 | Procedural backstory grammar |
| Petition wording, wedding vows, eulogies | P1 | Templates |
| Villager intentions and plans (existing strategy) | P2 | Utility AI |
| Village chronicle / weekly "newsletter" | P4 | Event log summary |

### 4.8 A world of several towns

The world is a **region of valleys**, not a single village plot, so several players can each found their own town and still meet.

- **World sizes** (chosen when the world is created; 1 tile = 2 m):

| Size | Tiles | Area | Suggested players | Town sites |
|---|---|---|---|---|
| Valley | 192 × 192 | 0.4 km × 0.4 km | 1 | 3–4 |
| Region | 384 × 384 | 0.8 km × 0.8 km | 2–4 | 6–8 |
| Highlands | 512 × 512 | 1 km × 1 km | 4–8 | 10–12 |

- **World generation** creates several **town sites**: sheltered valleys with water, fields, forest and rock in reach, separated by hills, forests and rivers and linked by old trails. Rival gods start at sites of equal value (checked by a fairness score); co-op players can share one site or pick their own.
- **Towns are first-class:** each town has a name, founder, tier, treasury, storehouse, policies, attractiveness and its own goals. People belong to a town through their household. A player can found **additional towns** later (needs a settler group and a cart of materials, sent from an existing town).
- **Between towns:** roads connect them; **traders** carry surplus goods along roads (price differences make trade worthwhile); people **migrate** between towns (moving for work, marrying into another town, fleeing an unhappy one); **festivals and markets** can be visited from neighbouring towns. In Rival gods, roads and trade are diplomacy: a trade road helps both, a closed border keeps believers in.
- **Scale:** up to ~150 people per town and ~600 per world. Towns no player is looking at run the same rules at a **coarser time step** (people re-plan less often, movement is resolved by schedule instead of per-step walking). The result stays deterministic and identical in totals, and costs a fraction of the CPU.
- **Rendering:** chunked terrain with LOD and streaming around the camera; distant towns are drawn as low-detail impostor clusters with chimney smoke and lights at night, so the world feels alive from afar.
- **UI:** a **world map** (hotkey `M`) shows towns, roads, trade flows and each god's territory of believers; the register can filter by town.

## 5. User interface

**HUD (top):** date and year, tier and progress, people / housed / free beds, food days, wood, stone, tools, coins, faith (+income), happiness, attractiveness, speed controls, AI status.

**Build bar (bottom):** categories with icons, cost badges, locked items greyed with the unlock requirement on hover.

**Village register (new, key screen; hotkey `P`):**
- **People tab:** sortable, filterable table: name, age and stage, household, home, job, happiness (bar), top need, status icons (hungry, sick, homeless, unemployed, grieving, courting, feuding, leaving). Quick filters: *Needs attention*, *Unemployed*, *Children*, *Elders*, *Leaving*. Click a row to focus the camera and open the inspector; double-click to follow the person.
- **Households tab:** household name (family surname), members, home, purse, pantry days, mood, reasons.
- **Family tree tab:** select a family to see generations as rows (SVG), with partners connected horizontally, children below, deceased greyed with years, and lines to other families by marriage. Relationship lines (friend, rival, feud) as a toggle.
- **Relationships view** inside the inspector: the person's top 8 bonds with icons, a mini family tree, and memories.

**Inspector (existing, extended):** life stage and age, family links (clickable), household, job assignment dropdown, home (move to another free home), needs, happiness breakdown with reasons, chat.

**Overlays (toggle bar):** water, faith, market and healer coverage; beauty and desirability; happiness heat map; jobs (open slots); roads.

**Event cards:** settler arrivals, births, weddings, deaths, feuds, emigration warnings, tier-ups. Each has actions (accept or decline, attend wedding, mediate, view).

**Goals panel:** 3 active milestones plus tier requirements checklist.

**Tutorial:** the first-20-minutes goal cards double as the tutorial; skippable.

## 6. Engine and architecture: Godot 4

### 6.1 Why a full Godot rewrite
The game must be easy to **play and host for non-developers**. One exported executable that can play solo, host a game (with automatic router setup) or join a friend beats "install Node, run a TypeScript server, open a browser". Godot also gives us a stronger renderer (Forward+: SDFGI, volumetric fog, SSAO/SSIL, glow), an editor for scenes and animation, native performance and built-in UDP networking with UPnP.

- **Engine:** Godot **4.7.2**, **GDScript** (same as Brandmauer; static typing everywhere), **Forward+** renderer on desktop with a **Compatibility** fallback preset for weak GPUs. No web build (Forward+ and ENet don't run in browsers). The existing TypeScript web game stays online as "GENESIS classic" until the Godot build reaches parity, then it is archived.
- **Where:** the Godot project lives in this repo under `godot/`. The TypeScript code moves to `legacy/` once the Godot build ships its first playable release.
- **One code path:** single player is a local host with one player (Brandmauer principle). Gameplay code asks about authority, never "solo vs multiplayer".

### 6.2 Project layout (`godot/`)
```
project.godot
src/
  autoload/   Net (transport, lobby, discovery), Session (players, roles, modes), Game (flow),
              Save, Ai (scheduler + Ollama client, host only), Loc, Audio, Settings
  sim/        pure simulation: RefCounted classes, no nodes, no rendering, no wall clock
              world.gd, terrain.gd, person.gd, household.gd, structure.gd, site.gd,
              economy.gd, needs.gd, life.gd, social.gd, faith.gd, goals.gd, rng.gd, commands.gd
  net/        state codec (snapshot + delta), command codec, interest management
  view/       3D: terrain, water, foliage, buildings, people, effects, camera, placement ghost
  ui/         HUD, build bar, register (people/households/family tree), inspector, cards, menus
  data/       buildings.json, names, traits, balance tables (data-driven, hot-reloadable)
tests/godot/  run_tests.gd (headless runner), test_*.gd with AREAS tags
tools/        balance_bot.gd, net_smoke.gd, affected_tests.py, asset pipeline scripts
docs/         specs (spec-first, like Brandmauer), decisions log
```

### 6.3 Simulation (host-authoritative)
- The host owns the world and runs the simulation at a **fixed tick** (1 tick = 1 game minute; 5 ticks per real second at 1x; speeds 1x/2x/5x/20x). Clients never simulate rules; they render and interpolate.
- **Deterministic by design** (seeded `RandomNumberGenerator` per system, stable ordering by id, integer or fixed-step math where it matters). Every accepted command is logged with its tick. Gains: replays for bug reports, save integrity checks, and balance bots that are reproducible.
- **Commands** are typed dictionaries validated on the host (`commands.gd`), applied atomically at tick boundaries, and recorded. The UI sends the same commands in solo and multiplayer.
- **Performance target:** 600 people across several towns at 20x on one desktop core (towns outside every player's view run at a coarser step, §4.8). People only re-plan when an action ends or an event interrupts them; pathfinding uses `AStarGrid2D` (C++), cached per road graph; coverage and desirability grids are rebuilt only when structures change.

### 6.4 Networking and multiplayer
Taken from Brandmauer where it fits; extended where a long-running builder needs more.

| Topic | Decision |
|---|---|
| Transport | `ENetMultiplayerPeer` over **UDP 24713** (Brandmauer's port; configurable, `--port=N`), range-coder compression. LAN discovery on **24714** |
| Hosting | **Solo** (no socket), **Listen server** ("Host game" in the menu), **Dedicated server** (same export, `--headless --server`, for an always-on home PC or VPS) |
| Reaching the host | **UPnP** port mapping on a worker thread with status in the lobby (Brandmauer); **LAN discovery** by UDP broadcast; **join by IP:port**. Later: optional lightweight relay/rendezvous for players behind CGNAT (never required) |
| Handshake | Protocol + game version check, player name, **session token** for reconnects, optional **host password** |
| Join timing | **Join any time** (unlike Brandmauer's lobby-only). A joining player receives a compressed full world snapshot, then deltas |
| Players | 1–8 per world (soft cap; 4 recommended for performance on a listen host) |
| Persistence | Worlds are long-lived saves on the host. Players are identified by a per-install key, so they keep their god, faith and permissions when they return days later |
| Host leaves | The world pauses and saves; clients get a clean "host closed the world" message. No host migration (a dedicated server avoids the problem) |

**State sync (different from Brandmauer's action-game snapshots):** a builder has a large, slowly changing world and many small moving people.
- **Reliable channel:** world snapshot on join (compressed), then **event deltas** per tick batch: structures placed/changed, sites progress, people born/died/moved house, household and relationship changes, faith, goals. Each delta carries the tick, so clients apply them in order.
- **Unreliable channel at 10 Hz:** quantized positions and animation state of people in view (interest management by camera area, everyone else at 1 Hz), interpolated on the client.
- **Checksums:** the host sends a state hash every N seconds; a client that diverges asks for a fresh snapshot. This replaces lockstep.
- **Bandwidth goal:** under 50 KB/s per client with 150 people.

### 6.5 Game modes
| Mode | Summary |
|---|---|
| **Solo** | The full game, local host, no socket |
| **Co-op valley** | Several gods share one village. Shared treasury and stockpiles; each god has **their own faith pool** earned from villagers devoted to them. The host sets permissions per player (build, demolish, spend shared materials, use powers on people). Blueprint ownership is shown; conflicting placements are rejected by the host |
| **Rival gods** | Up to 4 gods share one valley. Every villager has a devotion value per god and joins the congregation of the god they believe in most. Each god builds through their own followers (a god's blueprints are built by their congregation, with shared roads and markets). Miracles convert, scare or poach believers. Win by reaching **Town tier first** or by **most devotees after N years**; or play it open-ended |

Every mode works offline with procedural AI; with AI on, only the host needs Ollama.

### 6.6 Local AI in Godot (host only)
- An `Ai` autoload on the host talks to Ollama over HTTP (`HTTPRequest`/`HTTPClient`, `/api/chat`, `think:false`, JSON schema output). Clients send chat and command requests to the host over RPC; the host answers through the same scheduler.
- The scheduler is a port of the TypeScript one with ADR 0006 rules: one in-flight request, bounded queue, background pacing, hourly caps, **player-first without interruption**, plus **fair share between players** (round-robin across players' P0 requests so one chatty player can't starve another).
- Model and endpoint are set in Settings with live model discovery (as today). Default `qwen3.5:9b-q4_K_M`.
- Embedding a model inside the game (llama.cpp GDExtension) is rejected: it would bypass the scheduler, tie VRAM to the game process and complicate exports.

## 7. Graphics: as pretty as the stack allows

Target: `references/02-settlement-art-direction.png`, warm storybook realism with strong readability from the strategy camera. The art direction document in `docs/04_VISUAL_DIRECTION.md` stays the guide.

### 7.1 Lighting and atmosphere
- `WorldEnvironment`: physical sky with sun disc and drifting clouds (cloud shader), **SDFGI** for soft bounce light (High+), **SSAO** + **SSIL**, **volumetric fog** for morning haze and god rays, **glow** for lanterns and miracles, **AgX** tone mapping, color correction LUT toward warm highlights and teal shadows.
- `DirectionalLight3D` sun with 4 shadow cascades, animated through a day cycle with a **golden hour** palette; warm `OmniLight3D` window and lantern lights at night (pooled, distance culled).
- Camera: smooth orbit/zoom/tilt with depth of field in close views and a subtle tilt-shift option.

### 7.2 Terrain, water, nature
- Heightmap terrain mesh in chunks with a **splat shader**: grass, meadow, dirt, path, rock, sand, tilled soil (tileable textures from Flux, see §8), triplanar on slopes, macro variation noise, painted paths that blend in.
- **Water:** river and ponds with a stylized shader (depth color, refraction, fresnel, flowing normal maps, shoreline foam), a waterwheel at the mill.
- **Foliage:** `MultiMeshInstance3D` grass, flowers (lavender, daisies, poppies), bushes and trees with a wind vertex shader, density from fertility and beauty, LOD and distance fade.

### 7.3 Buildings
- A **modular half-timbered kit** (stone plinth, cream plaster, dark timber, terracotta roofs, chimneys with smoke particles, glowing windows, flower boxes, shutters), assembled by code per building with seeded variation, so no two houses are identical.
- Construction is visible: stakes and string → foundation → timber frame with scaffolding → finished, with material piles and dust.
- Props (barrels, crates, carts, market stalls, fences, benches, lanterns, haystacks, wells, signs) from the Flux → Pixal3D pipeline, cleaned up in Blender by script.

### 7.4 People
- One rigged low-poly humanoid base (generated in Blender by script) with walk, run, carry, work (hoe, axe, hammer), sit, talk, pray, sleep and baby-carry animations. Variation through body proportions, skin and hair colors, hair and hat meshes and clothing color palettes per profession. Children and elders are scaled and posed differently.
- **Portraits** for the register and inspector: Flux-generated painted portraits from a pool (age group × sex × look), matched to each villager's appearance seed.

### 7.5 Effects and UI art
- Divine hand cursor with gold-blue particle trails; blessing motes, healing light pillars, localized rain clouds, golden construction sweep for "hasten".
- UI: painted building icons, resource icons and event-card illustrations from Flux in one consistent style; a warm parchment-and-wood UI theme.

### 7.6 Performance and quality presets
- Presets Low (Compatibility renderer, no GI) / Medium / High / Ultra. Budget: **Medium ≥ 60 fps at 1440p on an RX 9070 XT with the 9B model loaded in Ollama**, rendering VRAM ≤ 3 GB so the model keeps its space. Measured on the real machine, not assumed.
- Screenshot review at day, golden hour and night, wide and close, for each visual milestone.

## 8. Asset pipeline: Flux 3 Klein + Pixal3D (local)

The maintainer's local asset toolchain produces images with Flux 3 Klein (scripted batch jobs, no UI); Pixal3D (in WSL) turns single-object images into textured GLB meshes; Blender scripts clean them up. Generated files and their captions are committed under `godot/assets/`; the toolchain itself stays outside this repository.

| Asset | Route |
|---|---|
| Tileable terrain textures (albedo), bark, plaster, roof tiles, wood planks | Flux, prompted for seamless top-down texture → made tileable (offset + blend script) → normal/roughness derived in a script |
| Props (barrels, carts, stalls, crates, tools, signs) | Flux studio image → Pixal3D GLB → Blender cleanup script (decimate, origin, scale, LOD) → Godot import |
| Villager portraits | Flux, painted portrait style, consistent framing and palette |
| Icons, event cards, loading screens, menu art | Flux, one shared style prompt |

Rules:
- Flux and Pixal3D need the GPU on their own: **stop Ollama models and the game** before a batch. Batches run "all text encodings first, then all images" (per the Flux setup notes).
- Every generated asset gets a caption file and an entry in `godot/assets/CREDITS.md` (generator, model, date). The **Flux 3 Klein model license must be checked for commercial use** before any public or paid release.

## 9. Testing and CI

- **Headless Godot tests** (`tests/godot/run_tests.gd`, Brandmauer pattern with `AREAS` tags and an affected-tests runner): simulation rules, construction accounting, life cycle, households, faith ledger, command validation, state codec round-trip, save migration, AI scheduler (fake clock).
- **Net smoke test:** two headless instances on localhost: host + client join, mid-game join, reconnect with token, command round-trip, checksum agreement.
- **Balance bots** (`tools/balance_bot.gd`): passive, greedy-builder and neglectful players for 60 game days per difficulty; their curves are CI gates for "challenging but playable".
- **Visual checks:** a headless-capable screenshot tool renders fixed cameras (day, golden hour, night) for human review on visual PRs.
- **CI** (GitHub Actions): Godot 4.7.2 headless import + tests + net smoke on every PR; export builds (Windows, Linux) on tags. Third-party actions pinned to SHAs.

## 10. Milestones (Godot)

Each milestone ends playable or testable, with green CI and updated specs. Estimates assume one focused developer with agent help.

| # | Milestone | Content | Done when |
|---|---|---|---|
| P0 | Foundation (≈3 days) | `godot/` project, autoload skeleton, specs (`docs/specs/` for networking, simulation, AI), test runner, CI, export presets | Empty project boots, tests run in CI |
| P1 | Pretty valley (≈1 week) | Terrain + splat shader with Flux textures, water, foliage, sky, day cycle, lighting presets, camera; first building kit pieces | Screenshot review against the reference passes |
| P2 | Simulation core (≈1.5 weeks) | Port of world, people, needs, utility AI, economy, prayers; new building catalog, blueprints, construction, hauling, roads; save/load; deterministic tests | The "wagon start" plays to the first harvest, solo |
| P3 | Multiplayer (≈1 week) | Net autoload (ENet, UPnP, LAN, handshake, tokens, mid-game join), state codec, interest management, co-op permissions, dedicated server, net smoke | Two PCs play one valley; a third joins mid-game |
| P4 | People and families (≈1.5 weeks) | Households, settlers with cards, life cycle, partners, births, deaths, inheritance, register (people, households, family tree), portraits, rigged villagers | A 3-generation family appears in a soak test and in the tree |
| P5 | Economy, social, faith (≈1.5 weeks) | Coverage needs and overlays, food chain, tools, budgets, feuds, festivals, faith currency and powers, petitions | Balance bots show Normal is survivable but not trivial |
| P6 | Goals and modes (≈1 week) | Tiers, unlocks, milestones, difficulty, scenarios, **Rival gods** mode | Rival gods match playable start to finish |
| P7 | Local AI (≈4 days) | Ai autoload, scheduler port with player-first + fair share, chat, settler backstories, petitions, natural-language build commands with preview | Chats < 3 s on the 9B with 2 players; offline fallbacks everywhere |
| P8 | Polish and release (≈1.5 weeks) | Audio, tutorial, settings, accessibility, exports, installer-free zip, release notes | v1.0 playtest checklist passed |

Total: about 11–13 weeks for the full scope. A pretty, playable solo valley (P0–P2) lands in about 3 weeks; multiplayer follows one week later.

## 11. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Full rewrite takes longer than planned | The TypeScript game stays playable meanwhile; milestones are independently useful; cut order if needed: scenarios, crime, affairs, school, Rival gods polish |
| GDScript performance at 150 people × 20x | Event-driven re-planning, `AStarGrid2D`, cached grids, profiling in CI soak tests; move a hot path to C++ GDExtension only if measured necessary |
| Desync between host and clients | Host-authoritative state, ordered reliable deltas, periodic checksums with automatic resnapshot |
| Players behind CGNAT can't host | Dedicated server option; later an optional rendezvous/relay service |
| Port 24713 clashes with Brandmauer on the same PC | Configurable port; clear error message when the port is taken |
| Generated asset licensing | Check the Flux 3 Klein license before release; credits file for every asset |
| GPU contention (game + Ollama on one card) | Quality presets, measured VRAM budget, AI scheduler limits |
| Balance | Balance bots as CI gates, difficulty presets, readable cause chains |

## 12. Open questions

1. **Time scale:** 1 year = 6 game days (≈29 min at 1x). Faster generations (4 days) or slower (8 days)?
2. **Romance content:** keep affairs out entirely, or as an opt-in "drama" setting?
3. **Name:** keep "GENESIS" for the Godot game?
4. **Language:** English first with translations prepared (Brandmauer does German first). Which is the primary language?
