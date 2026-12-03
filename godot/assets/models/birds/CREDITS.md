# Bird kit credits

| Asset | Source | License |
|---|---|---|
| `birds.glb` (swallow, crow/rook, buzzard, mallard, house sparrow; near and far mesh each) | Original, generated procedurally by `godot/tools/blender/build_birds.py` (Blender 5.2 headless, 2026-12-03). No textures, no scanned or third-party data: shapes are lofted from hand-written measurements, plumage colours live in `godot/src/view/creatures/bird_species.gd`. | Same as the GENESIS code |

Rebuild: `blender -b --python godot/tools/blender/build_birds.py` from the repository root, then `--import` in Godot. The `.import` file keeps generated LODs and shadow meshes off (the vertex shader positions every bird).
