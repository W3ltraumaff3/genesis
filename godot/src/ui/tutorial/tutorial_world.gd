class_name TutorialWorld
extends RefCounted
## The tutorial valley (tutorial.md §1.2): which setup a chapter uses, the
## top-ups after SimSetup built it, and the chapter preparations (a settler
## family, a prayer, faith for the lesson, a trader). Only SIM's own public
## setup calls and the fields the simulation itself writes at the same
## moments; applied between ticks on the solo host.

## The god's town of `player` (else the first town).
static func town_of(w: World, player: int) -> Town:
	if w == null or w.towns.is_empty():
		return null
	var id := SimSetup.home_town_id(w, player)
	if id != 0 and w.towns.has(id):
		return w.towns[id]
	return w.towns[World.sorted_ids(w.towns)[0]]


## SimSetup preset for a chapter setup.
static func preset_for(setup: String) -> String:
	return "big_valley" if setup == "village" else "wagon"


## Builds a complete tutorial world without the shell (tests and tools; the
## game goes through Main.generate_world so the loading screen animates).
static func build(setup: String, player: int = 1, player_name: String = "Player") -> World:
	var cfg := TutorialData.world_cfg()
	var w := SimSetup.start_new_world(int(cfg.get("size", 192)), int(cfg.get("seed", 4711)), "solo",
			[{"id": player, "name": player_name}], preset_for(setup), "normal")
	apply_setup(w, setup, player)
	return w


## After SimSetup: gentle difficulty, stock for the lessons, the village at
## the market town stage (territory as SimProgress.set_stage sets it), and the
## clock run on to the morning (worlds start at midnight; lessons need light
## and villagers who are up and about).
static func apply_setup(w: World, setup: String, player: int) -> void:
	var cfg := TutorialData.world_cfg()
	w.difficulty = str(cfg.get("difficulty", "gentle"))
	var t := town_of(w, player)
	if t == null:
		return
	var stock: Dictionary = cfg.get("village_stock" if setup == "village" else "wagon_stock", {})
	for g in stock:
		t.stock[g] = maxi(int(t.stock.get(g, 0)), int(stock[g]))
	if setup == "village" and t.tier < Town.Tier.MARKET_TOWN:
		# The village chapters teach markets, festivals and policies: they
		# run at the market town (stage 4), with the research it took.
		SimProgress.set_stage(w, t, Town.Tier.MARKET_TOWN)
		for st in range(0, t.tier):
			for tech in SimProgress.required_techs(st):
				if not SimProgress.has_tech(t, tech):
					(SimProgress.research_rw(t)["done"] as Array).append(tech)
		w.structures_revision += 1
	var until := int(float(cfg.get("start_hour", 7)) * World.TICKS_PER_HOUR)
	while w.tick < until:
		Sim.step(w)


## The tick the "Skip the night" step runs the world on to: half past the
## hour skipping starts (balance.json speed.skip_from_hour, 20:30), or -1 when
## it is night already (Game.can_skip: 20:00-05:00).
static func evening_tick(w: World) -> int:
	var from := SimCatalog.bali("speed.skip_from_hour", 20)
	var until := SimCatalog.bali("speed.skip_until_hour", 5)
	var day := w.tick / World.TICKS_PER_DAY
	var h := (w.tick % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR
	if h >= from or h < until:
		return -1
	return day * World.TICKS_PER_DAY + from * World.TICKS_PER_HOUR + World.TICKS_PER_HOUR / 2


## Chapter preparations (tutorial.json chapters[].prepare). Returns what was
## done, for the log and tests.
static func prepare(w: World, player: int, kinds: Array) -> Array[String]:
	var done: Array[String] = []
	var t := town_of(w, player)
	if t == null:
		return done
	for k in kinds:
		match str(k):
			"settlers":
				if _waiting_groups(w, t.id) == 0:
					var g := SimMigration.make_group(w, t, w.rng.stream("migration"))
					if not g.is_empty():
						done.append("settlers")
				else:
					done.append("settlers")
			"petition":
				if add_petition(w, t):
					done.append("petition")
			"faith":
				var cfg := TutorialData.world_cfg()
				var caps := SimFaith.compute_caps(w)
				w.faith_caps = caps
				var cap := float(caps.get(player, SimFaith.cap(w, player)))
				var want := maxf(cap * float(cfg.get("faith_fill", 0.9)), float(cfg.get("faith_min", 260)))
				if SimFaith.pool(w, player) < want:
					SimFaith.add_pool(w, player, want - SimFaith.pool(w, player))
				done.append("faith")
			"trader":
				if not SimEconomy.trader_present(w, t):
					SimEconomy._trader_arrives(w, t)
				if not t.trader.is_empty():
					var hours := int(TutorialData.world_cfg().get("trader_hours", 24))
					t.trader["until"] = maxi(int(t.trader.get("until", 0)), w.tick + hours * World.TICKS_PER_HOUR)
					done.append("trader")
	return done


## Settler groups waiting for an answer in a town.
static func _waiting_groups(w: World, town_id: int) -> int:
	var n := 0
	for o in EventFeed.offers(w):
		if int((o as Dictionary).get("town", 0)) == town_id:
			n += 1
	return n


## A prayer the god can grant with a power (marriage, inspire, heal ...),
## from SimFaith's own candidates; any candidate when none is grantable.
static func add_petition(w: World, t: Town) -> bool:
	if not SimFaith.open_petitions(t).is_empty():
		return true
	var list := SimFaith.candidates(w, t)
	if list.is_empty():
		return false
	var pick: Array = list[0]
	for c in list:
		if SimFaith.GRANT_KINDS.has(str((c as Array)[0])):
			pick = c
			break
	var pe := SimFaith.add_petition(w, t, str(pick[0]), int(pick[1]), int(pick[2]), str(pick[3]), pick[4])
	return not pe.is_empty()
