extends TestCase
## Audio autoload: headless boot, buses and defaults, every referenced file
## exists, missing files are harmless, crossfade/duck/day-night math, music and
## ambience state, voice caps and gaps, loops (docs/specs/audio.md §9).

const AREAS := ["audio"]
const AudioScript := preload("res://src/autoload/audio.gd")


class FakeClock extends RefCounted:
	var ms: int = 1_000_000

	func now() -> int:
		return ms


var audio: Node
var clock: FakeClock


func before_each() -> void:
	clock = FakeClock.new()
	audio = AudioScript.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(audio)
	audio.clock = clock.now
	audio.rng.seed = 7


func after_each() -> void:
	audio.free()


func test_loads_headless_and_creates_buses() -> void:
	for bus in ["Master", "Music", "Ambience", "SFX", "UI"]:
		assert_true(AudioServer.get_bus_index(bus) >= 0, "bus %s exists" % bus)
	for bus in ["Music", "Ambience", "SFX", "UI"]:
		var idx := AudioServer.get_bus_index(bus)
		assert_eq(AudioServer.get_bus_send(idx), &"Master", "%s sends to Master" % bus)
	# idempotent: a second call adds nothing
	var count := AudioServer.bus_count
	AudioScript.ensure_buses()
	assert_eq(AudioServer.bus_count, count, "ensure_buses is idempotent")


func test_bus_volumes_follow_defaults_or_settings() -> void:
	var settings := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")
	for key in AudioScript.DEFAULT_VOLUME:
		var expected: float = AudioScript.DEFAULT_VOLUME[key]
		if settings and ("volume_" + str(key)) in settings:
			expected = float(settings.get("volume_" + str(key)))
		assert_near(audio.get_volume(key), expected, 0.0001, "%s slider" % key)
		var idx := AudioServer.get_bus_index(AudioScript.BUS_OF[key])
		assert_near(AudioServer.get_bus_volume_db(idx), AudioScript.slider_to_db(expected), 0.01, "%s dB" % key)
	assert_near(AudioScript.slider_to_db(1.0), 0.0, 0.0001, "full slider is 0 dB")
	assert_near(AudioScript.slider_to_db(0.5), -12.04, 0.01, "half slider is -12 dB")
	assert_eq(AudioScript.slider_to_db(0.0), AudioScript.SILENT_DB, "zero slider is silent")


func test_settings_fields_override_defaults() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var real := root.get_node_or_null("Settings")
	if real:
		root.remove_child(real)
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar volume_music: float = 0.25\nvar volume_ui: float = 0.0\n"
	gs.reload()
	var fake: Node = gs.new()
	fake.name = "Settings"
	root.add_child(fake)
	audio.apply_settings()
	assert_near(audio.get_volume("music"), 0.25, 0.0001, "music from Settings")
	assert_near(audio.get_volume("sfx"), AudioScript.DEFAULT_VOLUME["sfx"], 0.0001, "sfx default")
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index("UI")), "ui muted at 0")
	fake.free()
	if real:
		root.add_child(real)
	audio.apply_settings()
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index("UI")), "ui unmuted again")


func test_every_referenced_sound_exists() -> void:
	var paths: PackedStringArray = AudioScript.all_paths()
	assert_true(paths.size() >= 60, "table lists the full set (%d)" % paths.size())
	for p in paths:
		assert_true(FileAccess.file_exists(p), "file %s" % p)
		assert_true(ResourceLoader.exists(p), "imported %s" % p)


func test_generator_hashes_cover_every_file() -> void:
	var f := FileAccess.open("res://tools/audio/pcm_hashes.json", FileAccess.READ)
	assert_true(f != null, "tools/audio/pcm_hashes.json exists")
	if f == null:
		return
	var hashes: Dictionary = JSON.parse_string(f.get_as_text())
	for p in AudioScript.all_paths():
		var rel := p.trim_prefix(AudioScript.ROOT)
		assert_true(hashes.has(rel), "generator hash for %s" % rel)
		assert_eq(str(hashes.get(rel, "")).length(), 64, "sha256 for %s" % rel)


func test_events_point_at_known_sounds() -> void:
	for kind in AudioScript.EVENTS:
		var e: Dictionary = AudioScript.EVENTS[kind]
		if e.has("sfx"):
			assert_true(AudioScript.SFX.has(e["sfx"]), "%s -> sfx %s" % [kind, e["sfx"]])
		if e.has("stinger"):
			assert_has(AudioScript.STINGERS, e["stinger"], "%s stinger" % kind)


func test_missing_and_unknown_sounds_are_harmless() -> void:
	assert_eq(audio.play_sfx("no_such_sound"), null, "unknown sfx is dropped")
	assert_eq(audio.play_sfx("construction_loop"), null, "loops only via start_loop")
	assert_eq(audio._stream("res://assets/audio/sfx/not_there.ogg"), null, "missing stream is null")
	assert_has(audio.missing, "res://assets/audio/sfx/not_there.ogg", "missing file is remembered")
	assert_false(audio.play_stinger("sting_not_there"), "missing stinger is skipped")
	audio.set_ambience({"lava": 1.0})
	audio.on_event("no_such_event", {})
	audio.start_loop("x", "no_such_loop", Vector3.ZERO)
	assert_eq(audio._loops.size(), 0, "unknown loop is not started")


func test_every_sound_plays_2d_3d_and_tile() -> void:
	for n in AudioScript.SFX:
		if str(n).ends_with("_loop"):
			continue
		clock.ms += 10_000
		assert_true(audio.play_sfx(n) != null, "%s plays" % n)
		clock.ms += 10_000
		assert_true(audio.play_sfx(n, Vector3(10, 2, 30)) != null, "%s plays at a position" % n)
		clock.ms += 10_000
		assert_true(audio.play_sfx(n, Vector2(5, 7)) != null, "%s plays at a tile" % n)
	for kind in AudioScript.EVENTS:
		clock.ms += 30_000
		audio.on_event(kind, {"pos": Vector3(1, 0, 1)})
	audio.set_camera(Transform3D(Basis.IDENTITY, Vector3(0, 40, 20)), Vector3(0, 0, 0))
	assert_true(audio._listener.is_current(), "listener is current after set_camera")
	assert_near(audio._listener.global_position.y, 40.0 * (1.0 - AudioScript.EAR_LERP), 0.001, "ear moves toward focus")


func test_voice_cap_and_gap() -> void:
	var a: Node = audio.play_sfx("ui_click")
	assert_true(a != null, "first click plays")
	assert_eq(audio.play_sfx("ui_click"), null, "click inside its gap is dropped")
	clock.ms += 31
	assert_true(audio.play_sfx("ui_click") != null, "click after the gap plays")
	var players := {}
	for i in 10:
		clock.ms += 100
		var p: Node = audio.play_sfx("hammer", Vector3(i, 0, 0))
		players[p.get_instance_id()] = true
	assert_true(players.size() <= int(AudioScript.SFX["hammer"]["cap"]), "hammer never uses more than its cap")


func test_variants_do_not_repeat() -> void:
	var last := -1
	for i in 30:
		clock.ms += 1000
		audio.play_sfx("footstep_grass")
		var v: int = audio._last_var["footstep_grass"]
		assert_true(v != last, "variant changes every step")
		last = v


func test_crossfade_math() -> void:
	var g0: Vector2 = AudioScript.crossfade_gains(0.0)
	var g1: Vector2 = AudioScript.crossfade_gains(1.0)
	assert_near(g0.x, 1.0, 0.0001, "start: out full")
	assert_near(g0.y, 0.0, 0.0001, "start: in silent")
	assert_near(g1.x, 0.0, 0.0001, "end: out silent")
	assert_near(g1.y, 1.0, 0.0001, "end: in full")
	for i in 11:
		var g: Vector2 = AudioScript.crossfade_gains(i / 10.0)
		assert_near(g.x * g.x + g.y * g.y, 1.0, 0.0001, "equal power at %d/10" % i)
	assert_near(AudioScript.crossfade_gains(0.5).x, sqrt(0.5), 0.0001, "midpoint -3 dB")


func test_duck_envelope() -> void:
	assert_eq(AudioScript.duck_db_at(-1.0, 2.0), 0.0, "no duck before start")
	assert_near(AudioScript.duck_db_at(AudioScript.DUCK_ATTACK * 0.5, 2.0), AudioScript.DUCK_DB * 0.5, 0.001, "attack ramp")
	assert_near(AudioScript.duck_db_at(AudioScript.DUCK_ATTACK + 1.0, 2.0), AudioScript.DUCK_DB, 0.001, "hold")
	var mid := AudioScript.DUCK_ATTACK + 2.0 + AudioScript.DUCK_RELEASE * 0.5
	assert_near(AudioScript.duck_db_at(mid, 2.0), AudioScript.DUCK_DB * 0.5, 0.001, "release ramp")
	assert_eq(AudioScript.duck_db_at(100.0, 2.0), 0.0, "released")


func test_time_of_day_mapping() -> void:
	assert_eq(AudioScript.mood_for_hour(6.0), "morning")
	assert_eq(AudioScript.mood_for_hour(12.0), "day")
	assert_eq(AudioScript.mood_for_hour(18.5), "evening")
	assert_eq(AudioScript.mood_for_hour(23.0), "night")
	assert_eq(AudioScript.mood_for_hour(2.0), "night")
	assert_eq(AudioScript.mood_for_hour(26.0), "night", "wraps")
	assert_near(AudioScript.day_weight(12.0), 1.0)
	assert_near(AudioScript.day_weight(0.0), 0.0)
	assert_near(AudioScript.day_weight(5.5), 0.5, 0.001, "dawn midpoint")
	assert_near(AudioScript.day_weight(20.0), 0.5, 0.001, "dusk midpoint")
	var prev := 0.0
	for i in 21:
		var w: float = AudioScript.day_weight(4.5 + i * 0.1)
		assert_true(w >= prev - 0.000001, "dawn rises monotonically")
		prev = w
	var t: Dictionary = AudioScript.ambience_targets({"day": 1.0, "night": 1.0, "rain": 1.0, "river": 0.5}, 12.0)
	assert_near(t["day"], 0.3, 0.001, "birds quieter in rain")
	assert_near(t["night"], 0.0, 0.001, "no night at noon")
	assert_near(t["river"], 0.5, 0.001, "river as given")
	var off: Dictionary = AudioScript.ambience_targets({"day": 1.0, "night": 1.0, "river": 1.0}, -1.0)
	assert_near(off["day"] + off["night"] + off["river"], 0.0, 0.001, "silent before an hour is set")


func test_music_follows_mood_with_crossfade() -> void:
	audio.set_music_mood("menu")
	audio.advance(AudioScript.FIRST_GAP + 0.1)
	assert_eq(audio.current_track(), "menu", "menu theme starts after the first gap")
	var first: int = audio._active
	assert_true(first >= 0 and audio._music[first].playing, "a music player is playing")
	audio.set_music_mood("")
	audio.set_time_of_day(12.0)
	assert_eq(audio.mood, "day", "noon is day")
	audio.advance(AudioScript.MOOD_GAP + 0.1)
	assert_eq(audio.current_track(), "day", "day track after the mood gap")
	var a: int = audio._active
	audio.advance(5.0)
	assert_near(audio._music_level[a], 1.0, 0.001, "faded in")
	audio.set_time_of_day(18.0)
	assert_eq(audio.current_track(), "evening", "evening crossfades in at once")
	var b: int = audio._active
	assert_true(a != b, "the other player takes the new track")
	audio.advance(AudioScript.MUSIC_FADE * 0.5)
	var g: float = sin(audio._music_level[a] * PI * 0.5) ** 2 + sin(audio._music_level[b] * PI * 0.5) ** 2
	assert_near(g, 1.0, 0.01, "equal power during the crossfade")
	audio.advance(AudioScript.MUSIC_FADE)
	assert_near(audio._music_level[a], 0.0, 0.001, "old track faded out")
	assert_false(audio._music[a].playing, "old player stopped")


func test_stinger_ducks_music_and_limits_repeats() -> void:
	audio.set_time_of_day(12.0)
	audio.advance(AudioScript.FIRST_GAP + 0.1)
	audio.advance(AudioScript.MUSIC_FADE + 0.1)
	var a: int = audio._active
	var before: float = audio._music[a].volume_db
	assert_true(audio.play_stinger("sting_birth"), "stinger plays")
	audio.advance(AudioScript.DUCK_ATTACK + 0.2)
	assert_near(audio._music[a].volume_db, before + AudioScript.DUCK_DB, 0.05, "music ducked")
	audio._stinger.stop()
	clock.ms += 1000
	assert_false(audio.play_stinger("sting_birth"), "same stinger not repeated within 20 s")
	audio.advance(30.0)
	assert_near(audio._music[a].volume_db, before, 0.05, "duck released")


func test_ambience_crossfades_day_to_night() -> void:
	audio.set_ambience({"river": 1.0})
	audio.advance(1.0)
	assert_near(audio.ambience_levels().get("river", 0.0), 0.0, 0.001, "silent before the hour is set")
	audio.set_time_of_day(12.0)
	audio.advance(AudioScript.AMBIENCE_FADE * 0.5)
	assert_near(audio.ambience_levels()["day"], 0.5, 0.01, "day half way")
	assert_near(audio.ambience_levels()["river"], 0.5, 0.01, "river half way")
	audio.advance(AudioScript.AMBIENCE_FADE)
	assert_near(audio.ambience_levels()["day"], 1.0, 0.001, "day full")
	assert_true(audio._amb_players.has("day") and audio._amb_players.has("river"), "layers playing")
	audio.set_time_of_day(23.0)
	audio.advance(AudioScript.AMBIENCE_FADE + 0.1)
	assert_near(audio.ambience_levels()["day"], 0.0, 0.001, "day gone at night")
	assert_near(audio.ambience_levels()["night"], 1.0, 0.001, "night full")
	assert_false(audio._amb_players.has("day"), "silent layer is released")


func test_loops_start_move_cap_and_stop() -> void:
	audio.start_loop("site:1", "construction_loop", Vector3(0, 0, 0))
	audio.start_loop("site:1", "construction_loop", Vector3(4, 0, 0))
	assert_eq(audio._loops.size(), 1, "same key reuses its loop")
	assert_near((audio._loops["site:1"] as Node3D).global_position.x, 4.0, 0.001, "loop moved")
	for i in 12:
		audio.start_loop("site:%d" % (i + 2), "construction_loop", Vector2(i, i))
	assert_eq(audio._loops.size(), AudioScript.MAX_LOOPS, "loop count capped")
	audio.stop_all_loops()
	assert_eq(audio._loops.size(), 0, "all loops stopped")


func test_enter_and_leave_world() -> void:
	audio.set_music_mood("menu")
	audio.set_time_of_day(12.0)
	assert_eq(audio.mood, "menu", "the clock does not override the menu")
	audio.enter_world()
	audio.set_time_of_day(12.0)
	assert_eq(audio.mood, "day", "after enter_world the clock drives the mood")
	audio.start_loop("site:1", "construction_loop", Vector3.ZERO)
	audio.advance(AudioScript.AMBIENCE_FADE + 0.1)
	assert_near(audio.ambience_levels()["day"], 1.0, 0.001, "day ambience in the world")
	audio.leave_world()
	assert_eq(audio.mood, "menu", "menu theme again")
	assert_eq(audio._loops.size(), 0, "loops stopped")
	audio.advance(AudioScript.AMBIENCE_FADE + 0.1)
	assert_near(audio.ambience_levels()["day"], 0.0, 0.001, "ambience faded out")
