# Audio credits

Every file under `godot/assets/audio/` is **original work made for GENESIS**: synthesised from
scratch by the generators in `godot/tools/audio/` (no recorded samples, no third-party
loops, no downloaded or AI-generated music). The melodies and chord charts in
`gen_music.py` were written for this game.

| Folder | Files | Made by | Source | License |
|---|---|---|---|---|
| `music/` | `menu`, `morning`, `day`, `evening`, `night`, `sting_*` | GENESIS project | `tools/audio/gen_music.py` | same as the project |
| `ambience/` | `day`, `night`, `river`, `village`, `rain`, `wind` | GENESIS project | `tools/audio/gen_ambience.py` | same as the project |
| `sfx/` | all | GENESIS project | `tools/audio/gen_sfx.py` | same as the project |

Third-party assets: **none.** If one is ever added, give it a row here with title, author,
source URL, license (CC0 or CC BY only) and the changes made, and an attribution line for the
in-game credits.

Tools used (not distributed): Python, numpy, scipy, soundfile (libsndfile), ffmpeg (libvorbis encoder).
