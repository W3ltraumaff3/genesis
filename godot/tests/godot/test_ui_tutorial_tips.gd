extends TestCase
## Contextual tips (tutorial.md §3): detectors, once only, the first delay
## and the gap between tips, the queue cap, lifetime, waiting while a
## decision card or window is open, the "tips" preference, tips the goal
## cards cover, and host-only tips skipped on clients.

const AREAS := ["ui"]

class ClientNet extends Node:
	func is_client() -> bool:
		return true

	func is_host() -> bool:
		return false

	func local_player_id() -> int:
		return 1


var game: Node
var ui: GameUi
var tips: TutorialTips
var now := [0.0]


func before_each() -> void:
	TutorialStore.configure(false)
	TutorialSession.clear()
	ShellPrefs.configure(false)
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 7)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	tips = ui.tutorial.tips
	tips.force_enabled = true
	now[0] = 0.0
	tips.now_fn = func() -> float: return float(now[0])
	tips.reset_session()
	tips.covered = [] as Array[String]


func after_each() -> void:
	TutorialData.reset_cache()
	ShellPrefs.configure(false)
	ui.free()
	game.free()


func _town() -> Town:
	return ui.town()


func test_tips_live_in_the_hud() -> void:
	assert_true(tips != null and tips.is_inside_tree(), "tips panel in the HUD")
	assert_false(tips.visible, "nothing shown at start")
	var bare := TutorialTips.new()
	bare.ui = ui
	assert_false(bare.enabled(), "outside the game shell tips stay off (tests, tools)")
	bare.free()


func test_detectors() -> void:
	var w := ui.world()
	var t := _town()
	assert_false(TutorialTips.happening("first_prayer", w, t))
	assert_true(TutorialWorld.add_petition(w, t) or not SimFaith.open_petitions(t).is_empty() or SimFaith.candidates(w, t).is_empty(),
			"a prayer added when anyone has a wish")
	if not SimFaith.open_petitions(t).is_empty():
		assert_true(TutorialTips.happening("first_prayer", w, t), "a prayer")
	assert_false(TutorialTips.happening("first_settlers", w, t))
	SimMigration.make_group(w, t, w.rng.stream("migration"))
	assert_true(TutorialTips.happening("first_settlers", w, t), "settlers wait")
	assert_false(TutorialTips.happening("first_tierup", w, t, {}, t.tier), "no tier-up yet")
	var was := t.tier
	t.tier = was + 1
	assert_true(TutorialTips.happening("first_tierup", w, t, {}, was), "tier rose this session")
	t.tier = was
	assert_false(TutorialTips.happening("first_trader", w, t))
	TutorialWorld.prepare(w, 1, ["trader"])
	assert_true(TutorialTips.happening("first_trader", w, t), "a trader")
	w.tick = 21 * World.TICKS_PER_HOUR
	assert_true(TutorialTips.happening("first_night", w, t), "night")
	w.tick = 12 * World.TICKS_PER_HOUR
	assert_false(TutorialTips.happening("first_night", w, t), "midday")
	var found := tips.detect(w, t)
	assert_has(found, "first_settlers")
	assert_has(found, "first_trader")


func test_once_only_first_delay_and_gap() -> void:
	tips.offer("first_trader")
	tips.offer("first_night")
	tips.offer("first_trader")
	assert_eq(tips.queue, ["first_trader", "first_night"] as Array[String], "queued once")
	tips._started_at = 0.0   # the session clock starts with the world
	tips.tick(5.0, false)
	assert_eq(tips.current, "", "not in the first seconds of a world")
	tips.tick(21.0, false)
	assert_eq(tips.current, "first_trader", "first tip after the first delay")
	assert_true(tips.visible)
	assert_true(TutorialStore.tip_seen("first_trader"), "marked seen when shown")
	tips.dismiss()
	tips.tick(30.0, false)
	assert_eq(tips.current, "", "the gap between tips")
	tips.tick(21.0 + 46.0, false)
	assert_eq(tips.current, "first_night", "next tip after the gap")
	tips.tick(21.0 + 46.0 + 21.0, false)
	assert_eq(tips.current, "", "a tip hides itself after its lifetime")
	tips.offer("first_trader")
	assert_false(tips.queue.has("first_trader"), "a seen tip never comes back")


func test_queue_cap_blocking_and_covered() -> void:
	for id in ["first_prayer", "first_settlers", "first_unhappy", "first_shortage", "first_trader"]:
		tips.offer(id)
	assert_eq(tips.queue.size(), 3, "at most three waiting")
	assert_false(TutorialStore.tip_seen("first_prayer"), "dropped tips are not seen")
	tips.queue.clear()
	tips.offer("first_unhappy")
	tips._started_at = 0.0
	ui.cards.shown.append({"key": "x", "actionable": true})
	assert_true(tips.blocked(), "a decision card blocks tips")
	tips.tick(100.0, tips.blocked())
	assert_eq(tips.current, "", "waits for the decision")
	ui.cards.shown.clear()
	ui.toggle_register()
	assert_true(tips.blocked(), "an open window blocks tips")
	ui.register.close()
	assert_false(tips.blocked())
	tips.tick(100.0, tips.blocked())
	assert_eq(tips.current, "first_unhappy")
	tips.dismiss()
	tips.covered = ["first_homeless"] as Array[String]
	tips.offer("first_homeless")
	assert_false(tips.queue.has("first_homeless"), "the goal cards teach this one")


func test_preference_and_dont_show() -> void:
	tips.offer("first_trader")
	tips.tick(25.0, false)
	assert_eq(tips.current, "first_trader")
	tips.turn_off()
	assert_false(tips.visible)
	assert_false(bool(ShellPrefs.get_value("gameplay", "tips")), "Don't show tips sets the preference")
	assert_false(tips.enabled(), "tips off")
	tips.offer("first_night")
	tips.poll()
	assert_eq(tips.current, "", "nothing while tips are off")
	ShellPrefs.set_value("gameplay", "tips", true)
	assert_true(tips.enabled())


func test_learn_more_opens_the_guide_topic() -> void:
	tips.offer("first_trader")
	tips.tick(25.0, false)
	assert_true(tips.learn_button.visible)
	tips.learn_more()
	assert_true(ui.help.visible, "the guide opens")
	assert_eq((ui.help as GuideWindow).current_topic, "traders", "at the tip's topic")


func test_host_only_tips_skip_clients() -> void:
	var d := TutorialData.data()
	(d["tips"] as Array).append({"id": "host_test", "title": "Speed", "text": "Host advice.", "guide": "time", "host_only": true})
	var net := ClientNet.new()
	ui.net = net
	tips.offer("host_test")
	assert_false(tips.queue.has("host_test"), "clients get no host-only tip")
	ui.net = null
	tips.offer("host_test")
	assert_true(tips.queue.has("host_test"), "hosts and solo players do")
	net.free()


## QA: a new world starts at midnight and "Night falls" came at once.
func test_night_tip_needs_a_day_first() -> void:
	var w := ui.world()
	var t := _town()
	w.tick = 1 * World.TICKS_PER_HOUR
	assert_false(tips.detect(w, t).has("first_night"), "not at the first midnight")
	w.tick = 12 * World.TICKS_PER_HOUR
	tips.detect(w, t)
	w.tick = 21 * World.TICKS_PER_HOUR
	assert_true(tips.detect(w, t).has("first_night"), "after a day")


## QA: a toast and the tip shared the top centre.
func test_tip_sits_below_toasts() -> void:
	ui.toast("Saved", "ok")
	tips.offer("first_trader")
	tips.tick(25.0, false)
	assert_true(tips.position.y >= ui.toasts.position.y + ui.toasts.get_combined_minimum_size().y, "below the toasts")
