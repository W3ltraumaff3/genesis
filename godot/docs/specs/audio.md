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
5. **Original content in the repository.** Every committed file is rendered by the
   deterministic generators in `tools/audio/` (no samples, no downloaded music). The owner's
   licensed "Medieval Music" pack is used when present locally but is never committed (§5.4).
   See `assets/audio/CREDITS.md`.

## 2. Buses

Created at runtime by `Audio.ensure_buses()` if missing (there is no `default_bus_layout.tres`,
so tests and headless runs need nothing extra). All send to Master.

| Bus | Carries | Default slider | Default gain |
|---|---|---|---|
| Master | everything; `AudioEffectHardLimiter` at -0.5 dBFS | 0.5 (first start at half volume) | -6.0 dB |
| Music | the 2 music players and the stinger player | 0.5 | -6.0 dB |
| Ambience | the looping ambience layers | 0.8 | -1.9 dB |
| SFX | world sounds (2D and 3D pools, construction loops) | 0.8 | -1.9 dB |
| UI | interface sounds | 0.8 | -1.9 dB |

- **Sliders are 0..1** and map to `gain_dB = 20·log10(slider)` (amplitude = slider, the same
  mapping as `ShellPrefs.linear_to_bus_db`, so the settings screen's live preview and Audio
  agree). 0 mutes the bus. Defaults equal the `ShellPrefs` "audio" defaults.
- **Settings:** `Audio.apply_settings()` takes, per bus, `Settings.volume_<key>` if that field
  exists, else the `ShellPrefs` "audio" section (master, music, ambience, sfx; what the
  settings screen writes), else the defaults above. It re-applies on `Settings.changed` (if
  that signal exists) and on `ShellPrefs.notifier.changed` for the "audio" section. ShellPrefs
  is looked up by class name, so Audio still works without it.

## 3. Loudness tiers

Files are mastered so the relative levels are right at equal bus gains. Measured with
`tools/audio/analyze.py` (BS.1770 integrated loudness, 4x oversampled true peak).

| Tier | Content | Target |
|---|---|---|
| Music | 5 tracks | -18 LUFS integrated, true peak ≤ -1 dBFS, gentle glue compression |
| Stingers | 5 cues | -17 LUFS (a little above the music they duck), true peak ≤ -1 dBFS |
| Ambience | 6 loops | -23 (rain) to -27 LUFS (village), limited at -3 dBFS, seamless |
| SFX: events | bells, horn, fanfare, cheer, miracles | peak -4 to -9 dBFS (≈ -18 to -22 LUFS) |
| SFX: work hits and the site loop | hammer, saw, axe, pickaxe, hoe, `construction_loop` | peak -13 to -17 dBFS (≈ -32 to -40 LUFS): a background patter |
| SFX: feedback | coins, harvest, doors, blueprint, construction finished | peak -9 to -14 dBFS |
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
| `notification` | 1 | 1 | 4000 | – | UI | soft plucked A4-D5 harp call, low-passed (peak -16) |
| `error_buzz` | 1 | 1 | 200 | – | UI | low double buzz (invalid placement) |
| `place_blueprint` | 1 | 2 | 50 | 4 % | 2D | stake thud + two tines |
| `cancel` | 1 | 2 | 60 | – | 2D | falling air + soft tock |
| `construction_loop` | 1 | loop | – | – | 5 / 60 ² | 8 s seamless, sparse wooden knocks and low saw strokes (via `start_loop`, at most 4 sites) |
| `construction_finish` | 1 | 2 | 300 | – | 25 / 250 | harp arpeggio + small bell |
| `hammer` | 4 | 3 | 60 | 7 % | 4 / 60 ² W | wooden mallet knock on timber (150-760 Hz, no metal ring) |
| `saw` | 2 | 2 | 300 | 5 % | 4 / 60 ² W | two low saw strokes (rasp around 650-1500 Hz) |
| `demolish` | 1 | 2 | 200 | – | 15 / 160 | creak and falling planks |
| `axe_chop` | 3 | 3 | 60 | 6 % | 5 / 70 ² W | thock and chips |
| `pickaxe` | 3 | 3 | 60 | 6 % | 4 / 60 ² W | stone tock and crumble (no metal ring) |
| `hoe` | 3 | 3 | 60 | 6 % | 3 / 45 ² W | soil thud and scrape |
| `footstep_grass` / `footstep_path` | 4 | 6 | 30 | 8 % | 3 / 35 | swish / gravel crunch |
| `door_open` / `door_close` | 1 | 2 | 150 | 5 % | 5 / 50 | latch + creak / thud + latch |
| `coins` | 2 | 2 | 120 | 3 % | 2D | a few coins |
| `harvest` | 2 | 3 | 120 | 3 % | 8 / 90 | rustle + reward tines D5-A5 |
| `tree_fall` | 1 | 2 | 400 | – | 20 / 220 | creak, swish, thud |
| `bell_chapel` | 1 | 1 | 1500 | – | 40 / 600 | one church bell strike (A) |
| `shrine_chime` | 1 | 1 | 2000 | – | 15 / 160 | four low tines A4-F#5 over a soft "ooh" |
| `faith_gain` | 1 | 1 | 800 | 2 % | 2D | five rising tines D5-B5, low-passed, no air shimmer |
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

"2D" rows are non-positional by intent, but every name accepts a position. ² = inverse-square
distance falloff (the default is inverse distance), so work sounds fade fast with distance;
bells, horns and miracles still carry. W = a work hit, thinned out as follows.

**Work hits** (`WORK_*` in `audio.gd`): a busy site should be a gentle patter, not a stream of
clicks. Per 6 m cell at most one hit every 0.6-1.2 s (random), a random 30 % of hits are
skipped (three builders do not make three times the clicks), and at most 3 work hits sound
at once anywhere.

**Playtest fix (the "blink, blink").** The owner heard a repeating, high, ringing "blink" in a
village with construction. A probe of the real main scene (wagon start, four cottage
blueprints, camera on the site, 150 s at speed 3) logged every started sound: footsteps, the
`construction_loop` of each site (whose hammers carried a metallic nail ping at 2.6-6.9 kHz)
and the event-card `notification` (two pure celesta tones, A5 and E6, about every 25 s). Both
were rebuilt: the hammer is now a wooden knock with its energy below 800 Hz (spectral centroid
~250 Hz instead of ~700 Hz, 0 % above 1.5 kHz instead of 8-14 %), the pickaxe a stone tock
(centroid ~220 Hz instead of ~2.1 kHz), the saw an octave lower, the notification a soft
plucked A4-D5 call; and the work hits, the site loop, notification, shrine and faith cues are
6-9 dB quieter. Footsteps are merged when they come within 90 ms of each other (a running
crowd stays a patter).

### 4.1 Footsteps

Villagers' steps go through `Audio.footstep(pos: Vector3, ground: int, gait: String = "walk")`,
called by the people renderer on every foot-plant (`pos` = the foot in world metres, `ground`
= the `World.Ground` under it, or `Audio.GROUND_WOOD` (100) on bridges, jetties and wooden
floors; `gait` = "walk", "run", "sprint" or "sneak").

| Ground | Material | In rain |
|---|---|---|
| GRASS, MEADOW | grass | grass |
| DIRT, FIELD | dirt | mud |
| ROAD_DIRT | gravel | mud |
| ROCK, ROAD_PAVED | concrete (stone, cobbles) | concrete |
| SAND | sand | sand |
| WATER (shallows, fords) | shallow_water | shallow_water |
| FOREST_FLOOR | undergrowth | undergrowth |
| `GROUND_WOOD` | wood | wood |

"In rain" = the ambience context `rain` > 0.4 (`set_ambience`).

- **Sound:** the licensed TomWinandySFX footstep pack when imported (below): 25 variants per
  material for walk and for run; sprint uses run (+1.5 dB), sneak uses walk (-7 dB). Without
  the pack: the synthesised `footstep_grass` (soft grounds) or `footstep_path` (gravel, stone,
  wood).
- **Variation:** a random variant that is never the previous one of that material and gait,
  pitch ±5 %, volume ±1.5 dB.
- **Budget:** at most 6 steps sound at once (`FOOTSTEP_CAP`), steps closer than 90 ms to the
  previous one are dropped (`FOOTSTEP_GAP_MS`), and a step only takes a free
  3D voice, never steals one from a bell or a hammer. Steps more than 45 m from the listener
  are skipped before any work is done; within that they attenuate in 3D with a 3 m unit size.
- **Licensed footstep pack:** "Footsteps Sound FX – Essential Collection Bundle" by
  TomWinandySFX, bought by the owner. Its readme gives no redistribution terms, so it is
  handled exactly like the music pack: **never committed or uploaded**.
  `tools/audio/import_licensed_sfx.py [--src DIR]` (default
  `D:/Game Dev Assets/SFX/Footsteps - TomWinandySFX Essential Collection`) converts walk and
  run for nine materials (450 files) into the git-ignored
  `assets/audio/licensed/footsteps/<material>_<gait>_<nn>.ogg`: mono, 44.1 kHz OGG q4,
  leading silence trimmed to 5 ms, each step's loudest 100 ms pulled 70 % toward its
  group and each group set to -27 dB (walk) / -24 dB (run), the synthesised steps' level,
  peaks ≤ -8 dBFS. The tool writes a `.gitignore` (`*`) into that folder as well.
  `Audio.scan_footsteps()` counts the imported variants at startup.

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

- `set_music_mood(m)` starts mood `m` ("" stops). The first track starts after 3 s. Outside
  headless runs Audio starts the `menu` mood by itself at startup.
- `set_time_of_day(hour)` picks the mood from the table. Its **first call after the menu
  counts as entering a world**: the menu theme gives way and the clock drives the music
  (`enter_world()` does the same explicitly; `leave_world()` returns to the menu).
- **Mood change while a track plays:** crossfade to the new mood's track over 4 s (equal
  power: out = cos(u·π/2), in = sin(u·π/2)), but only once the track has played
  `MIN_PLAY` = 75 s. A game day lasts about 5 real minutes at 1x, so without this the music
  would be reshuffled every minute. Changes to or from the menu crossfade at once.
- **Mood change during a gap:** the gap is shortened to at most 8 s.
- **Track ends:** silence (ambience only) for 25-70 s (random), then the next track of the
  current mood: a weighted pick that is never the same track twice in a row when the mood has
  several. The menu loops after 4 s.
- **Loop versions** (`*_loop.ogg` of the pack) are seamless: they play one pass and fade out
  over their last 6 s across the loop point (no hard cut, no restart click).
- Music keeps playing while the game is paused (`PROCESS_MODE_ALWAYS`).

### 5.4 Licensed music: INeedMusic.co "Medieval Music" pack

The owner bought the pack (8 tracks, each as a seamless loop and a full version with an
ending). **License:** use inside the game, commercial use allowed, no attribution required;
**non-transferable; the tracks must not be distributed as individual or standalone tracks.**
The repository is public, so the files are **never committed or uploaded**:

- `tools/audio/import_licensed_music.py [--src DIR] [--quality Q] [--full ids|all|none]
  [--verify] [--verify-only] [--analyze]` converts the purchased WAVs (48 kHz, 24-bit) into
  `assets/audio/licensed/medieval/`: **all 8 loops** (`<track>_loop.ogg`, they carry the
  in-game moods) and **only the full versions the game plays** (`FULL_USED`, today
  `howdy_full.ogg` for the menu); outputs no longer selected are deleted with their
  `.import` files. Encoding: OGG Vorbis **q4 (~120-145 kbps)** at the source's 48 kHz (no
  resampling), one plain gain per file to -18 LUFS (the original score's level) capped at
  -1 dBTP. No limiter and no fades, so the loop points are untouched; the tool measures the
  seam before and after encoding (all ≤ 0.32× a typical sample step: no click). `--analyze`
  prints tempo, brightness, key and loudness range. Default source:
  `C:/PythonProjekte/genesis/licensed-audio/medieval` (`loop/` + `full/`), else
  `D:/Game Dev Assets/Music/medieval/Medieval Music` (`Loop/` + `No Loop/`).
- **Size:** 16 files / 83 MB (q5, all full versions) → 9 files / 39 MB (q4, loops + Howdy full).
- **Transparency, measured** (`--verify`, encode vs the gain-matched source; q5 in brackets):

  | Check | q4 result | Reading |
  |---|---|---|
  | Alignment / length | lag 0, identical length | sample-exact, loops stay seamless |
  | Loudness change | -0.01 to -0.09 LU (≤ 0.07) | unchanged |
  | Third-octave bands 1-16 kHz | worst -0.24 to -0.43 dB (same with q5) | no band-limiting below 16 kHz |
  | 20 kHz band | -2 to -15 dB (-0.2 to -6) | the encoder's lowpass starts above 16 kHz; content there is tiny and beyond most listeners |
  | Pre-echo (coding noise > 2 kHz in the 10 ms before the 50 strongest attacks, vs the attack) | median -26 to -33 dB, worst -22 dB (-27 to -35 / -25) | well inside backward masking; ~2 dB from q5 |
  | Null (difference) level | -20 to -26 dB (-22 to -27) | normal for a perceptual codec: the residual is shaped noise under the masking threshold, not an artefact by itself |

  The original score and ambience are already at or below this rate (music 68-113 kbps at
  44.1 kHz q4, ambience 104-109 kbps q3), so they stay as they are.
- Git safety: `assets/audio/licensed/.gitignore` ignores everything but itself and its
  README; the root `.gitignore` repeats the rule; the import tool writes a `.gitignore` (`*`)
  into `medieval/` too, so even an older checkout ignores the files.
- Exports: the client presets use `all_resources`, so a build made where the files exist
  includes them and a CI build ships the original score only. The server presets remove
  `assets/audio/` entirely.

**Analysis and mood mapping** (`import_licensed_music.py --analyze`; tempo from spectral-flux
autocorrelation, so a half/double-time reading is possible; brightness = spectral centroid):

| Track | Tempo | Brightness | Loudness in / range | Character | Used for |
|---|---|---|---|---|---|
| **July** | ~71 (142) | 1830 Hz | -14.8 LUFS, LRA 3.4 | gentle, even, warm | **main track**: first in every world, day (weight 3), morning |
| Howdy (Main) | ~71 | 1720 Hz | -11.5, LRA 5.9-8.1 | busy, friendly, the pack's main theme | menu (full version), day |
| Dublin | ~156 | 2560 Hz | -12.3, LRA 3.6 | bright, lively | day |
| Kingdom | ~141 | 2510 Hz | -12.4, LRA 5.5 | bright, grand | day (weight 0.7), celebration (tier-up) |
| Iris | ~152 (76) | 1610 Hz | -13.6, LRA 6.5 | soft, quieter | morning, night |
| Lilly | ~82 | 1570 Hz | -11.3, LRA 7.5 | darker, most dynamic | evening, night |
| Justice | ~120 | 1450 Hz | -10.7, LRA 2.9 | darkest, steady | evening |
| Newport | ~75 | 1890 Hz | -7.9, LRA 5.4 | loudest and densest | celebration (festival) |

`Audio.MEDIEVAL` (mood → [track, weight]):

| Mood | Tracks |
|---|---|
| menu | `howdy_full` |
| morning | `iris_loop`, `july_loop` |
| day | `july_loop` ×3, `dublin_loop`, `howdy_loop`, `kingdom_loop` ×0.7 |
| evening | `lilly_loop`, `justice_loop` |
| night | `iris_loop`, `lilly_loop` |
| celebration | `newport_loop`, `kingdom_loop` |

- **Music style** setting: `Audio.music_style` is `"medieval"` (default) or `"original"`.
  With "medieval", each mood uses the pack tracks that are imported and falls back to the
  original score when there are none (fresh clone, CI). `Audio.music_styles()` lists
  `{"id", "name", "available"}` for a settings screen; `Audio.set_music_style(id)` switches
  (the playing track crossfades at once) and saves `music_style` in `user://settings.cfg`
  `[audio]`. At startup the value comes from `Settings.music_style` (if that field exists),
  else `ShellPrefs` "audio"/"music_style", else the file, else "medieval". A
  `ShellPrefs.set_value("audio", "music_style", id)` from the settings screen is picked up
  through its notifier.
- **First track in a world:** with the pack, `july_loop` plays first whatever the hour.
- **Celebrations** (pack only): `on_event("festival")` crossfades to `newport_loop` for one
  pass instead of the original `sting_festival` (the pack is in another key); `tier_up` plays
  `sting_tier_up` and then `kingdom_loop` once the stinger is over. After one pass the clock's
  mood returns after 2 s. `Audio.celebrate(track)` does this on demand.
- `Audio.scan_licensed()` re-checks the folder (called at startup).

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
| `Audio.set_volume(key, slider)` / `Audio.apply_settings()` | UI options | slider moved / settings loaded (also automatic via ShellPrefs) |
| `Audio.music_styles()` / `Audio.set_music_style(id)` / `Audio.music_style` | UI options | "Music style: Medieval pack / Original score" (§5.4) |
| `Audio.celebrate(track)` | Game / UI | a festive moment not covered by `on_event` (pack only) |
| `Audio.footstep(foot_pos, ground, gait)` | CHARACTERS (`valley_people.gd`) | each foot-plant of a villager near the camera (§4.1); `Audio.GROUND_WOOD` on bridges |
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
Licensed music (§5.4): playlist selection and fallback, weighted picks without repeats,
July first in a world, the style setting, loop versions fading out across their seam,
celebrations only with the pack, and (only where the pack is imported) that every pack track
loads and loops. Footsteps: ground → material (incl. rain and bridges), fallbacks exist, the step cap, distance
cull, licensed or synthesised choice, volume spread and (with the pack) variant rotation. The
suite passes with and without the packs. Generator determinism is checked
in Python: `build_all.py --verify`.
