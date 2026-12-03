# Audio: mix, music, ambience, sound effects and hooks

**Status: implemented** (stream AUDIO). Owner files: `src/autoload/audio.gd` (autoload `Audio`),
`assets/audio/**`, `tools/audio/**`, `tests/godot/test_audio_*.gd`, this spec.

Goal: a warm, quiet, pastoral soundscape that makes the valley feel alive without ever
getting in the way. The player should hear life (birds, a brook, a carpenter, a bell) and
feel the day pass (morning flute, evening cello, night celesta and crickets). Big moments
(a birth, a wedding, a death, a tier-up) get a short musical cue that the music makes room for.

## 1. Principles

1. **Quiet by default, loud by exception.** Routine sounds (footsteps, tools, UI) are short and
   low. Event sounds (bells, horn, fanfare) are louder and tonal. The music is a bed, not a show.
2. **Everything belongs to one key family.** All music, stingers and tonal SFX live in D major and
   its neighbours (G major, B minor, D lydian), so a chime or a bell never clashes with the score.
3. **Silence is part of the music.** Tracks of the same mood are separated by 25-70 s of
   ambience only (like Banished or Stardew Valley); the menu loops with a short breath.
4. **The world is heard where it happens.** World sounds are 3D-positional; the listener sits
   between the camera and the point it looks at, so zooming out does not mute the village.
5. **Original content only.** Every file is rendered by the deterministic generators in
   `tools/audio/` (no samples, no downloaded music). See `assets/audio/CREDITS.md`.

## 2. Buses

Created at runtime by `Audio.ensure_buses()` if missing (there is no `default_bus_layout.tres`,
so tests and headless runs need nothing extra). All send to Master.

| Bus | Carries | Default slider | Default gain |
|---|---|---|---|
| Master | everything; `AudioEffectHardLimiter` at -0.5 dBFS | 1.0 | 0 dB |
| Music | the 2 music players and the stinger player | 0.75 | -5.0 dB |
| Ambience | the looping ambience layers | 0.8 | -3.9 dB |
| SFX | world sounds (2D and 3D pools, construction loops) | 0.9 | -1.8 dB |
| UI | interface sounds | 0.8 | -3.9 dB |

- **Sliders are 0..1** and map to `gain_dB = 40·log10(slider)` (amplitude = slider², so 0.5 is
  -12 dB, which feels like "half"). 0 mutes the bus.
- **Settings:** `Audio.apply_settings()` reads `volume_master`, `volume_music`,
  `volume_ambience`, `volume_sfx`, `volume_ui` from the `Settings` autoload when those
  properties exist, otherwise the defaults above. If `Settings` has a `changed` signal, Audio
  re-applies on it; otherwise the options screen calls `Audio.set_volume(key, value)` directly.

## 3. Loudness tiers

Files are mastered so the relative levels are right at equal bus gains. Measured with
`tools/audio/analyze.py` (BS.1770 integrated loudness, 4x oversampled true peak).

| Tier | Content | Target |
|---|---|---|
| Music | 5 tracks | -18 LUFS integrated, true peak ≤ -1 dBFS, gentle glue compression |
| Stingers | 5 cues | -17 LUFS (a little above the music they duck), true peak ≤ -1 dBFS |
| Ambience | 6 loops | -23 (rain) to -27 LUFS (village), limited at -3 dBFS, seamless |
| SFX: events | bells, horn, fanfare, cheer, miracles | peak -4 to -9 dBFS (≈ -18 to -22 LUFS) |
| SFX: work and feedback | tools, coins, harvest, doors, blueprint | peak -6 to -10 dBFS |
| SFX: footsteps | grass, path | peak -15 / -16 dBFS |
| UI | click, hover, open, close, confirm, error | peak -11 to -22 dBFS (hover is the quietest) |

All files: 44.1 kHz OGG Vorbis; music, stingers and ambience stereo, SFX mono (positional).
No DC, no clipped samples (checked by `analyze.py`, exit code 1 on failure).

## 4. Sound table (SFX)

`Audio.SFX` holds one row per name. `var` = rendered variants (`<name>_<n>.ogg`, a random one
that is never the same twice in a row); `cap` = voices of this name at once (a new start
restarts the oldest); `gap` = minimum ms between two starts (a start inside is dropped);
`pitch` = random ± fraction; `unit`/`range` = 3D unit size and max distance in metres.

| Name | Var | Cap | Gap ms | Pitch | 3D unit / range m | Sound |
|---|---|---|---|---|---|---|
| `ui_click` | 1 | 2 | 30 | 2 % | UI | wooden tick |
| `ui_hover` | 1 | 1 | 40 | 3 % | UI | tiny high tick |
| `ui_open` / `ui_close` | 1 | 1 | 60 | – | UI | rising / falling harp pair + air |
| `ui_confirm` | 1 | 1 | 80 | – | UI | celesta D-F#-A |
| `ui_error` | 1 | 1 | 120 | – | UI | soft falling marimba third |
| `notification` | 1 | 1 | 400 | – | UI | celesta A-E ping |
| `error_buzz` | 1 | 1 | 200 | – | UI | low double buzz (invalid placement) |
| `place_blueprint` | 1 | 2 | 50 | 4 % | 2D | stake thud + two tines |
| `cancel` | 1 | 2 | 60 | – | 2D | falling air + soft tock |
| `construction_loop` | 1 | loop | – | – | 8 / 90 | 8 s seamless hammering and sawing (via `start_loop`) |
| `construction_finish` | 1 | 2 | 300 | – | 25 / 250 | harp arpeggio + small bell |
| `hammer` | 3 | 4 | 40 | 6 % | 8 / 90 | hammer on wood with nail ping |
| `saw` | 2 | 3 | 200 | 5 % | 8 / 90 | two saw strokes |
| `demolish` | 1 | 2 | 200 | – | 15 / 160 | creak and falling planks |
| `axe_chop` | 3 | 4 | 60 | 6 % | 8 / 100 | thock and chips |
| `pickaxe` | 3 | 4 | 60 | 5 % | 8 / 100 | metal on stone, crumble |
| `hoe` | 3 | 4 | 60 | 6 % | 6 / 70 | soil thud and scrape |
| `footstep_grass` / `footstep_path` | 4 | 6 | 30 | 8 % | 3 / 35 | swish / gravel crunch |
| `door_open` / `door_close` | 1 | 2 | 150 | 5 % | 5 / 50 | latch + creak / thud + latch |
| `coins` | 2 | 2 | 120 | 3 % | 2D | a few coins |
| `harvest` | 2 | 3 | 120 | 3 % | 8 / 90 | rustle + reward tine |
| `tree_fall` | 1 | 2 | 400 | – | 20 / 220 | creak, swish, thud |
| `bell_chapel` | 1 | 1 | 1500 | – | 40 / 600 | one church bell strike (A) |
| `shrine_chime` | 1 | 2 | 400 | – | 15 / 160 | four tines over a soft "ooh" |
| `faith_gain` | 1 | 2 | 250 | 2 % | 2D | rising pentatonic sparkle |
| `miracle_bless` | 1 | 1 | 500 | – | 40 / 500 | choir "aah", harp gliss, sparkle |
| `miracle_heal` | 1 | 1 | 500 | – | 40 / 500 | warm pad, rising tines |
| `miracle_rain` | 1 | 1 | 800 | – | 60 / 700 | whoosh, soft rumble, first drops |
| `miracle_hasten` | 1 | 1 | 400 | – | 40 / 500 | upward whoosh, ticking, harp run |
| `settler_horn` | 1 | 1 | 3000 | – | 60 / 900 | natural horn call D-A-D |
| `birth` | 1 | 1 | 1500 | – | 20 / 250 | short celesta lullaby motif |
| `wedding_bells` | 1 | 1 | 3000 | – | 60 / 900 | three changes on four bells |
| `funeral_toll` | 1 | 1 | 3000 | – | 60 / 900 | two strikes of a low B bell |
| `feud_sting` | 1 | 1 | 2000 | – | 2D | cello minor second tremolo, thump |
| `festival_cheer` | 1 | 1 | 2000 | – | 40 / 500 | applause, "hey!" voices, a whistle |
| `tier_up` | 1 | 1 | 1000 | – | 2D | short horn fanfare (building upgrade) |

"2D" rows are non-positional by intent, but every name accepts a position.

## 5. Music

### 5.1 Moods and tracks

| Mood | Hours | Track | Key, metre, tempo | Instruments | Length |
|---|---|---|---|---|---|
| `menu` | main menu | `menu` "The Valley" | D major, 4/4, 76 | flute, harp, celesta, pad, bass | 1:57 |
| `morning` | 5-10 | `morning` "First Light" | D major, 4/4, 88 | flute, harp, celesta, shaker, bass | 2:28 |
| `day` | 10-17 | `day` "Busy Hands" | G major, 6/8, ♪=176 | flute, lute, harp, frame drum, tambourine | 2:08 |
| `evening` | 17-21 | `evening` "Hearth Smoke" | B minor / D, 4/4, 68 | low flute, harp, cello, pad | 2:38 |
| `night` | 21-5 | `night` "Starlight" | D lydian, 3/4, 60 | celesta, flute, sparse harp, pad | 2:43 |

Each track has an intro, an A and a B theme (8 bars each) with variations (counter-lines a
third below, the theme moved to harp or celesta, percussion in and out), an interlude and a
written ending. `Audio.MUSIC` maps a mood to a list, so more tracks per mood can be added.

### 5.2 Playlist behaviour

- `set_music_mood(m)` starts mood `m` ("" stops). The first track starts after 3 s.
- `set_time_of_day(hour)` picks the mood from the table (unless the menu is playing).
- **Mood change while a track plays:** crossfade to the new mood's track over 4 s
  (equal power: out = cos(u·π/2), in = sin(u·π/2)).
- **Mood change during a gap:** the gap is shortened to at most 8 s.
- **Track ends:** silence (ambience only) for 25-70 s (random), then the next track of the
  current mood (never the same one twice in a row when the mood has several). The menu loops
  after 4 s.
- Music keeps playing while the game is paused (`PROCESS_MODE_ALWAYS`).

### 5.3 Stingers and ducking

| Stinger | Event | Length | Content |
|---|---|---|---|
| `sting_tier_up` | settlement tier reached | 7 s | harp gliss, horn fanfare, drum roll, D major bloom |
| `sting_wedding` | wedding | 9 s | bell peal twice, flute F#-A-D, harp roll |
| `sting_birth` | birth | 10 s | celesta lullaby over D-A-G-D |
| `sting_funeral` | death | 14 s | low bell, B minor pads, cello, a lament on the flute |
| `sting_festival` | festival starts | 7 s | jig on flute, lute, drum, tambourine |

- `play_stinger(name)` plays on the Music bus and **ducks the music by -12 dB** (attack 0.4 s,
  hold for the stinger's length minus 1.4 s, release 2.5 s) and the **ambience by -4 dB**.
- Only one stinger at a time (a second one is dropped, its SFX still plays); the same stinger
  at most every 20 s, so five births in a minute don't stack.

## 6. Ambience

Six seamless stereo loops (`assets/audio/ambience/`), mixed as layers with independent gains:

| Layer | Loop | Content | Driven by |
|---|---|---|---|
| `day` | 75 s | breeze, grass, warblers, blackbird phrases, chaffinch trills, a distant cuckoo, a bee | hour (day weight) |
| `night` | 75 s | soft wind, six crickets + distant chorus, a tawny owl twice | hour (1 - day weight) |
| `river` | 40 s | brook: hundreds of tiny bubbles over a soft rush | VIEW: water near the focus |
| `village` | 60 s | distant babble, a carpenter, a smith, a door | VIEW: houses near the focus |
| `rain` | 40 s | rain on leaves, drops in puddles, one far rumble | weather |
| `wind` | 45 s | gusting howl for hills and high zoom | VIEW: camera height / hills |

- **Day/night crossfade:** `day_weight(hour)` is 1 from 6:30 to 19:00, 0 from 21:00 to 4:30,
  with cosine ramps at dawn (4:30-6:30) and dusk (19:00-21:00). Night = 1 - day.
- **Rain** lowers birds to 30 % and night insects to 50 %.
- `set_ambience({"river": 0.4, "village": 0.8, "wind": 0.2, "rain": 0.0})` sets context
  levels 0..1 (keys left out keep their value; `day` and `night` default to 1 and are
  multiplied by the hour weight). Layers move linearly toward their targets at
  1 / `AMBIENCE_FADE` (3 s) per second; a layer at 0 is stopped and freed; the gain follows
  sin(level·π/2) so a crossfade sounds even.
- Ambience is silent until `set_time_of_day` is called once (the menu has music only).
- Layers start at a random point of their loop so the same bird never opens every session.

## 7. Generators (`tools/audio/`)

Python 3.10+ with numpy, scipy, soundfile; ffmpeg with libvorbis for bit-exact OGG.
`tools/audio/.gdignore` keeps Godot out of the folder.

| File | Makes | Approach |
|---|---|---|
| `dsp.py` | – | oscillators, RBJ biquads, swept filters, pink/brown noise, convolution reverb with a synthetic decaying-noise IR, compressor, look-ahead limiter, BS.1770 loudness, seamless loop crossfade, OGG writer |
| `instruments.py` | – | additive harp (pluck-position spectrum, per-partial decay, slight inharmonicity, damping), lute, breathy flute (delayed vibrato, breath noise, chiff), detuned pad, upright bass, cello, church bell (hum/prime/tierce/quint/nominal partials with beating), celesta, natural horn (brightness follows loudness), frame drum, shaker, tambourine, formant choir |
| `gen_music.py` | 5 tracks + 5 stingers | hand-written melodies and chord charts; arpeggio, bass and percussion patterns generated from the charts; seeded humanisation (timing ±7 ms, velocity); stems mixed with reverb sends, mastered to -18 LUFS |
| `gen_ambience.py` | 6 loops | shaped noise beds rendered long and crossfaded into themselves; birds, crickets, owl, bubbles, babble and work sounds placed with wrap-around (tails included) |
| `gen_sfx.py` | 39 names, 56 files | modal synthesis for impacts, friction pulses for creaks, filtered noise for air/water/crowds, instruments for tonal cues; peak-normalised per tier |
| `build_all.py` | all | renders everything, records SHA-256 of each file's 16-bit PCM in `pcm_hashes.json`; `--verify` re-renders into a temp dir and compares (determinism check) |
| `analyze.py` | report | peak, true peak, LUFS, loudness range, DC, clipping, crest, stereo correlation, band energy shares, loop seams (`--loops`), spectrogram PNGs (`--png DIR`) |

Regenerate: `python godot/tools/audio/build_all.py`, then `--import` in Godot. Rendering takes
about 6 minutes (music dominates). Every random choice comes from a named, seeded generator.

## 8. Listen-proof by analysis

`python godot/tools/audio/analyze.py --loops` must report no CLIP/DC/TP flags. Reference
values at commit time (music): -18.0 LUFS, true peak -2 to -6 dBFS, crest 14-19 dB, stereo
correlation 0.5-0.8; energy mostly below 1 kHz (low 35-70 %, low-mid 20-60 %, mid 2-8 %), a
warm acoustic balance. Ambience loop seams: sample jump ≤ 1.1× the 99th-percentile step, level
step between the first and last second < 2 dB (birds and owls make the rest uneven by design). A human listen test is still welcome: the relative levels in §3 are the knobs.

## 9. API and hooks for other streams

All calls are safe at any time, headless included; a missing file is skipped (remembered in
`Audio.missing`, one warning), an unknown name is ignored with a warning.

| Call | Who calls it | When |
|---|---|---|
| `Audio.set_music_mood("menu")` | UI | main menu opens (first time) |
| `Audio.enter_world()` | UI / Game | a world was loaded or joined: the menu theme fades, the clock takes over |
| `Audio.leave_world()` | UI | back to the main menu: ambience fades, loops stop, menu theme |
| `Audio.set_time_of_day(hour)` | VIEW (or Game) | every frame or every game minute with `world.time_of_day()` |
| `Audio.set_ambience({"river": r, "village": v, "wind": w, "rain": x})` | VIEW | a few times a second from the camera focus: water tiles, houses and terrain height around it, weather |
| `Audio.set_camera(camera.global_transform, focus_point)` | VIEW | every frame (3D listener) |
| `Audio.play_ui(name)` | UI | buttons: `ui_click`, `ui_hover`, `ui_open`, `ui_close`, `ui_confirm`, `ui_error`, `error_buzz`, `notification` |
| `Audio.play_sfx(name, pos)` | VIEW | animation hits (`axe_chop`, `pickaxe`, `hoe`, `hammer`, `saw`, footsteps, doors) at `Vector3` world or `Vector2` tile positions |
| `Audio.start_loop("site:%d" % id, "construction_loop", pos)` / `Audio.stop_loop(key)` | VIEW | a structure enters / leaves BUILDING |
| `Audio.on_event(kind, {"pos": pos})` | Game / UI | sim events, see below |
| `Audio.play_stinger(name)` | anyone | only for cues not covered by `on_event` |
| `Audio.set_volume(key, slider)` / `Audio.apply_settings()` | UI options | slider moved / settings loaded |
| `Audio.music_changed(track)` | signal | for a "now playing" line if wanted |

**Event kinds for `on_event`** (`Audio.EVENTS`):

| Kind | Stinger | SFX |
|---|---|---|
| `birth` | `sting_birth` | `birth` |
| `wedding` | `sting_wedding` | `wedding_bells` |
| `death` | `sting_funeral` | `funeral_toll` |
| `funeral` | – | `funeral_toll` |
| `festival` | `sting_festival` | `festival_cheer` |
| `tier_up` | `sting_tier_up` | – |
| `settlers_arrived` | – | `settler_horn` |
| `feud` | – | `feud_sting` |
| `prayer` / `prayer_answered` / `faith_gained` | – | `shrine_chime` / `faith_gain` / `faith_gain` |
| `construction_done` / `building_upgraded` / `demolished` / `tree_felled` | – | `construction_finish` / `tier_up` / `demolish` / `tree_fall` |
| `chapel_bell` | – | `bell_chapel` |
| `miracle_bless` / `miracle_heal` / `miracle_rain` / `miracle_hasten` | – | same name |
| `trade` / `harvest` / `notification` | – | `coins` / `harvest` / `notification` |

Placement: `play_blueprint` is UI-adjacent but world-related: VIEW plays `place_blueprint`,
`cancel` and `error_buzz` (invalid spot) without a position.

## 10. Tests

`tests/godot/test_audio_autoload.gd` (AREAS `["audio"]`): the autoload boots headless and
creates the buses idempotently; bus volumes match the defaults or the Settings fields; every
file in `Audio.all_paths()` exists and is imported; `pcm_hashes.json` covers every file; event
rows point at known sounds; unknown and missing sounds are harmless; every SFX plays 2D, 3D
and at a tile; caps, gaps and variant rotation; crossfade equal power; duck envelope; hour →
mood and day weight; music crossfade on a mood change; stinger ducking and repeat limit;
ambience day→night crossfade and layer release; construction loops (reuse, move, cap, stop).
Generator determinism is checked in Python: `build_all.py --verify`.
