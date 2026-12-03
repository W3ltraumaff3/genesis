# GENESIS - credits and licenses

GENESIS is free software under the MIT license (`LICENSE.txt`).

## Made with

- **Godot Engine 4.7.2** - MIT license, (c) 2014-present Godot Engine contributors, (c) 2007-2014 Juan Linietsky, Ariel Manzur. Full text: `licenses/GODOT_LICENSE.txt`. Godot bundles third-party libraries (FreeType, HarfBuzz, ICU, ENet, mbedTLS, libogg/libvorbis, zstd and others); their notices are in `licenses/GODOT_THIRDPARTY_COPYRIGHT.txt`.

## Fonts

All fonts are under the **SIL Open Font License 1.1** (texts in `licenses/`):

- **Cinzel** - (c) 2020 The Cinzel Project Authors - the GENESIS wordmark (`licenses/OFL-Cinzel.txt`)
- **Alegreya** - (c) 2011 The Alegreya Project Authors (Huerta Tipografica) - headings and quotes (`licenses/OFL-Alegreya.txt`)
- **Alegreya Sans** - (c) 2013 The Alegreya Sans Project Authors (Huerta Tipografica) - interface text (`licenses/OFL-AlegreyaSans.txt`)

## Art

- **Textures, portraits, icons, menu and loading art, event cards** were generated locally for GENESIS with the **Flux 3 Klein** image model (black-forest-labs) and post-processed by project scripts. No third-party artwork, photos or stock images are included. Generated images fall under the license terms of the model that made them; GENESIS is a free, non-commercial project. Anyone who wants to use these images commercially must check the Flux 3 Klein model license first.
- **3D buildings, people, trees and terrain** are built procedurally by the game's own code; the **app icon** is original vector art (`icon.svg`).
- Per-asset records (prompt captions, seeds, post-processing) are kept in the source repository under `godot/assets/`.

## Sound and music

Every sound effect, ambience loop and music track is **original work made for GENESIS**, synthesised from scratch by the project's own generators (no recorded samples, no third-party loops, no AI-generated music). Same license as the project.

## Local AI (optional)

GENESIS can talk to a local model server you install yourself (for example Ollama with the Qwen 3.5 model). No model or model weights are bundled with the game, and nothing is sent to any cloud service.
