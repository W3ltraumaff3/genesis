# Release notes

## GENESIS 2 (Godot) 0.3.2-beta (in progress)

**Status:** not released yet; fixes from the owner's 0.3.1-beta playtest.

### Fixes from the 0.3.1 playtest

- **Coverage moves with a lifted building:** after *Lift and move*, a department store, market, well or any other service now covers the area around its new place. Before, its coverage stayed at the old spot until something else was built or torn down.
- **Lift and move shows the building:** picking where to set a building down shows its real footprint and door, like placing a new one: centred on the cursor, red where it can't go, and **R** turns it. Before, the spot was a single square.
- **Every coverage has an overlay:** running water, bakery, entertainment, power, transport and safety (fire and police) join water, market, faith, healer and school, so *Show coverage* works for every service (the aqueduct gets a button for water and one for running water). The bar only offers what the town can build; from the market town on it folds into **Needs**, **City** and **Land**, which open a labelled list, and keeps the last two overlays you used as icons. Legends say how many homes are served and from which home level homes need it.
- **Placing a service shows its coverage:** the matching overlay appears while a well, fire station, tram stop and so on is on the cursor, with a ring showing how far the new building will reach; your own overlay comes back afterwards.
- **One number for the population:** the people chip shows villagers and tenants together (987 instead of "303+684"); the tooltip has the split.
- **Every building says what it is for:** tooltips and the inspector start with a sentence on the building's purpose, and list what was missing before: income (the office tower earns 3 coins a day per worker), recipes ("makes tools from 2 iron ore + 1 wood"), research knowledge, tenants, upkeep, power and fire risk. The bakery's overlay text now says what it really does: farm fields in its reach grow half again as much food.
- **Command lists the wish first:** the villager's wish (their work prayer or life goal) leads, then workplaces with open jobs (most open first, A to Z), then full ones A to Z.
- **No more lines to lay: power and transport work by radius.** Power lines, railway and monorail track are gone.
  - **Power:** a power plant now powers 32 tiles around it (was 24). The new **substation** (2×1, cheap) passes power on for 14 tiles, but only when it stands inside powered land: the ghost turns amber and says "Not connected" outside it, and the inspector says whether it is connected. Substations can be chained.
  - **Rail station:** now 5×2, with a covered tunnel mouth at the end of its platform. Trains come out of the tunnel, stop and go back in.
  - **Metro station:** replaces the monorail (the "Monorails" research is now "Metro"): stairs down under the street, transport for 16 tiles.
  - **Trams** run on your roads as before.
  - **Trade between towns:** caravans travel three times faster when both towns have a rail station.
  - **Goals:** "Lay 12 tiles of railway" is now "Open a rail station".
  - **Old saves:** existing track tiles are removed when a save loads and their materials go back into the town's stock.
- **Area selection for demolish and upgrade:** in the Demolish (X) or Upgrade (U) tool, drag a rectangle to select everything in it. The tooltip sums it up ("Upgrade 38 road tiles to paved road · 76 stone", "Demolish 14 buildings · half the materials back"); release, then click to apply; right-click or Esc cancels. Landmarks are never bulk-demolished; locked upgrades are skipped and counted.
- **Building placement warns about power:** a building that needs power shows an amber ghost where no power reaches yet ("it stays closed until a power plant or substation reaches it").
- **Landmarks stand plumb:** some generated landmark models leaned a few degrees (the Cathedral 5° backwards, so the back of its nave hung in the air; also the Clock Tower, Observatory, Radio Tower and Sky Spire). The game now levels a model whose base is tilted, so it meets the ground all round.
- **Goods window (`I`):** see where every good comes from and goes. One row per good, coal, iron ore and the other chain goods included: in stock, made and used a day, the balance and a status (Short, Runs out in N days, Piling up, Balanced). Click a good for its sources and uses with their share ("Weaver (6)", "Households", "Building sites", "Steel mill (2) · makes steel"), workshops waiting for it ("Steel mill (2) waits about 4 h a day for it"), demand nobody could meet, and one tip: empty jobs or a missing input first, otherwise how many more of the best building would cover the gap, or where a surplus could go. Clicking a material in the top bar opens it on that good, and the material tooltips show the balance ("−12 a day (made 30, used 42)"). A Goods button sits in the bottom-right bar.
- **Goods last longer:** households bought one good every evening for a mood that lasts two days; now they buy again only when it wears off, about every second day, at 8 coins instead of 6 (the town keeps about two thirds of the coins it earned from household goods; tenants pay the new price too). Weavers make a third more (0.4 per worker-hour) from half the wool (1 instead of 2), so one sheep farm keeps about one and a half weavers busy; glassworks make a third more too.

## GENESIS 2 (Godot) 0.3.1-beta

**Status:** beta, tag `v0.3.1-beta` (2026-12-05), draft pre-release built by `release_local.py`.

0.3.1-beta is the first published build of the 0.3 line: it contains all of [0.3.0](#genesis-2-godot-030) (ten stages, research, landmarks, the Great Work, dreams, trade between gods), the fixes from the owner's playtest of 0.3.0-beta and prayers that sound like real people.

**Upgrading:** worlds saved with 0.2.x and 0.3.0 load in 0.3.1. Everyone who plays together needs 0.3.1-beta.

### Prayers that sound like people

- **Every prayer is its own:** about 150 prayer themes across the five eras (a goat that ate the wedding bread, a song on the radio a mother used to sing, a partner's empty side of the bed), each with several wordings, a tone (moving, silly, eerie, hopeful, bitter, plain or dramatic) and a twist in how the person prays (haggling like at the market, whispering so the neighbours can't hear, a clumsy rhyme, a child who keeps interrupting, a telegram, the radio at night). The same theme doesn't come back from the same person or right after itself in a town.
- **People pray about their own lives:** a broken courtship, loneliness, envy of a richer neighbour, an empty nest, widowhood, a new baby that keeps everyone awake, a dream given up, growing old, the big "why me?". Grief stays the most moving prayer: it names the one who died, how and who they were.
- **The town gets a word in:** prayers notice what is wrong in town and give the god a hard time about it: hunger while wood piles up everywhere, a building site waiting for a material, homeless families, people without work, deaths, a fire, an empty treasury, no shrine. And when the town still stacks stone but has no steel in the industrial age: did the god doze off for a second in god time and miss the new age?
- **A dash of dark humour:** about one prayer in fifteen, where it fits, is a joke about envy, greed or a petty revenge ("grant me patience with my neighbour, or a shovel and an alibi"). Never with grief, sickness or hunger, never cruel.
- **Fewer job prayers:** "I want to work at X" now comes only from adults who have been without work for a whole day, and at most one waits per town.
- **With a local AI** (optional, host only) the model writes every prayer and its thanks fresh from everything the game knows: the person's life, family, losses, mood and dream, the town's state, the era (no radios in the middle ages), the theme and tone and a random twist, and it avoids the words of the town's recent prayers. Nothing marks a prayer as AI-written. To give the prayers the model's time, it no longer writes speech bubbles, settler backstories, chronicle lines or dream choices; those use the game's own texts. Talking to villagers and the *Book of the Valley* still use the model.

### Fixes from the 0.3.0 playtest

- **Stone and tools in the hamlet:** the quarry and the workshop now unlock at the hamlet instead of the village. Before, the hamlet's Stone Circle (26 stone), well and shrine needed more stone than the starting cart holds, with no way to make more, and farm fields used up the cart's tools. Tools at the trader are cheaper too: 8 coins instead of about 13.
- **Register pantries:** households no longer show a red "0.0 days" pantry and "Pantry almost empty" while the town has plenty of food. Villagers eat from the town's stock when their pantry is empty, so the warning now appears only when the town is low on food too.
- **The builder crew grows with the town:** two builders plus one per 25 residents (at most ten) while something is being built, drawn from people without a job first, then from the busiest workplace; after a day with nothing to build the extra builders go back to regular jobs. Before, a town kept the starting wagon's builders forever, so a large town built roads and landmarks very slowly. The construction queue shows "Builders: n / target".
- **The Cathedral** keeps the proportions of its model (22 m instead of 48 m): before, it was stretched to almost three times its height, and its buttresses looked like spikes hanging in the air.
- **Workshops leave wood for building:** the workshop (and other workshops with recipes) no longer uses up the wood that open building sites need, and always leaves 20 wood in stock, so a busy workshop can't stall a young town's cottages.
- **Saving goods for a landmark:** households and tenants no longer buy the goods an open building site still needs, including the later phases of a landmark. Place the Observatory and its goods stay in store.
- **Workers follow the work:** an empty workplace (its last worker died or left) gets a worker from the busiest one; with more than 30 days of food, farmers move to empty jobs elsewhere (sheep farms, weavers), and back to the fields when food falls under 10 days. Before, a town could pile up months of food while its sheep farms stood empty.
- **Steel and concrete in the top bar:** both materials now have their chip (from the industrial city and the metropolis on, or as soon as there is any); before, steel was invisible.
- **Ore for steel first:** while a steel mill has workers, smithies leave 6 ore in stock for it; before, two smithies could turn every bit of ore into tools.
- **A dream job never empties a workplace:** villagers who want a new trade no longer leave as the last worker of their workplace.
- **Mines and quarries on slopes:** quarries, mines, clay and sand pits can be built on hillsides (up to 6 m of rise) and on rocky ground; they sit into the slope instead of floating.
- **A new look for the iron mine:** a rough rock outcrop around the timbered adit and a heap of ore chunks, instead of a flat grey block and a big red ball.
- **One settlement per player:** towns can no longer send founders to start daughter towns; a town's land grows with the stages instead. Daughter towns in older saves stay.
- **Steady side panel:** the inspector (town overview and others) no longer grows to the bottom of the screen and shrinks back while it is open.
- **More land in the later stages:** a town's land grows faster from the city on (industrial city 62 tiles instead of 55, megacity 94 instead of 70), so landmarks and dense districts have room.
- **News cards stay readable:** a card you bring up with "n more" stays until you close it, and no card retires while the mouse is over it.
- **No empty "<null>" overlay legend:** "Show coverage" on power, transport and safety buildings no longer opens an empty overlay (running water shows the water overlay).
- **The goals panel stays open** when you unfold it, even while a decision card waits; before, it folded again every half second.
- **Finished landmarks** no longer leave a "Choose a bonus" card behind: the bonus window opens by itself, and the alert and the landmark's panel still lead back to it.
- The camera keys no longer move the map while you type in the chat or other text fields.
- Tutorial: answering a prayer with **Answer** completes the faith chapter's prayer step (before, it could only be skipped); "Open Miracles" highlights the Miracles button again (it pointed at the new Trade button); the camp's food chapter no longer asks for a storehouse and a workshop, which unlock at the village now. The F1 guide has new topics for home upgrades, research, landmarks, stages 7-10, the Great Work, dreams and bubbles, and co-op trade.

### Evidence for this release

Run on 2026-12-05 on the development PC (Windows 11, RX 9070 XT, Godot 4.7.2 official), branch `feat/prayers` at 83fb6a4 (main with the three playtest rounds, #15-#17, merged in). Repository build: no licensed packs in this checkout.

| Check | Result |
|---|---|
| Headless Godot tests (`run_tests.gd`) | **1236 passed, 0 failed**, locally and on GitHub Actions (also export smoke, browser E2E, lint and CodeQL green) |
| `tools/net_smoke.py` and `--real` | **passed** both (bad version, join, late join, reconnect, dedicated server; the co-op world waiting for players) |
| Same-machine AI smoke (`tools/ai_live_smoke.gd`, qwen3.5:9b-q4_K_M via Ollama, GPU lock held) | **LIVE SMOKE OK**, the small valley (51 s) and for the first time the `real` mode (a simulated valley of 30 people): 5 concurrent chats of 2 players answered in 0.9-4.6 s after submit, fair share kept; a prayer worded by the model in 5-17 s (background priority), the partner prayer open, answered and expired all from the model and in character; backstory, chronicle, dream choice and bubbles used the game's own texts as intended (no model call); 10 model calls, no rejection. Model unloaded afterwards. Two bugs of the smoke tool itself fixed on the way: in `real` mode the connection probe ran right after the long world build and failed in 2 ms, and a valley without homeless villagers crashed the cast |
| Pacing (`tools/balance_pacing.gd`, Normal, wagon start, 3 seeds) after the builder and labour changes | hamlet on day 7-19, city on day 77-84 (target about 100) |
| The owner's saves (copies; originals untouched) | roads 6 -> 35 tiles a day with the builder crew; sheep farms staffed within a day; goods 7 -> 13 a day; steel from day 3 with a staffed steel mill |

**Not run for this build:** the QA runs (`run_qa.py`), Linux exports and the Linux smoke (CI does them on the tag); a visual review of the merged build on real hardware beyond the owner's playtest screenshots and the iron mine, hillside and cathedral checks; any GPU other than this PC's.

**Known for 0.3.2:** the model now and then mixes up a child's sex in a prayer ("my son Mary") or words a thanks from the god's side; `test_sim_speed` flaked once on CI (skip to morning) and passed on rerun.

## GENESIS 2 (Godot) 0.3.0

**Status:** tag `v0.3.0-beta` (2026-12-04), built as a draft pre-release and never published: the owner's playtest came first, and everything below ships in [0.3.1-beta](#genesis-2-godot-031-beta) together with its fixes.

0.3.0 is the big progression update: a settlement now grows from a camp to a megacity in ten stages, villagers pray and dream for themselves, and co-op players have real reasons to work together. It also contains everything planned for 0.2.1-beta, which was never released on its own.

**Upgrading:** worlds saved with 0.2.x load in 0.3.0 (see [Old saves](#old-saves)). Everyone who plays together needs 0.3.0; a 0.2.x game can't join a 0.3.0 host.

### What's new

**Ten stages, research, homes and coins**

- **Ten stages instead of four:** Camp, Hamlet, Village, Market town, Town, City, then Industrial city, Electric city, Metropolis and Megacity, from medieval huts to skyscrapers. The goals panel (G) lists what the next stage needs with "have / need" for each line: people, happiness, food, key buildings, services for most homes from the market town on, research, home levels and the stage's landmark. No line is "just wait"; the old "family with three living generations" gate is now an optional milestone.
- **Research (T):** knowledge from the elders, schools, pupils, libraries and the university buys three or four techs per stage, in the order you choose. Techs the next stage needs are marked, and the build bar names the tech or stage that unlocks a locked building.
- **Homes grow in place:** select a home and press **Upgrade** (U): a cottage becomes a house, townhouse, rowhouse, tenement, apartment block, highrise and skyscraper on the same lot while the family stays. Neighbouring homes of the same level that form a rectangle can be **joined** into one building with more beds. **Auto-upgrade homes** lets the town do it.
- **A short list of materials:** at most eight ever (food, goods, wood, stone, tools, bricks, steel, concrete). Clay, ore, coal, sand and wool stay inside their production chains, and goods is one consumer good whose look changes with the era.
- **Coins matter:** once the market opens, new workshops and services cost a builders' fee, service and chain buildings cost daily upkeep, and research and landmarks cost coins. An empty treasury closes the paid services (with an alert) until it can pay again, so taxes and rent become a real trade-off.
- **Stages 7-10:** tenements and taller homes also hold **tenants**: many more people, counted for the stage, paying rent and working in industry, with their own mood. Steel and concrete chains, factories, power plants and power lines, rail, trams and a monorail (caravans travel faster on rail), fire and police stations, hospital, department store, offices, university and stadium.

**Landmarks, chosen bonuses and the finale**

- **One landmark per stage** (Founders' Totem, Stone Circle, Bell Tower, Clock Tower, Cathedral, Observatory, Crystal Palace, Radio Tower, Grand Opera, Sky Spire), built in phases and needed for the next stage. When one is finished you **choose one of three lasting bonuses** (economy, people or faith); you can change it later for a large faith cost.
- **The Great Work:** the megacity's Sky Spire is built in four phases from every production chain plus faith (**Offer faith** in its panel); in co-op every town must give a part.
- **The finale and the Book of the Valley:** the valley keeps a chronicle of founders, stages, landmarks, weddings, births, feuds and miracles. Finishing the Great Work shows a victory screen with the valley's statistics (one row per god in multiplayer) and opens the **Book of the Valley**, an illustrated chronicle with a chapter per era and the notable lives. Play continues. Read it at any time with **The story so far** in the register (P) and export it as a Markdown file. With a local AI the chapters are written in prose; without one, from the same facts.

**Living villagers**

- **Prayers from real lives:** besides healing, food and homes, villagers pray for a partner, an end to a family feud, work, comfort after a death or a child; the most urgent come first and at most three wait per town. **Answer** in Miracles > Prayers opens the matching miracle already aimed at them and casts it when you pick it; they thank you, or are disappointed when a prayer runs out after two days.
- **Dreams:** grown-ups hold a life goal (marry, a child, a new trade, a home of their own, make peace, a market stall, a new life in another town, see the town grow). It shows in the register's Dream column and the person panel, nudges what they do and ends fulfilled or given up.
- **Speech bubbles** above villagers for chats, flirts, quarrels, prayers, thanks and reactions to miracles (Settings > Gameplay > Show speech bubbles above villagers).
- With a local model, the host's AI words prayers, thanks and bubble lines and picks dreams from the allowed list, all as paced background work; the game uses its own texts whenever the model is busy or missing.

**Miracles on a selected villager**

- Select someone on the map, in the register or in the inspector and open Miracles (F): the powers that can act on them cast directly, the others say why not. **Nudge hearts** offers fitting partners (with hints like "Sweet on Alice" or "Also looking"), **Mediate** finds their feud, **Command** lists workplaces with free jobs; "Pick on the map..." is still there. New **Miracles** button in the inspector, a sparkle button on every register row, and **Single** and **Feuding** filters in the register.

**Playing together**

- **Resource deposits:** every town site is rich in some deposits (clay, iron ore, coal, sand, fertile soil, river power) and lacks others; all start sites are worth the same. The Deposits overlay (O) and the world map show them, and chain buildings must stand on the right deposit.
- **Trade between gods (K):** offers ("40 bricks for 10 steel"), gifts and standing contracts ("20 food every 5 days for 30 coins"), carried by caravans. Only a town's own god decides for it.
- **Families across towns:** villagers of towns linked by a road visit, court and marry; a cross-town wedding blesses both towns, and Nudge hearts lists singles of linked towns too.
- **Shared services:** healers, schools, chapels and later hospitals, universities and aqueducts also serve a linked neighbour's homes nearby; the neighbour pays a share of the upkeep, and the owner can switch sharing off.
- **Help build and merge towns:** send materials to a friend's construction site; when two towns' land touches and a road links them, both gods can agree to merge them into one town (Trade > Towns). In Rival gods the same systems are competition.
- **One town spot per player:** a multiplayer world has exactly as many town spots as its max players (towns, spots kept for players who haven't joined yet, and merged towns each use one). When all are used, nobody can found another town and the world map shows no spare sites. Solo worlds and worlds from 0.2.x have no limit.

**The look of the eras**

- Every new building has its own procedural look per era: home levels that grow in height, joined homes, industry, civic buildings, rail, power lines, avenues and the monorail, era materials with shader-drawn windows, and lattice sails on the windmill.
- The ten landmarks are 3D models (generated locally from concept art), shown under scaffolding while they are built and revealed bottom-up. The late landmarks stand on gardens, reflecting pools and plazas; the Crystal Palace is made of crystal, and the 170 m Sky Spire is the tallest silhouette in the valley.
- Villagers dress for their town's era (early modern, industrial, electric, modern), with era portraits.
- **Street traffic** from hand carts to lorries, trams and monorail trains, depending on the era, with lights at night; trade caravans are drawn as the era's vehicle.
- New generated art (Flux 3 Klein, made locally): era facade textures, icons for the new buildings, goods, stages and home actions, event cards and loading art per era.
- **Bridges:** world generation crosses rivers on straight bridges, and all bridges render as stone arch bridges.

**Build bar**

- Locked buildings show a padlock badge, costs wrap onto two lines (landmarks with many costs get a wider card), and each stage's buildings sit in a frame with the stage name above them.

**Calmer days**

- The simulation's daily rules are spread over the waking day instead of piling up at dawn: prayers, settlers, stage-ups and goals now arrive between 08:00 and 18:00, event cards are paced, and similar toasts are batched and kept clear of window headers.

**Support GENESIS**

- A small **Support GENESIS** item in the main menu and **Support the game** in the Esc menu open a short dialog with a voluntary Ko-fi link. The game stays free, never asks on its own and never handles money or personal data.

### Old saves

Worlds from 0.2.x load and keep everything: tiers map to the new stages (camp -> Camp, hamlet -> Hamlet, village -> **Market town**, town -> Town) so no unlocked building is lost, the research of the passed stages counts as known, houses become level 2 homes, and resource deposits are placed for the old world (every kind for solo and rival worlds, as in a new world). The file is converted the first time it is saved in 0.3.0, and 0.2.x can't read it properly after that: keep a copy of the `.genesis` file if you may want to go back.

### Known limitations

- **Pacing of the late stages.** Measured with the greedy test bot (wagon start, size 192, 480 days; `simulation.md` §16i): on **Normal** stages 1-6 arrive close to the targets (city on day 87-102 against ~100); the megacity came on day 408 in one of three seeds, and that town finished the Sky Spire (from an earlier day-300 save: megacity day 401, Sky Spire done day 459). The other two Normal seeds reached the industrial city (5 people short of the electric city by day 480) and the metropolis (day 435). No famine on Normal. On **Hard** the bot reached the metropolis at best (day 472). Deferred to 0.3.1:
  - Hard famine: one Hard run starved after the electric city (308 villagers down to 19); the town planted fields too late.
  - Hard poverty trap: a Hard town can sit at the industrial city for hundreds of days with 50-500 coins, unable to save for the Crystal Palace while upkeep eats the income.
  - Coin hoarding late: from the electric city on, Normal treasuries pile up (tens of thousands of coins) with little to spend them on, because traders sell only a few late goods per visit.
  - The test bot's coal and deposit planning (it builds homes over the only coal deposit). This is the bot, not a rule of the game, but it is the same trap a player can fall into.
- **Playtest tips** until then: build several coal mines early (steel, concrete and factories all need coal, and a deposit built over with homes is lost); highrises and skyscrapers need all seven services around them (running water, market, health, school, power, transport, safety); keep a 16 x 14 tile space free for the Crystal Palace; on Hard, watch food from about 200 people on and plant fields before the store falls.
- Tenants are counted, pay rent and work, but don't walk the streets yet.
- Caravans move faster on railways, but are drawn as road vehicles on the road route; there are no freight trains yet.
- Finished buildings in a 0.2.x save keep the materials they were built with at the old prices; this shows only in developer invariant checks, not in play.
- Windows builds are not code-signed (SmartScreen warning on first start); no macOS build; no relay for players behind carrier-grade NAT.
- Generated art uses the Flux 3 Klein model; its license must be checked before any commercial use.

### Evidence for this release candidate

Run on 2026-12-04 on the development PC (Windows 11, Godot 4.7.2 official), branch `godot/releaseprep` = `release/0.3.0` at 9aab179 plus the release-prep commits (merge b6ae09c). Builds are repository builds: no licensed packs on this machine's checkout, so the exports use the fallback music, footsteps and villagers.

| Check | Result |
|---|---|
| Headless Godot tests (`run_tests.gd`), b6ae09c | **1198 passed, 0 failed** (8.4 min); no script errors or leaks at exit. Before the last merge (a08ab5b): 1189 passed, 0 failed |
| `tools/net_smoke.py` (bad version, join, late join, reconnect, dedicated server) | **passed** (b6ae09c; also before the merge) |
| `tools/net_smoke.py --real` (real game and simulation, plus a co-op world waiting for players) | **passed** (b6ae09c; also before the merge) |
| Export "Windows Desktop" and "Windows Server" + `tools/release/smoke_export.py` | **passed**: `GENESIS.exe` 633.9 MB (repository build) booted headless, 300 frames, no errors; `GENESISServer.console.exe` (113.6 MB) took a client that joined, matched checksums, dropped and reconnected as the same player |
| QA `run_qa.py tutorial` (all ten chapters, real input) | **PASS**. One step, "Watch them build", was skipped by the QA's timeout: the game slowed back to 1x for a trader and the cottage was finished only after the night |
| QA `run_qa.py mp` (host, client, late joiner) | **PASS** for all three (b6ae09c and once before the merge). The first run flagged "client built without permission" (the check counted the host's own new structures; the client was refused correctly, check fixed) and the late joiner did not exit after its PASS until the runner killed it; not seen again in two runs |
| QA `run_qa.py journey` (wagon start to market town) | **5 issues**, all where the QA script expects the 0.2 flow: the hamlet came on about day 9 (bot pacing, measured 8-9) after the script's 900 s wait; Esc closed the Founders' Totem bonus popup on top of the register instead of the register; Provide, Nudge hearts and Mediate cast through the new target lists were not counted. Answering a prayer, settlers, the first cottage, the village (day 15.5), founding a second town, save and load, and the market town (day 32.5) passed |
| 0.2.x save migration | The owner's day-194 co-op save (a copy; the original untouched, checksum compared): loads in 0.1 s; stages camp -> Camp, village -> Market town, town -> Town; 17 deposits placed; all 565 buildings, 229 living villagers (307 with the dead) and 115 households kept; 10 more days ran without an engine error; save and reload give the same state hash before and after the run and continue identically. New test `test_sim_save_migration.gd` (synthetic 0.2.x file) passes |
| Same-machine AI smoke (`tools/ai_live_smoke.gd`, qwen3.5:9b-q4_K_M via Ollama, GPU lock held) | **LIVE SMOKE OK** (1.9 min): 5 concurrent chats of 2 players answered 0.9-4.3 s after submit (about 0.8-0.9 s of model time each), backstory, prayer and chronicle, the living villagers' prayer (open, answered, expired), a dream picked from the offer and 4 speech-bubble lines, all from the model; 22 calls, no rejection. The bubble batch took 46.7 s (background priority). Model unloaded afterwards. The heavier `real` mode was not run |

**Not run for this candidate:** `run_qa.py mp_rivals`, `mp_dedicated`, `settings` and `robust`; Linux exports and the Linux smoke (CI does them); `release_local.py` with the licensed packs (the public build); GitHub Actions on the final commit; a visual review on real hardware (screenshots of day, golden hour and night) of the merged build; the graphics benchmark matrix; any GPU other than this PC's.

## GENESIS 2 (Godot) 0.2.0-beta

**Date:** 2026-12-03 · **Status:** public beta (pre-release), built locally with `release_local.py` and uploaded as a **draft** release; the maintainer publishes it after a final licence check.

GENESIS 2 is the Godot 4.7 rewrite as a settlement builder with a life-sim heart ([ADR 0007](decisions/0007-godot-city-builder.md), [plan](../plans/CITY_BUILDER_PLAN.md)). Player guide: [`godot/README.md`](../godot/README.md).

### What's in it

- Deterministic, command-driven simulation: people, households, families, needs, construction and hauling, social life, migration, several towns, economy with coverage, coins, wages and traders, faith with a soft cap per god, miracles (incl. Bless the town, Consecrate, Sermon), petitions, goals and tiers, difficulty (Hard no longer stalls) and scenarios. New worlds start at 07:00; villagers have English (UK) names.
- Game speed 1×/2×/5×/10× with automatic slow-down on important events, a speed lock and "Skip to morning"; in multiplayer only the host controls speed.
- Multiplayer: solo, Co-op valley and Rival gods; listen host with UPnP and LAN discovery, passwords, join any time, reconnect, dedicated server. Every player gets their own wagon or village, including late joiners; a town site is reserved per player slot; worlds wait for players and the host starts, pauses and continues for everyone; a Players panel in the Esc menu.
- A guided tutorial (10 chapters, main menu), one-time contextual tips in normal games and a searchable F1 guide.
- Graphics presets Low/Medium/High/Ultra with a first-start recommendation (preset plus render resolution, upscaled with FSR); "Leave GPU room for local AI" switches on automatically when this PC also runs the AI model; 60 fps cap everywhere, lower frame rate in the background; a beta stutter log (`logs/hitches.log`, see the player guide).
- New birds (five species with flocks, landing and roosting), natural fireflies and meadow flowers, merged building meshes, OpenGL fallback for very old GPUs.
- Optional local AI (Ollama or OpenAI-compatible, host only) through one bounded scheduler with player-first admission and offline fallbacks.
- Licensed music (INeedMusic.co "Medieval Music"), footsteps (TomWinandySFX) and stylised character bodies (Superhive) are embedded in the release build only; the repository builds use the game's own fallback assets.

### Evidence for this release (2026-12-03, Windows 11, RX 9070 XT, Godot 4.7.2)

| Check | Result |
|---|---|
| Headless Godot tests (`run_tests.gd`) | **834 passed, 0 failed** |
| `tools/net_smoke.py --real` (host, clients, late joiner, reconnect, dedicated) | passed |
| GitHub Actions on the integration branch | all 6 checks green (Godot tests, Godot export smoke, Browser E2E, lint/typecheck/test/build, CodeQL) |
| Same-machine AI smoke (`tools/ai_live_smoke.gd`, qwen3.5:9b-q4_K_M via Ollama) | **LIVE SMOKE OK**: 5 concurrent chats from 2 players answered in 1.0–4.6 s, backstory, petition and chronicle through the scheduler; model unloaded afterwards. The heavier `real` mode (simulated big valley) did not finish within 15 min and was not repeated |
| Full graphics matrix (`tools/screenshot_bench.py --matrix`, borderless 4K, render 720p–2160p, all presets, 133 villagers) | High 4K 11.8 ms GPU per frame (60 fps); Ultra 1440p→4K 15.4 ms (60 fps), Ultra native 4K 21.4 ms (~47 fps). No real frame over 50 ms in the share runs |
| Game + model on one GPU (High, 4K output, "Leave GPU room" balanced) | game 60 fps, Godot ~51 % GPU, model 55 tok/s (76 tok/s alone) |
| Black-dot check (5 min at 10×, automatic detector) | 0 dots in 297 frames |
| Packaged build smoke (`smoke_export.py`, run by `release_local.py`) | recorded in the GitHub release description |

**Estimated, not measured on real hardware** (GPU time here × relative performance): Steam Deck at Low/800p about 30 fps; GTX 1060 / RX 580 at Medium/1080p 57–60 fps; RTX 3060 / RX 7600 at High/1080p 58–60 fps (1440p output with 1080p render: 60 fps). No test on a real Steam Deck, other GPUs, older Windows versions or Linux desktops in this pass.

### Known limits

- Windows builds are not code-signed: SmartScreen shows a warning on first start (see the player guide).
- Generated art uses the Flux 3 Klein model; its license must be checked before any commercial use.
- The OpenGL fallback renders distant trees darker and greyer than Forward+.
- The interface size is capped by the window size (e.g. 150 % shows as 140 % at 1080p and 4K) so the HUD always fits.
- No macOS build yet. Players behind carrier-grade NAT cannot host for internet friends without a public IP or a dedicated server; there is no relay.

### Local release dry run (2026-12-03, `release_local.py --version v0.2.0-dryrun --no-upload --allow-missing`)

Windows 11, Godot 4.7.2 official, commit on `godot/release` after merging `feat/godot-foundation` (not tagged; nothing uploaded). 5.8 min end to end once the packs were imported.

| Step | Result |
|---|---|
| Licensed packs | music: imported by `import_licensed_music.py` (16 files, 83.0 MB) and embedded; footsteps: imported by `import_licensed_sfx.py` (450 files, 3.6 MB) and embedded; characters: **missing** (no pack on this PC yet), so `--allow-missing` and the kit villagers. Without `--allow-missing` the script stopped as intended |
| Headless tests | **583 passed, 0 failed** |
| Export Windows Desktop | `GENESIS.exe` **352.3 MB** (single file; 243 MB game data incl. the licensed music and footsteps; checked that all 16 tracks and 450 steps are in the PCK) |
| Export Linux | 316.7 MB |
| Export servers | Windows 111.6 MB (+ console exe), Linux 75.9 MB (no audio, visuals stripped) |
| Upload set | `GENESIS-0.2.0-dryrun-windows.exe` 352.3 MB, `-windows.zip` 274.1 MB, `-linux.zip` 264.6 MB, `GENESIS-Server-…-windows.zip` 40.1 MB, `-linux.zip` 30.5 MB, `SHA256SUMS.txt`; zips checked: no loose licensed or audio/model file |
| Smoke, packaged Windows game | headless boot, exit 0, no script errors; Godot's shutdown leak report (RIDs, ObjectDB) appears after `--quit-after` and is listed as a warning (same when run from the editor) |
| Smoke, packaged Windows server | a real client joined, matched checksums, dropped and reconnected as the same player |
| Version stamp | `project.godot` / `export_presets.cfg` restored afterwards |

### Earlier pipeline evidence (2026-12-03, before the asset and view integration)

| Check | Result |
|---|---|
| Headless Godot tests (`run_tests.gd`) | **459 passed, 0 failed** (about 3 min) |
| Export "Windows Desktop" (single exe, embedded PCK) | `GENESIS.exe` 125.9 MB (109.3 MB engine + 16.6 MB game data) |
| Export "Linux" | `GENESIS.x86_64` 90.3 MB |
| Export "Windows Server" (visuals stripped, audio removed) | `GENESISServer.exe` 110.8 MB + `GENESISServer.console.exe` 0.1 MB (1.5 MB game data) |
| Export "Linux Server" | `GENESISServer.x86_64` 75.1 MB |
| Zips (`package.py`) | Windows 53.7 MB, Linux 44.1 MB, Server Windows 39.5 MB, Server Linux 29.8 MB |
| `smoke_export.py`, Windows game exe | headless boot 300 frames, exit 0, no errors; the exe as dedicated server created a world from the shipped data, a client (editor, `net_smoke.gd --real`) joined, matched checksums, dropped and reconnected as the same player |
| `smoke_export.py`, Windows server build | same LAN test against `GENESISServer.console.exe`: passed |
| Linux game export under WSL (Ubuntu) | headless boot exit 0 |
| Linux server zip under WSL | unzipped with exec bits, `start_server.sh` started the server, world created, log lines flushed (`override.cfg`) |
| `start_server.bat` | starts the Windows server with the defaults from the script |

Not verified yet: the GitHub upload step of `release_local.py` (needs `GH_TOKEN` of the repository owner and a pushed tag); the GitHub Actions export-smoke job and the manual fallback workflow have not run; the Linux LAN client test runs only in CI; no GPU frame-time benchmark of the exported game; no test on other GPUs, older Windows versions or other Linux distributions; the windowed (non-headless) export was not played through by hand in this pass.

### Known limits

- Windows builds are not code-signed: SmartScreen shows a warning on first start (see the player guide).
- Generated art uses the Flux 3 Klein model; its license must be checked before any commercial use.
- No macOS build yet.
- Players behind carrier-grade NAT cannot host for internet friends without a public IP or a dedicated server; there is no relay.

---

## GENESIS classic 0.1.0 — release evidence

**Date:** 2026-12-02 · **Commit:** see the tagged release · **Status:** playable vertical slice

This document records what was actually run while preparing the first release. It is not a promise that every provider, GPU or OS combination works. Unverified paths are named.

### Verified environment

| | |
|---|---|
| OS | Windows 11 Pro 10.0.26200 |
| Node / npm | 22.23.1 / 10.9.8 |
| Browser tests | Playwright 1.65.2, Chromium headless, software rendering (SwiftShader) |
| Simulation | Same TypeScript engine used by server, browser and CLI |
| Ollama | 0.40.19, same machine and a trusted LAN host (96 GB VRAM class) |
| Models | `qwen3.8:27b-mtp-q4_K_M` (remote and default), `qwen3.5:4b-q4_K_M` (same-machine smoke) |
| Docker | Docker 29.9.2 CLI present; **daemon unavailable**, image not built locally |

### Commands and results

| Command | Result |
|---|---|
| `npm run lint` | Pass |
| `npm audit --omit=dev --audit-level=high` | **0 vulnerabilities** (Zod upgraded to 4.6.7 for GHSA-mrhx-c7xc-m3w5) |
| `npm run typecheck` | Pass |
| `npm test` | **39 passed** in 3 files (~4.6 s) |
| `npm run build` | Pass; main minified chunk ~6.49 MB (~1.46 MB gzip), Vite size warning only |
| `npm run test:e2e` | **10 passed** (~2.4 min), headless Chromium software rendering |
| `npm run benchmark -- --seeds 10 --days 30` | 27.0 s; **0 invariant failures** |
| `npm run sim -- --days 30 --seed 42` | 6.48 s; **0 invariants**; hash `9920e9cb070e8e14` |

#### Benchmark aggregate (10 seeds × 30 days, `new-beginnings`, 30 people)

```
population 30.0   health 99.34   hunger 87.07   happiness 95.22
food 21775.7      marketFood 533.1   money 12034.6
belief 42.6       fear 2.69      open prayers 0.9
invariant failures: none
```

The food total includes private inventories; the market stock is the separate `marketFood` figure. These are CPU headless numbers, not frame rates.

#### Browser tests (all passed)

Village load and time advance; selecting a villager and reading their reasoning; rain changing weather with visible feedback; god console preview and confirmation; settings; divine-hand move; valley oracle → console; private thought; chronicle from public events; causal chronicle detail.

Screenshots were captured from the real browser build at 1600×1000:

- `docs/screenshots/01-village-day.png`
- `docs/screenshots/02-inspector.png`
- `docs/screenshots/03-rain.png`
- `docs/screenshots/04-night.png`
- `docs/screenshots/05-fire.png`
- `docs/screenshots/06-ai-settings.png`

The browser tests run on software rendering; the reported 5 fps in this environment is **not** representative of a GPU.

### Live local AI verification

All requests passed through the single scheduler with the `remoteBalanced` profile (one in-flight, 30 starts/hour, 100k tokens/hour, 20% duty, 60 s minimum interval).

| Path | Result |
|---|---|
| `POST /api/ai/test` (LAN Ollama) | Healthy, 35 ms, 17 models listed |
| `POST /api/ai/nl` — “the harvest is failing, bring rain but do not hurt anyone” | `source: ai`; validated `setWeather rain` proposal; ~9.2 s cold, ~3.3 s warm |
| `POST /api/ai/oracle` | `source: ai`; three grounded, named suggestions with risk levels, naturalized for the console (~13.5 s) |
| `POST /api/ai/inner-voice` | `source: ai`; one private, grounded thought in ~3.4 s |
| `POST /api/ai/chronicle` | `source: ai`; chronicle from public events with evidence IDs, ~4.5 s |
| Same-machine Ollama, `qwen3.5:4b-q4_K_M` | `source: ai` after switching to structured JSON output; correctly refused an ambiguous “sickest villager” target rather than guessing |
| llama.cpp / OpenAI-compatible | Adapter protocol **unit test passes** (`/v1/models`, `/v1/chat/completions`, usage parsing). The supplied LAN port `1234` was closed during testing; no live llama.cpp run is claimed. |

Structured outputs (`format` JSON schema for Ollama) plus Zod revalidation are used for NL intents, strategy, oracle, chronicle and inner voice. Invalid or empty responses fall back to deterministic in-world text; the UI never presents a fake model answer.

The remote host’s address is intentionally omitted from this report. Configure it in Settings → Local AI or `.env`.

### Security checks exercised

- Remote-mode auth: unauthenticated `/api/state` → 401; correct bearer token → 200; health remains public.
- Command batches are atomic; invalid drops, out-of-bounds edits and unknown targets leave state untouched (unit tests).
- Save-name traversal rejected; save round-trip verified; schema validation on load.
- No secrets returned by `/api/config` or `/api/state`; CSP and security headers asserted in server tests.
- The AI never executes tools; model output is validated, previewed and confirmed.

### Known gaps at this release

- P1/P2 design scope is not implemented (politics, factions, rumors, births/deaths, seasons, multiple settlements, terraforming, modding, creature).
- No representative GPU performance measurement; no claim of 60 fps on any hardware.
- No 365-day endurance run; evidence covers 10-day invariant tests and 30-day runs.
- The Docker image was not built because the local Docker daemon was unavailable. The Dockerfile and Compose configuration are otherwise ready for CI/release.
- GitHub Actions workflows are prepared in the local `ci-workflows` branch. At release preparation the local GitHub token lacked the `workflow` scope, so they were not pushed and have not run. After `gh auth refresh -h github.com -s workflow`, run `git push origin ci-workflows:main`; status must then be read from the Actions tab.
- The llama.cpp live endpoint was unavailable; only its protocol adapter is tested.
- No paid cloud provider is used or configured.
