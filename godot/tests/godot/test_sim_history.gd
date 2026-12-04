extends TestCase
## World.history and the Book of the Valley (simulation.md §15): recording by
## category, era quotas, bounds, determinism, saves and the wire, the finale
## (once only), book_chapter, assembly for solo and co-op, fallback prose.

const AREAS := ["sim"]


func _world(seed_value: int = 401) -> World:
	return SimSetup.start_new_world(192, seed_value, "solo", [{"id": 1, "name": "Ada"}], "wagon")


func _town(w: World) -> Town:
	return w.towns[World.sorted_ids(w.towns)[0]]


func _some_people(w: World, n: int) -> Array[int]:
	var out: Array[int] = []
	for pid in w.person_ids():
		if out.size() < n:
			out.append(pid)
	return out


func test_events_are_recorded_by_category() -> void:
	var w := _world()
	var t := _town(w)
	var ppl := _some_people(w, 2)
	SimEvents.add(w, "birth", t.id, "Mia Stone was born to Ada and Tom", [ppl[0]])
	SimEvents.add(w, "wedding", t.id, "Ada Stone and Tom Reed were married", ppl)
	SimEvents.add(w, "trader", t.id, "A traveling trader stopped")   # not a history kind
	var rec := SimHistory.town_record(w, t.id)
	assert_false(rec.is_empty(), "town recorded")
	assert_eq(str(rec["name"]), t.name, "town name")
	assert_true((rec["founders"] as Array).size() > 0, "founders from the wagon")
	var era: Dictionary = (rec["eras"] as Array).back()
	assert_eq(int(era["n"]["birth"]), 1, "birth counted")
	assert_eq(int(era["n"]["wedding"]), 1, "wedding counted")
	assert_false((era["n"] as Dictionary).has("trader"), "unknown kinds are ignored")
	assert_eq((era["lines"] as Array).size(), 2, "two lines kept")
	assert_eq(str(era["lines"][0]["k"]), "birth", "line category")
	assert_eq(int(era["lines"][0]["p"][0]), ppl[0], "line people")


func test_stage_closes_the_era_and_landmarks_are_milestones() -> void:
	var w := _world(402)
	var t := _town(w)
	SimEvents.add(w, "birth", t.id, "A child was born")
	var rev0 := int(SimHistory.of(w)["rev"])
	w.tick += 600
	SimEvents.add(w, "tier_up", t.id, "%s is now a Hamlet!" % t.name, [], [], {"tier": 1})
	SimEvents.add(w, "landmark_done", t.id, "The Stone Circle is finished", [], [], {"landmark": "stone_circle"})
	var rec := SimHistory.town_record(w, t.id)
	var eras: Array = rec["eras"]
	assert_eq(eras.size(), 2, "a new era")
	assert_eq(int(eras[0]["to"]), w.tick, "first era closed at the stage-up")
	assert_eq(int(eras[1]["s"]), 1, "second era is the hamlet")
	assert_eq(int(eras[1]["to"]), -1, "second era open")
	assert_eq(int(rec["stage"]), 1, "stage")
	var kinds: Array = []
	for m: Dictionary in rec["ms"]:
		kinds.append(str(m["k"]))
	assert_has(kinds, "stage", "stage milestone")
	assert_has(kinds, "landmark", "landmark milestone")
	assert_eq(str(rec["ms"].back()["d"]["landmark"]), "stone_circle", "landmark id kept")
	assert_true(int(SimHistory.of(w)["rev"]) >= rev0 + 2, "rev bumped by stage and landmark")
	assert_has(SimBook.pending_prose(w), "era:%d:0" % t.id, "the closed era waits for prose")


func test_quotas_and_bounds_hold_over_a_long_game() -> void:
	var w := _world(403)
	var t := _town(w)
	var ids := _some_people(w, 2)
	for i in 3000:
		w.tick += 7
		SimEvents.add(w, "birth", t.id, "Child %d was born" % i, [ids[0]])
		SimEvents.add(w, "death", t.id, "Elder %d died" % i)
		SimEvents.add(w, "first_built", t.id, "The first thing %d is finished" % i)
		# Distinct insulters fill the folk table.
		SimEvents.add(w, "insult", t.id, "Someone insulted someone", [100000 + i, ids[1]])
		if i % 300 == 0:
			SimEvents.add(w, "tier_up", t.id, "Stage up", [], [], {"tier": 1 + i / 300})
	var h := SimHistory.of(w)
	var rec := SimHistory.town_record(w, t.id)
	var quota: Dictionary = SimHistory.data()["era_quota"]
	for era: Dictionary in rec["eras"]:
		var per := {}
		for l: Dictionary in era["lines"]:
			per[l["k"]] = int(per.get(l["k"], 0)) + 1
		for k in per:
			assert_true(int(per[k]) <= int(quota.get(k, 0)), "era quota for %s" % k)
	assert_eq(int(rec["eras"][1]["n"]["birth"]), 300, "every birth still counted")
	assert_true((rec["ms"] as Array).size() <= SimHistory.cfg_i("max_milestones", 60), "milestones bounded")
	var firsts := 0
	for m: Dictionary in rec["ms"]:
		if str(m["k"]) == "first":
			firsts += 1
	assert_eq(firsts, SimHistory.cfg_i("max_first", 12), "firsts bounded")
	assert_true((h["folk"] as Dictionary).size() <= SimHistory.cfg_i("max_folk", 300), "folk bounded")
	var bytes := var_to_bytes(h).size()
	assert_true(bytes < 60000, "history stays compact (%d bytes)" % bytes)


func test_feud_starters_and_peacemakers() -> void:
	var w := _world(404)
	var t := _town(w)
	var hids := World.sorted_ids(w.households)
	assert_true(hids.size() >= 2, "two households")
	var a: Household = w.households[hids[0]]
	var insulter := a.member_ids[0]
	SimEvents.add(w, "insult", t.id, "X insulted Y", [insulter, 1])
	SimEvents.add(w, "feud_started", t.id, "The A and B families are feuding", [], [hids[0], hids[1]])
	SimEvents.add(w, "feud_ended", t.id, "The A and B families made peace", [], [hids[0], hids[1]])
	var folk: Dictionary = SimHistory.of(w)["folk"]
	assert_eq(int(folk[insulter][0]), 1, "insult counted")
	assert_eq(int(folk[insulter][1]), 1, "the insulter of the same tick started the feud")
	var head := SimHistory.household_head(w, hids[1])
	assert_true(head != 0 and int(folk[head][2]) == 1, "the other head made peace")


func test_determinism_and_long_run() -> void:
	var a := SimSetup.start_new_world(192, 405, "big_valley", [1])
	var b := SimSetup.start_new_world(192, 405, "big_valley", [1])
	for w: World in [a, b]:
		for day in 4:
			for tid in World.sorted_ids(w.towns):
				for cmd in SimAutoPlayer.think(w, w.towns[tid], "greedy"):
					SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_DAY)
	assert_false(a.history.is_empty(), "history recorded")
	assert_eq(var_to_bytes(a.history), var_to_bytes(b.history), "same history from the same seed")
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "same state")
	var era: Dictionary = (SimHistory.town_record(a, _town(a).id)["eras"] as Array).back()
	assert_true(int(era["n"].get("birth", 0)) + int(era["n"].get("settlers", 0)) + (era["lines"] as Array).size() >= 0, "era readable")
	assert_true(int(SimHistory.of(a)["peak"]) > 0, "valley peak recorded")


func test_save_load_codec_and_wire() -> void:
	var w := _world(406)
	var t := _town(w)
	Sim.run(w, 200)
	SimEvents.add(w, "wedding", t.id, "Two were married")
	SimHistory.valley_complete(w, t.id)
	var back := SimCodec.decode(SimCodec.encode(w))
	assert_eq(var_to_bytes(back.history), var_to_bytes(w.history), "history survives the codec")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "same hash after load")
	assert_true(SimHistory.is_complete(back), "finale survives a save")
	var save: GDScript = load("res://src/autoload/save.gd")
	var loaded: World = save.from_bytes(save.to_bytes(w, {}, "Test"))
	assert_eq(var_to_bytes(loaded.history), var_to_bytes(w.history), "history in a save file")
	# The wire: clients get the published copy (history itself stays on the host).
	assert_false(NetCodec.schema("world").has("history"), "the record is host only")
	assert_has(NetCodec.schema("world"), "history_view", "the published copy is world meta")
	var meta := NetCodec.encode_meta(w)
	var replica := World.new()
	NetCodec.apply_meta(replica, meta)
	for kind in ["towns", "households", "people", "structures"]:
		replica.set(kind, w.get(kind))
	replica.mark_people_changed()
	assert_true(replica.history.is_empty(), "no record on a client")
	assert_true(SimHistory.is_complete(replica), "the client knows the valley is complete")
	assert_eq(var_to_bytes(SimBook.assemble(replica)), var_to_bytes(SimBook.assemble(w)), "the same book on a client")
	assert_false(SimCodec.to_dict(w).has("history_view"), "the copy is not saved")
	# Old saves without history still load.
	var d := SimCodec.to_dict(w)
	d.erase("history")
	var old := SimCodec.from_dict(d)
	assert_true(old.history.is_empty(), "old save: empty history")
	assert_false(SimBook.assemble(old)["chapters"].is_empty(), "the book still assembles")


func test_published_rarely() -> void:
	var w := _world(412)
	var t := _town(w)
	SimEvents.add(w, "birth", t.id, "A child was born")
	var first := w.history_view.duplicate(true)
	assert_false(first.is_empty(), "published on the first event")
	for i in 20:
		SimEvents.add(w, "birth", t.id, "Another child was born")
	assert_eq(var_to_bytes(w.history_view), var_to_bytes(first), "counts alone do not republish within a day")
	SimEvents.add(w, "tier_up", t.id, "Hamlet", [], [], {"tier": 1})
	assert_true(int(w.history_view["rev"]) > int(first["rev"]), "a stage republishes at once")
	w.tick += World.TICKS_PER_DAY
	SimEvents.add(w, "birth", t.id, "A child of the next day")
	var era: Dictionary = (w.history_view["towns"][t.id]["eras"] as Array).back()
	assert_eq(int(era["n"]["birth"]), 1, "a new day republishes the counts")


func test_valley_complete_once_and_system_only() -> void:
	var w := _world(407)
	var t := _town(w)
	var cmd := {"type": "complete_valley", "town": t.id}
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "system_only", "players can't finish the valley")
	assert_eq(str(SimCommands.validate(w, 0, {"type": "complete_valley", "town": 999})["code"]), "no_town", "unknown town")
	var r := SimCommands.execute(w, 0, cmd)
	assert_true(bool(r["ok"]), "the world completes it")
	assert_eq(SimEvents.count(w, "valley_complete"), 1, "one event")
	var done: Dictionary = SimHistory.of(w)["done"]
	assert_eq(int(done["town"]), t.id, "town")
	assert_eq(int(done["t"]), w.tick, "tick")
	assert_true(int(done["stats"]["population"]) > 0, "stats snapshot")
	assert_eq(int((SimHistory.town_record(w, t.id)["eras"] as Array).back()["to"]), w.tick, "eras closed")
	assert_eq(str(SimCommands.validate(w, 0, cmd)["code"]), "already_complete", "only once (command)")
	assert_eq(str(SimHistory.valley_complete(w, t.id)["code"]), "already_complete", "only once (function)")
	assert_eq(SimEvents.count(w, "valley_complete"), 1, "still one event")
	assert_eq(str(w.command_log.back()["cmd"]["type"]), "complete_valley", "logged for replay")
	# Play continues: later events open an era after the Great Work.
	w.tick += 100
	SimEvents.add(w, "birth", t.id, "A child of the new age was born")
	var eras: Array = SimHistory.town_record(w, t.id)["eras"]
	assert_eq(int(eras.back().get("after", 0)), 1, "an era after the Great Work")
	var keys := SimBook.chapter_keys(w)
	assert_has(keys, "epilogue", "epilogue chapter")
	var pend := SimBook.pending_prose(w)
	assert_true(pend.find("epilogue") >= 0 and pend.find("epilogue") < pend.find("valley"), "epilogue before the prologue")


func test_book_chapter_command() -> void:
	var w := _world(408)
	var t := _town(w)
	w.tick += 900
	SimEvents.add(w, "tier_up", t.id, "Hamlet", [], [], {"tier": 1})
	var key := "era:%d:0" % t.id
	assert_eq(str(SimCommands.validate(w, 1, {"type": "book_chapter", "key": key, "text": "x"})["code"]), "system_only", "system only")
	assert_eq(str(SimCommands.validate(w, 0, {"type": "book_chapter", "key": "era:99:9", "text": "Hello"})["code"]), "bad_chapter", "unknown chapter")
	assert_eq(str(SimCommands.validate(w, 0, {"type": "book_chapter", "key": key, "text": " " + String.chr(0x200b) + " "})["code"]), "bad_text", "empty text")
	var text := "It began [b]boldly[/b]." + String.chr(0x202e) + " Then" + String.chr(7) + " more.



A second paragraph."
	assert_true(bool(SimCommands.execute(w, 0, {"type": "book_chapter", "key": key, "text": text})["ok"]), "stored")
	var ch := SimBook.chapter(w, key)
	assert_eq(str(ch["source"]), "chronicle", "chronicle prose used")
	assert_false(str(ch["prose"]).contains("["), "no BBCode brackets")
	assert_false(str(ch["prose"]).contains(String.chr(0x202e)), "no bidi override")
	assert_true(str(ch["prose"]).contains("\n\nA second"), "one blank line between paragraphs")
	assert_false(str(ch["prose"]).contains("\n\n\n"), "never more")
	assert_false(SimBook.pending_prose(w).has(key), "no longer pending")
	var long := "Word. ".repeat(600)
	SimCommands.execute(w, 0, {"type": "book_chapter", "key": key, "text": long})
	assert_true(str(SimBook.chapter(w, key)["prose"]).length() <= SimHistory.cfg_i("prose_max_chars", 1400), "cut to the limit")


func test_replay_reproduces_finale_and_prose() -> void:
	var w := _world(409)
	var t := _town(w)
	Sim.run(w, 300)
	SimCommands.execute(w, 0, {"type": "complete_valley", "town": t.id})
	SimCommands.execute(w, 0, {"type": "book_chapter", "key": "epilogue", "text": "The spire rose."})
	Sim.run(w, 30)
	var game: GDScript = load("res://src/autoload/game.gd")
	var r: World = game.replay(192, 409, "solo", [{"id": 1, "name": "Ada"}], "wagon", w.command_log, w.tick)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(w), "replay gives the same world, history included")


func test_solo_book_reads_well_offline() -> void:
	var w := SimSetup.start_new_world(192, 410, "big_valley", [{"id": 1, "name": "Ada"}])
	for day in 6:
		var town := _town(w)
		for cmd in SimAutoPlayer.think(w, town, "greedy"):
			SimCommands.execute(w, 1, cmd)
		Sim.run(w, World.TICKS_PER_DAY)
	var t := _town(w)
	SimEvents.add(w, "tier_up", t.id, "%s is now a Village!" % t.name, [], [], {"tier": 2})
	SimHistory.valley_complete(w, t.id, 1)
	var book := SimBook.assemble(w)
	assert_eq(str(book["title"]), "The Book of the Valley", "title")
	assert_true(bool(book["complete"]), "complete")
	var kinds := {}
	for ch: Dictionary in book["chapters"]:
		kinds[ch["kind"]] = true
		assert_false(str(ch["title"]).is_empty(), "title of %s" % ch["key"])
		assert_true(str(ch["prose"]).length() > 60, "prose of %s reads (%d chars)" % [ch["key"], str(ch["prose"]).length()])
		assert_eq(str(ch["source"]), "written", "offline fallback")
		assert_false(str(ch["prose"]).contains("["), "no brackets in %s" % ch["key"])
		assert_false(str(ch["prose"]).contains("%"), "no format leftovers in %s" % ch["key"])
		assert_true((ch["facts"] as Array).size() > 0, "facts of %s" % ch["key"])
		assert_true((ch["art"] as Array).has("book_of_the_valley"), "art fallback")
	for k in ["valley", "era", "family", "lives", "epilogue"]:
		assert_true(kinds.has(k), "has a %s chapter" % k)
	assert_eq(var_to_bytes(SimBook.assemble(w)), var_to_bytes(book), "deterministic")
	var first: Dictionary = book["chapters"][1]
	assert_true(str(first["title"]).begins_with("The founding of"), "the first era is the founding")
	assert_true((first["portraits"] as Array).size() > 0, "founders' portraits")
	var md := SimBook.to_markdown(book)
	assert_true(md.begins_with("# The Book of the Valley"), "markdown title")
	assert_true(md.contains("## The founding of"), "markdown chapters")
	var stats: Dictionary = book["stats"]
	assert_eq(int((stats["players"] as Array)[0]["id"]), 1, "per player")
	assert_true(int(stats["generations"]) >= 1, "generations")


func test_coop_book_has_every_town() -> void:
	var w := SimSetup.start_new_world(192, 411, "coop", [{"id": 1, "name": "Ada"}, {"id": 2, "name": "Ben"}], "wagon", "normal",
		true, 2)
	SimSetup.join_player(w, 2, "Ben")
	assert_true(w.towns.size() >= 2, "two towns")
	Sim.run(w, World.TICKS_PER_DAY)
	var tids := World.sorted_ids(w.towns)
	SimHistory.valley_complete(w, int(tids[1]), 2)
	var book := SimBook.assemble(w)
	var towns := {}
	for ch: Dictionary in book["chapters"]:
		if str(ch["kind"]) == "era":
			towns[int(ch["town"])] = true
	assert_eq(towns.size(), w.towns.size(), "an era chapter for every town")
	var stats: Dictionary = book["stats"]
	assert_eq((stats["players"] as Array).size(), 2, "both players in the statistics")
	assert_true(str(book["subtitle"]).contains((w.towns[tids[0]] as Town).name), "subtitle names the towns")
	var ep := SimBook.chapter(w, "epilogue")
	assert_true(str(ep["fallback"]).contains((w.towns[tids[1]] as Town).name), "epilogue names the town that finished")


func test_progression_events_are_milestones() -> void:
	var w := _world(413)
	var t := _town(w)
	w.tick += 600
	# The ten-stage progression names the stage by id; tier holds the index.
	SimEvents.add(w, "tier_up", t.id, "Now a market town", [], [], {"stage": "market_town", "era": "medieval"})
	var rec := SimHistory.town_record(w, t.id)
	assert_eq(int(rec["stage"]), SimCatalog.TIER_IDS.find("market_town"), "stage id read as its index")
	SimEvents.add(w, "landmark_done", t.id, "%s finished the Clock Tower!" % t.name, [], [], {"landmark": "clock_tower"})
	SimEvents.add(w, "landmark_bonus", t.id, "%s chose Market days for the clock tower" % t.name, [], [],
		{"landmark": "clock_tower", "bonus": "market_days"})
	SimEvents.add(w, "research_done", t.id, "%s learned Crop rotation" % t.name, [], [], {"tech": "crop_rotation"})
	var kinds := {}
	for m: Dictionary in rec["ms"]:
		kinds[str(m["k"])] = m["d"]
	assert_eq(str(kinds["landmark"]["landmark"]), "clock_tower", "landmark")
	assert_eq(str(kinds["bonus"]["bonus"]), "market_days", "chosen bonus")
	assert_eq(str(kinds["research"]["tech"]), "crop_rotation", "research milestone")
	var era := SimBook.chapter(w, "era:%d:1" % t.id)
	assert_true(str(era["fallback"]).contains("Clock Tower"), "the landmark leads the era's prose")
	assert_true(str(era["fallback"]).contains("Market days"), "and the chosen bonus")


func test_a_valley_complete_event_from_another_stream_completes_once() -> void:
	var w := _world(414)
	var t := _town(w)
	SimEvents.add(w, "valley_complete", t.id, "The Sky Spire is finished", [], [], {"by": 1})
	assert_true(SimHistory.is_complete(w), "bound to the event")
	assert_eq(int(SimHistory.of(w)["done"]["by"]), 1, "who finished it")
	assert_eq(SimEvents.count(w, "valley_complete"), 1, "no second event")
	assert_eq(str(SimHooks.valley_complete(w, t.id)["code"]), "already_complete", "the hook is once only too")
	var w2 := _world(415)
	assert_true(bool(SimHooks.valley_complete(w2, _town(w2).id, 1)["ok"]), "the hook completes the valley")
	assert_eq(SimEvents.count(w2, "valley_complete"), 1, "with its event")
