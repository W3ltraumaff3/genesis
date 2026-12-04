# Valley view screenshots (stream VIEW)

Rendered by `tools/screenshot.gd` on the real renderer (Godot 4.7.2, Forward+,
AMD Radeon RX 9070 XT), preset **High**, 1920x1080, ASSETS textures present.
Art target: `references/02-settlement-art-direction.png`.

| File | What |
|---|---|
| `valley_wide.jpg` | Demo valley, mid-afternoon overview: village, river with stone bridge, pond, forests, fields |
| `valley_golden.jpg` | Golden hour, side-lit village with chimney smoke |
| `valley_hero.jpg` | Low "hero" angle along the river at sunset |
| `valley_night.jpg` | Moonlit night: lit windows, lantern pools, fireflies |
| `valley_night_top.jpg` | Night at the default gameplay zoom: every building, road and villager stays readable |
| `valley_dusk.jpg` | Late dusk (20:48) |
| `valley_street.jpg` | Close-up of the plaza: market stalls, fountain, shrine, villagers |
| `valley_market.jpg` | Close-up of the market stalls |
| `valley_rain.jpg` / `valley_rain_street.jpg` | Rain: streaks, wet ground, grey sky, denser air |
| `valley_miracles.jpg` | Divine effects on the plaza (heal pillar, blessing, hasten, inspire, provide) and the god's hand |
| `valley_smite.jpg` | Night: smite lightning and shockwave, a local rain miracle, lit windows |
| `valley_faces.jpg` | Villagers up close: faces, hair, hats, carried goods |
| `sim_world_top.jpg` | A real SIM world (`big_valley`, seed 3) after 8 autoplayed days |
| `sim_world_street.jpg` | The same SIM town up close |

Reproduce (take the GPU lock first, see `docs/specs/README.md` §5):

```text
godot --path godot -s res://tools/screenshot.gd -- shots=wide,golden,night,street,hero,market,rain,rain_street,miracles,smite,faces size=1920x1080 frames=130 format=jpg out=res://docs/screenshots/view prefix=valley_
godot --path godot -s res://tools/screenshot.gd -- world=sim town=big_valley days=8 seed=3 shots=top,street size=1920x1080 frames=130 format=jpg out=res://docs/screenshots/view prefix=sim_world_
```

## Measured performance

`tools/screenshot.gd -- bench=20 preset=<p> size=2560x1440` (gameplay camera
orbiting the demo village, vsync off, no frame cap), RX 9070 XT:

| Preset | Avg fps | 1% low | VRAM |
|---|---|---|---|
| Low | 140 | 119 | 0.43 GB |
| Medium | 144 | 143 | 1.00 GB |
| High | 95 | 82 | 1.71 GB |
| High, rain | 94 | 81 | 1.71 GB |
| Ultra | 55 | 51 | 1.71 GB |

VRAM includes the ASSETS textures and Pixal3D props. Low and Medium are CPU-bound around 140 fps. Measured without the Ollama
model loaded; the plan budget (Medium >= 60 fps at 1440p with the 9B model
loaded, rendering VRAM <= 3 GB) has ample headroom.

## Villagers (stream CHARS)

Rendered by `src/view/characters/people_shots.gd` (demo valley plus added
villagers; 1920x1080, preset High, with the licensed stylized bodies converted
by `tools/blender/build_licensed_villagers.py`; without them the committed
Blender kit villagers are drawn instead).

| File | What |
|---|---|
| `people_lineup.jpg` | Every body type, job and age: farmer, baker, smith, healer, priest, miner, elders, teens, children, a toddler |
| `people_market.jpg` | Market crowd: talking, eating, carrying sacks and logs, children playing |
| `people_farmers.jpg` | Farmers hoeing the fields |
| `people_family.jpg` | A family: mother holding the baby, father, children, grandparents |
| `people_wide.jpg` | The village with 150 villagers |

```text
godot --path godot -s res://src/view/characters/people_shots.gd -- shots=lineup,market,farmers,family,wide out=res://docs/screenshots/view
godot --path godot -s res://src/view/characters/people_shots.gd -- bench=20 crowd=150 preset=medium size=2560x1440 dist=40
```

150 villagers (clothing geometry, strand-card hair), RX 9070 XT, 2560x1440
(camera orbiting the plaza; vsync off):

| Preset, camera distance | Avg fps | 1% low | VRAM |
|---|---|---|---|
| Medium, 40 m | 80 | 77 | 0.7 GB |
| Medium, 25 m (94 villagers at LOD0) | 106 | 75 | 0.7 GB |
| Medium, 70 m | 124 | 94 | 0.7 GB |

## Street traffic (graphics.md §8)

Rendered by `src/view/vehicles/traffic_shots.gd` (High, 1600x900, scaled to
1280x720) on the demo valley drawn as each era, with synthetic rail, tram and
monorail lines fed through `ValleyTraffic.set_track_lines`.

| File | What |
|---|---|
| `traffic_medieval_lineup.jpg` | Hand cart, ox cart, horse cart, covered wagon |
| `traffic_early_modern_lineup.jpg` | Carriage, coach, covered wagon, horse cart |
| `traffic_industrial_lineup.jpg` | Dray, steam locomotive, tender, rail coach, goods wagon |
| `traffic_electric_lineup.jpg` | Bicycle, early car, early lorry, tram |
| `traffic_modern_lineup.jpg` | Car, van, bus, lorry, low-floor tram, multiple unit, monorail |
| `traffic_modern_plaza.jpg` | A modern town's streets by day (stage 9) |
| `traffic_modern_night.jpg` / `traffic_modern_night_wide.jpg` | Headlights, lit bus and tram windows, the monorail at night |
| `traffic_industrial_train.jpg` | A steam train on a fed rail line |
