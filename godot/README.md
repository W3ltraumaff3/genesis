# GENESIS

**Build, they live.** A cozy settlement builder with a life-sim heart. You are the valley's god *and* its town planner: place cottages, fields and workshops; families arrive, take jobs, fall in love, raise children, quarrel and pray. Play alone or with friends in the same valley.

This file is for players. Developers: see the [repository README](../README.md) and [`docs/specs/`](docs/specs/README.md).

---

## Contents

1. [Download and start](#1-download-and-start)
2. [System requirements and graphics](#2-system-requirements-and-graphics)
3. [Your first valley (wagon start)](#3-your-first-valley-wagon-start)
4. [Controls](#4-controls)
5. [Playing with friends: hosting](#5-playing-with-friends-hosting)
6. [Playing with friends: joining](#6-playing-with-friends-joining)
7. [Dedicated server](#7-dedicated-server)
8. [Talking villagers: local AI (optional)](#8-talking-villagers-local-ai-optional)
9. [Saves, settings and logs](#9-saves-settings-and-logs)
10. [Troubleshooting](#10-troubleshooting)
11. [Credits](#11-credits)
12. [Support](#12-support)

---

## 1. Download and start

Get the latest version from the project's **Releases** page on GitHub.

| You have | Download | Start |
|---|---|---|
| Windows 10/11 (64-bit) | `GENESIS-<version>-windows.exe` (just the game, one file) or `GENESIS-<version>-windows.zip` (game, this guide and credits) | Put the exe in a folder of its own (for example `Documents\GENESIS`) and double-click it; or unzip the zip and double-click **`GENESIS.exe`** |
| Linux (x86_64) | `GENESIS-<version>-linux.zip` | Unzip, then `./GENESIS.x86_64` (or double-click it in your file manager) |

- **No installer, no account, no internet needed.** The game is one file; delete the folder to uninstall (your saves stay, see [section 9](#9-saves-settings-and-logs)).
- **Windows SmartScreen** may say "Windows protected your PC" because the game is not signed by a paid certificate. Click **More info -> Run anyway**. Only do this for a zip you downloaded from the official Releases page; you can compare its SHA-256 with `SHA256SUMS.txt` there (`certutil -hashfile GENESIS-<version>-windows.zip SHA256`).
- **Linux:** if double-clicking does nothing, make it executable once: `chmod +x GENESIS.x86_64`.
- **Everyone who plays together needs the same version.** A different version is refused with a clear message when joining.
- **Official downloads vs. building it yourself:** the downloads on the Releases page include licensed music, footsteps and character art inside the game data, used under their licenses (see `CREDITS.md`). A build made from the source code has none of these purchased assets and uses the game's own original score, synthesised footsteps and built-in villagers instead; everything else is the same, and both builds of the same version play together.

## 2. System requirements and graphics

| | Minimum | Recommended |
|---|---|---|
| OS | Windows 10 64-bit, or a 64-bit Linux distribution from 2020 or newer (X11 or Wayland) | Windows 11 / current Linux |
| CPU | 4 cores, 2015 or newer | 6+ cores (the host simulates the whole valley) |
| Memory | 8 GB RAM | 16 GB RAM (32 GB if Ollama runs on the same PC) |
| Graphics | A GPU with **Vulkan 1.2** support (or Direct3D 12 on Windows) and 4 GB VRAM, up-to-date drivers. Start on **Low** or **Medium** | 8 GB+ VRAM. **High** is the default |
| Disk | 300 MB for the game, plus a few MB per saved world | SSD |
| Network (multiplayer) | UDP port 24713 reachable on the host | Wired or good Wi-Fi |

GENESIS uses Godot's modern Forward+ renderer (real-time global illumination, soft shadows, volumetric fog). It was developed and tested on a Radeon RX 9070 XT; the table above is guidance, not a measured guarantee for every card.

**Quality presets** (Settings -> Graphics, applied instantly):

| Preset | What changes | Use it for |
|---|---|---|
| **Low** | No global illumination, no screen-space effects or fog, small shadow maps | Older or integrated GPUs, laptops on battery |
| **Medium** | Ambient occlusion, sharper shadows, no global illumination | Mid-range GPUs, or any GPU that also runs the local AI model |
| **High** (default) | Global illumination (SDFGI), indirect light, volumetric fog, large shadows | Modern gaming GPUs |
| **Ultra** | Everything at the highest quality | High-end GPUs, screenshots |

Each effect can also be switched on its own (GI, indirect light, AO, fog, glow, TAA, chimney smoke), plus **resolution scale** and **foliage density** sliders, window mode, **frame-rate limit** and **vsync**. If the game stutters: lower the preset first, then resolution scale. Running the local AI on the same graphics card? Use **Medium** and a frame-rate limit of 60 so the model keeps its share of the GPU.

## 3. Your first valley (wagon start)

**New to GENESIS?** **Main menu -> Tutorial** teaches the game in ten short chapters (camera, building and roads, food and production, your people, newcomers, faith and miracles, coins and traders, goals and stages, time and saving, playing together) in a calm practice valley. Play them in order or pick one; finished chapters are ticked off. In every game, short **tips** explain things the first time they happen (Settings -> Gameplay -> Show tips), and **F1** opens the searchable **Guide**.

1. **Main menu -> New world.** Pick **Solo**, the **Valley** size and the **Wagon start** (default). Difficulty **Gentle** is a relaxed first game; **Normal** is the intended balance; **Hard** is for veterans. Click **Found the valley**.
2. A wagon arrives with **two families**, a cart of wood, stone, tools and food, and a small **shrine**. The **goal cards** tell you what the hamlet needs next.
3. **Give everyone a roof:** open the build bar (**B**), pick a **Cottage** and place it near the stockpile. You only place a *blueprint*: villagers haul the materials and build it over about half a game day. Roads (dirt paths) make hauling faster.
4. **Bring in the first harvest / Feed the hamlet:** place a **farm field** and a **woodcutter**. Watch the food bar at the top; it turns green when the hamlet has food for several days.
5. **Settlers:** new families ask to join and show their names, ages and skills. **Accept** or **decline** (Settings -> Gameplay can auto-accept when a home is free).
6. **Prayers:** villagers pray for what their lives need: healing, food, a home, but also a partner, an end to a family feud, work, comfort after a death or a child. **Miracles (F) -> Prayers** lists them, most urgent first. **Answer** opens the right miracle already aimed (Nudge hearts with the person they like, Mediate for that feud, Command to the workplace they hope for, Heal, Inspire, Provide, Bless field); pick the first entry to cast it at the usual price. The villager thanks you (devotion up, a good mood, a memory); a prayer left unanswered for two days disappoints them. Homes and wells answer the building prayers. Faith pays for miracles.
   **Miracles on someone:** select a villager (click them, or a row in the village register) or use the **Miracles** button in their panel or the sparkle on their register row, and the powers act on them without a click on the map. **Nudge hearts** offers a list of people they could marry (best friends first, marked *also looking*), **Mediate** goes straight to their family's feud (or lets you pick one when there are several), and **Command** lists the workplaces. Powers that can't help them are greyed out and say why. **✕** on the name drops the target, so the powers pick on the map again. In the register, the **Single** and **Feuding** filters find candidates.
   **Dreams:** grown-ups pick an ambition (marry, a child, a new trade, a home of their own, peace with a feuding family, a market stall, a new life in another town, seeing the town grow). The register's **Dream** column and the person panel show it; it nudges what they do, and they celebrate when it comes true or sigh when they give up. **Speech bubbles** show what villagers say when they chat, flirt, quarrel, pray or see a miracle (Settings -> Gameplay -> Show speech bubbles).
7. Build the **Founders' Totem** (Landmarks tab) and grow to **12 people** with everyone housed: the camp becomes a **hamlet** and new buildings unlock. Open the **village register** (**P**) at any time to see every person, family, home and job, and *why* someone is unhappy.

### Growing from camp to city

A settlement grows through **ten stages**: Camp, Hamlet, Village, Market town, Town, City, then Industrial city, Electric city, Metropolis and Megacity. The goals panel (**G**) lists what the next stage still needs, with "have / need" for each line: people, happiness, food, a few key buildings, from the market town on **services for most homes** (water, faith, a healer, a school), the **research** the stage requires, and the stage's **landmark**. Nothing in it is "just wait": every line is something to build, research or grow.

- **Landmarks:** every stage has one (Founders' Totem, Stone Circle, Bell Tower, Clock Tower, Cathedral, Observatory, ...). It is built in phases, each with its own materials, and the next stage needs it. When it is finished you choose **one of three lasting bonuses** (economy, people or faith); you can change it later for a lot of faith.
- **Research (T):** knowledge comes from the elders, schools (with a teacher), pupils and later libraries. Pick what to learn next in the Research window; techs marked "needed for the next stage" are your short-term goal. Some buildings and home levels need a tech first (the build bar tells you which).
- **Homes grow in place:** select a home and press **Upgrade** (or **U**) once its stage, research and nearby services allow: a cottage becomes a house, a townhouse, a rowhouse, on the same lot, and the family stays. Neighbouring homes of the same level that together form a rectangle can be **joined** into one building with more beds. Tick **Auto-upgrade homes** to let the town do it by itself.
- **Materials:** you only ever manage a few: food, wood, stone, tools, goods and (from the town stage) bricks. Clay, iron ore, sand and wool stay inside their production chains (clay pit -> brickworks, iron mine -> smithy for better tools, sheep farm -> weaver and sand pit -> glassworks for goods).
- **Where does it all go? Goods window (`I`, or click a material at the top).** One row per good: what is in the stores, what was made and used a day, the balance and a status (Short, Runs out in N days, Piling up, Balanced). Click a good to see what it comes from and goes to (your weavers, the households, building sites, the steel mill ...), workshops waiting for it, demand nobody could meet, and one tip ("Your steel mill waits about 4 h a day for coal: about 1 more coal mine would cover it"). Coal, ore and the other chain goods are listed too.
- **Goods** are bought by every household about every second day (a new purchase once the last one's "New things at home" wears off) and used by homes from level 4 up and by tenants. One sheep farm keeps about one and a half weavers busy; a factory makes the most.
- **Coins:** once the market opens, new workshops and services cost a builders' fee, service and chain buildings cost a little **upkeep** every morning, and research and landmarks cost coins. Homes, roads and decoration cost materials only. An empty treasury closes the paid services until it can pay again; raise taxes or sell surplus to traders.
- **Industrial city to megacity (stages 7-10):** homes grow on as tenements, apartment blocks, highrises and skyscrapers that also hold **tenants**: many more people, counted for the stage targets, paying rent and working in industry, happy when services, goods, jobs and clean air are near (hover the tenants line in the inspector to see why). Two more materials join: **steel** (iron mine + coal mine -> steel mill) and **concrete** (quarry + coal mine -> cement works); factories make goods. **Power plants** bring electricity to the land around them and **substations** pass it on further, as long as they stand inside powered land (trams, department stores, offices, the university and apartment blocks need power); **rail stations** (trains come and go through a tunnel), tram stops and **metro stations** give transport, with no track to lay (two towns with a rail station trade faster), and **fire and police stations** keep fires and crime away.
- **Tips from playtests:** build several coal mines early (steel, concrete and factories all burn coal, and a deposit built over with homes is lost); highrises and skyscrapers need all seven services around them (running water, market, health, school, power, transport, safety); keep a 16 x 14 tile space free for the Crystal Palace; on Hard, watch food from about 200 people on and plant fields before the store falls.
- **The Great Work:** the megacity's landmark, the **Sky Spire**, is built in four phases from every chain plus **faith** (select it and press **Offer faith**). In a shared world every town must give a part. Finishing it completes the valley; play continues.

The game autosaves every 5 minutes (adjustable) and when you close the window. **F5** saves at any time.

**The end goal and the Book of the Valley.** Your valley keeps a chronicle of everything that matters: who founded each town, every stage it reached and every landmark it raised, the first weddings, births, feuds and reconciliations of each era, the miracles your god worked. Finishing the last stage's **Great Work** completes the valley: a victory screen shows its years, peak population, generations, landmarks, miracles and faith (in multiplayer, one row per god, and everyone sees it), and opens the ***Book of the Valley***, an illustrated chronicle with a chapter for every era and the founding families, portraits, the notable lives (longest-lived, most children, most devoted, the feud-starter and the peacemaker) and the Great Work itself. Then play simply goes on. Read the story so far at any time with **The story so far** in the village register (**P**); **Export the book** saves it as a text file (Markdown) next to your saves. With a local AI the chronicler writes the chapters in prose as your valley grows; without one, the book is written from the same facts.

## 4. Controls

Press **F1** in game for the Guide: search any topic, building or key (its Controls page has the full, current list).

| Camera | |
|---|---|
| `W A S D` / arrow keys | Move |
| Mouse wheel, `+` / `-` | Zoom |
| `Q` / `E`, or hold the middle mouse button and drag | Rotate |
| Mouse at the screen edge | Pan (can be turned off in Settings -> Gameplay) |
| `Home` | Jump to your town |
| `[` / `]` | Previous / next town |

| Building and people | |
|---|---|
| Left click | Select a person or building; place the current blueprint |
| Right click / `Esc` | Cancel the current tool |
| `B` | Build bar |
| `R` (`Shift+R`) | Rotate the blueprint |
| `X` / `U` | Demolish / upgrade tool; drag over an area to select many (roads too), then click to apply |
| `Delete` | Demolish the selected building |
| `P` | Village register |
| `T` | Research |
| `M` | World map |
| `G` | Goals |
| `F` | Faith and god powers |
| `K` | Trade and the valley: offers, contracts, caravans, towns, the Great Work |
| `I` | Goods: what each good comes from and goes to, what is short and what would help (also: click a material at the top) |
| `O` | Cycle map overlays (water, faith, market, beauty, happiness, jobs, ...) |

| Time and game | |
|---|---|
| `Space` | Pause / resume |
| `1` `2` `3` `4` | Speed 1x, 2x, 5x, 10x (interesting moments slow it back to 1x unless the speed is locked; padlock button) |
| `N` | Skip to morning (at night, 20:00-05:00; the moon button) |
| `F5` | Quick save (solo and host) |
| `F11` | Fullscreen on/off |
| `Esc` | Back / close panel; with nothing open: pause menu |

Menus also work with the keyboard (arrows, Tab, Enter) and a game controller (A confirm, B back, Start menu).

## 5. Playing with friends: hosting

One player **hosts** the valley; the world lives on the host's PC. Friends can join and leave whenever they like; the world keeps going (it pauses and saves when the host leaves).

1. **Main menu -> New world**, choose **Co-op valley** (share one village; each god earns their own faith) or **Rival gods** (2-4 gods compete for believers in one valley).
2. In the **Hosting** block: your name, an optional **password**, max players (up to 8; 4 is the comfortable number for a listen host), and leave **UPnP** and **LAN announce** on. With **Own town per player** every player slot gets a town site kept free for them, so everyone who joins later still gets their own start; the world must be big enough: a Valley holds 3 own towns, a Region 6, the Highlands 8 (the dialog picks a fitting size or tells you to choose a larger one).
   **One town spot per player:** a multiplayer world has exactly as many town spots as its max players. Every town, every spot kept free for a player who hasn't joined yet and every town merged into another uses one. So two players in a world for two have their two towns, and in a world for four, two more friends can still join with their own towns. Towns don't send founders to start daughter towns: each player builds one settlement, and its land grows with every stage.
3. Click **Found the valley**. The world waits until you press **Start** and then always runs at 1x (also after loading). In the game, **Esc -> Players** (for every player; the host's version adds the invites) lists everyone with their town, ping and whether they are online, reconnecting or away, with **Go to their town** to look at it. For the host it also shows:
   - **Your LAN address** (for friends in the same house or network) and, when UPnP worked, your **internet address** with a **Copy** button. Send that `address:port` to your friends.
   - The **UPnP status** in words, players with their colour, and permissions (build, demolish, spend shared materials, use powers) per player. You can remove or ban a player.
4. To continue later: **Load world** and keep **"Open multiplayer worlds for others to join"** ticked. Returning friends keep their god, faith and permissions.

**Ports:**

| Port | Protocol | What for | Needs to be reachable |
|---|---|---|---|
| **24713** (changeable) | UDP | The game itself | From the internet, if friends join from outside your home |
| **24714** | UDP | LAN discovery (the "On your network" list) | Only inside your local network |

**UPnP** asks your router to forward the game port automatically. Most home routers allow it; the lobby says "ok" or why it failed. **If UPnP fails** (it is off on some routers, and it can't help behind carrier-grade NAT):

1. Give your PC a fixed local address in the router (DHCP reservation), for example `192.168.1.20`.
2. In the router's **port forwarding** page, forward **UDP 24713** to that address (same port outside and inside).
3. Friends join with your **public IP** and the port, e.g. `203.0.113.7:24713` (search "what is my IP" to find it). If your public address starts with `100.64`-`100.127` or your router's WAN address differs from it, your provider uses carrier-grade NAT: port forwarding cannot work; ask your provider for a public IPv4 address, use IPv6, or run a [dedicated server](#7-dedicated-server) on a rented server.

**Windows Firewall:** the first time you host, Windows asks whether GENESIS may communicate on networks. Tick **Private networks** (your home network) and click **Allow access**. Tick **Public networks** only if you really host on such a network. If you clicked *Cancel* by mistake: Start -> "Allow an app through Windows Firewall" -> Change settings -> find **GENESIS** and tick **Private** (or "Allow another app..." and pick `GENESIS.exe`).

**Linux firewall** (if one is active): `sudo ufw allow 24713/udp` and, for the LAN list, `sudo ufw allow 24714/udp`.

## 6. Playing with friends: joining

**Main menu -> Join game.**

- **On your network:** games hosted in your LAN appear in the list by themselves (world name, mode, players, a lock when a password is set). Pick one and click **Join**.
- **Direct connect:** type the address your host sent you: `203.0.113.7:24713`, `192.168.1.20` (the default port 24713 is assumed), a host name, or an IPv6 address as `[2001:db8::7]:24713`. The last address is remembered.
- **Rejoin** reconnects to the last world you played on.
- **Password:** if the world is locked, the game asks for it. The password itself never travels over the network.

While connecting you see the progress of the world download. Short connection drops reconnect by themselves ("Reconnecting ..."). If joining fails, the message says why: different version, wrong password, world full, or "Could not reach the host" (check the address, that the host is still in the game, and the host's port forwarding/firewall).

The **host** simulates the world and runs the AI; joining players only need the game itself.

### Why play together

- **Resource sites.** Every town site is rich in some deposits (clay, iron ore, coal, sand, fertile soil, river power), poor in others and lacks two; all start sites are worth the same. Overlay **Deposits** (`O`) and the world map show them. Later production chains need deposits your site may not have.
- **Trade (`K`).** Offer goods for goods or coins ("40 bricks for 10 steel"), send gifts, or agree standing contracts ("20 food every 5 days for 30 coins"). Goods and coins travel as caravans on the roads; only the eight materials and coins can be traded. Only a town's own god decides for it.
- **Families across towns.** Villagers of towns linked by a road visit each other, court and marry; the couple settles where there is room, and a wedding blesses both towns. Nudge hearts lists singles of linked towns too.
- **Shared services.** A healer, school or chapel (later hospital, university, aqueduct ...) also serves a linked neighbour's homes nearby; the neighbour pays a share each day. Its god can switch sharing off in the building's panel.
- **Help build.** Send materials to a friend's construction site ("Send materials..." in its panel). The Great Work of the last stage needs a part from every town in co-op.
- **Growing together.** Towns grow with every stage. When their land touches and a road links them, their gods may merge them into one town (both must agree) from the Trade window's Towns tab.

In **Rival gods** the same systems are competition: trade only while both borders are open, and merging only when both gods agree.

## 7. Dedicated server

A dedicated server keeps a world online without anyone playing on that PC: an always-on home PC, a spare laptop or a small rented Linux server (2 cores and 2 GB RAM are plenty for a few players). It has no window, no graphics and no sound.

Download **`GENESIS-Server-<version>-windows.zip`** or **`GENESIS-Server-<version>-linux.zip`** (same version as the players), unzip, and run:

- **Windows:** double-click **`start_server.bat`** (allow the firewall prompt for *Private networks*). Edit the `NAME`, `WORLD` and `MODE` lines in the file to change the defaults. Close the window to stop.
- **Linux:** `./start_server.sh`, stop with `Ctrl+C`. Defaults can come from the environment: `GENESIS_NAME="Friday valley" ./start_server.sh`.

Both scripts pass your own flags through, e.g. `./start_server.sh --name="Friday valley" --password=secret`:

| Flag | Default | Meaning |
|---|---|---|
| `--server` | - | Start as dedicated server (the scripts add it) |
| `--port=N` | `24713` | UDP game port (LAN discovery always uses 24714) |
| `--name=TEXT` | `GENESIS server` | Name shown in the LAN list |
| `--password=TEXT` | none | Join password |
| `--mode=coop` or `rivals` | `coop` | Mode for a new world |
| `--world=NAME` | `server` | World save to load, or to create (a Region-sized wagon start) |
| `--max-players=N` | `8` | 1 to 8; with own towns (the default) a site is kept for every player, and a new world (a Region, room for 6 own towns) grows to the Highlands for 7-8 players |
| `--no-upnp` | off | Don't ask the router to forward the port (use on rented servers) |
| `--no-lan` | off | Don't announce in the local network |

The server writes one log line per event (`[Net] ...`: listening, UPnP result, joins, leaves, rejections) and saves the world under the same folder as the game (section 9). The player game can also run as a server: `GENESIS.x86_64 --headless -- --server --port=24713` (Linux) or `GENESIS.exe --headless -- --server` (Windows, no console output there; prefer the server zip).

Running it permanently on Linux: a systemd unit with `ExecStart=/opt/genesis/start_server.sh --no-upnp --name=...`, `Restart=on-failure` and a dedicated user works well; open UDP 24713 in the provider's firewall.

## 8. Talking villagers: local AI (optional)

GENESIS is complete without AI. With a **local** language model, villagers answer when you talk to them (and bring up their dreams and prayers), every prayer is written fresh for the person who prays (their life, their mood, the town's troubles and the age they live in), along with their thanks and disappointment, and the *Book of the Valley* is told in prose. Speech bubbles, backstories, dreams and the town chronicle use the game's own texts, so the model's time goes to the prayers. Everything runs on your own computer; nothing is sent to the internet, and the game falls back to its built-in texts whenever the model is busy or missing.

**Only the host needs it.** Players who join use the host's model through the game.

1. Install **[Ollama](https://ollama.com/download)** (Windows, Linux, macOS) and start it (it runs in the background, tray icon on Windows).
2. Download the default model once (about 6.6 GB):

   ```text
   ollama pull qwen3.5:9b-q4_K_M
   ```

3. In GENESIS: **Settings -> AI**. Provider **Ollama**, endpoint `http://127.0.0.1:11434` (default), click **Refresh** and pick `qwen3.5:9b-q4_K_M`, then **Test connection**. It shows the response time or a readable error.

**Performance notes**

- The 9B model needs about **7-8 GB of free VRAM** to run fast on the GPU. Measured on a Radeon RX 9070 XT (16 GB) with the game running: about 11 s to load the model on the first request, then a villager's answer takes about 1 s of model time; several players' questions are answered in turn within a few seconds.
- Sharing one graphics card between game and model: use the **Medium** preset and a 60 fps limit. With less VRAM, Ollama runs part of the model on the CPU: it still works, answers just take longer. A smaller model (`ollama pull qwen3.5:4b-q4_K_M`) is faster and lighter; pick it in Settings -> AI.
- The game limits how often it asks the model: your own questions always go first, background writing (prayers, the Book of the Valley) is paced and pauses at high game speeds. **Pause AI** in Settings -> AI stops all requests at once.
- **Model on another PC** (e.g. a gaming PC in the same network): on that PC set the environment variable `OLLAMA_HOST=0.0.0.0` and restart Ollama, allow TCP 11434 in its firewall, then in GENESIS set the endpoint to `http://<that-pc's-address>:11434`. Only do this in a network you trust: Ollama has no password.
- Other local servers with an OpenAI-compatible API (llama.cpp server, LM Studio) work too: provider **OpenAI-compatible**, endpoint e.g. `http://127.0.0.1:1234`.

## 9. Saves, settings and logs

| | Windows | Linux |
|---|---|---|
| Worlds (`<name>.genesis`) | `%APPDATA%\Godot\app_userdata\GENESIS\worlds\` | `~/.local/share/godot/app_userdata/GENESIS/worlds/` |
| Exported books (`<name>_book.md`) | `%APPDATA%\Godot\app_userdata\GENESIS\worlds\` | `~/.local/share/godot/app_userdata/GENESIS/worlds/` |
| Settings | `...\GENESIS\settings.cfg` | `.../GENESIS/settings.cfg` |
| Your player identity | `...\GENESIS\net_identity.cfg` | `.../GENESIS/net_identity.cfg` |
| Logs | `...\GENESIS\logs\` | `.../GENESIS/logs/` |

(Paste `%APPDATA%\Godot\app_userdata\GENESIS` into the Explorer address bar on Windows.)

- **Worlds from an older version** load in the new one: a 0.2.x world keeps all its people and buildings, its tiers become stages (a village becomes a **market town**, so nothing it had unlocked is lost) and resource deposits are added. Once it is saved in the new version, the old version can't read it properly any more, so copy the `.genesis` file first if you may want to go back.
- **Back up** a world by copying its `.genesis` file; to move a hosted world to a dedicated server, copy it into the server machine's `worlds` folder and start the server with `--world=<name>` (without `.genesis`).
- **Your player identity** is what lets hosts recognise you (your god, faith and permissions) when you come back. Keep `net_identity.cfg` when you reinstall or move to a new PC.
- Delete `settings.cfg` to reset all settings.

## 10. Troubleshooting

| Problem | Try this |
|---|---|
| The game doesn't start or closes at once | Update your graphics driver. Then look at the newest file in the `logs` folder (section 9). On Windows, try starting from a terminal with `GENESIS.exe --rendering-driver d3d12`. |
| "Your video card driver does not support Vulkan" / very old GPU | Update the driver. As a last resort start with `--rendering-driver opengl3` (compatibility mode: runs on much older hardware, but lighting and effects look simpler). |
| Low frame rate, stutter | Settings -> Graphics: **Medium** or **Low**, lower resolution scale, set a frame-rate limit. Close other GPU-heavy programs. If Ollama runs on the same GPU, see section 8. If the game freezes for a moment now and then, send us `logs/hitches.log` (section 9): every frame over 250 ms leaves one line there with what the game was doing (no names or chat). |
| Fonts or UI too small/large | Settings -> Gameplay -> Interface size (75-150 %). |
| Friends can't find my game in the LAN list | Both PCs in the same network (not a guest Wi-Fi), firewall allows GENESIS on *Private* networks, UDP 24714 open. Joining by address still works. |
| "Could not reach the host" | Host still in the game? Correct address and port? From outside the home: UPnP status "ok", or port forwarding for UDP 24713 (section 5). Firewall prompt allowed? |
| "Could not open the game port" | Another program (or a second GENESIS) already uses port 24713. Close it, or host on another port (e.g. 24715) and tell your friends. |
| "The host runs a different version" | Everyone needs the same release. Download the version the host uses. |
| "Wrong password" | Passwords are case-sensitive; ask the host. |
| Lag or rubber-banding | The host's upload matters most; a wired connection helps. Keep a listen-hosted world at about 4 players, or use a dedicated server. |
| Villagers don't talk (AI) | Settings -> AI -> Test connection. "Cannot reach the model server": start Ollama, check the endpoint. Model missing: `ollama pull qwen3.5:9b-q4_K_M`, then Refresh. The game keeps working with built-in texts meanwhile. |
| AI makes the game stutter | Use the Medium preset and a 60 fps limit, pick a smaller model, or **Pause AI**. |
| Windows SmartScreen / antivirus blocks the exe | See section 1. Unsigned games are sometimes flagged by heuristics; you can check the zip against `SHA256SUMS.txt` from the Releases page. |

Still stuck? Open an issue on GitHub and attach the newest log file (it contains no passwords).

## 11. Credits

Full credits and license texts are in `CREDITS.md` and the `licenses/` folder next to the game.

- **Game:** the GENESIS project, MIT license (`LICENSE.txt`). Made with the **Godot Engine** (MIT).
- **Fonts:** Cinzel, Alegreya and Alegreya Sans, all under the **SIL Open Font License 1.1**.
- **Art:** textures, portraits, icons and menu art were generated locally for GENESIS with the **Flux 3 Klein** image model and post-processed by project scripts; the model's license terms apply to these images (GENESIS is free and non-commercial; check that license before any commercial use). 3D buildings, people, trees and terrain are built procedurally by the game's code. No stock or third-party artwork.
- **Sound and music:** sound effects, ambience and the original score are synthesised from scratch for GENESIS by the project's own generators. Official release builds also contain the **"Medieval Music" pack by INeedMusic.co** and the **"Footsteps Sound FX – Essential Collection Bundle" by TomWinandySFX**, licensed for use in this game only (Settings -> Audio -> Music style switches between the pack and the original score). The pack is not part of the source repository: if you build the game yourself you get the original score, and synthesised footsteps, unless you own the packs and import them with `godot/tools/audio/import_licensed_music.py` / `import_licensed_sfx.py` (see `godot/assets/audio/licensed/README.md`).
- **Characters:** official downloads may include purchased **Superhive** (formerly Blender Market) character packs, credited by creator in `CREDITS.md`; builds from the source use the game's own villagers.
- **AI:** optional, runs on your own machine through Ollama; no model is bundled.

## 12. Support

GENESIS is made by one independent developer and is and stays free to play. If you'd like to support its development, **Support GENESIS** in the main menu (or **Support the game** in the Esc menu) opens the developer's Ko-fi page (or the GENESIS "Support GENESIS" pay-what-you-want item there) in your web browser. A tip is entirely voluntary, goes to the developer personally and pays for development time, music, sounds and models. There are no in-game rewards: nothing is unlocked and everyone plays the same game. The game never asks on its own and never handles money or personal data; Ko-fi does that on its own website.
