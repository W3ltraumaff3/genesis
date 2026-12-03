# Asset credits

**Important: the license of the Flux 3 Klein model (black-forest-labs/flux-3-image-klein) must be checked for commercial use before any public or paid release.**

All images below were generated locally with Flux 3 Klein (text-to-image, 16 steps, seed in the caption folder manifest) by the ASSETS stream, 2026-12-03. Captions are in `captions/<category>/`.

| Asset | Generator | Caption | Post-processing |
|---|---|---|---|
| `textures/<name>/{albedo,normal,roughness}.png` (16 materials) | Flux 3 Klein, local, 2026-12-03, seed 1 | `captions/textures/tex_<name>_s1.txt` | low-frequency lighting removal, half-offset seam blending (`godot/tools/assets/make_tileable.py`), normal map via Sobel-style gradient of luminance, roughness derived from luminance. 2x2 tiling previews in `_previews/` |
| `portraits/<group>_<n>.png` (36: 6 per group child_f, child_m, adult_f, adult_m, elder_f, elder_m) | Flux 3 Klein, local, 2026-12-03 | `captions/portraits/` | resized 1024 -> 512 (generated at 512) |
| `icons/<id>.png` (24 buildings + food, wood, stone, tools, coins, faith) | Flux 3 Klein, local, 2026-12-03 | `captions/icons/` | white background flood-fill removed to alpha, cropped to square, resized to 256 (`godot/tools/assets/postprocess_batch2.py`) |
| `art/menu.png`, `art/loading.png` (1792x768) | Flux 3 Klein, local, 2026-12-03 | `captions/art/` | none |
| `art/cards/<event>.png` (9 event cards, 1024x640) | Flux 3 Klein, local, 2026-12-03 | `captions/cards/` | none |
