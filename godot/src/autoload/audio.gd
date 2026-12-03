extends Node
## Audio: buses, time-of-day music with crossfades, ambience layers, a pooled
## 2D/3D sound-effect player, looping site sounds and stingers that duck the
## music (docs/specs/audio.md). Registered as autoload `Audio`.
##
## Everything is driven by advance(delta) (called from _process), so fades are
## deterministic and testable headless. Missing files never raise errors: the
## call is skipped and the path is remembered in `missing`.

signal music_changed(track: String)

const ROOT := "res://assets/audio/"
const BUSES := ["Music", "Ambience", "SFX", "UI"]
## Slider defaults (0..1, the same as ShellPrefs "audio"). Gain in dB = 20*log10(slider)
## (amplitude = slider, as ShellPrefs.linear_to_bus_db), see slider_to_db().
const DEFAULT_VOLUME := {"master": 0.5, "music": 0.5, "ambience": 0.8, "sfx": 0.8, "ui": 0.8}
const BUS_OF := {"master": "Master", "music": "Music", "ambience": "Ambience", "sfx": "SFX", "ui": "UI"}
const SILENT_DB := -80.0

const POOL_2D := 12
const POOL_UI := 6
const POOL_3D := 20
const MAX_LOOPS := 4              # construction sites heard at once (the nearest win)
const EAR_LERP := 0.65            # listener sits 65 % of the way from the camera to its focus point

const MUSIC_FADE := 4.0           # s, crossfade between tracks / moods
const MUSIC_GAP := Vector2(25.0, 70.0)  # s of silence between two tracks of the same mood
const MENU_GAP := 4.0
const FIRST_GAP := 3.0            # s before the first track
const MOOD_GAP := 8.0             # a mood change during a gap shortens the gap to this
const AMBIENCE_FADE := 3.0        # s for a layer to go from silent to full
const DUCK_DB := -12.0            # music under a stinger
const DUCK_AMBIENCE_DB := -4.0
const DUCK_ATTACK := 0.4
const DUCK_RELEASE := 2.5
const STINGER_REPEAT_MS := 20000  # the same stinger at most every 20 s

## Moods and their tracks (assets/audio/music/<track>.ogg). More tracks per mood can be appended.
const MUSIC := {
	"menu": ["menu"],
	"morning": ["morning"],
	"day": ["day"],
	"evening": ["evening"],
	"night": ["night"],
}
const STINGERS := ["sting_tier_up", "sting_wedding", "sting_birth", "sting_funeral", "sting_festival"]

## Licensed "Medieval Music" pack (INeedMusic.co). Never in git: imported locally by
## tools/audio/import_licensed_music.py into a git-ignored folder (audio.md §5.4).
const LICENSED_DIR := "res://assets/audio/licensed/medieval/"
## Mood -> [[track, weight], ...]. "_loop" files are seamless loops: they play one
## pass and fade out across their loop point; "_full" files have a written ending.
const MEDIEVAL := {
	"menu": [["howdy_full", 1.0]],
	"morning": [["iris_loop", 1.0], ["july_loop", 1.0]],
	"day": [["july_loop", 3.0], ["dublin_loop", 1.0], ["howdy_loop", 1.0], ["kingdom_loop", 0.7]],
	"evening": [["lilly_loop", 1.0], ["justice_loop", 1.0]],
	"night": [["iris_loop", 1.0], ["lilly_loop", 1.0]],
	"celebration": [["newport_loop", 1.0], ["kingdom_loop", 1.0]],
}
## The owner's favourite: the first track in a world and the most-played day loop.
const MAIN_TRACK := "july_loop"
## Music styles for the settings screen: "medieval" (the pack, when present) or "original".
const STYLES := ["medieval", "original"]
const STYLE_NAMES := {"medieval": "Medieval pack", "original": "Original score"}
const MIN_PLAY := 75.0            # s a track plays before a mood change may crossfade it away
const LOOP_TAIL := 6.0            # s: a loop version fades out over its last seconds
const CELEBRATION_GAP := 2.0      # s of silence before the clock's music returns
const SETTINGS_PATH := "user://settings.cfg"

## Licensed footsteps (TomWinandySFX), imported locally by
## tools/audio/import_licensed_sfx.py into a git-ignored folder (audio.md §4.1):
## <material>_<gait>_<nn>.ogg. Without them the synthesised steps play.
const FOOTSTEP_DIR := "res://assets/audio/licensed/footsteps/"
const FOOTSTEP_MATERIALS := ["grass", "dirt", "gravel", "wood", "mud", "undergrowth", "shallow_water", "concrete", "sand"]
const FOOTSTEP_GAITS := ["walk", "run"]
const FOOTSTEP_MAX_VARIANTS := 25
## Not a World.Ground value: pass it for bridges, wooden floors and jetties.
const GROUND_WOOD := 100
const FOOTSTEP_CAP := 6           # steps sounding at once (they never steal another voice)
const FOOTSTEP_RANGE := 45.0      # m from the listener beyond which a step is skipped
const FOOTSTEP_UNIT := 3.0        # m, 3D unit size of a step
const FOOTSTEP_PITCH := 0.05      # ± fraction
const FOOTSTEP_VOL := 1.5         # ± dB
const FOOTSTEP_GAP_MS := 90       # at most ~11 steps a second in total (a running crowd stays a patter)
const FOOTSTEP_GAIT_DB := {"walk": 0.0, "run": 0.0, "sprint": 1.5, "sneak": -7.0}

## Work hits ("work": true rows: hammer, saw, axe, pickaxe, hoe) are thinned out
## so a busy site is a gentle patter, not a stream of clicks (playtest feedback):
## per 6 m cell at most one hit every 0.6-1.2 s, a random 30 % are skipped, and
## no more than WORK_CAP sound at once anywhere.
const WORK_CELL := 6.0
const WORK_INTERVAL := Vector2(0.6, 1.2)
const WORK_SKIP := 0.3
const WORK_CAP := 3
## Ambience layers (assets/audio/ambience/<layer>.ogg, seamless loops).
const AMBIENCE := ["day", "night", "river", "village", "rain", "wind"]

## Sound table (audio.md §4). bus: SFX or UI; var: variants <name>_<n>.ogg; vol: dB trim;
## pitch: ± random fraction; cap: voices of this name at once; gap: ms between starts;
## unit: 3D unit size in m (distance with no attenuation); range: 3D max distance in m.
const SFX := {
	"ui_click": {"bus": "UI", "cap": 2, "gap": 30, "pitch": 0.02},
	"ui_hover": {"bus": "UI", "cap": 1, "gap": 40, "pitch": 0.03},
	"ui_open": {"bus": "UI", "cap": 1, "gap": 60},
	"ui_close": {"bus": "UI", "cap": 1, "gap": 60},
	"ui_confirm": {"bus": "UI", "cap": 1, "gap": 80},
	"ui_error": {"bus": "UI", "cap": 1, "gap": 120},
	"notification": {"bus": "UI", "cap": 1, "gap": 4000},
	"error_buzz": {"bus": "UI", "cap": 1, "gap": 200},
	"place_blueprint": {"cap": 2, "gap": 50, "pitch": 0.04},
	"cancel": {"cap": 2, "gap": 60},
	"construction_loop": {"unit": 5.0, "range": 60.0, "sq": true},
	"construction_finish": {"cap": 2, "gap": 300, "unit": 25.0, "range": 250.0},
	"hammer": {"var": 4, "cap": 3, "gap": 60, "pitch": 0.07, "vol": 1.5, "unit": 4.0, "range": 60.0, "sq": true, "work": true},
	"saw": {"var": 2, "cap": 2, "gap": 300, "pitch": 0.05, "unit": 4.0, "range": 60.0, "sq": true, "work": true},
	"demolish": {"cap": 2, "gap": 200, "unit": 15.0, "range": 160.0},
	"axe_chop": {"var": 3, "cap": 3, "gap": 60, "pitch": 0.06, "unit": 5.0, "range": 70.0, "sq": true, "work": true},
	"pickaxe": {"var": 3, "cap": 3, "gap": 60, "pitch": 0.06, "unit": 4.0, "range": 60.0, "sq": true, "work": true},
	"hoe": {"var": 3, "cap": 3, "gap": 60, "pitch": 0.06, "unit": 3.0, "range": 45.0, "sq": true, "work": true},
	"footstep_grass": {"var": 4, "cap": 6, "gap": 30, "pitch": 0.08, "vol": 1.0, "unit": 3.0, "range": 35.0},
	"footstep_path": {"var": 4, "cap": 6, "gap": 30, "pitch": 0.08, "vol": 1.0, "unit": 3.0, "range": 35.0},
	"door_open": {"cap": 2, "gap": 150, "pitch": 0.05, "unit": 5.0, "range": 50.0},
	"door_close": {"cap": 2, "gap": 150, "pitch": 0.05, "unit": 5.0, "range": 50.0},
	"coins": {"var": 2, "cap": 2, "gap": 120, "pitch": 0.03},
	"harvest": {"var": 2, "cap": 3, "gap": 120, "pitch": 0.03, "unit": 8.0, "range": 90.0},
	"tree_fall": {"cap": 2, "gap": 400, "unit": 20.0, "range": 220.0},
	"bell_chapel": {"cap": 1, "gap": 1500, "unit": 40.0, "range": 600.0},
	"shrine_chime": {"cap": 1, "gap": 2000, "unit": 15.0, "range": 160.0},
	"faith_gain": {"cap": 1, "gap": 800, "pitch": 0.02},
	"miracle_bless": {"cap": 1, "gap": 500, "unit": 40.0, "range": 500.0},
	"miracle_heal": {"cap": 1, "gap": 500, "unit": 40.0, "range": 500.0},
	"miracle_rain": {"cap": 1, "gap": 800, "unit": 60.0, "range": 700.0},
	"miracle_hasten": {"cap": 1, "gap": 400, "unit": 40.0, "range": 500.0},
	"settler_horn": {"cap": 1, "gap": 3000, "unit": 60.0, "range": 900.0},
	"birth": {"cap": 1, "gap": 1500, "unit": 20.0, "range": 250.0},
	"wedding_bells": {"cap": 1, "gap": 3000, "unit": 60.0, "range": 900.0},
	"funeral_toll": {"cap": 1, "gap": 3000, "unit": 60.0, "range": 900.0},
	"feud_sting": {"cap": 1, "gap": 2000},
	"festival_cheer": {"cap": 1, "gap": 2000, "unit": 40.0, "range": 500.0},
	"tier_up": {"cap": 1, "gap": 1000},
}

## Game events -> sounds (audio.md §6). "sfx" may be positional via data["pos"].
const EVENTS := {
	"birth": {"stinger": "sting_birth", "sfx": "birth"},
	"wedding": {"stinger": "sting_wedding", "sfx": "wedding_bells"},
	"death": {"stinger": "sting_funeral", "sfx": "funeral_toll"},
	"funeral": {"sfx": "funeral_toll"},
	"festival": {"stinger": "sting_festival", "sfx": "festival_cheer"},
	"tier_up": {"stinger": "sting_tier_up"},
	"settlers_arrived": {"sfx": "settler_horn"},
	"feud": {"sfx": "feud_sting"},
	"prayer": {"sfx": "shrine_chime"},
	"prayer_answered": {"sfx": "faith_gain"},
	"faith_gained": {"sfx": "faith_gain"},
	"construction_done": {"sfx": "construction_finish"},
	"building_upgraded": {"sfx": "tier_up"},
	"demolished": {"sfx": "demolish"},
	"tree_felled": {"sfx": "tree_fall"},
	"chapel_bell": {"sfx": "bell_chapel"},
	"miracle_bless": {"sfx": "miracle_bless"},
	"miracle_heal": {"sfx": "miracle_heal"},
	"miracle_rain": {"sfx": "miracle_rain"},
	"miracle_hasten": {"sfx": "miracle_hasten"},
	"trade": {"sfx": "coins"},
	"harvest": {"sfx": "harvest"},
	"notification": {"sfx": "notification"},
}

var volumes := {}                 # key (master/music/...) -> slider 0..1
var missing := PackedStringArray()
var clock: Callable = Time.get_ticks_msec   # ms clock, replaceable in tests
var rng := RandomNumberGenerator.new()

# music
var mood := ""
var hour := -1.0                  # -1 until set_time_of_day() is called
var _music: Array[AudioStreamPlayer] = []
var _music_level: Array[float] = [0.0, 0.0]   # fade progress 0..1 per player (equal-power mapped)
var _music_dir: Array[float] = [0.0, 0.0]     # +1 fading in, -1 fading out, 0 still
var _active := -1                 # index of the player that carries the current track
var _track := ""
var _gap_left := 0.0              # s until the next track starts (when nothing plays)
var _music_fade: Array[float] = [MUSIC_FADE, MUSIC_FADE]   # fade time per player
var _last_track := {}             # mood -> last track path
var music_style := "medieval"     # preference; falls back to "original" per mood when the pack is absent
var persist := true               # false in tests: the style is not written to disk
var _licensed := {}               # pack track name -> imported and loadable
var _track_path := ""
var _track_mood := ""             # the mood the playing track was chosen for
var _track_time := 0.0            # s the current track has played
var _track_len := 0.0
var _track_loop := false
var _override := ""               # "celebration" while a festival/tier-up track plays
var _celebrate_in := -1.0         # s until a queued celebration starts (after a stinger)
var _celebrate_first := ""
var _first_in_world := false      # the next pick is MAIN_TRACK when available
var _prefs: Script                # ShellPrefs (if the project has it), looked up by name
var _fs_count := {}               # "<material>_<gait>" -> imported variants (0 = use the synthesised steps)
var _fs_last := {}                # "<material>_<gait>" -> last variant
var _fs_last_ms := -1000000       # ms of the last step (global step rate)
var work_skip := WORK_SKIP        # chance a work hit is skipped (tests set 0)
var _work_next := {}              # work cell -> ms when its next hit may sound
var _duck_t := -1.0               # s since the duck started (-1 = no duck)
var _duck_hold := 0.0
var _stinger: AudioStreamPlayer
var _stinger_last := {}           # name -> ms

# ambience
var _amb_ctx := {"day": 1.0, "night": 1.0, "river": 0.0, "village": 0.0, "rain": 0.0, "wind": 0.0}
var _amb_players := {}            # layer -> AudioStreamPlayer
var _amb_level := {}              # layer -> current linear gain 0..1
var _amb_fade := AMBIENCE_FADE

# sfx
var _pool2d: Array[AudioStreamPlayer] = []
var _pool_ui: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _voice := {}                  # player instance id -> {"name", "start"}
var _last_start := {}             # sfx name -> ms
var _last_var := {}               # sfx name -> last variant index
var _loops := {}                  # key -> AudioStreamPlayer3D / AudioStreamPlayer
var _listener: AudioListener3D
var _cache := {}                  # path -> AudioStream or null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rng.randomize()
	ensure_buses()
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = SILENT_DB
		p.finished.connect(_on_music_finished.bind(i))
		add_child(p)
		_music.append(p)
	_stinger = AudioStreamPlayer.new()
	_stinger.bus = "Music"
	add_child(_stinger)
	for i in POOL_2D:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool2d.append(p)
	for i in POOL_UI:
		var p := AudioStreamPlayer.new()
		p.bus = "UI"
		add_child(p)
		_pool_ui.append(p)
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.attenuation_filter_cutoff_hz = 9000.0
		p.attenuation_filter_db = -12.0
		add_child(p)
		_pool3d.append(p)
	_listener = AudioListener3D.new()
	add_child(_listener)
	_prefs = _global_script("ShellPrefs")
	scan_licensed()
	scan_footsteps()
	music_style = _load_style()
	apply_settings()
	var settings := get_node_or_null("/root/Settings")
	if settings and settings.has_signal("changed"):
		settings.connect("changed", apply_settings)
	var notifier: Variant = _prefs.get("notifier") if _prefs else null
	if notifier is Object and (notifier as Object).has_signal("changed"):
		(notifier as Object).connect("changed", _on_pref_changed)
	# the main menu has music without anyone asking; a world takes over on its first hour
	if DisplayServer.get_name() != "headless":
		set_music_mood("menu")


func _process(delta: float) -> void:
	advance(delta)


# --------------------------------------------------------------------------- pure helpers (tested)

## Slider 0..1 -> bus gain in dB (amplitude = slider, so 0.5 is -6 dB; matches
## ShellPrefs.linear_to_bus_db). 0 -> silent.
static func slider_to_db(v: float) -> float:
	if v <= 0.001:
		return SILENT_DB
	return maxf(SILENT_DB, linear_to_db(clampf(v, 0.0, 1.0)))


## [[path, weight], ...] for a mood. style "medieval" uses the licensed tracks that
## exist (available: track -> bool); anything else, or a mood the pack has nothing
## for, uses the original score. "celebration" has no original tracks (empty).
static func select_playlist(mood_name: String, style: String, available: Dictionary) -> Array:
	var out: Array = []
	if style == "medieval" and MEDIEVAL.has(mood_name):
		for e in MEDIEVAL[mood_name]:
			if bool(available.get(e[0], false)):
				out.append([LICENSED_DIR + "%s.ogg" % e[0], float(e[1])])
	if out.is_empty():
		for t in MUSIC.get(mood_name, []):
			out.append([ROOT + "music/%s.ogg" % t, 1.0])
	return out


## Weighted pick of a path that avoids `last` when there is a choice. roll in [0, 1).
static func pick_weighted(list: Array, last: String, roll: float) -> String:
	var pool: Array = []
	for e in list:
		if list.size() == 1 or str(e[0]) != last:
			pool.append(e)
	var total := 0.0
	for e in pool:
		total += float(e[1])
	var x := roll * total
	for e in pool:
		x -= float(e[1])
		if x < 0.0:
			return str(e[0])
	return str(pool[-1][0]) if not pool.is_empty() else ""


static func _global_script(cls: String) -> Script:
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == cls:
			return load(str(c["path"])) as Script
	return null


## Equal-power crossfade at progress u (0..1): x = outgoing gain, y = incoming gain.
static func crossfade_gains(u: float) -> Vector2:
	var t := clampf(u, 0.0, 1.0)
	return Vector2(cos(t * PI * 0.5), sin(t * PI * 0.5))


## Music mood for an hour of the day (0..24).
static func mood_for_hour(h: float) -> String:
	var x := fposmod(h, 24.0)
	if x >= 5.0 and x < 10.0:
		return "morning"
	if x >= 10.0 and x < 17.0:
		return "day"
	if x >= 17.0 and x < 21.0:
		return "evening"
	return "night"


## Weight of the day layer (1 = full day, 0 = full night) with smooth dawn (4:30-6:30)
## and dusk (19:00-21:00) ramps. The night layer gets 1 - weight.
static func day_weight(h: float) -> float:
	var x := fposmod(h, 24.0)
	if x >= 6.5 and x <= 19.0:
		return 1.0
	if x > 19.0 and x < 21.0:
		return 0.5 + 0.5 * cos((x - 19.0) / 2.0 * PI)
	if x > 4.5 and x < 6.5:
		return 0.5 - 0.5 * cos((x - 4.5) / 2.0 * PI)
	return 0.0


## Duck depth in dB at time t (s) after a stinger started: attack, hold, then release.
static func duck_db_at(t: float, hold: float, depth: float = DUCK_DB,
		attack: float = DUCK_ATTACK, release: float = DUCK_RELEASE) -> float:
	if t < 0.0:
		return 0.0
	if t < attack:
		return depth * (t / attack)
	if t < attack + hold:
		return depth
	var r := (t - attack - hold) / release
	return 0.0 if r >= 1.0 else depth * (1.0 - r)


## Target gains for every ambience layer given the context levels and the hour.
static func ambience_targets(ctx: Dictionary, h: float) -> Dictionary:
	var out := {}
	var w := day_weight(h) if h >= 0.0 else 0.0
	var on := 1.0 if h >= 0.0 else 0.0
	var rain := clampf(float(ctx.get("rain", 0.0)), 0.0, 1.0)
	for layer in AMBIENCE:
		var v := clampf(float(ctx.get(layer, 0.0)), 0.0, 1.0) * on
		if layer == "day":
			v *= w * (1.0 - 0.7 * rain)   # birds hide in the rain
		elif layer == "night":
			v *= (1.0 - w) * (1.0 - 0.5 * rain)
		out[layer] = v
	return out


## Files behind a sound name (variants expanded).
static func sfx_paths(sfx_name: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not SFX.has(sfx_name):
		return out
	var n: int = int(SFX[sfx_name].get("var", 1))
	if n <= 1:
		out.append(ROOT + "sfx/%s.ogg" % sfx_name)
	else:
		for i in n:
			out.append(ROOT + "sfx/%s_%d.ogg" % [sfx_name, i + 1])
	return out


## Every file the autoload can reference (tests check that they all exist).
static func all_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for n in SFX:
		out.append_array(sfx_paths(n))
	for m in MUSIC:
		for t in MUSIC[m]:
			out.append(ROOT + "music/%s.ogg" % t)
	for s in STINGERS:
		out.append(ROOT + "music/%s.ogg" % s)
	for a in AMBIENCE:
		out.append(ROOT + "ambience/%s.ogg" % a)
	return out


# --------------------------------------------------------------------------- buses and volume

## Creates Music, Ambience, SFX and UI (sending to Master) if they don't exist,
## plus a limiter on Master. Safe to call repeatedly.
static func ensure_buses() -> void:
	for bus_name in BUSES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
	var master := AudioServer.get_bus_index("Master")
	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(master):
		if AudioServer.get_bus_effect(master, i) is AudioEffectHardLimiter:
			has_limiter = true
	if not has_limiter:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(master, lim)


## Volume per bus: Settings.volume_<key> if that field exists, else the ShellPrefs
## "audio" section (what the settings screen writes), else DEFAULT_VOLUME.
func apply_settings() -> void:
	var settings := get_node_or_null("/root/Settings")
	for key in DEFAULT_VOLUME:
		var v: float = DEFAULT_VOLUME[key]
		var field := "volume_" + str(key)
		var pref: Variant = _prefs.call("get_value", "audio", key) if _prefs else null
		if settings and field in settings and (settings.get(field) is float or settings.get(field) is int):
			v = float(settings.get(field))
		elif pref is float or pref is int:
			v = float(pref)
		set_volume(key, v)


func _on_pref_changed(section: String, key: String, value: Variant) -> void:
	if section != "audio":
		return
	if key == "music_style":
		set_music_style(str(value), false)
	elif DEFAULT_VOLUME.has(key):
		apply_settings()


## key: master, music, ambience, sfx or ui; value: slider 0..1.
func set_volume(key: String, value: float) -> void:
	if not BUS_OF.has(key):
		return
	volumes[key] = clampf(value, 0.0, 1.0)
	var idx := AudioServer.get_bus_index(BUS_OF[key])
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, slider_to_db(volumes[key]))
		AudioServer.set_bus_mute(idx, volumes[key] <= 0.0001)


func get_volume(key: String) -> float:
	return float(volumes.get(key, DEFAULT_VOLUME.get(key, 1.0)))


# --------------------------------------------------------------------------- streams

func _stream(path: String, looped: bool = false) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path) as AudioStream
	if s == null:
		if not missing.has(path):
			missing.append(path)
			push_warning("Audio: missing %s" % path)
	elif looped and "loop" in s:
		s.set("loop", true)
	elif not looped and "loop" in s:
		s.set("loop", false)
	_cache[path] = s
	return s


func _now() -> int:
	return int(clock.call())


# --------------------------------------------------------------------------- sfx

## Plays a sound by name. pos: null = non-positional, Vector3 = world position
## (metres), Vector2 = tile coordinates (converted with the world's tile_to_world).
## Returns the player used, or null when the sound was dropped or is missing.
func play_sfx(sfx_name: String, pos: Variant = null, volume_db: float = 0.0) -> Node:
	if not SFX.has(sfx_name) or sfx_name.ends_with("_loop"):
		push_warning("Audio: unknown sfx '%s' (loops go through start_loop)" % sfx_name)
		return null
	var def: Dictionary = SFX[sfx_name]
	var now := _now()
	var gap: int = int(def.get("gap", 0))
	if _last_start.has(sfx_name) and now - int(_last_start[sfx_name]) < gap:
		return null
	var world_pos: Variant = _to_world(pos)
	if bool(def.get("work", false)) and not _work_ok(world_pos, now):
		return null
	var paths := sfx_paths(sfx_name)
	var vi := 0
	if paths.size() > 1:
		vi = rng.randi_range(0, paths.size() - 2)
		if vi >= int(_last_var.get(sfx_name, -1)):
			vi += 1
	var stream := _stream(paths[vi])
	if stream == null:
		return null
	var bus: String = def.get("bus", "SFX")
	var player: Node
	if world_pos == null or bus == "UI":
		player = _pick(_pool_ui if bus == "UI" else _pool2d, sfx_name, int(def.get("cap", 3)))
	else:
		player = _pick(_pool3d, sfx_name, int(def.get("cap", 3)))
		var p3 := player as AudioStreamPlayer3D
		p3.global_position = world_pos
		p3.unit_size = float(def.get("unit", 10.0))
		p3.max_distance = float(def.get("range", 120.0))
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE if bool(def.get("sq", false)) \
			else AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	var pitch := float(def.get("pitch", 0.0))
	player.set("stream", stream)
	player.set("volume_db", float(def.get("vol", 0.0)) + volume_db)
	player.set("pitch_scale", 1.0 + (rng.randf_range(-pitch, pitch) if pitch > 0.0 else 0.0))
	player.call("play")
	_voice[player.get_instance_id()] = {"name": sfx_name, "start": now}
	_last_start[sfx_name] = now
	_last_var[sfx_name] = vi
	return player


## Footstep material for a World.Ground value (or GROUND_WOOD). wet: it is raining,
## so bare earth turns to mud.
static func footstep_material(ground: int, wet: bool = false) -> String:
	match ground:
		World.Ground.GRASS, World.Ground.MEADOW:
			return "grass"
		World.Ground.DIRT, World.Ground.FIELD:
			return "mud" if wet else "dirt"
		World.Ground.ROAD_DIRT:
			return "mud" if wet else "gravel"
		World.Ground.ROCK, World.Ground.ROAD_PAVED:
			return "concrete"
		World.Ground.SAND:
			return "sand"
		World.Ground.WATER:
			return "shallow_water"
		World.Ground.FOREST_FLOOR:
			return "undergrowth"
		GROUND_WOOD:
			return "wood"
	return "grass"


## The synthesised step used when the pack lacks a material.
static func footstep_fallback(material: String) -> String:
	return "footstep_grass" if material in ["grass", "dirt", "mud", "undergrowth", "sand", "shallow_water"] \
		else "footstep_path"


## Counts the imported licensed footsteps per material and gait.
func scan_footsteps() -> void:
	_fs_count.clear()
	for m in FOOTSTEP_MATERIALS:
		for g in FOOTSTEP_GAITS:
			var n := 0
			while n < FOOTSTEP_MAX_VARIANTS and ResourceLoader.exists(FOOTSTEP_DIR + "%s_%s_%02d.ogg" % [m, g, n + 1]):
				n += 1
			_fs_count["%s_%s" % [m, g]] = n


func footsteps_licensed() -> bool:
	for k in _fs_count:
		if int(_fs_count[k]) > 0:
			return true
	return false


## One foot-plant of a villager. pos: world position (m) of the foot; ground: the
## World.Ground under it (GROUND_WOOD for bridges/floors); gait: "walk", "run",
## "sprint" or "sneak". Picks a licensed step for the material (never the same
## variant twice in a row) or the synthesised one, with a little pitch and
## volume spread. Steps farther than FOOTSTEP_RANGE from the listener, or beyond
## FOOTSTEP_CAP sounding steps, are skipped. Returns the player or null.
func footstep(pos: Vector3, ground: int, gait: String = "walk") -> Node:
	if _listener.is_current() and pos.distance_to(_listener.global_position) > FOOTSTEP_RANGE:
		return null
	var playing := 0
	var free: AudioStreamPlayer3D = null
	for p in _pool3d:
		if p.playing:
			if str(_voice.get(p.get_instance_id(), {}).get("name", "")).begins_with("step:"):
				playing += 1
		elif free == null:
			free = p
	if playing >= FOOTSTEP_CAP or free == null:
		return null
	var now := _now()
	if now - _fs_last_ms < FOOTSTEP_GAP_MS:
		return null
	_fs_last_ms = now
	var material := footstep_material(ground, float(_amb_ctx.get("rain", 0.0)) > 0.4)
	var g := "run" if gait == "run" or gait == "sprint" else "walk"
	var key := "%s_%s" % [material, g]
	var n: int = int(_fs_count.get(key, 0))
	var stream: AudioStream = null
	if n > 0:
		var last := int(_fs_last.get(key, 0))
		var v := rng.randi_range(1, n)
		if n > 1 and last > 0:
			v = rng.randi_range(1, n - 1)
			if v >= last:
				v += 1
		_fs_last[key] = v
		stream = _stream(FOOTSTEP_DIR + "%s_%02d.ogg" % [key, v])
	if stream == null:
		var paths := sfx_paths(footstep_fallback(material))
		var v := rng.randi_range(0, paths.size() - 1)
		stream = _stream(paths[v])
		if stream == null:
			return null
	free.global_position = pos
	free.unit_size = FOOTSTEP_UNIT
	free.max_distance = FOOTSTEP_RANGE
	free.stream = stream
	free.volume_db = float(FOOTSTEP_GAIT_DB.get(gait, 0.0)) + rng.randf_range(-FOOTSTEP_VOL, FOOTSTEP_VOL)
	free.pitch_scale = 1.0 + rng.randf_range(-FOOTSTEP_PITCH, FOOTSTEP_PITCH)
	free.play()
	_voice[free.get_instance_id()] = {"name": "step:" + key, "start": now}
	return free


## Work-hit thinning (WORK_* constants): random skip, one hit per cell per
## 0.6-1.2 s, at most WORK_CAP at once.
func _work_ok(world_pos: Variant, now: int) -> bool:
	if work_skip > 0.0 and rng.randf() < work_skip:
		return false
	var key := "-"
	if world_pos is Vector3:
		var v: Vector3 = world_pos
		key = "%d,%d" % [floori(v.x / WORK_CELL), floori(v.z / WORK_CELL)]
	if now < int(_work_next.get(key, 0)):
		return false
	var playing := 0
	for p in _pool3d:
		if p.playing and SFX.get(str(_voice.get(p.get_instance_id(), {}).get("name", "")), {}).get("work", false):
			playing += 1
	for p in _pool2d:
		if p.playing and SFX.get(str(_voice.get(p.get_instance_id(), {}).get("name", "")), {}).get("work", false):
			playing += 1
	if playing >= WORK_CAP:
		return false
	if _work_next.size() > 256:
		for k in _work_next.keys():
			if int(_work_next[k]) < now:
				_work_next.erase(k)
	_work_next[key] = now + int(rng.randf_range(WORK_INTERVAL.x, WORK_INTERVAL.y) * 1000.0)
	return true


## UI sound (never positional).
func play_ui(sfx_name: String) -> Node:
	return play_sfx(sfx_name, null)


## Voice choice: restart the oldest voice of this name when it is at its cap,
## else a free voice, else steal the oldest voice in the pool.
func _pick(pool: Array, sfx_name: String, cap: int) -> Node:
	var same: Array = []
	var oldest: Node = pool[0]
	var oldest_t := 1 << 62
	for p in pool:
		var v: Dictionary = _voice.get(p.get_instance_id(), {})
		var playing: bool = p.call("is_playing")
		if playing and v.get("name", "") == sfx_name:
			same.append(p)
		var st: int = int(v.get("start", -1)) if playing else -1
		if st < oldest_t:
			oldest_t = st
			oldest = p
	if same.size() >= cap and cap > 0:
		var first: Node = same[0]
		for p in same:
			if int(_voice[p.get_instance_id()]["start"]) < int(_voice[first.get_instance_id()]["start"]):
				first = p
		return first
	return oldest


func _to_world(pos: Variant) -> Variant:
	if pos is Vector3:
		return pos
	if pos is Vector2:
		var game := get_node_or_null("/root/Game")
		var w: Variant = game.get("world") if game and "world" in game else null
		if w != null and w is Object and (w as Object).has_method("tile_to_world"):
			return (w as Object).call("tile_to_world", pos)
		var t: Vector2 = pos
		return Vector3(t.x * 2.0 + 1.0, 0.0, t.y * 2.0 + 1.0)
	return null


## Starts (or moves) a looping positional sound under a caller-chosen key, e.g.
## start_loop("site:42", "construction_loop", pos). At most MAX_LOOPS run; a new
## one replaces the loop farthest from the listener.
func start_loop(key: String, sfx_name: String, pos: Variant = null) -> void:
	var world_pos: Variant = _to_world(pos)
	if _loops.has(key):
		var existing: Node = _loops[key]
		if world_pos != null and existing is AudioStreamPlayer3D:
			(existing as AudioStreamPlayer3D).global_position = world_pos
		return
	var paths := sfx_paths(sfx_name)
	if paths.is_empty():
		return
	var stream := _stream(paths[0], true)
	if stream == null:
		return
	if _loops.size() >= MAX_LOOPS:
		var far_key := ""
		var far_d := -1.0
		for k in _loops:
			var n: Node = _loops[k]
			var d := 0.0
			if n is AudioStreamPlayer3D:
				d = (n as AudioStreamPlayer3D).global_position.distance_to(_listener.global_position)
			if d > far_d:
				far_d = d
				far_key = k
		stop_loop(far_key)
	var def: Dictionary = SFX.get(sfx_name, {})
	var player: Node
	if world_pos == null:
		var p2 := AudioStreamPlayer.new()
		p2.bus = "SFX"
		player = p2
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = "SFX"
		p3.unit_size = float(def.get("unit", 10.0))
		p3.max_distance = float(def.get("range", 120.0))
		p3.attenuation_filter_cutoff_hz = 6000.0
		if bool(def.get("sq", false)):
			p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		player = p3
	add_child(player)
	if world_pos != null:
		(player as AudioStreamPlayer3D).global_position = world_pos
	player.set("stream", stream)
	player.set("volume_db", float(def.get("vol", 0.0)))
	# start at a random point so several sites don't hammer in unison
	var length := stream.get_length()
	player.call("play", rng.randf_range(0.0, length) if length > 0.0 else 0.0)
	_loops[key] = player


func stop_loop(key: String) -> void:
	if not _loops.has(key):
		return
	var n: Node = _loops[key]
	_loops.erase(key)
	n.call("stop")
	n.queue_free()


func stop_all_loops() -> void:
	for k in _loops.keys():
		stop_loop(k)


## Places the 3D listener. cam: camera Vector3 position or Transform3D; focus:
## optional ground point the camera looks at (the ear is moved EAR_LERP toward it,
## so a zoomed-out camera still hears the village it looks at).
func set_camera(cam: Variant, focus: Variant = null) -> void:
	var xf := Transform3D.IDENTITY
	if cam is Transform3D:
		xf = cam
	elif cam is Vector3:
		xf.origin = cam
	else:
		return
	if focus is Vector3:
		xf.origin = xf.origin.lerp(focus, EAR_LERP)
	if not _listener.is_current():
		_listener.make_current()
	_listener.global_transform = xf


# --------------------------------------------------------------------------- music

## Checks which licensed pack tracks are imported. Called at startup; call again
## after importing the pack while the game runs.
func scan_licensed() -> void:
	_licensed.clear()
	for m in MEDIEVAL:
		for e in MEDIEVAL[m]:
			_licensed[e[0]] = ResourceLoader.exists(LICENSED_DIR + "%s.ogg" % e[0])


func licensed_available() -> bool:
	for k in _licensed:
		if _licensed[k]:
			return true
	return false


## For the settings screen: [{"id", "name", "available"}] per style.
func music_styles() -> Array:
	var out: Array = []
	for st in STYLES:
		out.append({"id": st, "name": STYLE_NAMES[st], "available": st != "medieval" or licensed_available()})
	return out


## Switches between the licensed pack ("medieval") and the original score
## ("original"). The playing track crossfades at once; the choice is saved in
## user://settings.cfg [audio] music_style.
func set_music_style(style: String, save: bool = true) -> void:
	if not STYLES.has(style):
		return
	var changed := style != music_style
	music_style = style
	if save and persist:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS_PATH)   # keep everyone else's sections
		cfg.set_value("audio", "music_style", style)
		cfg.save(SETTINGS_PATH)
	if changed and _active >= 0:
		_start_track(_pick_track(_effective_mood()), MUSIC_FADE)


func _load_style() -> String:
	var settings := get_node_or_null("/root/Settings")
	if settings and "music_style" in settings and STYLES.has(str(settings.get("music_style"))):
		return str(settings.get("music_style"))
	var pref: Variant = _prefs.call("get_value", "audio", "music_style") if _prefs else null
	if pref is String and STYLES.has(pref):
		return pref
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var v: Variant = cfg.get_value("audio", "music_style", "")
		if v is String and STYLES.has(v):
			return v
	return "medieval"


## Explicit mood ("menu", "morning", "day", "evening", "night"; "" stops the music).
## A playing track gives way at once when the menu is involved; otherwise only
## after it has played MIN_PLAY seconds (checked every frame), so the fast game
## clock doesn't reshuffle the music every minute.
func set_music_mood(new_mood: String, fade: float = MUSIC_FADE) -> void:
	if new_mood == mood:
		return
	var old := mood
	mood = new_mood
	if mood == "" or not MUSIC.has(mood):
		_fade_out_music(fade)
		_track = ""
		_track_path = ""
		_gap_left = 0.0
		_override = ""
		return
	if _active >= 0 and _music[_active].playing:
		if old == "menu" or mood == "menu" or _track_time >= MIN_PLAY:
			_start_track(_pick_track(_effective_mood()), fade)
	else:
		_gap_left = minf(_gap_left, MOOD_GAP) if _gap_left > 0.0 else FIRST_GAP


## Hour 0..24 from the world clock: picks the music mood and crossfades the
## day/night ambience. The first call after the menu counts as entering a world.
func set_time_of_day(h: float) -> void:
	if hour < 0.0:
		_first_in_world = true
		if mood == "menu":
			set_music_mood("")
	hour = fposmod(h, 24.0)
	if mood != "menu":
		set_music_mood(mood_for_hour(hour))


## Back to the main menu: ambience fades out (until the next set_time_of_day),
## construction loops stop and the menu theme takes over.
func leave_world() -> void:
	hour = -1.0
	_override = ""
	_celebrate_in = -1.0
	stop_all_loops()
	set_music_mood("menu")


## A world was entered: hand the music over to the clock (set_time_of_day does
## this by itself on its first call).
func enter_world() -> void:
	_first_in_world = true
	if mood == "menu":
		set_music_mood("")


func stop_music(fade: float = MUSIC_FADE) -> void:
	set_music_mood("", fade)


## Name of the playing (or last chosen) track: "day", "july_loop", ...
func current_track() -> String:
	return _track


## A festive track from the pack (festival, tier-up) that interrupts the clock's
## music for one pass. prefer: a track name from MEDIEVAL["celebration"].
## Returns false (nothing happens) with the original score or without the pack.
func celebrate(prefer: String = "") -> bool:
	if music_style != "medieval" or mood == "" or mood == "menu":
		return false
	var list := select_playlist("celebration", music_style, _licensed)
	if list.is_empty():
		return false
	_override = "celebration"
	var path := ""
	for e in list:
		if str(e[0]).get_file().get_basename() == prefer:
			path = str(e[0])
	_start_track(path if path != "" else _pick_track("celebration"), MUSIC_FADE * 0.5)
	return true


func _effective_mood() -> String:
	return _override if _override != "" else mood


func _pick_track(for_mood: String) -> String:
	var list := select_playlist(for_mood, music_style, _licensed)
	if list.is_empty():
		return ""
	if _first_in_world and for_mood != "menu":
		_first_in_world = false
		for e in list + select_playlist("day", music_style, _licensed):
			if str(e[0]).get_file().get_basename() == MAIN_TRACK:
				return str(e[0])
	return pick_weighted(list, str(_last_track.get(for_mood, "")), rng.randf())


func _start_track(path: String, fade: float) -> void:
	if path == "":
		return
	var em := _effective_mood()
	var is_loop := path.get_file().get_basename().ends_with("_loop")
	var stream := _stream(path, is_loop)
	_last_track[em] = path
	_track_path = path
	_track = path.get_file().get_basename()
	_track_mood = em
	_track_time = 0.0
	_track_loop = is_loop
	_track_len = stream.get_length() if stream else 0.0
	music_changed.emit(_track)
	if stream == null:
		_gap_left = MUSIC_GAP.x
		return
	var nxt := 0 if _active != 0 else 1
	if _active < 0 and _music[0].playing:
		# both free: take the quieter one (the other may still be fading out)
		nxt = 1 if _music_level[1] < _music_level[0] or not _music[1].playing else 0
	if _active >= 0:
		_music_dir[_active] = -1.0
		_music_fade[_active] = maxf(fade, 0.001)
	_music[nxt].stream = stream
	_music_level[nxt] = 0.0 if fade > 0.0 else 1.0
	_music_dir[nxt] = 1.0
	_music_fade[nxt] = maxf(fade, 0.001)
	_music[nxt].play()
	_active = nxt
	_apply_music_volume()


func _fade_out_music(fade: float) -> void:
	for i in 2:
		if _music[i].playing:
			_music_dir[i] = -1.0
			_music_fade[i] = maxf(fade, 0.001)
	_active = -1


## The current track is over (natural end, or a loop's tail fade): silence, then
## the next track. A celebration returns to the clock's mood quickly.
func _track_done() -> void:
	_active = -1
	if mood == "":
		return
	if _override != "":
		_override = ""
		_gap_left = CELEBRATION_GAP
	else:
		_gap_left = MENU_GAP if mood == "menu" else rng.randf_range(MUSIC_GAP.x, MUSIC_GAP.y)


func _on_music_finished(i: int) -> void:
	if i != _active:
		return
	_music_level[i] = 0.0
	_music_dir[i] = 0.0
	_track_done()


func _update_music(delta: float) -> void:
	for i in 2:
		if _music_dir[i] != 0.0:
			_music_level[i] = clampf(_music_level[i] + _music_dir[i] * delta / _music_fade[i], 0.0, 1.0)
			if _music_level[i] >= 1.0 and _music_dir[i] > 0.0:
				_music_dir[i] = 0.0
			elif _music_level[i] <= 0.0 and _music_dir[i] < 0.0:
				_music_dir[i] = 0.0
				_music[i].stop()
	if _celebrate_in >= 0.0:
		_celebrate_in -= delta
		if _celebrate_in < 0.0:
			celebrate(_celebrate_first)
	if _active >= 0:
		_track_time += delta
		var want := _effective_mood()
		if want != _track_mood and _track_time >= MIN_PLAY:
			_start_track(_pick_track(want), MUSIC_FADE)
		elif _track_loop and _track_len > LOOP_TAIL * 2.0 and _track_time >= _track_len - LOOP_TAIL:
			# one pass of a seamless loop: fade out across its loop point
			_music_dir[_active] = -1.0
			_music_fade[_active] = LOOP_TAIL
			_track_done()
	elif mood != "" and _gap_left > 0.0:
		_gap_left -= delta
		if _gap_left <= 0.0:
			_gap_left = 0.0
			_start_track(_pick_track(_effective_mood()), 2.0)


func _apply_music_volume() -> void:
	var duck := duck_db_at(_duck_t, _duck_hold) if _duck_t >= 0.0 else 0.0
	for i in 2:
		var g := sin(clampf(_music_level[i], 0.0, 1.0) * PI * 0.5)
		_music[i].volume_db = maxf(SILENT_DB, linear_to_db(g) + duck) if g > 0.0001 else SILENT_DB


## Plays a short musical cue on the Music bus and ducks music and ambience under it.
func play_stinger(stinger_name: String) -> bool:
	var now := _now()
	if _stinger_last.has(stinger_name) and now - int(_stinger_last[stinger_name]) < STINGER_REPEAT_MS:
		return false
	if _stinger.playing:
		return false
	var stream := _stream(ROOT + "music/%s.ogg" % stinger_name)
	if stream == null:
		return false
	_stinger_last[stinger_name] = now
	_stinger.stream = stream
	_stinger.play()
	_duck_t = 0.0
	_duck_hold = maxf(0.0, stream.get_length() - DUCK_ATTACK - 1.0)
	return true


# --------------------------------------------------------------------------- ambience

## Sets context levels (0..1) for ambience layers: day, night, river, village,
## rain, wind. Keys left out keep their value. day/night are further weighted by
## the hour (set_time_of_day); ambience stays silent until an hour is set.
func set_ambience(levels: Dictionary, fade: float = AMBIENCE_FADE) -> void:
	for k in levels:
		if _amb_ctx.has(k):
			_amb_ctx[k] = clampf(float(levels[k]), 0.0, 1.0)
		else:
			push_warning("Audio: unknown ambience layer '%s'" % k)
	_amb_fade = maxf(fade, 0.001)


func ambience_levels() -> Dictionary:
	return _amb_level.duplicate()


func _update_ambience(delta: float) -> void:
	var targets := ambience_targets(_amb_ctx, hour)
	var duck := duck_db_at(_duck_t, _duck_hold, DUCK_AMBIENCE_DB) if _duck_t >= 0.0 else 0.0
	for layer in AMBIENCE:
		var target: float = targets[layer]
		var cur: float = _amb_level.get(layer, 0.0)
		var step := delta / _amb_fade
		cur = minf(target, cur + step) if cur < target else maxf(target, cur - step)
		_amb_level[layer] = cur
		var p: AudioStreamPlayer = _amb_players.get(layer)
		if cur > 0.0001:
			if p == null:
				var stream := _stream(ROOT + "ambience/%s.ogg" % layer, true)
				if stream == null:
					continue
				p = AudioStreamPlayer.new()
				p.bus = "Ambience"
				p.stream = stream
				add_child(p)
				_amb_players[layer] = p
				var length := stream.get_length()
				p.play(rng.randf_range(0.0, length) if length > 0.0 else 0.0)
			# equal-power feel: amplitude follows sin of the linear level
			p.volume_db = linear_to_db(sin(cur * PI * 0.5)) + duck
		elif p != null:
			p.stop()
			p.queue_free()
			_amb_players.erase(layer)


# --------------------------------------------------------------------------- events

## Turns a game event into sounds (EVENTS table). data may hold "pos" (Vector3
## world or Vector2 tile) for the positional part.
func on_event(kind: String, data: Dictionary = {}) -> void:
	if not EVENTS.has(kind):
		return
	var e: Dictionary = EVENTS[kind]
	if kind == "festival" and celebrate("newport_loop"):
		pass   # the pack's festive track replaces the original stinger (different key)
	elif kind == "tier_up" and e.has("stinger"):
		# fanfare first, then (with the pack) a grand track once the music is free again
		if play_stinger(e["stinger"]) and music_style == "medieval":
			_celebrate_in = maxf(0.0, _duck_hold)
			_celebrate_first = "kingdom_loop"
	elif e.has("stinger"):
		play_stinger(e["stinger"])
	if e.has("sfx"):
		play_sfx(e["sfx"], data.get("pos"))


# --------------------------------------------------------------------------- frame update

func advance(delta: float) -> void:
	_update_music(delta)
	# ducking
	if _duck_t >= 0.0:
		_duck_t += delta
		if _duck_t > DUCK_ATTACK + _duck_hold + DUCK_RELEASE:
			_duck_t = -1.0
	_apply_music_volume()
	_update_ambience(delta)
