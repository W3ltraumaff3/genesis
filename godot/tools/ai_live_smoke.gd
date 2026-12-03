extends SceneTree
## Live smoke test of the AI layer against a real model server. NOT run in CI.
## Take the GPU lock first (docs/specs/README.md §5) and unload the model
## afterwards (`ollama stop <model>`).
##
##   godot --headless --path godot -s res://tools/ai_live_smoke.gd
##   godot ... -s res://tools/ai_live_smoke.gd -- endpoint=http://127.0.0.1:11434 model=qwen3.5:9b-q4_K_M
##   godot ... -s res://tools/ai_live_smoke.gd -- preview     (no network: prompts + fallbacks only)
##
## Checks: model discovery, a warm-up dialogue, two players chatting at once
## (fair share, player-first), backstory, petition and chronicle through the
## scheduler, JSON validation of every answer. Exit code 1 if a live answer
## had to fall back.

var ai: Node
var world: World
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name + "="):
			return a.trim_prefix(name + "=")
	return fallback


func _run() -> void:
	_build_world()
	if OS.get_cmdline_user_args().has("preview"):
		_preview()
		quit(0)
		return
	ai = load("res://src/autoload/ai.gd").new()
	ai.name = "Ai"
	ai.host_override = 1
	root.add_child(ai)
	var endpoint := _arg("endpoint", "http://127.0.0.1:11434")
	var model := _arg("model", "qwen3.5:9b-q4_K_M")
	ai.configure({"provider": _arg("provider", "ollama"), "endpoint": endpoint, "model": model,
			"profile": _arg("profile", "sameMachinePlayerFirst"), "allow_background_headless": true})
	print("== AI live smoke: %s @ %s" % [model, endpoint])

	var conn: Dictionary = await ai.check_connection()
	var models: Array[String] = []
	models.assign(conn["models"])
	print("connection: %s in %d ms; models: %s" % ["ok" if conn["ok"] else str(conn["error"]), conn["latency_ms"], ", ".join(models)])
	if not conn["ok"]:
		printerr("FAIL endpoint unreachable: %s" % conn["error"])
		ai.queue_free()
		quit(1)
		return
	if not models.has(model):
		failures.append("model %s not listed" % model)

	var warm := await _timed(ai.dialogue(world, 3, "Good morning, Mara. Are you awake?", 1))
	print("\n[warm-up, includes model load] %d ms (%s)\n  Mara: %s" % [warm["ms"], warm["source"], warm["text"]])

	# Two players chat at the same time: player 1 asks three villagers,
	# player 2 asks one. Fair share serves player 2 second, not fourth.
	var asks := [
		[1, 3, "How is your family doing?"],
		[1, 4, "What do you think of the new cottage?"],
		[1, 5, "Do you like living here?"],
		[2, 8, "Is the farm feeding everyone?"],
	]
	var tickets: Array = []
	var started := Time.get_ticks_msec()
	for a in asks:
		tickets.append([a, ai.dialogue(world, a[1], a[2], a[0]), started])
	print("\n[4 concurrent player chats, 2 players]")
	var order: Array[String] = []
	var latencies: Array[int] = []
	for entry in tickets:
		var t: AiTicket = entry[1]
		t.completed.connect(func(_ok: bool, _text: String, _err: String) -> void:
			order.append("p%d:%s" % [t.player_id, world.people[entry[0][1]].first_name]))
	for entry in tickets:
		var r := await _timed(entry[1], entry[2])
		var who: Person = world.people[entry[0][1]]
		latencies.append(int(r["ms"]))
		print("  p%d -> %s (%s, %d ms since submit, model %d ms)\n    god: %s\n    %s: %s" % [entry[0][0], who.first_name, r["source"], r["ms"], r["latency_ms"], entry[0][2], who.first_name, r["text"]])
	print("  completion order: %s" % ", ".join(order))
	if order.size() >= 2 and not order[1].begins_with("p2"):
		failures.append("fair share: player 2 was not served second (%s)" % ", ".join(order))

	var story := await _timed(ai.backstory(world, 4))
	print("\n[backstory P1] %d ms (%s)\n  %s" % [story["ms"], story["source"], story["text"]])
	var plea := await _timed(ai.petition(world, 3, "hunger"))
	print("\n[petition P1] %d ms (%s)\n  %s" % [plea["ms"], plea["source"], plea["text"]])
	var news := await _timed(ai.chronicle(world, 1, ["Ben Miller was born to Mara and Tom", "The Baker cottage was finished on the river road",
			"Old Anna Miller died in her sleep", "The wheat harvest came in early"]))
	print("\n[chronicle P4] %d ms (%s)\n  %s" % [news["ms"], news["source"], news["text"]])

	var s: Dictionary = ai.status()
	print("\nstatus: starts %d/%d, tokens %d/%d, duty %.3f, last latency %s ms, last error %s, rejected %d" % [
			s["starts_last_hour"], s["max_starts_per_hour"], s["tokens_last_hour"], s["max_tokens_per_hour"],
			s["duty_fraction"], str(s["last_latency_ms"]), str(s["last_error"]), s["rejected_last_hour"]])
	latencies.sort()
	if not latencies.is_empty():
		print("chat latency since submit (4 queued at once): min %d ms, max %d ms" % [latencies[0], latencies[-1]])
	if failures.is_empty():
		print("\nLIVE SMOKE OK")
	else:
		for f in failures:
			printerr("FAIL ", f)
	ai.queue_free()
	quit(0 if failures.is_empty() else 1)


func _timed(t: AiTicket, since := -1) -> Dictionary:
	var start := Time.get_ticks_msec() if since < 0 else since
	var r: Dictionary = await t.wait()
	r["ms"] = Time.get_ticks_msec() - start
	if r["source"] != "ai":
		failures.append("%s fell back: %s" % [t.purpose, r["error"]])
	return r


func _preview() -> void:
	var spec := AiPrompts.dialogue(world, 3, "How is your family doing?")
	print("== SYSTEM\n%s\n\n== PROMPT\n%s\n" % [spec["system"], spec["prompt"]])
	for id in [3, 4, 5, 7, 8]:
		var p: Person = world.people[id]
		print("-- %s %s" % [p.first_name, p.family_name])
		for q in ["How is your family doing?", "What is your work?", "Do you pray?", "How are you?", "Hello there"]:
			print("   %s -> %s" % [q, AiPrompts.dialogue_fallback(world, id, q)])
		print("   backstory: %s" % AiPrompts.backstory_fallback(world, id))
		print("   petition:  %s" % AiPrompts.petition_fallback(world, id, "hunger"))
	print("chronicle: %s" % AiPrompts.chronicle_fallback(world, 1, ["Ben Miller was born", "The wheat harvest came in early"]))


## A small valley: the Millers (three generations) and the Bakers.
func _build_world() -> void:
	world = World.new()
	world.tick = World.TICKS_PER_DAY * World.DAYS_PER_YEAR * 12 + 9 * 60
	var town := Town.new()
	town.id = world.new_id() # 1
	town.name = "Oakford"
	town.tier = Town.Tier.HAMLET
	world.towns[town.id] = town
	var miller := _household("Miller", "cottage", 14) # 2
	var mara := _person("Mara", "Miller", Person.Sex.FEMALE, Person.Stage.ADULT, 31, miller, "farmer") # 3
	var tom := _person("Tom", "Miller", Person.Sex.MALE, Person.Stage.ADULT, 34, miller, "builder") # 4
	var ella := _person("Ella", "Miller", Person.Sex.FEMALE, Person.Stage.CHILD, 8, miller, "") # 5
	mara.partner_id = tom.id
	tom.partner_id = mara.id
	ella.parent_ids = PackedInt32Array([mara.id, tom.id])
	mara.activity = "Hoeing the wheat field"
	tom.activity = "Raising the frame of the Baker cottage"
	ella.activity = "Chasing the geese"
	mara.needs["hunger"] = 28.0
	ella.needs["fun"] = 85.0
	tom.happiness = 78.0
	var baker := _household("Baker", "", 3) # 6
	var greta := _person("Greta", "Baker", Person.Sex.FEMALE, Person.Stage.ELDER, 66, baker, "baker") # 7
	var jon := _person("Jon", "Baker", Person.Sex.MALE, Person.Stage.ADULT, 40, baker, "farmer") # 8
	jon.parent_ids = PackedInt32Array([greta.id])
	greta.needs["faith"] = 90.0
	greta.activity = "Kneading dough"
	jon.needs["comfort"] = 20.0
	jon.activity = "Sleeping under the cart"
	for p in [mara, tom, ella, greta, jon]:
		p.town_id = town.id


func _household(name: String, home_type: String, purse: int) -> Household:
	var hh := Household.new()
	hh.id = world.new_id()
	hh.name = name
	hh.purse = purse
	if home_type != "":
		var s := Structure.new()
		s.id = 100 + hh.id
		s.type = home_type
		world.structures[s.id] = s
		hh.home_id = s.id
	world.households[hh.id] = hh
	return hh


func _person(first: String, family: String, sex: int, stage: int, age: int, hh: Household, profession: String) -> Person:
	var p := Person.new()
	p.id = world.new_id()
	p.first_name = first
	p.family_name = family
	p.sex = sex
	p.stage = stage
	p.birth_tick = world.tick - age * World.TICKS_PER_DAY * World.DAYS_PER_YEAR - 100
	p.household_id = hh.id
	p.profession = profession
	p.appearance_seed = p.id * 104729
	hh.member_ids.append(p.id)
	world.people[p.id] = p
	return p
