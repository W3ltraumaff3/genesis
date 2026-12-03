extends SceneTree
## Event pacing: plays a start with the greedy bot and reports when the
## player-visible events land in the day (simulation.md §2, ui.md §event
## pacing). Cards are every event the event feed turns into a card (all
## kinds but EventFeed.QUIET, plus `settlers_waiting`, which comes with the
## settler offer card).
## 1x = 5 ticks/s: 50 ticks = 10 real seconds, 1 game day = 4.8 minutes.
##   godot --headless --path godot -s res://tools/balance_events.gd -- [days=30] [seed=1] [preset=wagon] [players=1] [size=192]
## players > 1 plays a rival-gods world with one greedy town per player.

const WINDOW := 50   ## ticks: 10 real seconds at 1x


func _initialize() -> void:
	var days := 30
	var seed_value := 1
	var preset := "wagon"
	var players := 1
	var size := 192
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"days":
				days = int(kv[1])
			"seed":
				seed_value = int(kv[1])
			"preset":
				preset = kv[1]
			"players":
				players = int(kv[1])
			"size":
				size = int(kv[1])
	var ids: Array = []
	for i in players:
		ids.append(i + 1)
	var w := SimSetup.start_new_world(size, seed_value, "rivals" if players > 1 else "solo", ids, preset, "normal", players > 1, players)
	var log := collect(w, days)
	print(report(log, "size %d seed %d %s players %d, %d days" % [size, seed_value, preset, players, days]))
	quit()


## Plays `days` days with the greedy bot in every town; returns the events
## the first town's player sees (that town and world news) as [tick, kind],
## leaving out the ones the bot's own commands caused: it acts on the hour,
## where a player acts any time.
static func collect(w: World, days: int) -> Array:
	var log: Array = []
	var own := int(World.sorted_ids(w.towns)[0])
	var seen := w.next_event_id - 1
	for d in days:
		for h in 24:
			for tid in World.sorted_ids(w.towns):
				var town: Town = w.towns[tid]
				var player := town.founder_player if town.founder_player != 0 else 1
				for cmd in SimAutoPlayer.think(w, town, "greedy"):
					SimCommands.execute(w, player, cmd)
			seen = w.next_event_id - 1
			for q in 6:
				Sim.run(w, 10)
				for e in w.events:
					if int(e["id"]) > seen and int(e["town"]) in [own, 0]:
						log.append([int(e["tick"]), str(e["kind"])])
				seen = w.next_event_id - 1
	return log


static func is_card(kind: String) -> bool:
	return kind == "settlers_waiting" or not (kind in EventFeed.QUIET)


## Text report: cards by hour of day, kinds, and burst measures.
static func report(log: Array, title: String) -> String:
	var by_hour: Array[int] = []
	by_hour.resize(24)
	var by_kind := {}
	var ticks: Array[int] = []
	var by_minute := {}
	var minute_kinds := {}
	for e: Array in log:
		var kind := str(e[1])
		if not is_card(kind):
			continue
		var t := int(e[0])
		ticks.append(t)
		var m := t % World.TICKS_PER_DAY
		by_hour[m / World.TICKS_PER_HOUR] += 1
		by_kind[kind] = int(by_kind.get(kind, 0)) + 1
		by_minute[m] = int(by_minute.get(m, 0)) + 1
		var mk: Dictionary = minute_kinds.get(m, {})
		mk[kind] = int(mk.get(kind, 0)) + 1
		minute_kinds[m] = mk
	var s := measures(ticks)
	var out := "%s: %d cards (%d events)\n" % [title, ticks.size(), log.size()]
	out += "cards per hour of day:\n"
	for h in 24:
		out += "  %02d:00 %4d %s\n" % [h, by_hour[h], "#".repeat(int(ceil(by_hour[h] / 4.0)))]
	var kinds := by_kind.keys()
	kinds.sort_custom(func(a: String, b: String) -> bool: return int(by_kind[a]) > int(by_kind[b]) if by_kind[a] != by_kind[b] else a < b)
	out += "kinds: %s\n" % ", ".join(kinds.map(func(k: String) -> String: return "%s %d" % [k, by_kind[k]]))
	var mins := by_minute.keys()
	mins.sort_custom(func(a: int, b: int) -> bool: return int(by_minute[a]) > int(by_minute[b]) if by_minute[a] != by_minute[b] else a < b)
	var top: Array = []
	for m in mins.slice(0, 6):
		var mk: Dictionary = minute_kinds[m]
		top.append("%02d:%02d x%d (%s)" % [int(m) / 60, int(m) % 60, by_minute[m], ", ".join(mk.keys().map(func(k: String) -> String: return "%s %d" % [k, mk[k]]))])
	out += "busiest minutes of the day: %s\n" % ", ".join(top)
	out += "share 06:00-06:59: %.0f%% | most cards in one tick: %d | most in %d ticks (10 s at 1x): %d | windows with 3+ cards: %d" % [
		s["share_0600"] * 100.0, s["max_tick"], WINDOW, s["max_window"], s["windows3"]]
	return out


## Burst measures of card ticks (sorted): the most in one tick, the most in
## any WINDOW ticks, how many disjoint windows hold 3 or more, and the share
## landing between 06:00 and 06:59.
static func measures(ticks: Array[int]) -> Dictionary:
	var sorted := ticks.duplicate()
	sorted.sort()
	var max_tick := 0
	var max_window := 0
	var windows3 := 0
	var early := 0
	var j := 0
	var run := 0
	for i in sorted.size():
		run = run + 1 if i > 0 and sorted[i] == sorted[i - 1] else 1
		max_tick = maxi(max_tick, run)
		while sorted[i] - sorted[j] >= WINDOW:
			j += 1
		max_window = maxi(max_window, i - j + 1)
		var m := int(sorted[i]) % World.TICKS_PER_DAY
		if m >= 6 * 60 and m < 7 * 60:
			early += 1
	var i := 0
	while i < sorted.size():
		var k := i
		while k < sorted.size() and sorted[k] - sorted[i] < WINDOW:
			k += 1
		if k - i >= 3:
			windows3 += 1
			i = k
		else:
			i += 1
	return {"max_tick": max_tick, "max_window": max_window, "windows3": windows3,
		"share_0600": float(early) / float(maxi(1, sorted.size()))}
