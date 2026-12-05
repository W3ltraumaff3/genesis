extends SceneTree
## Live smoke test of the AI layer against a real model server. NOT run in CI.
## Take the GPU lock first (docs/specs/README.md §5) and unload the model
## afterwards (`ollama stop <model>`).
##
##   godot --headless --path godot -s res://tools/ai_live_smoke.gd
##   godot ... -s res://tools/ai_live_smoke.gd -- endpoint=http://127.0.0.1:11434 model=qwen3.5:9b-q4_K_M
##   godot ... -s res://tools/ai_live_smoke.gd -- preview     (no network: prompts + fallbacks only)
##   godot ... -s res://tools/ai_live_smoke.gd -- real [preview]  (villagers from a simulated big valley)
##
## Checks: model discovery, a warm-up dialogue, two players chatting at once
## (fair share, player-first), backstory, petition and chronicle through the
## scheduler, JSON validation of every answer, and the living villagers
## (ai.md §12, skip with `nolife`): a SIM prayer worded, thanks and a sigh, a
## life goal picked from the offer, a batch of speech bubbles. Exit code 1 if a live
## answer had to fall back.

var ai: Node
var world: World
var failures: Array[String] = []
## Villagers the smoke talks to: [parent, partner, child, homeless or other
## family, notable believer/doubter]; chronicle town and events.
var cast: Array[int] = [3, 4, 5, 8, 7]
var town_id: int = 1
var events: Array = ["Ben Miller was born to Mara and Tom", "The Baker cottage was finished on the river road",
		"Old Anna Miller died in her sleep", "The wheat harvest came in early"]
var petition_need: String = "hunger"


func _initialize() -> void:
	call_deferred("_run")


func _arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name + "="):
			return a.trim_prefix(name + "=")
	return fallback


func _run() -> void:
	if OS.get_cmdline_user_args().has("real"):
		_real_world()
	else:
		_build_world()
	if OS.get_cmdline_user_args().has("preview"):
		_preview()
		quit(0)
		return
	# Let the engine run a few frames after the (long, blocking) world build:
	# a probe started right after it failed to connect in 2-4 ms.
	for _i in 5:
		await process_frame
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

	var first: Person = world.people[cast[0]]
	var warm := await _timed(ai.dialogue(world, cast[0], "Good morning, %s. Are you awake?" % first.first_name, 1))
	print("\n[warm-up, includes model load] %d ms (%s)\n  %s: %s" % [warm["ms"], warm["source"], first.first_name, warm["text"]])

	# Two players chat at the same time: player 1 asks three villagers,
	# player 2 asks one. Fair share serves player 2 second, not fourth.
	var asks := [
		[1, cast[0], "How is your family doing?"],
		[1, cast[1], "What do you think of the village so far?"],
		[1, cast[2], "Do you like living here?"],
		[2, cast[3], "Is there enough food for everyone?"],
		[2, cast[4], "Do you still believe in me?"],
	]
	var tickets: Array = []
	var started := Time.get_ticks_msec()
	for a in asks:
		tickets.append([a, ai.dialogue(world, a[1], a[2], a[0]), started])
	print("\n[%d concurrent player chats, 2 players]" % asks.size())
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

	# Background purposes off by policy (ai_profiles.json background_purposes,
	# ai.md §12.1: prayers only) answer with their template and are not failures.
	var story := await _timed(ai.backstory(world, cast[1]), -1, ai.background_allowed("backstory"))
	print("\n[backstory P1] %d ms (%s)\n  %s" % [story["ms"], story["source"], story["text"]])
	var plea := await _timed(ai.petition(world, cast[3], petition_need))
	print("\n[petition P1] %d ms (%s)\n  %s" % [plea["ms"], plea["source"], plea["text"]])
	var news := await _timed(ai.chronicle(world, town_id, events), -1, ai.background_allowed("chronicle"))
	print("\n[chronicle P4] %d ms (%s)\n  %s" % [news["ms"], news["source"], news["text"]])

	if not OS.get_cmdline_user_args().has("nolife"):
		await _living()

	var s: Dictionary = ai.status()
	print("\nstatus: starts %d/%d, tokens %d/%d, duty %.3f, last latency %s ms, last error %s, rejected %d" % [
			s["starts_last_hour"], s["max_starts_per_hour"], s["tokens_last_hour"], s["max_tokens_per_hour"],
			s["duty_fraction"], str(s["last_latency_ms"]), str(s["last_error"]), s["rejected_last_hour"]])
	latencies.sort()
	if not latencies.is_empty():
		print("chat latency since submit (%d queued at once): min %d ms, max %d ms" % [latencies.size(), latencies[0], latencies[-1]])
	if failures.is_empty():
		print("\nLIVE SMOKE OK")
	else:
		for f in failures:
			printerr("FAIL ", f)
	ai.queue_free()
	quit(0 if failures.is_empty() else 1)


## Living villagers (ai.md §12) in a small simulated wagon valley: a SIM
## prayer worded, thanks and a sigh, a life goal picked from the offer and a
## bubble batch, all background work through the same scheduler.
func _living() -> void:
	var lw := SimSetup.start_new_world(192, 71, "solo", [1], "wagon")
	Sim.run(lw, 4 * World.TICKS_PER_HOUR)
	var town: Town = lw.towns[World.sorted_ids(lw.towns)[0]]
	var hh := SimPeople.create_household(lw, town, "Larkin")
	var lonely := SimPeople.create(lw, town, hh, Person.Sex.FEMALE, 27.0, town.center)
	lonely.needs["social"] = 25.0
	var other := SimPeople.create(lw, town, SimPeople.create_household(lw, town, "Wrenley"), Person.Sex.MALE, 29.0, town.center)
	SimEcon.add_affection(lw, lonely, other, 35.0)
	var pe: Dictionary = {}
	for c: Array in SimFaith.candidates(lw, town):
		if pe.is_empty() and str(c[0]) == "partner" and int(c[1]) == lonely.id:
			pe = SimFaith.add_petition(lw, town, "partner", lonely.id, lonely.household_id, str(c[3]), c[4])
	if pe.is_empty():
		failures.append("no partner prayer in the test valley")
		return
	print("\n[prayer %s of %s, SIM text] %s" % [pe["kind"], lonely.first_name, pe["text"]])
	for state in ["open", "answered", "expired"]:
		var r := await _timed(ai.petition_text(lw, int(pe["id"]), state))
		print("  %s (%s, %d ms): %s" % [state, r["source"], r["ms"], r["text"]])
	SimLifeGoals.offer(lw, lonely)
	var ids: Array[String] = []
	for o in lonely.goal_offer["options"]:
		ids.append(str(o["id"]))
	var g := await _timed(ai.life_goal_choice(lw, lonely.id), -1, ai.background_allowed("strategy"))
	print("\n[life goal P2] %s offered %s -> %s (%s, %d ms)" % [lonely.first_name, ", ".join(ids), g["text"], g["source"], g["ms"]])
	if g["source"] == "ai" and not ids.has(str(g["text"])):
		failures.append("life goal not from the offer: %s" % g["text"])
	if not ai.background_allowed("bubble"):
		print("
[bubbles P3] off (background purposes): templates only")
		return
	var speakers: Array[int] = [lonely.id, other.id]
	for pid in SimTowns.residents(lw, town.id):
		if speakers.size() < 5 and (lw.people[pid] as Person).stage >= Person.Stage.TEEN and not speakers.has(pid):
			speakers.append(pid)
	var keys: Array[String] = []
	var kinds := ["flirt", "chat", "grumble", "miracle"]
	for k in mini(4, speakers.size() - 1):
		var key := "live:%d" % k
		keys.append(key)
		ai.bubble_line(key, kinds[k], speakers[k], speakers[k + 1], AiLifePrompts.bubble_template(kinds[k], key))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 90_000:
		ai.director.update(lw, Time.get_ticks_msec(), Callable())
		await process_frame
		if int(ai.director.stats["bubble_calls"]) > 0 and not ai.director._bubble_busy:
			break
	print("\n[bubbles P3] %d ms, %d calls" % [Time.get_ticks_msec() - t0, int(ai.director.stats["bubble_calls"])])
	var lb: Dictionary = ai.director.last_bubble
	print("  call: ok %s, %s ms, %s lines kept, error %s" % [lb.get("ok"), lb.get("ms"), lb.get("lines"), lb.get("error")])
	print("  raw: %s" % str(lb.get("raw", "")).replace("\n", " "))
	var got := 0
	for k in keys.size():
		var line := str(ai.director.bubble_cache.get(keys[k], ""))
		if line != "":
			got += 1
		print("  %s (%s): %s" % [(lw.people[speakers[k]] as Person).first_name, kinds[k], line if line != "" else "(template)"])
	if got == 0:
		failures.append("no bubble line came back from the model")


func _timed(t: AiTicket, since := -1, expect_ai := true) -> Dictionary:
	var start := Time.get_ticks_msec() if since < 0 else since
	var r: Dictionary = await t.wait()
	r["ms"] = Time.get_ticks_msec() - start
	if expect_ai and r["source"] != "ai":
		failures.append("%s fell back: %s" % [t.purpose, r["error"]])
	return r


func _preview() -> void:
	var spec := AiPrompts.dialogue(world, cast[0], "How is your family doing?")
	print("== SYSTEM\n%s\n\n== PROMPT\n%s\n" % [spec["system"], spec["prompt"]])
	for id in cast:
		var p: Person = world.people[id]
		print("-- %s %s" % [p.first_name, p.family_name])
		for q in ["How is your family doing?", "What is your work?", "Do you pray?", "How are you?", "Hello there"]:
			print("   %s -> %s" % [q, AiPrompts.dialogue_fallback(world, id, q)])
		print("   backstory: %s" % AiPrompts.backstory_fallback(world, id))
		print("   petition:  %s" % AiPrompts.petition_fallback(world, id, petition_need))
	print("chronicle: %s" % AiPrompts.chronicle_fallback(world, town_id, events))


## A simulated big valley after a day and a half: picks a housed parent with
## children, their partner and a child, a homeless adult and the strongest
## believer or doubter.
func _real_world() -> void:
	world = SimSetup.start_new_world(192, int(_arg("seed", "71")), "solo", [1], "big_valley")
	Sim.run(world, World.TICKS_PER_DAY + 10 * World.TICKS_PER_HOUR)
	var parent := 0
	var homeless := 0
	var believer := 0
	var best := -1.0
	var ids := world.people.keys()
	ids.sort()
	for id in ids:
		var p: Person = world.people[id]
		if not p.alive:
			continue
		var hh: Household = world.households[p.household_id]
		if parent == 0 and p.stage == Person.Stage.ADULT and hh.home_id != 0 and p.partner_id != 0 \
				and not AiPrompts.children_of(world, p).is_empty():
			parent = p.id
		if homeless == 0 and p.stage == Person.Stage.ADULT and hh.home_id == 0:
			homeless = p.id
		var dev := absf(float(p.temperament.get("pious", 50)) - 50.0)
		if p.stage >= Person.Stage.ADULT and dev > best:
			best = dev
			believer = p.id
	var mum: Person = world.people[parent]
	var child: int = AiPrompts.children_of(world, mum)[0].id
	if homeless == 0:   # everyone housed: another adult outside the family
		for id in ids:
			var q: Person = world.people[id]
			if q.alive and q.stage == Person.Stage.ADULT and not [parent, mum.partner_id, believer].has(q.id):
				homeless = q.id
				break
	cast = [parent, mum.partner_id, child, homeless, believer]
	town_id = mum.town_id
	petition_need = "home"
	var town: Town = world.towns[town_id]
	events = ["%d settlers arrived in %s with their carts" % [town.population, town.name],
			"%d of them still sleep under the open sky" % town.homeless,
			"The first fields were tended and the woodcutters went to work"]
	for n in AiPrompts.person_facts(world, parent)["town_buildings"]:
		events.append("The %s stands finished" % n)
	print("real valley: %s, %d people, %d homeless, cast %s" % [town.name, town.population, town.homeless, cast])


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
