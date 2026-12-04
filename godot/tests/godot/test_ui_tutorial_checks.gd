extends TestCase
## Guided steps against a real tutorial valley and HUD (tutorial.md §1.2,
## §1.4): the world setups and chapter preparations, every check type, and
## a chapter played through the panel: paused info steps, gated build
## categories, highlights, the "place it here" marker, blueprints placed
## through the command path, the end card and continuing in the same world.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	TutorialStore.configure(false)
	TutorialSession.clear()


func after_each() -> void:
	TutorialSession.clear()
	if ui != null:
		ui.free()
		ui = null
	if game != null:
		game.free()
		game = null


func _start(setup: String, chapter: String = "") -> World:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	var w := TutorialWorld.build(setup)
	game.set("world_name", "tutorial")
	if chapter != "":
		TutorialSession.request(chapter, setup, "tutorial")
	game.call("set_world", w, true)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	return w


func _town(w: World) -> Town:
	return TutorialWorld.town_of(w, 1)


# --- world setups ------------------------------------------------------------------

func test_wagon_and_village_setups() -> void:
	var w := TutorialWorld.build("wagon")
	var t := _town(w)
	assert_eq(w.seed, int(TutorialData.world_cfg()["seed"]), "fixed seed")
	assert_eq(w.difficulty, "gentle")
	assert_eq(w.mode, "solo")
	assert_true(int(t.stock.get("wood", 0)) >= 160, "wood for every lesson: %s" % t.stock)
	var v := TutorialWorld.build("village")
	var vt := _town(v)
	assert_eq(vt.tier, Town.Tier.MARKET_TOWN, "the village chapters run at the market town stage")
	assert_true(SimTowns.residents(v, vt.id).size() >= 25, "a working village")
	assert_true(vt.radius > SimTowns.base_radius(v, vt), "territory grew with the tier")


func test_chapter_preparations() -> void:
	var w := TutorialWorld.build("village")
	var t := _town(w)
	var done := TutorialWorld.prepare(w, 1, ["settlers", "petition", "faith", "trader"])
	assert_has(done, "settlers")
	assert_eq(TutorialChecks.waiting_groups(w, t.id), 1, "a family waits")
	assert_has(done, "faith")
	assert_true(SimFaith.pool(w, 1) >= float(TutorialData.world_cfg()["faith_min"]), "faith for the lesson")
	assert_has(done, "trader")
	assert_true(SimEconomy.trader_present(w, t), "a trader is in town")
	assert_true(int(t.trader["until"]) >= w.tick + 20 * World.TICKS_PER_HOUR, "the trader stays long enough")
	if done.has("petition"):
		assert_false(SimFaith.open_petitions(t).is_empty(), "a prayer to answer")
	# Again: nothing piles up.
	TutorialWorld.prepare(w, 1, ["settlers"])
	assert_eq(TutorialChecks.waiting_groups(w, t.id), 1, "still one family")


# --- checks --------------------------------------------------------------------------

func test_pure_checks() -> void:
	var c0 := {"cam": {"target": Vector3(10, 0, 10), "yaw": 0.0, "distance": 60.0}}
	var moved := {"type": "camera_moved", "metres": 16}
	var base := TutorialChecks.baseline(moved, c0)
	assert_false(bool(TutorialChecks.evaluate(moved, c0, base)["done"]))
	var c1 := {"cam": {"target": Vector3(10, 0, 30), "yaw": 0.7, "distance": 40.0}}
	assert_true(bool(TutorialChecks.evaluate(moved, c1, base)["done"]), "moved 20 m")
	assert_true(bool(TutorialChecks.evaluate({"type": "camera_turned", "radians": 0.6}, c1, base)["done"]), "turned")
	assert_true(bool(TutorialChecks.evaluate({"type": "camera_zoomed", "metres": 12}, c1, base)["done"]), "zoomed")
	var speeds := [0, 1, 2, 5, 20]
	assert_true(bool(TutorialChecks.evaluate({"type": "speed", "speed": "paused"}, {"speed": 0}, {})["done"]))
	assert_true(bool(TutorialChecks.evaluate({"type": "speed", "speed": "faster"}, {"speed": 2}, {})["done"]))
	assert_false(bool(TutorialChecks.evaluate({"type": "speed", "speed": "fastest"}, {"speed": 5, "speeds": speeds}, {})["done"]))
	assert_true(bool(TutorialChecks.evaluate({"type": "speed", "speed": "fastest"}, {"speed": 20, "speeds": speeds}, {})["done"]))
	assert_true(bool(TutorialChecks.evaluate({"type": "speed", "speed": "fastest"}, {"speed": 10, "speeds": [0, 1, 2, 5, 10]}, {})["done"]),
			"a 10x maximum works the same")
	assert_true(bool(TutorialChecks.evaluate({"type": "speed_locked"}, {"speed_locked": true}, {})["done"]))
	var cmd := {"type": "command", "types": ["power_*"]}
	assert_false(bool(TutorialChecks.evaluate(cmd, {"commands": ["place_blueprint"]}, {})["done"]))
	assert_true(bool(TutorialChecks.evaluate(cmd, {"commands": ["power_inspire"]}, {})["done"]), "wildcard command")
	var saved := {"type": "saved"}
	var sb := TutorialChecks.baseline(saved, {"save_info": {"modified": 100, "tick": 5}})
	assert_false(bool(TutorialChecks.evaluate(saved, {"save_info": {"modified": 100, "tick": 5}}, sb)["done"]))
	assert_true(bool(TutorialChecks.evaluate(saved, {"save_info": {"modified": 130, "tick": 5}}, sb)["done"]), "saved again")
	var panel := {"type": "panel", "panel": "register", "tab": 1}
	assert_false(bool(TutorialChecks.evaluate(panel, {"panels": {"register": true, "register_tab": 0}}, {})["done"]))
	assert_true(bool(TutorialChecks.evaluate(panel, {"panels": {"register": true, "register_tab": 1}}, {})["done"]))
	assert_eq(TutorialChecks.next_morning(0), 7 * World.TICKS_PER_HOUR, "where a skip to morning ends")
	assert_eq(TutorialChecks.next_morning(7 * World.TICKS_PER_HOUR), World.TICKS_PER_DAY + 7 * World.TICKS_PER_HOUR)
	assert_eq(TutorialChecks.next_morning(21 * World.TICKS_PER_HOUR), World.TICKS_PER_DAY + 7 * World.TICKS_PER_HOUR)


func test_world_checks_count_from_the_step_start() -> void:
	var w := TutorialWorld.build("wagon")
	var t := _town(w)
	var ctx := {"world": w, "town": t}
	var placed := {"type": "placed", "building": "cottage", "count": 1}
	var built := {"type": "built", "building": "cottage", "count": 1}
	var bp := TutorialChecks.baseline(placed, ctx)
	var bb := TutorialChecks.baseline(built, ctx)
	var br := TutorialChecks.baseline({"type": "roads"}, ctx)
	assert_eq(TutorialChecks.evaluate(placed, ctx, bp)["text"], "0 / 1")
	var spot := TutorialGuided.find_spot(w, t, "cottage")
	assert_false(spot.is_empty(), "a spot to mark")
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"],
		"rotation": spot["rotation"], "town": t.id})
	assert_true(bool(res["ok"]), "blueprint placed: %s" % res)
	assert_true(bool(TutorialChecks.evaluate(placed, ctx, bp)["done"]), "placed counts the blueprint")
	assert_false(bool(TutorialChecks.evaluate(built, ctx, bb)["done"]), "not built yet")
	(w.structures[int(res["id"])] as Structure).state = Structure.State.DONE
	w.structures_revision += 1
	assert_true(bool(TutorialChecks.evaluate(built, ctx, bb)["done"]), "built when finished")
	assert_false(bool(TutorialChecks.evaluate({"type": "roads", "count": 1}, ctx, br)["done"]))
	var sel := {"type": "select", "kind": "structure", "building": "cottage"}
	assert_true(bool(TutorialChecks.evaluate(sel, {"world": w, "town": t, "selection": {"kind": "structure", "id": int(res["id"])}}, {})["done"]))
	assert_false(bool(TutorialChecks.evaluate(sel, {"world": w, "town": t, "selection": {"kind": "person", "id": 1}}, {})["done"]))


func test_settlers_answered() -> void:
	var w := TutorialWorld.build("village")
	var t := _town(w)
	TutorialWorld.prepare(w, 1, ["settlers"])
	var check := {"type": "settlers_answered"}
	var ctx := {"world": w, "town": t}
	assert_false(bool(TutorialChecks.evaluate(check, ctx, {})["done"]), "a family waits")
	var offer: Dictionary = EventFeed.offers(w)[0]
	var res := SimCommands.execute(w, 1, {"type": "decline_settlers", "town": t.id, "group": int(offer.get("id", 0))})
	assert_true(bool(res["ok"]), "declined: %s" % res)
	assert_true(bool(TutorialChecks.evaluate(check, ctx, {})["done"]), "answered")


# --- a chapter through the panel --------------------------------------------------------

func test_guided_chapter_in_the_hud() -> void:
	var w := _start("wagon", "building")
	var g := ui.tutorial.guided
	assert_true(g != null and g.is_running(), "the guided panel runs in the tutorial valley")
	assert_true(g.visible, "panel shown")
	assert_false(ui.tutorial.active, "no goal cards in the tutorial valley")
	assert_true(ui.goals_panel.collapsed, "goals fold while the tutorial explains")
	assert_eq(g.director.step_id(), "blueprints")
	assert_eq(int(game.get("speed")), 0, "info steps pause the world")
	assert_eq(ui.tutorial.overlay.target_id, "panel:build_bar", "the build bar is highlighted")
	assert_true(ui.tutorial.overlay.target_control() == ui.build_bar, "target resolves to the build bar")
	g.press_continue()
	assert_eq(g.director.step_id(), "homes")
	assert_eq(int(game.get("speed")), 1, "do steps run at normal speed")
	assert_eq(ui.build_bar.category, "homes", "gate: the taught category is shown")
	var tabs: Dictionary = ui.build_bar._tabs
	assert_true((tabs["roads"] as Button).disabled, "other categories are disabled")
	assert_false((tabs["homes"] as Button).disabled, "the taught one is not")
	g._process(0.3)
	assert_true(g._completing > 0.0, "the check passed (Homes is open)")
	g._process(1.2)
	assert_eq(g.director.step_id(), "cottage", "advanced after the short pause")
	assert_true(ui.tutorial.overlay.target_control() == (ui.build_bar._item_btns["cottage"] as Dictionary)["button"],
			"the cottage card is highlighted")
	var mk := g._marker({"type": "spot", "building": "cottage"})
	assert_false(mk.is_empty(), "a spot is marked")
	# Another category's placement tool is cancelled while the lesson runs.
	ui.build_tool.start_place("farm_field")
	g._process(0.01)
	assert_eq(ui.tool, "", "gate: farm field placement cancelled")
	# "Show me" picks the cottage, ready to place.
	g.show_me()
	assert_eq(ui.tool, "place")
	assert_eq(ui.build_tool.building, "cottage")
	ui.build_tool.cancel()
	var t := _town(w)
	var tile: Vector2i = g._spot["tile"]
	var rot := int(g._spot["rotation"])
	ui.submit({"type": "place_blueprint", "building": "cottage", "tile": tile, "rotation": rot, "town": t.id})
	game.call("apply_pending")
	g._process(0.3)
	g._process(1.2)
	assert_eq(g.director.step_id(), "road", "cottage placed through the command path")
	assert_true((tabs["homes"] as Button).disabled and not (tabs["roads"] as Button).disabled, "gate moved to Roads")
	g.go_back()
	assert_eq(g.director.step_id(), "cottage")
	assert_true(g.continue_button.visible, "a reviewed step offers Continue")
	g.press_continue()
	assert_eq(g.director.step_id(), "road")
	g.skip_chapter()
	assert_eq(g.director.state, "end", "end card")
	assert_true(g.action_buttons.has("next") and g.action_buttons.has("menu") and g.action_buttons.has("keep"), "end card actions")
	for k in tabs:
		assert_false((tabs[k] as Button).disabled, "gates lifted at the end (%s)" % k)
	g._action("next")
	assert_true(g.is_running(), "the next chapter continues in this valley")
	assert_eq(g.director.chapter_id, "food")
	assert_eq(TutorialSession.chapter, "food")
	g.stop()
	assert_false(g.is_running())
	assert_false(g.visible)
	assert_false(ui.goals_panel.collapsed, "goals unfold again")
	assert_eq(int(game.get("speed")), 1, "the world runs again")


func test_commands_and_prepare_in_the_faith_chapter() -> void:
	_start("village", "faith")
	var g := ui.tutorial.guided
	assert_true(g.is_running())
	assert_true(SimFaith.pool(ui.world(), 1) >= float(TutorialData.world_cfg()["faith_min"]), "faith prepared")
	g.press_continue()   # Faith -> Open Miracles
	assert_eq(g.director.step_id(), "open")
	for key in ["register", "world_map", "miracles"]:
		var qb := TutorialTargets.resolve(ui, "quick:" + key) as Button
		assert_true(qb != null and str(qb.get_meta("label", "")) == tr(str(TutorialTargets.QUICK[key])),
			"quick:%s highlights its own button, not Trade" % key)
	g.do_action({"do": "open", "arg": "powers"})
	assert_true(ui.powers.visible, "Show me opens Miracles")
	g._process(0.3)
	g._process(1.2)
	assert_eq(g.director.step_id(), "prayer")
	assert_eq(int(game.get("speed")), 0, "the prayer step waits paused; commands still apply")
	var t := ui.town()
	var open := SimFaith.open_petitions(t)
	if open.is_empty():
		return
	# The real Answer button: the prayer's miracle opens aimed at the person
	# praying, and picking its first entry casts it with the prayer attached.
	var pid := int(open[0]["id"])
	ui.powers.answer_prayer(pid)
	var first := -1
	for i in ui.powers.choice_options.size():
		if bool((ui.powers.choice_options[i] as Dictionary)["ok"]):
			first = i
			break
	if first >= 0:
		ui.powers.choose(first)
	else:
		ui.submit({"type": "answer_petition", "petition": pid})
	game.call("_process", 0.016)   # paused: queued commands apply between ticks
	g._process(0.3)
	assert_true(g._completing > 0.0, "answering a prayer passes the step (%s)" % [g._commands])


func test_no_guided_tutorial_in_normal_or_online_worlds() -> void:
	_start("wagon")
	assert_false(ui.tutorial.guided.is_running(), "no session request: no guided tutorial")
	assert_true(ui.tutorial.active, "goal cards on a fresh wagon start")
	TutorialSession.request("camera", "wagon", "tutorial")
	game.set("world_name", "my valley")
	ui.tutorial.on_world_started()
	assert_false(ui.tutorial.guided.is_running(), "only the tutorial save of this session")


func test_goal_cards_point_at_their_controls() -> void:
	_start("wagon")
	var cards := ui.tutorial
	assert_true(cards.active)
	cards.next_step()
	assert_eq(cards.step, 1)
	assert_eq(cards.overlay.target_id, "build_tab:homes", "the roof card points at Homes")
	assert_false(cards._marker({"type": "spot", "building": "cottage"}).is_empty(), "and marks a spot")
	cards.prev_step()
	assert_eq(cards.step, 0, "Back")
	cards.refresh()
	assert_true(cards.tips.covered.has("first_homeless"), "tips the cards teach wait while the cards run")


## 1280x720 at 150 % interface size leaves an 853x480 HUD; 4K at 75 % a
## 2560x1440 one. The panel and the tip fit either way.
func test_panel_and_tip_fit_small_and_large_screens() -> void:
	_start("wagon", "camera")
	var g := ui.tutorial.guided
	g.height_override = 330.0   # headless labels do not wrap to their real height
	for vs: Vector2 in [Vector2(853, 480), Vector2(1920, 1080), Vector2(2560, 1440)]:
		ui.size = vs
		g.place()
		assert_true(g.position.x >= 16.0 and g.position.x + TutorialGuided.WIDTH <= vs.x - 15.0, "panel inside %s: %s" % [vs, g.position])
		if vs.y >= 1080.0:
			assert_true(g.spacer.visible, "the right column keeps room for it")
		ui.tutorial.tips._layout()
		assert_true(ui.tutorial.tips.custom_minimum_size.x <= vs.x - 40.0, "tip fits %s" % vs)
	ui.size = Vector2(1920, 1080)
	ui.powers.visible = true
	ui.powers._layout()
	g.place()
	assert_true(g.position.x + TutorialGuided.WIDTH <= ui.powers.position.x - 11.0, "left of the Miracles panel")
	assert_false(g.spacer.visible, "no room held while it stands aside")
	# 1366x768 (1280x720 at 150 %): next to the wide Miracles panel it would
	# cover the middle of the view, so it goes to the left.
	ui.size = Vector2(1366, 768)
	ui.powers._layout()
	g.place()
	assert_true(g.position.x + TutorialGuided.WIDTH <= 1366.0 * 0.5 or g.position.x >= 1366.0 * 0.5, "the middle stays free: %s" % g.position)
	ui.powers.visible = false
	# Cards that would not fit below it: the panel stands aside on the left.
	ui.size = Vector2(1920, 1080)
	g.place()
	assert_true(g.spacer.visible)
	var tall := Control.new()
	tall.custom_minimum_size = Vector2(10, 700)
	ui.right_column.add_child(tall)
	g.place()
	assert_true(g.column_crowded(), "a full right column")
	assert_eq(g.position.x, 16.0, "at the left while the cards need the column")
	assert_false(g.spacer.visible, "the cards get its room")
	tall.free()
	g.place()
	assert_true(g.spacer.visible, "back at the top right")
	ui.toggle_register()
	g.place()
	assert_eq(g.position.x, 16.0, "at the left while the register is open")


## Chapter 9 on SIM's speed API (Game.SPEEDS [0, 1, 2, 5, 10], speed lock,
## skip to morning at night, signal slowed_down): no step is dropped, the
## tutorial's own pauses work while the speed is locked, and the night step
## runs the world on to the evening so the skip can be played.
func test_time_chapter_with_the_real_speed_api() -> void:
	_start("village", "time")
	var g := ui.tutorial.guided
	assert_true(g.is_running())
	var f := g.features()
	for k in f:
		assert_true(bool(f[k]), "%s found on Game" % k)
	assert_eq(g.director.step_count(), 7, "every time step on this build")
	assert_eq(TutorialChecks.fastest(g.speeds()), 10, "4 = 10x is the fastest")
	assert_eq(g.director.step_id(), "pause")
	assert_eq(int(game.get("speed")), 1, "the pause step starts running")
	# The lock only stops automatic slow-downs: the tutorial still pauses.
	game.call("set_speed_lock", true)
	g._set_speed(0)
	assert_eq(int(game.get("speed")), 0, "paused while locked")
	g._set_speed(10)
	assert_eq(int(game.get("speed")), 10)
	game.call("set_speed_lock", false)
	while g.director.step_id() != "lock":
		g.director.skip_step()
	g.do_action({"do": "lock"})
	assert_true(bool(game.get("speed_locked")), "Show me locks the speed")
	g._process(0.3)
	assert_true(g._completing > 0.0, "locking passes the step")
	g.director.complete_step()
	assert_eq(g.director.step_id(), "morning")
	var w := ui.world()
	var hour := (w.tick % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR
	assert_true(hour >= 5 and hour < 20, "the tutorial valley is in daylight here (%d:00)" % hour)
	assert_true(g.evening_pending(), "the night step runs on to the evening")
	assert_eq(int(game.get("speed")), 0, "paused meanwhile")
	assert_false(bool((game.call("can_skip") as Dictionary)["ok"]), "no skip by day")
	g.run_to_evening(0.0)
	assert_false(g.evening_pending())
	assert_eq((w.tick % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR, 20, "evening")
	assert_eq(int(game.get("speed")), 1, "running again")
	assert_true(bool((game.call("can_skip") as Dictionary)["ok"]), "skip to morning possible now")
	g.do_action({"do": "skip"})
	assert_true(bool(game.get("skipping")), "Show me skips to morning")
	var guard := 0
	while bool(game.get("skipping")) and guard < 5000:
		game.call("_process", 0.016)
		guard += 1
	assert_eq(w.tick % World.TICKS_PER_DAY, 7 * World.TICKS_PER_HOUR, "the skip ends at 07:00")
	g._process(0.3)
	assert_true(g._completing > 0.0, "the morning passes the step")
