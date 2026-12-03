extends SceneTree
## ECON balance bot: plays towns with SimAutoPlayer per difficulty and style
## and prints economy, faith and goal curves (docs/specs/economy.md §11).
##   godot --headless --path godot -s res://tools/balance_econ.gd -- [days=60] [seed=1]
##       [difficulty=all|gentle|normal|hard] [style=all|passive|greedy|neglect] [preset=wagon|big_valley] [every=5]
##       [scenario=refugees|old_grudge|faithless]
## Styles: passive (houses and feeds), greedy (builds everything, answers
## prayers, uses powers when rich), neglect (does nothing). Passive and greedy
## open with a farm field and a woodcutter.


func _initialize() -> void:
	var days := 60
	var seed_value := 1
	var diffs: Array = ["gentle", "normal", "hard"]
	var styles: Array = ["passive", "greedy", "neglect"]
	var preset := "wagon"
	var every := 5
	var scenario := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("days="):
			days = int(a.trim_prefix("days="))
		elif a.begins_with("seed="):
			seed_value = int(a.trim_prefix("seed="))
		elif a.begins_with("difficulty=") and a != "difficulty=all":
			diffs = [a.trim_prefix("difficulty=")]
		elif a.begins_with("style=") and a != "style=all":
			styles = [a.trim_prefix("style=")]
		elif a.begins_with("preset="):
			preset = a.trim_prefix("preset=")
		elif a.begins_with("scenario="):
			scenario = a.trim_prefix("scenario=")
		elif a.begins_with("every="):
			every = maxi(1, int(a.trim_prefix("every=")))
	var summary: Array[String] = []
	for d in diffs:
		for s in styles:
			summary.append(run(str(d), str(s), preset, seed_value, days, every, scenario))
	print("\n== summary (%s, seed %d, %d days)" % [preset, seed_value, days])
	print("difficulty style  | pop min/end | homeless | food_days min/end | happy min/end | tier | goals | faith earned/spent | treasury | ledger")
	for line in summary:
		print(line)
	quit()


static func run(difficulty: String, style: String, preset: String, seed_value: int, days: int, every: int, scenario: String = "") -> String:
	var t0 := Time.get_ticks_msec()
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], preset)
	var conf := {"type": "configure_world", "difficulty": difficulty}
	if not scenario.is_empty():
		conf["scenario"] = scenario
	SimCommands.execute(w, 0, conf)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	print("\n== %s / %s / %s seed %d: %s" % [difficulty, style, preset, seed_value, town.name])
	print("day | pop home | food wood stone tools | fdays | happy | tier | faith (+/day) | coins treas/purses | goals | alerts")
	var min_food := 99.0
	var min_happy := 100.0
	var min_pop := 9999
	var earned := 0.0
	var last_pool := 0.0
	for d in days:
		for h in 24:
			if style != "neglect":
				var bot_style := "greedy" if style == "greedy" else "passive"
				for cmd in opening(w, town):
					SimCommands.execute(w, 1, cmd)
				if style == "greedy":
					for cmd in god_think(w, town, 1):
						SimCommands.execute(w, 1, cmd)
				for cmd in SimAutoPlayer.think(w, town, bot_style):
					SimCommands.execute(w, 1, cmd)
			var before := SimFaith.pool(w, 1)
			Sim.run(w, World.TICKS_PER_HOUR)
			earned += maxf(0.0, SimFaith.pool(w, 1) - before)
		min_food = minf(min_food, town.food_days)
		min_happy = minf(min_happy, float(town.stats.get("happiness", 0.0)))
		min_pop = mini(min_pop, town.population)
		if (d + 1) % every == 0 or d == 0:
			var purses := 0
			for hh in SimEconomy.households_of(w, town.id):
				purses += hh.purse
			var alerts: Array[String] = []
			for al in town.alerts:
				alerts.append(str(al["id"]))
			print("%3d | %3d %3d | %4d %4d %4d %3d | %5.1f | %3.0f | %s | %5.0f (+%3.0f) | %4d %4d | %d | %s" % [d + 1,
				town.population, town.population - town.homeless, SimTowns.stock(town, "food"), SimTowns.stock(town, "wood"),
				SimTowns.stock(town, "stone"), SimTowns.stock(town, "tools"), town.food_days, float(town.stats.get("happiness", 0.0)),
				SimCatalog.TIER_IDS[town.tier], SimFaith.pool(w, 1), SimFaith.income_per_day(w, 1), town.treasury, purses,
				(town.goals.get("done", []) as Array).size(), ",".join(alerts)])
	var ledger_ok := SimEconomy.money_total(w) == SimEconomy.money_expected(w)
	if not town.alerts.is_empty():
		print("  alert: ", town.alerts[0]["text"])
	print("  ledger %s, %d ms" % [town.ledger, Time.get_ticks_msec() - t0])
	if not w.scenario.is_empty():
		print("  scenario %s: %s (%s) at day %d" % [w.scenario["id"], w.scenario["state"], w.scenario.get("result", ""),
			int(w.scenario.get("end_tick", w.tick)) / World.TICKS_PER_DAY + 1])
	return "%-7s %-7s | %3d / %3d | %3d | %5.1f / %5.1f | %3.0f / %3.0f | %-7s | %2d | %4.0f / %4d | %4d | %s" % [difficulty, style,
		min_pop, town.population, town.homeless, min_food, town.food_days, min_happy, float(town.stats.get("happiness", 0.0)),
		SimCatalog.TIER_IDS[town.tier], (town.goals.get("done", []) as Array).size(), earned, int(town.stats.get("faith_spent", 0)),
		town.treasury, "ok" if ledger_ok else "BROKEN"]


## A sensible opening: a farm field and a woodcutter before the houses
## (SimAutoPlayer houses everyone first, which starves Hard starts), and
## another field whenever food runs short and there are many mouths.
static func opening(w: World, town: Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for want in ["farm_field", "woodcutter"]:
		var have := false
		for sid in SimTowns.index(w, town.id)["all"]:
			if (w.structures[sid] as Structure).type == want:
				have = true
		if have and want == "farm_field" and town.food_days < 3.0:
			# More mouths than fields: one more field (one site at a time).
			var fields := 0
			var building := false
			for sid in SimTowns.index(w, town.id)["all"]:
				var st: Structure = w.structures[sid]
				if st.type == "farm_field":
					fields += 1
					building = building or st.state != Structure.State.DONE
			have = building or fields >= 1 + town.population / 7
		if have:
			continue
		var near := town.center + (Vector2i(6, 6) if want == "farm_field" else Vector2i.ZERO)
		var spot := SimSetup.find_spot(w, town, want, near, town.radius)
		if bool(spot["ok"]):
			out.append({"type": "place_blueprint", "building": want, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
			var res := out[out.size() - 1]
			res["priority"] = 5
		return out
	return out


## A caring god: answers grantable prayers it can afford with a reserve,
## blesses fields when rich, provides food to hungry households, buys
## missing stone, tools and wood from traders and food in need.
static func god_think(w: World, town: Town, player: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pool := SimFaith.pool(w, player)
	for pe in SimFaith.open_petitions(town):
		if SimFaith.GRANT_KINDS.has(str(pe["kind"])) and pool >= float(pe["cost"]) + 10.0:
			out.append({"type": "answer_petition", "petition": int(pe["id"])})
			pool -= float(pe["cost"])
	if SimEconomy.trader_present(w, town) and town.treasury > 60:
		for want: Array in [["stone", 30, 20], ["tools", 4, 4], ["wood", 30, 20]]:
			var n := mini(int(want[2]), int(want[1]) - SimTowns.stock(town, str(want[0])))
			if n > 0 and SimEconomy.trade_check(w, town, str(want[0]), n).is_empty():
				out.append({"type": "trade", "town": town.id, "good": want[0], "amount": n})
	if SimEconomy.trader_present(w, town) and town.food_days < 2.0:
		var n := mini(30, town.treasury / 2)
		if n > 0 and SimEconomy.trade_check(w, town, "food", n).is_empty():
			out.append({"type": "trade", "town": town.id, "good": "food", "amount": n})
	if town.food_days < 2.0 and pool >= 30.0:
		var hungry: Household = null
		for hh in SimEconomy.households_of(w, town.id):
			if int(hh.pantry.get("food", 0)) == 0:
				hungry = hh
				break
		if hungry != null:
			out.append({"type": "power_provide", "household": hungry.id, "amount": 10})
			pool -= 20.0
	out.append_array(scenario_think(w, town, player, pool))
	if pool > 60.0:
		for sid in SimTowns.index(w, town.id)["workplaces"]:
			var s: Structure = w.structures[sid]
			if s.type == "farm_field" and s.blessed_until <= w.tick and SimTowns.workers_of(w, sid) > 0:
				out.append({"type": "power_bless_field", "structure": sid})
				break
	return out


## What a player does for the scenario's goal: a shrine and inspiring the
## least devout (faithless), mediating the feud (old grudge).
static func scenario_think(w: World, town: Town, player: int, pool: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not SimScenarios.running(w):
		return out
	match str(w.scenario["id"]):
		"faithless":
			var has := false
			for sid in SimTowns.index(w, town.id)["all"]:
				var st: Structure = w.structures[sid]
				if st.type == "shrine":
					has = true
					if st.state != Structure.State.DONE and st.priority == 0:
						out.append({"type": "prioritize_blueprint", "structure": sid, "priority": 10})
			if not has:
				var spot := SimSetup.find_spot(w, town, "shrine", town.center, town.radius)
				if bool(spot["ok"]):
					out.append({"type": "place_blueprint", "building": "shrine", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
			elif pool >= 15.0:
				var low: Person = null
				for pid in SimTowns.residents(w, town.id):
					var p: Person = w.people[pid]
					if low == null or SimFaith.devotion(p, player) < SimFaith.devotion(low, player):
						low = p
				if low != null:
					out.append({"type": "power_inspire", "person": low.id})
		"old_grudge":
			var hhs: Array = w.scenario.get("households", [])
			if hhs.size() < 2 or pool < 25.0:
				return out
			var f := SimEcon.find_feud(w, int(hhs[0]), int(hhs[1]))
			if f.is_empty():
				return out
			var cmd := {"type": "power_mediate", "feud": int(f["id"])}
			if bool(SimCommands.validate(w, player, cmd)["ok"]):
				out.append(cmd)
			elif pool >= 40.0:
				for hid in hhs:
					for p in SimTowns.members(w, w.households[int(hid)]):
						if SimFaith.devotion(p, player) < 50.0:
							out.append({"type": "power_inspire", "person": p.id})
							return out
	return out
