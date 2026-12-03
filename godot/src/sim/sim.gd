class_name Sim
extends RefCounted
## The simulation step. One call = one tick (one game minute). Order:
## hourly town bookkeeping, daily rules, then every person by ascending id.
## Commands are applied by the caller (Game) before the step.


## The day's rules run spread over the morning so no tick carries them all
## (plan §6.3 performance): hourly bookkeeping at 06:00, then from 06:01
## DAILY_SLICES minutes of per-person slices (life, weddings, faith drift),
## then one minute per town for migration, then feuds, tiers and ECON's
## late daily rules. Same order every day: deterministic.
const DAILY_START := 6 * World.TICKS_PER_HOUR
const DAILY_SLICES := 20
const MIGRATION_START := DAILY_START + 1 + DAILY_SLICES        ## 06:21
const LATE_MINUTE := DAILY_START + 50                          ## 06:50


## Towns do their hourly bookkeeping at staggered minutes (town i at minute
## TOWN_STAGGER * i of each hour), so a world of several towns has no
## hourly spike.
const TOWN_STAGGER := 3


static func step(w: World) -> void:
	var tick := w.tick
	var in_hour := tick % World.TICKS_PER_HOUR
	if in_hour == 0:
		SimWeather.hourly(w)
	if in_hour % TOWN_STAGGER == 0:
		var ids := World.sorted_ids(w.towns)
		var k := in_hour / TOWN_STAGGER
		if k < ids.size():
			var town: Town = w.towns[ids[k]]
			SimTowns.hourly(w, town)
			SimSocial.hourly(w, town)
			SimMigration.hourly(w, town)
			SimEcon.town_hourly(w, town, (tick % World.TICKS_PER_DAY) / World.TICKS_PER_HOUR)
	_daily_schedule(w, tick % World.TICKS_PER_DAY)
	SimEcon.step(w)   # economy, faith, goals, trade (stream SIM-ECON)
	for pid in w.person_ids():
		var p: Person = w.people.get(pid)
		if p == null:
			continue
		var town: Town = w.towns.get(p.town_id)
		var lod := town.lod if town != null else 1
		if lod <= 1:
			SimPeople.update(w, p, 1)
		elif (tick + p.town_id) % lod == 0:
			# Coarse step for towns nobody watches (plan §4.8).
			SimPeople.update(w, p, lod)
	w.tick += 1


static func _daily_schedule(w: World, minute: int) -> void:
	if minute < DAILY_START + 1 or minute > LATE_MINUTE:
		return
	var k := minute - DAILY_START - 1
	if k < DAILY_SLICES:
		SimLife.daily_slice(w, k, DAILY_SLICES)
		SimSocial.weddings_slice(w, k, DAILY_SLICES)
		SimFaith.daily(w, k, DAILY_SLICES)
		return
	var ids := World.sorted_ids(w.towns)
	var t := minute - MIGRATION_START
	if t >= 0 and t < ids.size():
		SimMigration.daily_town(w, w.towns[ids[t]])
	if minute == LATE_MINUTE:
		SimSocial.feuds_daily(w)
		for tid in ids:
			SimTowns.update_tier(w, w.towns[tid])
		SimEcon.daily_late(w)


## All daily rules at once, in schedule order (tests, tools).
static func daily(w: World) -> void:
	SimLife.daily(w)
	SimSocial.daily(w)
	SimFaith.daily(w)
	SimMigration.daily(w)
	for tid in World.sorted_ids(w.towns):
		SimTowns.update_tier(w, w.towns[tid])
	SimEcon.daily_late(w)


## Runs `ticks` steps (tests, tools, catch-up).
static func run(w: World, ticks: int) -> void:
	for i in ticks:
		step(w)
