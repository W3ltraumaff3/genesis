extends TestCase
## Save header (world_info without decoding), old save versions, and the
## difficulty chosen when a world is created (replayable).

const AREAS := ["sim", "econ"]

const SAVE := "res://src/autoload/save.gd"
const GAME := "res://src/autoload/game.gd"


func test_world_info_reads_the_header() -> void:
	var save: Node = load(SAVE).new()
	save.persist = false
	var w := SimSetup.start_new_world(192, 81, "solo", [1], "wagon", "hard")
	Sim.run(w, 100)
	assert_eq(save.save_world("Green Hollow", w), OK, "saved")
	var info: Dictionary = save.world_info("Green Hollow")
	assert_eq(str(info["title"]), "Green Hollow", "display title")
	assert_eq(str(info["mode"]), "solo", "mode")
	assert_eq(int(info["size"]), 192, "size")
	assert_eq(int(info["towns"]), 1, "towns")
	assert_eq(int(info["people"]), w.people.size(), "people")
	assert_eq(int(info["tick"]), w.tick, "tick")
	assert_eq(str(info["difficulty"]), "hard", "difficulty")
	assert_true(int(info["modified"]) > 0 and int(info["bytes"]) > 100, "date and size")
	assert_true(save.world_info("missing").is_empty(), "missing save")
	# Only the first bytes are needed for the header.
	var bytes: PackedByteArray = load(SAVE).to_bytes(w, {}, "Green Hollow")
	var n := int(bytes.decode_u32(8))
	var head: Dictionary = load(SAVE).header_from_bytes(bytes.slice(0, 12 + n))
	assert_eq(int(head["people"]), w.people.size(), "header from a prefix")
	var back: World = save.load_world("Green Hollow")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "the world still loads")
	save.free()


func test_version_one_saves_still_load() -> void:
	var w := SimSetup.start_new_world(192, 82, "solo", [1], "wagon")
	Sim.run(w, 50)
	var out := "GNSW".to_ascii_buffer()
	var sb := var_to_bytes({"mode": "solo"})
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, 1)
	head.encode_u32(4, sb.size())
	out.append_array(head)
	out.append_array(sb)
	out.append_array(SimCodec.encode(w))
	var script: GDScript = load(SAVE)
	var back: World = script.from_bytes(out)
	assert_true(back != null, "v1 decoded")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "same world")
	assert_eq(str(script.session_from_bytes(out).get("mode", "")), "solo", "v1 session")
	assert_true(script.header_from_bytes(out).is_empty(), "no header in v1")
	var save: Node = script.new()
	save.persist = false
	save._memory["old"] = out
	var info: Dictionary = save.world_info("old")
	assert_eq(int(info["tick"]), w.tick, "info by decoding an old save")
	save.free()


func test_difficulty_at_creation_is_replayable() -> void:
	var a := SimSetup.start_new_world(192, 83, "solo", [1], "wagon", "gentle")
	assert_eq(a.difficulty, "gentle", "set at creation")
	var town: Town = a.towns[World.sorted_ids(a.towns)[0]]
	Sim.run(a, 300)
	assert_eq(SimTowns.stock(town, "tools"), 15, "gentle starting materials")
	assert_eq(str(a.command_log[0]["cmd"]["type"]), "configure_world", "logged for replays")
	var r: World = load(GAME).replay(192, 83, "solo", [1], "wagon", a.command_log, a.tick)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(a), "replay matches")
	# The New World dialog may set the field directly before the first tick.
	var b := SimSetup.start_new_world(192, 84, "solo", [1], "wagon")
	b.difficulty = "hard"
	Sim.run(b, 200)
	var rb: World = load(GAME).replay(192, 84, "solo", [1], "wagon", b.command_log, b.tick)
	assert_eq(rb.difficulty, "hard", "replay knows the difficulty")
	assert_eq(SimCodec.state_hash(rb), SimCodec.state_hash(b), "replay matches")
