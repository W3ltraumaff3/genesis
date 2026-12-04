extends TestCase
## The finale UI (ui.md §12): the watcher opens the victory screen once (and
## never for a world that was already complete), statistics and per-player
## rows, solo pause, the buttons, the book reader's spreads, contents,
## navigation, portraits and art fallbacks, live chronicle prose, the story
## so far from the register, export, and the dev hook.

const AREAS := ["ui"]
const EXPORT_DIR := "user://test_book_export"

var game: Node
var ui: GameUi


func before_each() -> void:
	_start("solo", [1])


func _start(mode: String, players: Array) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	if mode == "coop":
		game.call("start_new_world", 192, 96, "coop", players, "wagon", "", "normal", true, players.size())
		SimSetup.join_player(_w(), 2, "Ben")
	else:
		game.call("start_new_world", 192, 95, mode, players, "wagon")
	game.call("set_speed", 1)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	ui.book.export_dir = EXPORT_DIR
	ui.book.dev_hook = true


func after_each() -> void:
	_free()
	var d := DirAccess.open(EXPORT_DIR)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(EXPORT_DIR)


func _free() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)
	if ui != null:
		ui.net = null
		ui.free()
		ui = null
	if game != null:
		game.free()
		game = null


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[World.sorted_ids(_w().towns)[0]]


func _find(n: Node, name: String) -> Node:
	return n.find_child(name, true, false)


func test_watcher_opens_the_victory_screen_once() -> void:
	ui.book.poll()
	assert_eq(ui.book.shown, 0, "nothing yet")
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	assert_eq(ui.book.shown, 1, "opened when the valley was completed")
	assert_true(ui.book.victory != null and ui.book.victory.is_inside_tree(), "on screen")
	ui.book.poll()
	ui.book.victory.back()
	ui.book.poll()
	assert_eq(ui.book.shown, 1, "only once")


func test_a_world_complete_before_we_got_it_shows_no_screen() -> void:
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	ui.book.poll()
	assert_eq(ui.book.shown, 0, "no victory for a loaded or joined complete world")
	assert_true(ui.book.open_book() != null, "the book is still readable")


func test_clients_see_it_from_the_synced_history() -> void:
	# A client's replica: no record of its own, only the published copy.
	var host := _w()
	SimEvents.add(host, "birth", _town().id, "A child was born")
	var client := World.new()
	NetCodec.apply_meta(client, NetCodec.encode_meta(host))
	for kind in ["towns", "households", "people", "structures"]:
		client.set(kind, host.get(kind))
	game.call("set_world", client, false)
	ui.book.poll()
	assert_eq(ui.book.shown, 0, "not complete yet")
	SimHistory.valley_complete(host, _town().id, 1)
	NetCodec.apply_meta(client, {"history_view": NetCodec.encode_meta(host)["history_view"]})
	ui.book.poll()
	assert_eq(ui.book.shown, 1, "the client's screen opened too")
	assert_true(ui.book.open_book() != null, "and the client reads the book")
	assert_true(bool(ui.book.reader.book["complete"]), "the complete book")


func test_victory_statistics_and_solo_pause() -> void:
	ui.book.poll()
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	var v := ui.book.victory
	assert_eq(int(game.get("speed")), 0, "solo pauses")
	assert_eq((_find(v, "Title") as Label).text, "The valley is complete", "title")
	assert_true((_find(v, "Subtitle") as Label).text.contains(_town().name), "subtitle names the town")
	assert_eq((_find(v, "Tiles") as Node).get_child_count(), 6, "six statistic tiles")
	assert_true(_find(v, "Players") == null, "no player table in solo")
	var tiles := VictoryScreen.tiles(v.stats, 1)
	assert_eq(str(tiles[1][1]), "peak population", "peak population tile")
	assert_eq(int(tiles[1][0]), int(v.stats["peak"]), "peak value")
	(_find(v, "Continue") as Button).pressed.emit()
	assert_eq(int(game.get("speed")), 1, "speed restored on continue")


func test_coop_lists_every_player() -> void:
	_free()
	_start("coop", [{"id": 1, "name": "Ada"}, {"id": 2, "name": "Ben"}])
	ui.book.poll()
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	var table := _find(ui.book.victory, "Players") as Control
	assert_true(table != null, "player table in co-op")
	var grid := table.get_child(0) as GridContainer
	assert_eq(grid.get_child_count(), 5 * 3, "header and one row per player")
	var book := SimBook.assemble(_w())
	var towns := {}
	for ch: Dictionary in book["chapters"]:
		towns[int(ch["town"])] = true
	for tid in _w().towns:
		assert_true(towns.has(tid), "a chapter for town %d" % tid)


func test_victory_buttons() -> void:
	ui.book.poll()
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	var v := ui.book.victory
	(_find(v, "Export") as Button).pressed.emit()
	assert_false(ui.book.last_export.is_empty(), "exported")
	var text := FileAccess.get_file_as_string(BookExport.path_for(str(game.get("world_name")) if str(game.get("world_name")) != "" else _town().name, EXPORT_DIR))
	assert_true(text.begins_with("# The Book of the Valley"), "markdown written")
	assert_true(text.contains("## The Great Work"), "with the epilogue")
	(_find(v, "Read") as Button).pressed.emit()
	assert_true(ui.book.reader != null and ui.book.reader.is_inside_tree(), "the book opens")


func test_reader_spreads_and_navigation() -> void:
	SimEvents.add(_w(), "birth", _town().id, "Mia was born", [int(_w().person_ids()[0])])
	_w().tick += 3000
	SimEvents.add(_w(), "tier_up", _town().id, "Now a hamlet", [], [], {"tier": 1})
	var r := ui.book.open_book()
	var n := r.chapters().size()
	assert_true(n >= 4, "valley, two eras, families and lives")
	assert_eq(r.spread, 0, "opens on the contents")
	for i in n:
		assert_true(_find(r, "Toc%d" % (i + 1)) != null, "contents entry %d" % (i + 1))
	assert_true(r._prev.disabled, "no page before the contents")
	r.next_page()
	assert_eq(r.spread, 1, "next")
	var ch: Dictionary = r.chapters()[0]
	assert_eq((_find(r, "ChapterTitle") as Label).text, str(ch["title"]), "chapter title")
	assert_eq((_find(r, "Prose") as Label).text, str(ch["prose"]), "chapter prose")
	r.show_spread(2)
	assert_true(_find(r, "Portraits") != null, "the founding shows the founders' portraits")
	assert_true((_find(r, "Portraits") as Node).get_child_count() > 0, "portraits")
	assert_true(_find(r, "Art") != null, "art or its painted fallback")
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = true
	r._unhandled_key_input(key)
	assert_eq(r.spread, 3, "arrow key turns the page")
	key.keycode = KEY_HOME
	r._unhandled_key_input(key)
	assert_eq(r.spread, 0, "Home goes to the contents")
	r.show_spread(999)
	assert_eq(r.spread, n, "clamped to the last chapter")
	assert_true(r._next.disabled, "no page after the last")
	r.show_spread(0)
	(_find(r, "Toc1") as Button).pressed.emit()
	assert_eq(r.spread, 1, "contents entries open their chapter")


func test_reader_follows_new_chronicle_prose() -> void:
	_w().tick += 3000
	SimEvents.add(_w(), "tier_up", _town().id, "Now a hamlet", [], [], {"tier": 1})
	var key := "era:%d:0" % _town().id
	var r := ui.book.open_book(key)
	assert_eq(r.current_key(), key, "opened on the chapter")
	SimCommands.execute(_w(), 0, {"type": "book_chapter", "key": key, "text": "The chronicler wrote this."})
	r._process(1.1)
	assert_eq(r.current_key(), key, "stays on the chapter")
	assert_eq((_find(r, "Prose") as Label).text, "The chronicler wrote this.", "new prose shown")


func test_story_so_far_from_the_register() -> void:
	ui.toggle_register()
	var b := _find(ui.register, "StorySoFar") as Button
	assert_true(b != null, "register header button")
	b.pressed.emit()
	assert_false(ui.register.visible, "register closes")
	var r := ui.book.reader
	assert_true(r != null, "book open")
	assert_false(bool(r.book["complete"]), "the story so far")
	assert_false(r.chapters().any(func(c: Dictionary) -> bool: return str(c["key"]) == "epilogue"), "no epilogue yet")


func test_export_file_and_slug() -> void:
	assert_eq(BookExport.slug("Green Hollow!"), "green_hollow", "slug")
	assert_eq(BookExport.path_for("Green Hollow", EXPORT_DIR), EXPORT_DIR + "/green_hollow_book.md", "path")
	var p := BookExport.write(SimBook.assemble(_w()), "Green Hollow", EXPORT_DIR)
	assert_true(p.ends_with("green_hollow_book.md"), "absolute path returned")
	assert_true(FileAccess.get_file_as_string(EXPORT_DIR + "/green_hollow_book.md").contains("## Contents"), "contents")


func test_dev_hook_completes_as_the_world() -> void:
	ui.book.dev_hook = false
	assert_eq(str(ui.book.complete_valley_now()["code"]), "dev_only", "release builds refuse")
	ui.book.dev_hook = true
	var res := ui.book.complete_valley_now()
	assert_true(bool(res["ok"]), "queued")
	game.call("apply_pending")
	assert_true(SimHistory.is_complete(_w()), "complete")
	var last: Dictionary = _w().command_log.back()
	assert_eq(int(last["player"]), 0, "as the world itself")
	assert_eq(str(last["cmd"]["type"]), "complete_valley", "the system command")
	assert_eq(str(ui.book.complete_valley_now()["code"]), "already_complete", "only once")
	game.set("simulating", false)
	assert_eq(str(ui.book.complete_valley_now()["code"]), "host_only", "never on a client")
	game.set("simulating", true)


func test_victory_card_goes_first_through_the_card_queue() -> void:
	ui.book.poll()
	# The column is full of decisions and news.
	for i in 5:
		ui.cards.push({"key": "test:%d" % i, "kind": "feud", "town": _town().id, "title": "Feud %d" % i, "text": "",
			"people": [], "actionable": true, "actions": []})
	SimHistory.valley_complete(_w(), _town().id, 1)
	ui.book.poll()
	var kinds: Array = []
	for c in ui.cards.shown:
		kinds.append(str(c["kind"]))
	assert_has(kinds, "valley_complete", "the finale's card is on screen at once")
	assert_eq(EventCards.priority({"kind": "valley_complete", "actionable": true}), -1, "ahead of decisions")
	assert_eq(ui.book.shown, 1, "its card opened the victory screen")
	# The same completion from the event log makes no second card or screen.
	ui.feed.poll(_w())
	ui.cards.refresh()
	var n := 0
	for c in ui.cards.shown + ui.cards.queue:
		if str(c["kind"]) == "valley_complete":
			n += 1
	assert_eq(n, 1, "one card")
	assert_eq(ui.book.shown, 1, "one screen")
