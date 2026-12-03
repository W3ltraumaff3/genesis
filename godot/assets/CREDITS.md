# Asset credits

**Important: the license of the Flux 3 Klein model (black-forest-labs/flux-3-image-klein) must be checked for commercial use before any public or paid release.**

All images below were generated locally with Flux 3 Klein (text-to-image, 16 steps, seed in the caption folder manifest) by the ASSETS stream, 2026-12-03. Captions are in `captions/<category>/`.

| Asset | Generator | Caption | Post-processing |
|---|---|---|---|
| `textures/<name>/{albedo,normal,roughness}.png` (16 materials) | Flux 3 Klein, local, 2026-12-03, seed 1 | `captions/textures/tex_<name>_s1.txt` | low-frequency lighting removal, half-offset seam blending (`godot/tools/assets/make_tileable.py`), normal map via Sobel-style gradient of luminance, roughness derived from luminance. 2x2 tiling previews in `_previews/` |
