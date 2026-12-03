# Asset credits

**Important: the license of the Flux 3 Klein model (black-forest-labs/flux-3-image-klein) must be checked for commercial use before any public or paid release.**

All images below were generated locally with Flux 3 Klein (text-to-image, 16 steps, seed in the caption folder manifest) by the ASSETS stream, 2026-12-03. Captions are in `captions/<category>/`.

| Asset | Generator | Caption | Post-processing |
|---|---|---|---|
| `textures/<name>/{albedo,normal,roughness}.png` (16 materials) | Flux 3 Klein, local, 2026-12-03, seed 1 | `captions/textures/tex_<name>_s1.txt` | low-frequency lighting removal, half-offset seam blending (`godot/tools/assets/make_tileable.py`), normal map via Sobel-style gradient of luminance, roughness derived from luminance. 2x2 tiling previews in `_previews/` |
| `textures/<name>/{albedo,normal,roughness}.png` (13 era materials: brick, dressed_stone, slate_roof, copper_patina, cast_iron, concrete, glass_curtain_wall, office_windows, apartment_facade, steel_panel, asphalt, sidewalk_paving, rail_ballast) | Flux 3 Klein, local, 2026-12-03, seed 1 (office_windows, slate_roof: seed 2; glass_curtain_wall: seed 3, re-rolled for straight grids) | `captions/textures/tex_<name>_s<seed>.txt` | same as the other materials (`make_tileable.py`); jobs from `godot/tools/assets/make_jobs_gpuassets.py`. 2x2 previews and `_previews/textures_era.jpg` |
| `portraits/<group>_<n>.png` (36: 6 per group child_f, child_m, adult_f, adult_m, elder_f, elder_m) | Flux 3 Klein, local, 2026-12-03 | `captions/portraits/` | resized 1024 -> 512 (generated at 512) |
| `icons/<id>.png` (24 buildings + food, wood, stone, tools, coins, faith) | Flux 3 Klein, local, 2026-12-03 | `captions/icons/` | white background flood-fill removed to alpha, cropped to square, resized to 256 (`godot/tools/assets/postprocess_batch2.py`) |
| `icons/<id>.png` (51 more: all new building ids of the progression plan §2 and the 10 landmarks) | Flux 3 Klein, local, 2026-12-03, seeds 21/22 (best of two; `sky_spire` seed 22) | `captions/icons/icon_<id>_s<seed>.txt` | same as the other icons (`godot/tools/assets/postprocess_gpuassets.py`: white background to alpha, cropped square, 256 px); `_previews/icons_buildings_era.jpg` |
| `art/menu.png`, `art/loading.png` (1792x768) | Flux 3 Klein, local, 2026-12-03 | `captions/art/` | none |
| `art/cards/<event>.png` (9 event cards, 1024x640) | Flux 3 Klein, local, 2026-12-03 | `captions/cards/` | none |
| `models/<prop>/<prop>.glb` (+ `source.jpg` Flux studio shot, `preview.jpg`, `caption.txt`) | Flux 3 Klein (studio image, 2026-12-03) then Pixal3D (image to textured GLB; first-pass shots of crate, bucket, hand cart, haystack, market stall failed mesh QA and were regenerated as simplified solid-shape shots, see `models/*/source.jpg`, local WSL, MIT; image encoder DINOv3 has its own license, check before release) | `models/<prop>/caption.txt` | Blender cleanup via the maintainer's local toolchain: levelled, scaled to real size, ~7-8k triangles, 2048 px BaseColor/Normal/ORM baked |
| `textures/foliage/{albedo(RGBA),normal,roughness}.png` (tileable leaf canopy with alpha) | Flux 3 Klein, local, 2026-12-03 | `captions/textures/tex_foliage_s1.txt` | seamless as for the other textures; alpha cut from the darkest ~10-18 % of luminance |
| `models/birds/birds.glb` (5 ambient bird species, 2 LODs) | Original, procedural (`godot/tools/blender/build_birds.py`, Blender 5.2, 2026-12-03) | - | none, see `models/birds/CREDITS.md` |

Prop GLB optimisation (2026-12-03, `godot/tools/assets/blender_optimize.py`, Blender 5.2 headless): welded seams, collapse-decimated to 3-6.5k triangles, BaseColor 1024 px and Normal/ORM 512 px, JPEG-compressed inside the GLB (< 1 MB each). `lantern_post`: patchy generated post replaced by a clean solid post. `market_stall`: striped canvas awning added procedurally in Blender. Godot imports embed the textures (`gltf/embedded_image_handling=3`); `.import` files are versioned.
