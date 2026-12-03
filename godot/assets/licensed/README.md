# Licensed assets (not in git)

Purchased packs may not be redistributed in this public repository. Their
converted game files live here, are ignored by git, and are optional at
runtime: without them the game uses the committed Blender villagers
(`assets/models/characters/`, built by `tools/blender/build_villagers.py`).

## Characters: `characters/`

Source: Superhive "Base Meshes Collection" (09 Stylized Human Body Base Mesh,
10 the same bodies with facial shape keys). Populate with Blender 5.x:

```text
blender -b --python godot/tools/blender/build_licensed_villagers.py -- --src "D:/Game Dev Assets/Superhive/Base Meshes Collection"
```

This writes `villager_<body>.glb` (bodies re-rigged onto the kit skeleton, with
clothing zones, three LODs and expression shape keys), `villager_rig.json` and
`villager_faces.png`. `CharacterLibrary.active()` prefers these bodies; the
animations, hair, hats and props still come from the committed kit.

A different rigged pack can instead be described by `characters/pack.json`
(see `src/view/characters/pack_character_library.gd`).

## Animals: `animals/`

Source: Superhive 08 Cartoon Animals (animated). Populate with
`tools/blender/build_licensed_animals.py` (same `--src`).

After adding files, run the Godot import once (`--headless --import`).
