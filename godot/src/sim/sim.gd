class_name Sim
extends RefCounted
## The simulation step. One call = one tick (one game minute). Order:
## hourly town bookkeeping, daily rules, then every person by ascending id.
## Commands are applied by the caller (Game) before the step.


static func step(w: World) -> void:
	var tick := w.tick
	if tick % World.TICKS_PER_HOUR == 0:
		for tid in World.sorted_ids(w.towns):
			var town: Town = w.towns[tid]
			SimTowns.hourly(w, town)
			SimSocial.hourly(w, town)
			SimMigration.hourly(w, town)
		if tick % World.TICKS_PER_DAY == 6 * World.TICKS_PER_HOUR:
			daily(w)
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


## Once per day at 06:00: life cycle, society, migration, tiers.
static func daily(w: World) -> void:
	SimLife.daily(w)
	SimSocial.daily(w)
	SimMigration.daily(w)
	for tid in World.sorted_ids(w.towns):
		SimTowns.update_tier(w, w.towns[tid])


## Runs `ticks` steps (tests, tools, catch-up).
static func run(w: World, ticks: int) -> void:
	for i in ticks:
		step(w)
