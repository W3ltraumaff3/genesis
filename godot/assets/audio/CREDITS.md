# Audio credits

## In this repository: original work

Every file committed under `godot/assets/audio/` is **original work made for GENESIS**:
synthesised from scratch by the generators in `godot/tools/audio/` (no recorded samples, no
third-party loops, no downloaded or AI-generated music). The melodies and chord charts in
`gen_music.py` were written for this game.

| Folder | Files | Made by | Source | License |
|---|---|---|---|---|
| `music/` | `menu`, `morning`, `day`, `evening`, `night`, `sting_*` | GENESIS project | `tools/audio/gen_music.py` | same as the project |
| `ambience/` | `day`, `night`, `river`, `village`, `rain`, `wind` | GENESIS project | `tools/audio/gen_ambience.py` | same as the project |
| `sfx/` | all | GENESIS project | `tools/audio/gen_sfx.py` | same as the project |

## Licensed music: not in this repository

| Folder | Files | Title / author | Source | License |
|---|---|---|---|---|
| `licensed/footsteps/` (git-ignored) | `<material>_<walk/run>_<nn>` for grass, dirt, gravel, wood, mud, undergrowth, shallow water, concrete, sand | "Footsteps Sound FX – Essential Collection Bundle", TomWinandySFX (tomwinandy.com) | purchased by the project owner | commercial sound pack; its readme states no redistribution terms, so it is treated as licensed for use inside the game only and **never redistributed as files** |
| `licensed/medieval/` (git-ignored) | `dublin`, `howdy`, `iris`, `july`, `justice`, `kingdom`, `lilly`, `newport` (`_loop` and `_full`) | "Medieval Music" pack, INeedMusic.co | purchased by the project owner | INeedMusic.co license: use in this game (commercial use allowed), no attribution required, non-transferable, **no distribution as individual or standalone tracks** |

The licensed tracks are used under the INeedMusic.co license and the footsteps under
TomWinandySFX's terms; neither is **part of the repository**: they are never committed or
uploaded, only imported locally with `tools/audio/import_licensed_music.py` and
`tools/audio/import_licensed_sfx.py` (see `licensed/README.md`) and packed into release builds
made on the owner's machine. Builds without them play the original score and the synthesised
steps above. Changes made: music converted from 48 kHz / 24-bit WAV to OGG Vorbis and
loudness-matched (one gain per file, loop points unchanged); footsteps converted to mono OGG,
leading silence trimmed, loudness-matched per material and gait.

Other third-party audio: **none.** If one is ever added, give it a row here with title,
author, source URL, license (CC0 or CC BY only) and the changes made, and an attribution line
for the in-game credits.

Tools used (not distributed): Python, numpy, scipy, soundfile (libsndfile), ffmpeg (libvorbis encoder).
