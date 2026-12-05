# Graphics: presets, frame budget and sharing the GPU (stream VIEW)

The valley view must look good **and** leave the graphics card room for a
local AI model on the same PC (product priority 4, "same-machine play is
first-class"). Owner: VIEW (`src/view/**`, `src/shaders/**`, the graphics
part of `src/autoload/settings.gd`).

## 1. Frame cap

- Never render above 60 fps (README §1, `test_frame_cap.gd`). The frame rate
  limit itself is a display preference (`ShellPrefs`, 30 or 60).
- **Lower frame rate in background** (`Settings.background_fps`, default on):
  while the game window is not focused the cap drops to
  `Settings.BACKGROUND_FPS` (12 fps); while it is minimised to
  `Settings.MINIMIZED_FPS` (5 fps; a minimised window draws nothing, so the
  GPU is idle). Focus restores the previous cap. Benchmarks and QA runs turn
  it off with the environment variable `GENESIS_QA` (set by `run_qa.py` and `screenshot_bench.py`).

## 2. Quality presets

`GraphicsPresets.PRESETS` (low, medium, high, ultra) hold every key the view
reads; `Settings.graphics_overrides` override single keys. Keys beyond the
obvious toggles:

| Key | Meaning |
|---|---|
| `render_scale`, `scaling_mode` | 3D resolution scale and upscaler (the preset's maximum when the GPU budget is on) |
| `soft_shadows`, `shadow_size`, `shadow_distance`, `shadow_splits`, `shadow_blur` | sun shadows; `shadow_distance` is the maximum: the shadows reach `2.2 x camera distance + 20 m` (at least 80 m), so close-ups get tight, crisp cascades and the strategy view draws fewer casters |
| `gi_half_res` | resolve GI (SDFGI) at half resolution |
| `sdfgi_cascades`, `sdfgi_rays`, `sdfgi_converge`, `sdfgi_light_frames` | SDFGI cost |
| `grass_distance`, `grass_near`, `grass_far_blades`, `foliage_density` | grass: full clumps up to `grass_near`, then a third of the clumps with `grass_far_blades` wider blades, beyond ~60 % of `grass_distance` (where the shader already fades them) a sixth, larger. Flowers: small blooms among the grass tips, muted colours with poppies/cornflowers as sparse accents, clustered in noise patches and gathered along meadow edges (water, forest, paths, fields: the foliage texture's B channel blurred via a mip level); full blooms up to `grass_near`, the same instances as light three-petal heads beyond, both shrinking away with the grass; further out the grass tips keep a faint tint of the same patches |
| `tree_near`, `tree_shadow_proxy` | leaf-card trees up to `tree_near`, blob trees beyond; near trees cast their shadow from a proxy with a third of the cards (larger), horizon trees beyond the first 60 m outside the valley are three blobs and a trunk without shadows |
| `sky_radiance` | sky reflection/ambient cubemap size |
| `horizon_density` | share of the horizon forest beyond the first 60 m outside the valley (Low 0.35, Medium 0.6, otherwise 1); the remaining trees are scaled up a little so the hills stay covered |
| `horizon_detail` | the first horizon rows (within 60 m of the valley) as blob trees with shadows; off (Low, Medium, High) uses the lightest tree mesh without shadows there too (no visible difference in the review shots, -0.2 to -0.3 ms) |
| `terrain_lod_distance` | where the full-resolution terrain chunks hand over to the coarse ones (default 200 m) |
| `terrain_detail_distance` | the terrain's close-up detail (anti-tiling second sample, detail normals) fades out between 75 % and 100 % of this distance; beyond it the ground uses the macro colours only |

`shadow_splits` 1 uses a single orthogonal shadow map (no cascades).

**Resolution-aware adjustment** (`GraphicsPresets.for_resolution(params,
pixels)`): above 1920x1080 GI (SDFGI) resolves at half resolution (soft light,
the difference is not visible); above 2560x1440 (e.g. 4K) also the soft-shadow
filter one step lower (never below Low), hidden by the extra pixels. At 1080p
and below the preset applies unchanged.

## 2a. Recommended preset for this PC

The game must run on modest hardware, not only on high-end cards.

- **First start** (no saved preset): `Settings` applies
  `GraphicsPresets.recommend(adapter_info())`. Inputs: adapter name, vendor
  and type (`RenderingServer.get_video_adapter_*`), rendering method and
  screen size. Rules, in order: the Compatibility (OpenGL) renderer -> Low;
  the keyword table `src/view/gpu_tiers.json` (lowercase name substrings,
  lists checked low, medium, high); an integrated GPU never gets more than
  Low whatever its name; unknown adapters by type (integrated, CPU, virtual
  -> Low; discrete -> High; anything else -> Medium); a high card also in
  the table's `top` list is "top" (High, rendering up to 4K). The
  recommendation includes the render resolution (below). Godot exposes no
  total VRAM, so VRAM enters only through the card names in the table.
- **Settings > Graphics** shows "Recommended for your <GPU>: High at 1440p
  (upscaled to 4K)" with **Use recommended** (`Settings.recommendation()`),
  the **Render resolution** choice, **Leave GPU room for local AI** and
  **Lower frame rate in background**.
- **Safety net** (`PerfAdvisor`): during the first minute of play in front
  at a running speed (not in menus, paused or in the background, not while
  the GPU budget is active) the valley averages the frame rate; below 75 % of
  the cap while the GPU is busy for at least 70 % of the frame (GPU-bound),
  it suggests the next lighter preset once per session with a toast (through
  the app shell's `toast()`) and `Valley.performance_hint(preset)`.
- **Renderer fallback**: Forward+ needs Vulkan or Direct3D 12. Godot's
  `rendering/rendering_device/fallback_to_opengl3` (on by default) starts the
  Compatibility renderer on older cards; the recommendation then is Low, and
  effects the Compatibility renderer lacks (SDFGI, volumetric fog, SSIL) are
  skipped by the engine. `project.godot` sets the fallback explicitly. Under
  Compatibility the shaders branch on `CURRENT_RENDERER` where OpenGL differs
  (water: depth range -1..1 when reconstructing the river bed), and tree
  MultiMeshes carry white instance colours (OpenGL multiplies vertex `COLOR`
  by the instance colour, which is zero for custom-data-only MultiMeshes:
  black trees).
- **Renderer decisions** (measured on the reference card, Low at 1280x800):
  the Mobile renderer saves ~0.1 ms of 1.6 ms per view and needs a restart
  and its own look (no SDFGI/SSIL/volumetrics) - not used. The depth prepass
  stays on (`rendering/driver/depth_prepass/enable` default): without it
  High at 1080p goes from 6.5 to 10.7 ms and Medium from 4.2 to 5.6 ms
  (overdraw of foliage and buildings).
- **Medium** draws no SSAO and two shadow cascades (each -0.4 ms at 1080p;
  in the review shots SSAO was barely visible, MSAA 2x was kept for the
  foliage edges instead), which brings it to the 2.8 ms budget.
- **Black dots on pines** (a pixel that flared up, then went NaN/Inf; depth
  of field turned it into a black octagon, glow into a halo). Cause: with
  MSAA the fragment shader runs at the pixel centre even where only a sample
  of a thin triangle is covered, so vertex attributes extrapolate past the
  triangle; at the sharp pine tips the vertex colour went below zero and
  `pow(COLOR, 2.2)` returned NaN. Found by recording frames with SSIL, SDFGI
  and MSAA toggled (only MSAA mattered). The foliage, building, person and
  grass shaders now clamp extrapolated colours. Safety net for anything else:
  `HdrScrub`, a `CompositorEffect` after the transparent pass (before depth
  of field, glow and the next frame's SSIL) that replaces non-finite,
  negative or absurd (> 16384) pixels and isolated fireflies (> 64 and 12x
  their brightest neighbour) with the average of their sane neighbours
  (Forward+/Mobile; preset key `hdr_scrub`, default on).

**Render resolution** (`Settings.render_height`, 0 = native): the window
stays borderless fullscreen at the desktop resolution; only the 3D view
renders at that many lines (`Viewport.scaling_3d_scale`, FSR 1 upscaling) and
the interface stays sharp. Settings shows e.g. "1440p (upscaled to 4K)". The
recommendation includes it: at most 800 lines for the low tier, 1080 for
medium, 1440 for high and the screen's own resolution for the top tier
(`GraphicsPresets.RENDER_CAP`), e.g. "Recommended for your NVIDIA GeForce
RTX 3060: High at 1440p (upscaled to 4K)". No exclusive fullscreen or mode
switch.

**Targets** (owner): Low = Steam Deck (1280x800) 60 fps; Medium = GTX 1060 /
RX 580 at 1080p 60 fps; High = RTX 3060 / 4060 / RX 7600 at 1080p-1440p
60 fps and the RX 9070 XT at 1440p with the local model running (GPU budget);
Ultra = RX 9070 XT at 1440p without the model. Only the RX 9070 XT is
available for measuring, so the benchmark's weak-GPU estimate divides by an
assumed relative speed: Steam Deck 1/20, GTX 1060 / RX 580 1/6, RTX 3060 /
RX 7600 1/2.75 (rasterisation, from public relative-performance charts such
as TechPowerUp's GPU database; a rough proxy, not a measurement). The GPU time
per view is measured at full clocks (`--load`, see §5): an idle card
downclocks and makes every frame look slower than it is. GPU-time budgets
per view on the reference card for 60 fps on the target: Low at 800p
<= 0.8 ms, Medium at 1080p <= 2.8 ms, High at 1080p-1440p <= 6 ms, Ultra at
1440p <= 14 ms (headroom under 16.7).

## 3. GPU budget ("Leave GPU room for local AI")

`Settings.gpu_room`: `auto` (default), `off`, `balanced`, `strong`.
`auto` (`Settings.resolve_gpu_room`) is **balanced** only while all of this
holds, else **off** (players without a local model use their GPU fully, still
under the 60 fps cap):

- this instance runs the AI: solo or host, never a network client;
- the AI is enabled (provider not `disabled`);
- the endpoint is on this PC: `localhost`, `127.*`, `::1`, `0.0.0.0` or one
  of this machine's addresses (`IP.get_local_addresses()`).

The valley re-checks the mode every 2 s (AI settings or the network role may
change). The goal for Balanced: the model keeps roughly half or more of its
solo speed (it may get a bit slower) while the game holds 60 fps or a smooth
45+.

With the budget on, `GpuBudget` keeps the measured GPU time per frame
(`RenderingServer.viewport_get_measured_render_time_gpu`) at or below a
target share of the frame interval at the current cap:

| Mode | Target (share of the frame interval) | At 60 fps |
|---|---|---|
| balanced | 60 % | 10.0 ms |
| strong | 40 % | 6.7 ms |

Controller (smoothed GPU time, ~0.35 s; cooldowns between changes; changes
in steps of 0.05 so render buffers are not reallocated every frame):

1. **Over budget** (smoothed > target + 8 %): lower the 3D resolution scale
   (FSR 1 upscaling below 1.0) down to 0.67; then step effects down one level
   at a time, cheapest-looking first: (1) indirect light (SSIL) off, (2) sun
   shadow distance x0.6, (3) ambient occlusion off; only then the scale goes
   down to 0.5. Only switches without a shader recompile: toggling SDFGI,
   volumetric fog, MSAA or the soft-shadow filter stalls a frame for most of
   a second (measured 0.8 s), so the budget never touches them; nor models,
   foliage, textures or lights (the core look).
2. **Under budget** (smoothed < target x0.8, for a while): the reverse order,
   only when the predicted cost after the step stays below 95 % of the target
   (scale cost ~ scale squared), so it does not oscillate.
3. `off`: the preset applies unchanged.

The scale never goes above the preset's own `render_scale`. Under GPU
contention the measured GPU time grows, so the game backs off further while
the model runs. `Valley.gpu_budget.stats()` exposes mode, target, smoothed GPU
time, scale and effect level (diagnostics, benchmarks).

## 4. CPU frame budget (no hitches at high game speed)

Work triggered by world changes is spread over frames instead of stalling one:

- Terrain splat/foliage textures: the structure overlay is redrawn at once
  (~2 ms); the per-tile ground/fertility layer only when `ground` or
  `fertility` changed, in slices of `ValleyTerrain.BASE_ROWS_PER_FRAME` rows.
- Trees: per-tree data is cached; a rebuild after felling, planting or a new
  building runs in slices of `ValleyNature.TREES_PER_FRAME` trees and only
  replaces the MultiMesh cells whose trees changed.
- Buildings: after the first build at most `ValleyBuildings.SYNC_BUDGET_MS`
  of rebuilds per frame (at least one); the rest follow on the next frames.
- Merged building blocks (draw calls): finished structures are drawn as one
  mesh per 64 m block and material (roads: per 32 m block, faded out at
  100 m), repeated ASSETS parts (fence segments) as one MultiMesh per block
  and model; construction sites keep their own nodes (bridges: §6). That cut
  the town's building draws from ~1,260 to ~110 per view (shadow passes
  included; all draws per view ~2,575 -> ~1,260 on Low). Per-building shader
  state lives in a data texture (`state_tex`, two texels per slot: lit,
  highlight, origin x/z; yaw cos/sin) indexed by `CUSTOM0.x` of every merged
  vertex; tangents stay in the building's own space and the shader turns them
  by its yaw. Hover/selection glow and night windows write the texture;
  picking is by tile and unaffected. A changed structure shows on its own at
  once while its block is rebuilt by `process_merge()` within the same frame
  budget (about 1 ms per structure, the mesh upload in a frame of its own,
  ~1.6 ms); the block then takes over. GPU time hardly changes (the
  buildings' cost is their triangles and pixels, ~0.3 ms on Low); the gain is
  CPU draw submission, which matters most on weak CPUs such as the Steam Deck.
- Hitch log (beta): a frame over 250 ms appends one line to
  `user://logs/hitches.log` (`HitchLog`; kept to the newest ~200 lines /
  256 KB): time, frame/process/physics ms, render CPU/GPU ms when measured,
  game speed, preset, window and render scale, GPU-budget state, world size,
  population, structures, tick and the work items that ran that frame
  (`HitchLog.mark()`: world sync, terrain/forest slices, building
  rebuild/merge, villager spawns, game ticks, quality change; save, AI and net
  can mark theirs too). No names, prompts or chat. Off without a window
  (tests); a world load skips its first long frame.
- Villagers: at most `ValleyPeople.MAX_NEW_PER_FRAME` new characters per frame
  (the first frame of a world builds everyone); animation LOD by distance,
  off-screen characters do not animate.

## 5. Measuring

`python godot/tools/screenshot_bench.py` (GPU lock, temporary profile, AI off)
renders a cached grown town (~119 people) borderless fullscreen at the
desktop resolution, the 3D view at the given render resolutions (`--render
720,1080,...`), at real game speeds with the greedy autoplayer building, and
prints per phase: fps (capped at 60), frame time p99/max and frames over 50
ms, GPU and CPU render time, main-thread time, the view's script time per
layer, draw calls, the Godot process's GPU utilisation from the Windows
counters, and the cause of every frame over 33 ms. `--load N` renders N
copies of the view per frame (still at most 60 frames) so the card runs at
full clocks, and prints the estimated fps on the reference cards.
`--matrix` runs every preset at 720, 800, 1080, 1440 and 2160 lines with
`--load` 12, 8, 4 and 3 for Low, Medium, High and Ultra (light presets need more copies to reach full clocks), then the model-sharing runs (the Ollama model alone, then High
1440p, High 4K and Ultra 1440p with the GPU budget off and balanced while the
model answers 220-token prompts; tok/s per run; the model is unloaded with
keep_alive 0 at the end). `--screens` renders fixed day, golden-hour and
night shots of the same town for visual review. `--engine-args "..."` passes
Godot arguments (e.g. `--rendering-method gl_compatibility --rendering-driver
opengl3` for the fallback renderer); `--project-override section/key=value`
writes a temporary `godot/override.cfg` for one run (refused if one exists,
removed afterwards), e.g. to compare `rendering/driver/depth_prepass/enable`.
`record=<fps>` saves PNG frames while measuring (with `--shots`) for
diagnosis, e.g. scanning for black dots; spike lines name the sim tick and
autoplayer time. `--share-runs ultra:1440,...` limits the sharing runs.
Godot's output is drained on its own thread so the model hooks (which wait
for the model's current answer) never block Godot on a full stdout pipe:
that had shown up as 1-2 s "frames" at the start of share phases.

## 6. Structure and water rendering rules

- **Every catalog id has its own builder** in `BuildingKit` (`BuildingKit.BUILDERS`,
  guarded by `test_view_kits.gd`, `test_view_bridges.gd` and `test_view_eras.gd`;
  the later eras are in §8). An id without one renders as a neutral
  placeholder (a grey stone plinth with a marker post, no windows, chimneys,
  smoke or lights) and logs one warning per id; it never falls back to a
  house.
- **Bridges** (the `bridge` building, catalog `on_water`, and road tiles over
  water) share one look, `BuildingKit.bridge()`: a stone arch bridge.
  - Per tile the crossing axis is the one whose both ends reach land or
    another bridge tile; ties keep the structure's `rotation` (0 east-west,
    1 north-south). Arches open along the river, piers stand across it.
  - Connected bridge tiles (4-neighbours) form one bridge with **one deck
    height**: the highest water surface under it plus 1.0 m, at least the
    bank height at its land ends. Neighbouring bridge tiles join without
    gaps or repeated end pieces; parapets run along the sides of the
    crossing (open water, or a bank beside the deck: retaining wall); an
    end piece (abutment into the bank, a ramp of 1.6 m down to the bank
    with wing walls and end posts) only where the crossing axis meets land.
    An end over open water (a bridge still growing tile by tile) stays open.
    Player-built shapes stay bridges: two rows side by side make one wider
    deck (no parapet between them), an L joins at the corner.
  - `ValleyBuildings.bridge_decks` (tile -> walking height) holds the deck
    for finished tiles and for the deck stage; villagers walk on it
    (`walk_height`, also over the ramps) and picking hits the deck.
  - Construction stages: 0 stakes in the water, a plank walkway and stone and
    timber piled on the bank; 1 piers and abutments rising with a timber work
    platform; 2 arches on timber centring and the bare deck slab; 3 finished
    (cobbled deck, parapets, end pieces).
  - Finished bridges merge into the building blocks like other buildings
    (they share the per-bridge shader state so the colour variation is even
    along a bridge); a tile is rebuilt when its neighbours or deck height
    change. No windows, chimney smoke or lights.
- **Water** is drawn only where the world has water: `water_surface` (> 0)
  or `ground == WATER`. The global `water_level` (the lowest surface, the
  river mouth) floods tiles below it only for worlds without a ground layer;
  land that lies below the river mouth stays land (it had rendered as a
  white sheet of shoreline foam). Foam stays a band along shores and rapids.

## 7. Villager era outfits

Villagers dress for their town's era (plans/PROGRESSION_PLAN.md: medieval
stages 1-5, early modern 6, industrial 7, electric 8, modern 9-10) on the
existing bodies, kit and licensed alike: no new models, no per-person meshes
or materials.

- **Era** comes from one helper, `VillagerEra.era_for_stage(stage index)`
  (0-4 medieval, 5 early modern, 6 industrial, 7 electric, 8-9 modern), fed by
  `Town.tier`; people outside a town follow the most advanced town. Elders keep
  the clothes of the era before with `VillagerEra.ELDER_LAG` (55 %),
  deterministic by seed. `VillagerEra.force_era` overrides it for tools.
- **Wardrobe** (`VillagerEra.dress`, called by `VillagerLook.make(..., era)`):
  per era, sex, age and job class (workers, smart jobs such as merchants and
  teachers, care, clergy, bakers, none), seeded by the appearance seed: palette
  slots, hat, apron, rolled sleeves, a garment **cut** and **style flags**.
  Faces, skin, hair and beards stay those of the register portrait. Medieval
  looks are unchanged.
- **Cuts** (`VillagerCuts`, cached per body mesh and cut by
  `KitCharacterLibrary.body_meshes`): the body mesh's skirt pieces (tunic hem,
  dress skirt, robe tail: connected pieces hanging around the hips below the
  belt) and aprons get a new hem height (t-shirt `short`, `jacket`,
  knee-length `coat`, `midi`/`knee` skirt, `pants` = a short top over the
  legs) and narrow towards the waist; blend shapes move along. Each vertex
  also carries its rest position in `CUSTOM0` (relative to the belt, in body
  heights). The first use of a body mesh costs ~7-12 ms (analysis), each
  further cut ~2-3 ms; medieval looks use the kit meshes as they are.
- **Style flags** (shader instance uniform `style`, one of the shared villager
  material's 15 instance uniforms) draw what the geometry doesn't have, per
  pixel from the rest position: hem in the top/accent/bottom colour, jacket
  (sleeves and torso in the accent colour, the shirt in a lapel V), tie,
  breeches/shorts (legs below the knee in the shin colour), stockings under
  short skirts, stripes and checks (anti-aliased, fading with distance).
- **Accessories** (`VillagerAccessories`): era hats (tricorn, bonnet, top hat,
  bowler, fedora, flat cap, cloche, hard hat, beanie) built in code on the
  reference head and bound to `HeadAcc` like the kit's hats, two LODs; bags
  (satchel, handbag, backpack) built per body variant from its measured torso,
  bound to hips and chest, hidden at the far LOD. All in the kit's zone format
  (colours from hat, hat2 and belt).
- **Changing eras:** the look key includes the era, so a town that advances
  rebuilds its people within `ValleyPeople.MAX_NEW_PER_FRAME` per frame (the
  change ripples through town).
- **Portraits:** `UiIcons.portrait` takes `assets/portraits/<era>/` when the
  file exists (electric falls back to industrial, then modern; modern to
  electric), else the medieval set.
- **Cost** (RX 9070 XT, High, 1920x1080, `people_shots.gd bench=15
  crowd=400`, licensed bodies): medieval 18.0 ms average / 26.0 ms p99,
  modern 18.3 ms / 24.9 ms (within run-to-run noise), +13 MB VRAM. Deriving
  all era meshes for a 150-person modern town: ~0.3 s on licensed bodies,
  ~0.15 s on the kit, once; during an era change at most one first-time
  derivation runs per frame (`CharacterLibrary.is_cheap`).
- Review and benchmark: `people_shots.gd -- era=<era> [hour=21.5] [lib=kit]`
  (see the script header; `docs/screenshots/view/people_era_*.jpg`); tests:
  `test_view_outfits.gd`.

## 8. Buildings of the later eras (stages 4-10)

Every regular building is procedural (`BuildingKit` and its era kits); only
the ten stage landmarks get Pixal3D models (plan §5). The valley must read as
one town growing through time: the same warm palette, chunky readable shapes
and slight stylisation as the half-timbered village, then brick, stucco,
dressed stone, cast iron, concrete, steel and glass.

**Files.** `building_kit.gd` (contract, medieval buildings, dispatch),
`kit_homes.gd` (home levels 1-8 on any lot), `kit_works.gd` (camp,
production chains, industry), `kit_civic.gd` (services, civic, modern),
`kit_lines.gd` (network tiles), `kit_landmarks.gd` (landmark stand-ins),
`kit_parts.gd` (shared parts: facade walls, flat roofs, cornices, shop
fronts, doors, chimneys and stacks, balconies, street lamps and trees,
construction sites with scaffolding, skeletons and tower cranes),
`landmark_models.gd` (GLB landmarks). Review galleries:
`tools/screenshot_kit.gd` (see its header), shots in
`docs/screenshots/eras/`.

**Contract** (as §6 for every builder): front +Z; stages 0 stakes, 1
foundation and materials, 2 frame / scaffolding / skeleton (tall buildings
with a tower crane and a red light), 3 finished; window and door light
anchors (`lights`), lamps, furnaces and warning lights (`glows`), smoke
anchors for chimneys and stacks (every factory, steel mill, power plant,
brickworks, glassworks, smithy and cement works smokes visibly), spinners
(winding wheels); variants by seed (palettes, roof and crown styles,
shops, balconies) so streets are not copy-pasted.

**Materials.** One shared `ShaderMaterial` per surface key
(`ViewMaterials.building_materials()`), never per instance: the medieval
keys plus `brick`, `ashlar` (dressed stone), `iron` (cast iron), `concrete`,
`steel`, `asphalt`, `slate`, `copper`, `paving`, `ballast`, `rock` and `lamp`
(signs and warning lights that glow after dusk). With an ASSETS texture
(`brick`, `dressed_stone`, `slate_roof`, `copper_patina`, `cast_iron`,
`concrete`, `steel_panel`, `asphalt`, `sidewalk_paving`, `rail_ballast`) the
texture is used with its mean colour as tint reference (`KIND_REF`);
without, the shader draws an anti-aliased procedural version.

**Facade windows in the shader.** Facade materials (`ViewMaterials.FACADES`:
`f_brick`, `f_plaster`, `f_ashlar`, `f_concrete`, `f_office`, `f_glass`,
`f_factory`) draw windows on a grid of bays (UV2.y = bay width, set by
`MeshBuilder.facade()`) and storeys (`floor_h`): punched sash windows,
ribbon windows, curtain walls with spandrels and mullions, or many-paned
factory sashes; curtains, reveals, reflections, and at night a share of the
windows lit (warm in homes, cool in offices; gated by the building's `lit`
state). Far away the grid fades into its average colour and glow instead of
shimmering. So a high-rise is a few quads with hundreds of windows; the
ground floor (doors, shop fronts, lobbies) is modelled.

**Near-only detail (LOD).** Each kit result has a second mesh, `detail`
(sills, lintels, balconies, railings, awnings, rooftop clutter, cornice
brackets): drawn up to `ValleyBuildings.DETAIL_RANGE` (120 m) and merged
into detail blocks of its own (per 64 m block, placed at the block centre so
the visibility range is measured from there). Shells stay in the normal
blocks at any distance.

**Homes (plan §4).** One builder for every level on any lot
(`KitHomes.home(size, stage, level, lots)`): levels 1-3 half-timbered
(cottage, house, townhouse), 4 rowhouse (stucco or brick terrace, raised
ground floor, sash windows, slate mansard with dormers, party-wall
chimneys), 5 tenement (brick, shops or doors, iron balconies, cornice,
chimneys), 6 apartment (modernist stucco or concrete, balcony bands, stair
strip, flat roof, water tank), 7 high-rise (concrete with balcony bands or
ribbon windows with fins, lobby on pilotis, machine room), 8 skyscraper
(stone podium, double-height lobby, curtain-wall shaft with corner fins,
setback, crown with spire, lit glass crown or mast, warning light). The lot
never changes. **Height follows the lot area** (`KitHomes.upper_floors`,
storeys above the ground floor; "lots" = footprint tiles / 6, a 2x3 lot):

| Level | 1 lot | 2 lots | 4 lots | more |
|---|---|---|---|---|
| 4 rowhouse | 2 | 2 | 3 | 3 |
| 5 tenement | 3 | 4 | 4 | 4 |
| 6 apartment | 4 | 5 | 6 | up to 7 at 8 lots |
| 7 high-rise | 6 | 10 | 13 | up to 16 at 8 lots |
| 8 skyscraper | 8 | 15 | 24 | up to 32 at 8 lots |

In between it interpolates linearly; a 2x2 lot gets ~10 % less. So a single
lot tops out as a slim mid-rise (level 8: ~10 storeys with its crown, still
glass and crowned), real towers need joined lots. Tenant capacity (stream
5) can follow the same storey counts. The skyscraper crown (spire or mast)
scales with the shaft. The level is
`max(catalog home level of the id, Structure.level)`; the footprint is the
structure's own (`ValleyBuildings.kit_size`). **Joined lots**: the SIM's
`Structure.lots` (world tiles) become local rectangles
(`ValleyBuildings.lots_of`); along the front each original lot keeps its
own door, colour and party wall (levels 1-3: a row of narrow gabled houses;
4-6: a terrace or block with per-lot entrances); deeper joins build one
block over the whole footprint.

**Network tiles.** `road_avenue` links to neighbouring avenues and roads
(`ViewCatalog.LINKED`): a straight, a quarter curve, ends and junctions
(`KitLines.paths_for`). The link mask is part of the structure's signature,
so a tile redraws when a neighbour is added. Avenues are also painted into
the terrain like paved roads. (Rail, power line and monorail tiles were
retired in 0.3.1: see simulation.md §16e.)

**Underground transit.** The rail station's back row holds the platform
track; its last tile is a covered tunnel mouth (stone portal, dark arch
facing the platform, a roof over the ramp) that hides cars sinking into the
ground. The metro station is a 2x2 plaza with an open stairwell going down,
a glass-and-steel kiosk with a lit "M" sign and railings; the substation a
fenced transformer yard (two transformers, insulators, a small brick
switch house) with a yellow warning sign.

**Landmarks.** A GLB at `assets/models/landmarks/<id>/<id>.glb` (optional
`<id>_lod.glb`) is loaded (imported or raw), all meshes merged in the kit's
frame: base at y = 0, centred, uniformly scaled to fill the footprint
(`LandmarkModels.FILL`), turned a quarter when its long side does not match
the footprint's, with automatic LODs; the `_lod` model takes over beyond
`ValleyBuildings.landmark_lod_at(height)` (220 m, or 2.5 m per metre of
height for tall ones; the far model has no end, so the Sky Spire stays on
the skyline across the valley).

*Landmark heights.* Each landmark must dominate the skyline of its stage,
so the view (not the sim) gives it a finished height in
`ViewCatalog.LANDMARK_SHAPE`: founders_totem 10 m, stone_circle 4, bell_tower
24, clock_tower 28, cathedral 22, observatory 20, crystal_palace 22,
radio_tower 75, grand_opera 28, sky_spire 170 (it tops the 32-storey joined
level-8 skyscraper with its mast, ~125 m). The model keeps its footprint fit
in x/z and reaches the height by a plain vertical stretch while that stays
within `LandmarkModels.MAX_STRETCH` (1.6). The cathedral is 22 m (1.3x its
model), not 48 m: at 2.9x its buttresses became long spikes and the
building looked stretched and hovering (owner, 0.3.0 playtest); its big
footprint carries it instead. Beyond that a stretched model reads
as wrong, so the shape names a `band`: a slice of the model's own height
that reads well repeated (the clock tower's timber storey, the observatory's
first floor and wing, the palace's glass tiers, a lattice section of the
mast, the spire's terraces). The triangles are cut at both ends of the
band, the band is stacked until the height fits with a mild stretch
(`BAND_STRETCH` ~1.3, per shape `stretch`), and the part above sits on the
last copy. With `taper` the copies narrow along one line from the band's
bottom width to its top width, so the mast and the spire keep one clean
silhouette; no copy grows past the fitted footprint. Bands were picked by
eye from `screenshot_kit raw=1` shots: a band with open floors or a roof
in it stacks into a ladder. The Grand Opera's low shell hall cannot be
stacked, so it stands on a `podium`: `KitLandmarks.podium` draws a 16 m
glass foyer block (rising storey by storey with the site) and the shells,
stretched 2.4x, crown it. Stacking costs one to two seconds per model, so
`LandmarkModels.warm()` runs it on a worker thread as soon as the site is
staked out (loading and the final ArrayMesh stay on the main thread: they
talk to the RenderingServer, and waiting on a task that does would
deadlock). Finished models have no lit windows, so two warm floodlights
(`SpotLight3D`, no shadows, `ValleyBuildings.set_night`) wash each one from
the street front at night. `tools/screenshot_kit.gd -- raw=1` shows the
models as fitted, and ids like `skyscraper@8:8x6` put era homes beside a
landmark for review.

*Grounds and the two marvels.* A landmark must not vanish between its
neighbours, so the Crystal Palace (16x14 tiles) and the Sky Spire (12x12)
keep grounds inside their footprint (`LANDMARK_SHAPE` "grounds": ring, or
side / back / front metres, and a style). The building, or a GLB model,
fills only `ViewCatalog.landmark_area()`; `KitGrounds` lays the grounds when
the landmark is finished (a raw site with materials before). The "palace"
style: lawn, gravel walks, clipped hedges with a gate on the axis, flower
beds (near-only detail), trees at the edge, lanterns, two round fountains
and a reflecting pool on the front axis between cypress rows (the `mirror`
material: dark, nearly smooth water; a `ReflectionProbe` over the pool,
captured once and again when the light changes, mirrors the palace and the
sky). The "moat" style paves the ring round a model that fills its lot: a
water channel (the `mirror` water between marble coping) along the lot
edge, open on the four axes, with jets, a light strip and modern lamps on
the corners. "plaza" (a round paved plaza with a ring channel) and
"formal" (a hedged lawn) serve smaller landmarks. The other landmarks keep
their footprints: a ring inside them would only shrink the building.

`"model"` picks the design: `"glb"` (the Pixal3D model; `"natural"` keeps
its own proportions), `"procedural"` (the `KitMarvels` design even when a
GLB exists) or `"hybrid"`. The **Crystal Palace** is the GLB at natural
proportions (about 20 m on its 21x21 m area: the lot cannot hold a 30 m
model of these proportions and its pool), with `"crystal"`: the loader
swaps its materials for `landmark_crystal.gdshader`, which keeps the
texture and turns its glassy (aqua / jade) parts to crystal: smooth and
reflective, an aqua/rose thin-film rim, sparkles in the sun near the camera,
a soft inner glow that brightens at night; marble and gold keep their
texture. Floodlights wash it at night. The **Sky Spire** is the hybrid: the
GLB terrace mountain fills the lot (about 20 m wide, natural proportions),
cut where its needle gets thin (`"cut"`: the lowest height above which
every cross-section is at most that share of the model's width, found per
model in `LandmarkModels._needle_cut`); `KitMarvels.spire_needle` continues
from that summit to 170 m: a faceted jade-crystal flare sunk into the
summit, a shaft of 14 octagonal crystal segments on a concave taper (white
bands, fins with light lines on four corners, lit sky gardens every fourth
setback), then the crown of light: a crystal lantern, a glowing spike,
three halo rings of light on spokes, a needle with light rings, the beacon
and at night a beam of light 300 m into the sky (`beam`: additive, night
only, fading along its length). While it is built the needle rises with the
site inside scaffolding and a crane; the mountain rises with the reveal
shader. The procedural designs stay for comparison: the palace as a
crystal Taj Mahal on a marble terrace with arcade and grand stairs, gold
cornices, pishtaq portals, chhatris, a faceted crystal dome with gold ribs,
side pavilions and faceted minarets; the spire on six octagonal terraces
up to 45 m with waterfalls (`falls`), a crystal atrium and four flaring
wings under the same shaft and crown. `crystal` glass in the building
shader is prismatic: tilted facets, a thin-film tint, sun sparkles, a glow
from inside at night.

While a landmark is built, a reveal variant
(`landmark_reveal.gdshader`, shared per source material) discards everything
above the per-instance `reveal_y` (model height x
`KitLandmarks.reveal_share(progress)`, updated every second) inside
procedural scaffolding that steps up every 10 % of progress. Landmark nodes
stay out of the merged blocks. Without a model, `KitLandmarks` draws a
procedural stand-in per id, stretched to the same height
(`MeshBuilder.stretch_y`), that rises bottom-up inside scaffolding
(`MeshBuilder.clip_above`).

**Budgets** (`test_view_eras.gd`, `test_view_perf.gd`): finished main meshes
under 8k triangles (12k for the stadium, university and big landmarks);
level 6-8 shells under 3k. Dense district (288 level 6-8 homes on 2x3 lots,
headless): 12 draw instances, ~280 shell triangles per home, ~80k detail
triangles within 120 m. GPU numbers: `godot -s
res://tools/screenshot_kit.gd -- district=300 bench=20` (GPU lock).

## 9. Vehicles and street traffic (view only)

Streets show the era: carts in a medieval village, carriages in an early
modern city, drays and steam trains in an industrial one, trams, bicycles
and the first cars in an electric city, buses and car traffic in a modern
one. All of it lives in `src/view/vehicles/` and is **view only**: derived
from contract fields (road ground, structures, towns, people, caravans),
deterministic from the world seed, never written back and never synced.

- **Era of a town** (`VehicleEra.of_town`): the stage index in `Town.tier`
  mapped by the progression's `SimCatalog.ERAS` (the same table as
  `VillagerEra.era_for_stage`): stages 0-4 medieval, 5 early modern,
  6 industrial, 7 electric, 8-9 modern.
- **VehicleKit**: code-built meshes in the spirit of `BuildingKit`, one
  surface per mesh and one shared material (`vehicle.gdshader`). The surface
  kind sits in UV2.x (paint, trim, wood, metal, iron, glass, lit window,
  front/rear lamp, lantern, cloth, tinted cloth, rubber, hide, skin, legs);
  per instance (MultiMesh custom data) the paint colour, a clothes/canvas
  tint, the light bits (lamps on, braking) and the leg phase, so one mesh
  serves every colour of a kind. Horse, ox, walker and cyclist legs swing in
  the vertex shader. Kinds: hand cart, ox cart, horse cart, covered wagon,
  carriage, coach, dray, bicycle, early car, early lorry, car (sedan,
  hatchback, SUV), van, bus, lorry, steam locomotive, tender, rail coach,
  goods wagon (open, van), multiple-unit cab and car, tram, low-floor tram,
  monorail cab and car. Two LODs: full detail with shadows up to 70 m, a
  simplified mesh without shadows up to 280 m (200 m on Low), nothing
  beyond. Scale: a little under real size so they fit 2 m road tiles.
- **Road graph** (`RoadGraph`): road ground (every `World.Ground.ROAD_*`,
  so a later avenue counts), finished road and bridge structures (roads
  over water are bridges); four-neighbour links, a diagonal link only where
  neither corner is road (old trails). Kerbs: road tiles next to a building
  on a street (not in a plaza). Each road tile belongs to the nearest town
  within 1.3x its radius.
- **Ambient traffic** (`TrafficSim`): per town `round(population x
  per-capita[era] x quality)`, at most one vehicle per 9/7/6/5/3.5 road
  tiles (medieval .. modern) and a town cap of 8/14/24/48/110; the global
  cap per preset is Low 60, Medium 110, High 180, Ultra 260 (towns scale
  down alike). The kind comes from the era's mix by seed and slot. Fixed
  steps of 1/30 s, half of the vehicles per step (each moves at 15 Hz);
  drawing extrapolates between steps. Vehicles drive on the right (lane
  offset from their width), cross each tile on a curve from edge to edge,
  prefer going straight and staying in their town, avoid plazas, U-turn
  only at dead ends, slow in turns, keep 0.7 m to the vehicle ahead in
  their lane, enter a junction tile one at a time (first come; after 4 s of
  waiting they go anyway), crawl where villagers walk on the road, and now
  and then pull off a straight street onto open land beside a building
  (never onto a structure, water or another road) for 8-30 s. Cars give way
  to trams on the street. The same world seed and the same
  time give the same streets at any frame rate (`test_view_traffic.gd`).
- **Caravans** (`World.caravans`) are drawn as the source town's era
  vehicle: ox cart (camp), covered wagon (medieval, early modern), dray
  (industrial), early lorry (electric), lorry (modern), on the road path
  between the towns (`RoadGraph.path_between`, the same rule as
  `SimTrade.route`) at `(tick - depart) / (arrive - depart)` of its length;
  without a road path the sim's `SimTrade.caravan_pos` is used.
- **Tracks** (`TrackLine`): an ordered tile list becomes smooth curves
  (`build`), long rail cars get a moving average over 2.5 m (`smooth`; tram
  1 m, monorail 3 m); `TrackLine.chain(tiles)` splits an unordered set at
  ends and junctions and finds loops. Feeding API for the rail/tram sim:
  `ValleyTraffic.set_track_tiles(mode, tiles, stop_tiles, stage)` or
  `set_track_lines(mode, [{tiles, loop, stops, stage}])`, mode `rail`,
  `tram` or `monorail`. Without a feed the view builds one station line per
  finished `rail_station` (platform row plus 12 tiles underground past the
  tunnel mouth: cars beyond `dive_s` sink 0.5 m per metre, at most 6 m, and
  are not drawn once fully below; a two- or three-car consist) and runs a
  tram along the roads between a town's `tram_stop`s. One consist per open line
  (push-pull: it halts at stations and reverses at the end), one per 160 m
  on a loop (at most 4). Consists by era: steam locomotive, tender and
  coaches or goods wagons (industrial, electric), a multiple unit (modern);
  a tram (electric) or a low-floor tram (modern); monorail cars 5.5 m up.
  Rails set into the street are drawn for trams; rails and sleepers or the
  monorail beam only while `BuildingKit` has no builder for that structure.
- **Night**: lanterns on carts and coaches, lamps and lit windows from the
  electric era on (emission scaled by the valley's `night`), brake lights
  while slowing, and an additive light pool on the road ahead of lit
  vehicles (one MultiMesh, within 160 m).
- **Drawing**: one MultiMesh per kind, variant and LOD, filled from one
  buffer per frame (12 floats transform, 4 colour, 4 custom), frustum culled
  per vehicle. A busy modern district (180 vehicles, 4 trains, everything in
  view) costs about 3 ms CPU per frame headless and about 20 draw calls
  (`test_view_perf.gd` bounds it at 8 ms, which leaves room for a busy test machine, and 40 draws).
- **Sound hooks**: `ValleyTraffic.sound_cue(name, pos)` raises
  `cart_rumble`, `hooves`, `bicycle_bell`, `engine_old`, `engine`,
  `engine_bus` from a moving vehicle near the camera every few seconds and
  `<mode>_halt` / `<mode>_depart` for trains; the valley plays a cue only
  when `Audio.SFX` has that name (none yet: no licensed traffic audio).
- **Screenshots and benchmark**: `godot --path godot -s
  res://src/view/vehicles/traffic_shots.gd -- eras=0,5,6,7,9
  shots=street,wide,night,lineup,train` (GPU lock) renders every era with
  synthetic rail, tram and monorail lines; `bench=10` prints the traffic
  CPU time and GPU frame time with and without traffic.
