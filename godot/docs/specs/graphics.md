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
| `grass_distance`, `grass_near`, `grass_far_blades`, `foliage_density` | grass and flowers: full clumps and full flowers up to `grass_near`, then a third of the clumps with `grass_far_blades` wider blades and light far flowers, beyond ~60 % of `grass_distance` (where the shader already fades them) a sixth, larger |
| `tree_near`, `tree_shadow_proxy` | leaf-card trees up to `tree_near`, blob trees beyond; near trees cast their shadow from a proxy with a third of the cards (larger), horizon trees beyond the first 60 m outside the valley are three blobs and a trunk without shadows |
| `sky_radiance` | sky reflection/ambient cubemap size |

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
  -> Low; discrete -> High; anything else -> Medium); a mid-range card
  driving more than 2560x1440 gets Low. Godot exposes no total VRAM, so VRAM
  enters only through the card names in the table.
- **Settings > Graphics** shows "Recommended for your <GPU>: <preset>" with
  **Use recommended** (`Settings.recommendation()`).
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
  skipped by the engine.

Per-preset GPU time targets, measured on the reference card (RX 9070 XT) in
the ~119-person benchmark town at 1x and used as a proxy for slower cards
(assumed: GTX 1060 / RX 580 about 1/7 of it, integrated Iris Xe / 680M /
Steam Deck about 1/12 to 1/20):

| Preset | Resolution | GPU time here | Aim on the target hardware |
|---|---|---|---|
| Low | 1080p | <= ~1.5 ms | integrated GPUs 30-60 fps |
| Medium | 1080p | <= ~2.3 ms | GTX 1060 class 60 fps |
| High | 1440p | <= ~8 ms | mid/high-end 60 fps |
| High | 4K | <= ~15 ms | 60 fps on the reference card |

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
   (FSR 1 upscaling below 1.0) down to 0.67; then step costly effects down
   one level at a time, cheapest-looking first: (1) indirect light (SSIL)
   off, (2) shadow distance x0.6 and the soft-shadow filter one step lower,
   (3) volumetric fog off, (4) SDFGI off; only then the scale goes down to
   0.5. Never touched: models, foliage, textures, lights (the core look).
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
- Villagers: at most `ValleyPeople.MAX_NEW_PER_FRAME` new characters per frame
  (the first frame of a world builds everyone); animation LOD by distance,
  off-screen characters do not animate.

## 5. Measuring

`python godot/tools/screenshot_bench.py` (GPU lock, temporary profile, AI off)
renders a cached grown town (~119 people) at the given resolution and speeds
and prints per phase: fps (capped at 60), frame time p99/max and frames over
50 ms, GPU and CPU render time, main-thread time, the view's script time per
layer, draw calls, the Godot process's GPU utilisation from the Windows
counters, and the cause of every frame over 33 ms. `--screens` renders fixed
day, golden-hour and night shots of the same town for visual review.
