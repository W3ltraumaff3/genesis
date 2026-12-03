# Licensed music (not in the repository)

GENESIS can use the **"Medieval Music" pack by INeedMusic.co** as its in-game music. The pack
is licensed to the project owner for use inside the game (commercial use allowed, no
attribution required), but the license is **non-transferable** and the tracks **must not be
distributed as individual or standalone tracks**. That is why this folder is git-ignored: only
this README and `.gitignore` are tracked. Never commit, upload or attach these files anywhere.

Without the pack the game plays its own original score (`assets/audio/music/`), so nothing
breaks; with it, `Audio` prefers the pack (Settings → Audio → Music style).

## Populate it (owner / licensed builders only)

1. Extract the purchased pack so that the WAVs sit in
   `<checkout parent>/licensed-audio/medieval/loop/*.wav` and `.../full/*.wav`
   (or pass `--src` to point elsewhere).
2. Run, from the repository root:

   ```text
   python godot/tools/audio/import_licensed_music.py
   ```

   This writes `medieval/<track>_loop.ogg` for all eight tracks and the full versions the game uses (48 kHz OGG Vorbis q4,
   loudness-matched to -18 LUFS, loop points untouched). Add `--analyze` for tempo, brightness
   and key per track.
3. Open the project once (or run `--headless --import`) so Godot imports the files.

## Footsteps (TomWinandySFX "Footsteps Sound FX – Essential Collection Bundle")

Bought by the owner; the readme gives no redistribution terms, so the same rules apply: never
commit or upload. Populate `footsteps/` with

```text
python godot/tools/audio/import_licensed_sfx.py --src "D:/Game Dev Assets/SFX/Footsteps - TomWinandySFX Essential Collection"
```

(450 mono OGG steps: walk and run for nine materials). Without them the synthesised steps play.

Exports made on a machine with the files include them automatically; CI builds don't have them
and ship the original score only.
