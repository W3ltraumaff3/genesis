extends TestCase
## HUD for the faith economy (ui.md §10): the big-work miracles in the
## palette (entries, visibility per mode, real prices with the tier
## multiplier, readable disabled reasons, targeting checks, commands through
## the panel), the faith pool against its soft cap, and the consecrated /
## blessed marks in the inspector and the top bar.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	_start("solo", [1], 192, 95, "wagon")


func after_each() -> void:
	_stop()


func _start(mode: String, players: Array, size: int, seed_value: int, preset: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", size, seed_value, mode, players, preset)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func _stop() -> void:
	silence_audio((Engine.get_main_loop() as SceneTree).root)
	if ui != null:
		ui.free()
		ui = null
	if game != null:
		game.free()
		game = null


func _restart(mode: String, players: Array, size: int, seed_value: int, preset: String) -> void:
	_stop()
	_start(mode, players, size, seed_value, preset)


## Miracles play sounds through the Audio autoload; a playback still running
## when the test process quits keeps its stream alive ("resources still in use").
static func silence_audio(root: Node) -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


## A wagon start after an hour has its shrine.
func _shrine() -> Structure:
	var w := _w()
	Sim.run(w, 61)
	var shrines: Array = SimTowns.index(w, ui.town_id)["shrines"]
	return w.structures[int(shrines[0])] if not shrines.is_empty() else null


func _tier_cost(tier: int) -> float:
	var scale: Array = GameUiData.data_file("powers").get("tier_cost", [1.0])
	return float(scale[clampi(tier, 0, scale.size() - 1)])


func _status(id: String) -> Dictionary:
	return PowersPanel.status(_w(), ui.player_id(), id, ui.town_id)


# --- palette entries ---------------------------------------------------------------------

func test_big_works_in_the_palette() -> void:
	for id in ["bless_town", "consecrate", "convert"]:
		var d := PowersPanel.def(id)
		assert_false(d.is_empty(), "%s is defined" % id)
		assert_eq(PowersPanel.command_for(d), str(d["cmd"]), "%s uses ECON's own command" % id)
		assert_true(ui.powers.button(id) != null, "%s has a button" % id)
	assert_eq(PowersPanel.def("bless_town")["cmd"], "power_bless_town")
	assert_eq(PowersPanel.def("consecrate")["cmd"], "power_consecrate")
	assert_eq(PowersPanel.def("convert")["cmd"], "power_convert")
	# The minimum prices come from powers.json.
	assert_eq(int(PowersPanel.def("bless_town")["cost"]), int(SimPowers.pv("power_bless_town", "min")))
	assert_eq(int(PowersPanel.def("convert")["cost"]), int(SimPowers.pv("power_convert", "min")))
	assert_eq(int(PowersPanel.def("consecrate")["cost"]), int(SimPowers.pv("power_consecrate", "cost_shrine")))
	assert_has(PowersPanel.rule_text(PowersPanel.def("bless_town")), "per resident")
	assert_has(PowersPanel.rule_text(PowersPanel.def("consecrate")), "400")
	assert_has(PowersPanel.describe(PowersPanel.def("convert")), "14 tiles")
	# Solo: no sermons.
	ui.powers.toggle()
	ui.refresh_all()
	assert_false(ui.powers.button("convert").visible, "sermon hidden outside rival gods")
	assert_true(ui.powers.button("bless_town").visible, "bless the town shown")
	assert_true(ui.powers.button("consecrate").visible, "consecrate shown")
	assert_eq(str(_status("convert")["code"]), "not_rivals")
	# Every small miracle is usable through ECON's commands now.
	_w().faith_pools[1] = 500.0
	ui.refresh_all()
	assert_false(ui.powers.button("heal").disabled, "heal enabled with faith")
	assert_eq(str(ui.powers.last_status["heal"]["cost_text"]), "10 faith")


func test_prices_include_the_tier_multiplier() -> void:
	var w := _w()
	var t := _town()
	w.faith_pools[1] = 5000.0
	for tier in [Town.Tier.CAMP, Town.Tier.VILLAGE, Town.Tier.TOWN]:
		t.tier = tier
		for pair: Array in [["bless", "power_bless_field", 15], ["rain", "power_rain", 20], ["mediate", "power_mediate", 25]]:
			var base := int(SimPowers.pv(str(pair[1]), "cost", float(pair[2])))
			var want := roundi(float(base) * _tier_cost(tier))
			var st := _status(str(pair[0]))
			assert_eq(int(st["cost"]), want, "%s at tier %d" % [pair[0], tier])
			assert_eq(str(st["cost_text"]), "%d faith" % want, "%s label at tier %d" % [pair[0], tier])
			assert_eq(PowersPanel.price(w, {"type": pair[1], "town": t.id}), want, "price() = SimPowers.cost")
		# Powers on one person keep their price.
		assert_eq(int(_status("heal")["cost"]), int(SimPowers.pv("power_heal", "cost")), "heal unscaled")
	t.tier = Town.Tier.VILLAGE
	var bt := _status("bless_town")
	assert_true(bool(bt["ok"]), "bless the town at a village: %s" % bt)
	assert_eq(int(bt["cost"]), maxi(int(SimPowers.pv("power_bless_town", "min")), int(SimPowers.pv("power_bless_town", "per_person")) * t.population),
		"6 per resident, min 80")
	ui.powers.toggle()
	ui.refresh_all()
	var cost_label := ui.powers.button("bless").find_child("Cost", true, false) as Label
	assert_eq(cost_label.text, "%d faith" % roundi(15.0 * _tier_cost(Town.Tier.VILLAGE)), "the palette shows the scaled price")


# --- disabled states and reasons ---------------------------------------------------------

func test_bless_town_reasons() -> void:
	var w := _w()
	var t := _town()
	t.tier = Town.Tier.HAMLET
	w.faith_pools[1] = 5000.0
	var st := _status("bless_town")
	assert_false(bool(st["ok"]))
	assert_eq(str(st["code"]), "tier_too_low_power")
	assert_eq(str(st["reason"]), "Needs a Village (%s is a Hamlet)" % t.name)
	t.tier = Town.Tier.VILLAGE
	w.faith_pools[1] = 10.0
	st = _status("bless_town")
	assert_eq(str(st["code"]), "not_enough_faith")
	assert_eq(str(st["reason"]), "Not enough faith (%d needed, you have 10)" % int(st["cost"]))
	w.faith_pools[1] = 5000.0
	t.stats["blessed_until"] = w.tick + 2 * World.TICKS_PER_DAY
	st = _status("bless_town")
	assert_eq(str(st["code"]), "already_blessed")
	assert_eq(str(st["reason"]), "%s is already blessed (2 days left)" % t.name)
	ui.powers.toggle()
	ui.refresh_all()
	var b := ui.powers.button("bless_town")
	assert_true(b.disabled, "disabled while blessed")
	assert_has(b.tooltip_text, "already blessed", "the tooltip says why")
	t.stats["blessed_until"] = w.tick + 5 * World.TICKS_PER_HOUR
	assert_eq(PowersPanel.reason_text(w, 1, {"type": "power_bless_town", "town": t.id}, {"code": "already_blessed"}),
		"%s is already blessed (5 hours left)" % t.name, "hours below a day")
	t.stats["blessed_until"] = 0
	ui.refresh_all()
	assert_false(b.disabled, "enabled again")


func test_consecrate_reasons() -> void:
	var w := _w()
	var t := _town()
	w.faith_pools[1] = 5000.0
	var shrine := _shrine()
	assert_true(shrine != null, "wagon start has a shrine")
	# Nothing finished to consecrate (the shrine still a building site).
	shrine.state = Structure.State.BUILDING
	var none := _status("consecrate")
	assert_eq(str(none["code"]), "no_holy_place", "nothing to consecrate without a finished shrine")
	assert_eq(str(none["reason"]), "Build a shrine, a chapel, a garden or a fountain to consecrate")
	shrine.state = Structure.State.DONE
	t.tier = Town.Tier.HAMLET
	var st := _status("consecrate")
	assert_eq(str(st["code"]), "tier_too_low_power")
	assert_eq(str(st["reason"]), "Needs a Village (%s is a Hamlet)" % t.name)
	t.tier = Town.Tier.VILLAGE
	st = _status("consecrate")
	assert_true(bool(st["ok"]), "a village consecrates its shrine: %s" % st)
	assert_eq(int(st["cost"]), int(SimPowers.pv("power_consecrate", "cost_shrine")))
	w.faith_pools[1] = 50.0
	st = _status("consecrate")
	assert_eq(str(st["code"]), "not_enough_faith")
	assert_eq(str(st["reason"]), "Not enough faith (120 needed, you have 50)")
	w.faith_pools[1] = 5000.0
	shrine.consecrated = true
	st = _status("consecrate")
	assert_eq(str(st["code"]), "already_consecrated")
	assert_eq(str(st["reason"]), "Already consecrated")
	# A garden waits for the Town tier; a well can never be holy.
	var garden := SimSetup.place_done(w, t, "garden", t.center + Vector2i(-8, 6), 14)
	assert_true(garden != null, "garden placed")
	st = _status("consecrate")
	assert_eq(str(st["code"]), "tier_too_low_power", "only the garden is left")
	assert_eq(str(st["reason"]), "Needs a Town (%s is a Village)" % t.name)
	var well := SimSetup.place_done(w, t, "well", t.center, 14)
	var wc := PowersPanel.check_command(w, 1, {"type": "power_consecrate", "structure": well.id})
	assert_eq(str(wc["code"]), "not_holy")
	assert_eq(str(wc["reason"]), "Only a shrine, a chapel, a garden or a fountain can be consecrated")
	t.tier = Town.Tier.TOWN
	st = _status("consecrate")
	assert_true(bool(st["ok"]), "holy site at the Town tier")
	assert_eq(int(st["cost"]), int(SimPowers.pv("power_consecrate", "cost_holy_site")))


func test_convert_reasons_in_rival_gods() -> void:
	var solo := PowersPanel.check_command(_w(), 1, {"type": "power_convert", "town": ui.town_id})
	assert_eq(str(solo["code"]), "not_rivals")
	assert_eq(str(solo["reason"]), "Sermons only exist between rival gods")
	_restart("rivals", [1, 2], 384, 36, "wagon")
	var w := _w()
	Sim.step(w)
	var ids := World.sorted_ids(w.towns)
	var mine: Town = w.towns[ids[0]]
	var theirs: Town = w.towns[ids[1]]
	assert_eq(mine.founder_player, 1, "first town is ours")
	w.faith_pools[1] = 5000.0
	ui.set_town(mine.id)
	ui.powers.toggle()
	ui.refresh_all()
	assert_true(ui.powers.button("convert").visible, "sermon shown between rival gods")
	var st := _status("convert")
	assert_true(bool(st["ok"]), "can preach in the rival town: %s" % st)
	var want := maxi(int(SimPowers.pv("power_convert", "min")), int(SimPowers.pv("power_convert", "per_person")) * theirs.population)
	assert_eq(str(st["cost_text"]), "from %d faith" % want)
	var own := PowersPanel.check_command(w, 1, {"type": "power_convert", "town": mine.id})
	assert_eq(str(own["code"]), "own_town")
	assert_eq(str(own["reason"]), "These people already follow you; preach in a rival's town")
	theirs.stats["sermon_1"] = w.tick
	st = _status("convert")
	assert_eq(str(st["code"]), "too_soon")
	assert_eq(str(st["reason"]), "You preached in %s recently (again in 2 days)" % theirs.name)
	theirs.stats["sermon_1"] = w.tick - 2 * World.TICKS_PER_DAY + 3 * World.TICKS_PER_HOUR
	assert_eq(str(_status("convert")["reason"]), "You preached in %s recently (again in 3 hours)" % theirs.name)
	theirs.stats.erase("sermon_1")
	w.faith_pools[1] = 20.0
	st = _status("convert")
	assert_eq(str(st["code"]), "not_enough_faith")
	assert_eq(str(st["reason"]), "Not enough faith (%d needed, you have 20)" % want)
	ui.refresh_all()
	assert_true(ui.powers.button("convert").disabled, "disabled without faith")
	# Sent through the panel: the command reaches the simulation.
	w.faith_pools[1] = 5000.0
	ui.powers._cast(PowersPanel.def("convert"), {"kind": "town", "id": theirs.id, "tile": theirs.center})
	game.call("step_tick")
	assert_eq(int(theirs.stats.get("sermon_1", -1)), w.tick - 1, "sermon held")
	assert_near(SimFaith.pool(w, 1), 5000.0 - float(want), 0.5, "paid the sermon")


# --- the soft cap --------------------------------------------------------------------------

func test_cap_display() -> void:
	var w := _w()
	w.faith_pools[1] = 420.0
	w.faith_caps[1] = 950.0
	ui.powers.toggle()
	ui.refresh_all()
	var s := ui.summary()
	assert_near(float(s["faith_cap"]), 950.0, 0.001, "summary carries the cap")
	var chip := ui.hud_top.faith_chip()
	assert_eq(str(chip["text"]), "420 / 950")
	assert_true(bool(chip["bar_visible"]), "bar shown")
	assert_near(float(chip["bar"]), 420.0 / 950.0 * 100.0, 0.01, "bar = pool / cap")
	assert_eq(str(chip["style"]), "HudChip", "calm below 80 %")
	assert_has(str(chip["tip"]), "Income slows above 60% of the cap (570)")
	assert_has(str(chip["tip"]), "above 80% (760) slowly fades")
	assert_has(str(chip["tip"]), "Spend it")
	assert_has(str(chip["caption"]), "/day")
	var fd := ui.powers.faith_display()
	assert_has(str(fd["text"]), "Faith 420 / 950")
	assert_eq(str(fd["tip"]), str(chip["tip"]), "same tooltip in the panel")
	assert_eq(GameUiData.faith_level(420.0, 950.0), 0)
	assert_eq(GameUiData.faith_level(600.0, 950.0), 1, "income slows above 60 %")
	assert_eq(GameUiData.faith_level(900.0, 950.0), 2, "fading above 80 %")
	w.faith_pools[1] = 1200.0
	ui.refresh_all()
	chip = ui.hud_top.faith_chip()
	assert_eq(str(chip["text"]), "1200 / 950")
	assert_near(float(chip["bar"]), 100.0, 0.01, "bar full above the cap")
	assert_eq(str(chip["style"]), "HudChipWarn", "warns while faith fades")
	# The real cap from the simulation: base before the first hour.
	assert_near(GameUiData.faith_cap(w, 2), SimFaith.cap(w, 2), 0.001)


## QA: the faith chip's "+N/day" counted injected faith (goal rewards) as
## income. Chip and Miracles header read one helper,
## GameUiData.faith_income_per_day; a reward grows the pool, not the income.
func test_faith_income_comes_from_one_helper() -> void:
	var w := _w()
	Sim.run(w, 180)
	ui.powers.toggle()
	ui.refresh_all()
	var inc := GameUiData.faith_income_per_day(w, 1, _town())
	assert_true(inc >= 0.0, "known income: %s" % inc)
	assert_near(float(ui.summary()["faith_income"]), inc, 0.001, "the summary uses the helper")
	assert_eq(str(ui.hud_top.faith_chip()["caption"]), "Faith +%d/day" % int(round(inc)))
	assert_has(str(ui.powers.faith_display()["text"]), "(+%d/day)" % int(round(inc)))
	# A goal reward (SimGoals pays through SimFaith.add_pool).
	SimFaith.add_pool(w, 1, 500.0)
	ui.refresh_all()
	assert_near(GameUiData.faith_income_per_day(w, 1, _town()), inc, 0.001, "a reward is not income")
	assert_eq(str(ui.hud_top.faith_chip()["caption"]), "Faith +%d/day" % int(round(inc)), "chip unchanged by the reward")
	assert_eq(GameUiData.faith_income_per_day(null, 1), -1.0, "no world: unknown")


# --- inspector, top bar ------------------------------------------------------------------

func test_inspector_marks_and_blessing() -> void:
	var w := _w()
	var t := _town()
	var shrine := _shrine()
	t.tier = Town.Tier.VILLAGE
	w.faith_pools[1] = 5000.0
	ui.select_structure(shrine.id, false)
	ui.refresh_all()
	var btn := ui.inspector.find_child("ConsecrateButton", true, false) as Button
	assert_true(btn != null, "consecrate button on a shrine")
	assert_eq(btn.text, "Consecrate (120 faith)")
	assert_false(btn.disabled, "usable at a village")
	t.tier = Town.Tier.HAMLET
	ui.refresh_all()
	assert_true(btn.disabled, "disabled at a hamlet")
	assert_has(btn.tooltip_text, "Needs a Village")
	shrine.consecrated = true
	ui.refresh_all()
	assert_true(ui.inspector.find_child("ConsecrateButton", true, false) == null, "no button once consecrated")
	assert_true(_label_with(ui.inspector, "Consecrated"), "marked consecrated")
	assert_true(_label_with(ui.inspector, "Prayers here count double"), "explains the effect")
	# A blessed town: inspector and top bar.
	t.stats["blessed_until"] = w.tick + 2 * World.TICKS_PER_DAY
	ui.select("town", t.id)
	ui.refresh_all()
	var bl := ui.inspector.find_child("BlessedSeason", true, false) as Label
	assert_true(bl != null, "blessed season shown on the town")
	assert_eq(bl.text, "2 days left")
	assert_has(ui.hud_top._tier_text.text, "Blessed")
	assert_has(ui.hud_top._town_box.tooltip_text, "Blessed season: 2 days left")
	t.stats["blessed_until"] = 0
	ui.refresh_all()
	assert_true(ui.inspector.find_child("BlessedSeason", true, false) == null, "gone when it ends")


func _label_with(root: Node, text: String) -> bool:
	for n in root.find_children("*", "Label", true, false):
		if (n as Label).text.contains(text):
			return true
	return false


# --- targeting and commands --------------------------------------------------------------

func test_targeting_checks_and_commands() -> void:
	var w := _w()
	var t := _town()
	var shrine := _shrine()
	w.faith_pools[1] = 5000.0
	t.tier = Town.Tier.HAMLET
	ui.powers.use("bless_town")
	assert_eq(ui.tool, "power", "targeting started")
	var target := ui.build_tool._power_target(t.center)
	assert_eq(str(target.get("kind", "")), "town", "a town is picked")
	assert_eq(int(target["id"]), t.id)
	var check := ui.build_tool.power_check(target)
	assert_false(bool(check["ok"]), "hamlet can't be blessed")
	assert_has(str(check["reason"]), "Needs a Village")
	t.tier = Town.Tier.VILLAGE
	check = ui.build_tool.power_check(target)
	assert_true(bool(check["ok"]), "village: %s" % check)
	var cost := maxi(80, 6 * t.population)
	assert_eq(str(check["cost_text"]), "%d faith" % cost)
	assert_true(ui.build_tool._power_target(t.center + Vector2i(t.radius + 40, 0)).is_empty() or w.towns.size() > 1,
		"nothing to pick outside towns")
	ui.build_tool.cancel()
	# Bless the town through the panel's command path.
	ui.powers._cast(PowersPanel.def("bless_town"), target)
	game.call("step_tick")
	assert_true(GameUiData.blessing_left(w, t) > 0, "the season began")
	assert_near(SimFaith.pool(w, 1), 5000.0 - float(cost), 0.5, "paid the real price")
	# Consecrate: any structure can be pointed at, the check explains.
	ui.powers.use("consecrate")
	var well := SimSetup.place_done(w, t, "well", t.center, 14)
	var wt := ui.build_tool._power_target(well.tile)
	assert_eq(str(wt.get("kind", "")), "structure")
	assert_has(str(ui.build_tool.power_check(wt)["reason"]), "Only a shrine")
	var st := ui.build_tool._power_target(shrine.tile)
	assert_true(bool(ui.build_tool.power_check(st)["ok"]), "the shrine can be consecrated")
	ui.build_tool.cancel()
	var before := SimFaith.pool(w, 1)
	ui.powers._cast(PowersPanel.def("consecrate"), {"kind": "structure", "id": shrine.id, "tile": shrine.tile})
	game.call("step_tick")
	assert_true(shrine.consecrated, "consecrated through the panel")
	assert_near(before - SimFaith.pool(w, 1), 120.0, 0.5, "for 120 faith")


func test_client_without_permission() -> void:
	# A client whose host withheld "powers": everything disabled with the reason.
	var fake := FakeSession.new()
	var fake_net := FakeNet.new()
	ui.session = fake
	ui.net = fake_net
	_w().faith_pools[1] = 5000.0
	ui.powers.toggle()
	ui.refresh_all()
	assert_true(ui.powers.button("heal").disabled, "heal disabled")
	assert_has(ui.powers.button("heal").tooltip_text, "The host has not allowed you to use miracles")
	ui.session = null
	ui.net = null
	fake.free()
	fake_net.free()


class FakeSession extends Node:
	func can(_id: int, perm: String) -> bool:
		return perm != "powers"

	func player_name(id: int) -> String:
		return "God %d" % id

	func player_color(_id: int) -> Color:
		return Color.WHITE


class FakeNet extends Node:
	func is_client() -> bool:
		return true

	func is_host() -> bool:
		return false

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return 1
