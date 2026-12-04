class_name Sim
extends RefCounted
## The simulation step. One call = one tick (one game minute). Order:
## hourly town bookkeeping, the daily rules due this minute, then every person
## by ascending id.
## Commands are applied by the caller (Game) before the step.


## The day's rules are spread over the waking day (06:00-20:00), so their
## events (births, deaths, weddings, settlers, ...) turn up one by one instead
## of all in the morning, and no tick carries much of the day's work (plan
## §6.3 performance). Every rule has fixed minutes (deterministic):
## - per-person life and faith rules: LIFE_SLOTS slots every 3 minutes from
##   06:01; id `i` (person or household) has slot (i * LIFE_MULT) % LIFE_SLOTS
##   (life_minute), so the low ids of a young world spread over the whole day;
## - weddings in the afternoon: WEDDING_SLOTS slots from 14:02, every 3 min,
##   the same way (WEDDING_MULT);
## - migration: each town at its own minute between 08:02 and 16:59
##   (migration_minute, from the town id);
## - tiers and ECON's daily_late at LATE_MINUTE (12:49), feuds cool at
##   FEUD_MINUTE (18:01).
## Life slots are on minutes = 1 (mod 3), the others on 2 (mod 3) except the
## two single minutes, so none lands on a town's hourly minute (3 i).
## Night (20:00-06:00, skip to morning) stays quiet.
const DAY_FROM := 6 * World.TICKS_PER_HOUR
const DAY_UNTIL := 20 * World.TICKS_PER_HOUR
const SLOT_STEP := 3
const LIFE_SLOTS := (DAY_UNTIL - DAY_FROM) / SLOT_STEP         ## 280: 06:01 ... 19:58
const LIFE_MULT := 97                                          ## coprime to 280
const LIFE_INV := 153                                          ## 97 * 153 = 1 (mod 280)
const WEDDING_FROM := 14 * World.TICKS_PER_HOUR + 2
const WEDDING_SLOTS := 80                                      ## 14:02 ... 17:59
const WEDDING_MULT := 33                                       ## coprime to 80
const WEDDING_INV := 17                                        ## 33 * 17 = 1 (mod 80)
const MIGRATION_FROM := 8 * World.TICKS_PER_HOUR + 2
const MIGRATION_SLOTS := 180                                   ## 08:02 ... 16:59
const MIGRATION_MULT := 37                                     ## coprime to 180: ids 1, 2, 3 ~ 2 h apart
const LATE_MINUTE := 12 * World.TICKS_PER_HOUR + 49
const FEUD_MINUTE := 18 * World.TICKS_PER_HOUR + 1
## w.econ key: the first day planned this way. Saves from before (and worlds
## that never ticked) get it on their first step: the day they are loaded on
## finishes the old morning schedule (LEGACY_*), so nothing runs twice or
## not at all that day.
const PLAN_KEY := "day_plan_from"
const LEGACY_START := 6 * World.TICKS_PER_HOUR
const LEGACY_SLICES := 20
const LEGACY_MIGRATION := LEGACY_START + 1 + LEGACY_SLICES     ## 06:21
const LEGACY_LATE := LEGACY_START + 50                         ## 06:50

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
	if not spread_day(w):
		_legacy_schedule(w, minute)
		return
	if minute <= DAY_FROM or minute >= DAY_UNTIL:
		return
	var k := minute - DAY_FROM - 1
	if k % SLOT_STEP == 0:
		# Slot k holds the ids with id % LIFE_SLOTS == k * LIFE_INV (mod).
		var r := (k / SLOT_STEP * LIFE_INV) % LIFE_SLOTS
		SimLife.daily_slice(w, r, LIFE_SLOTS)
		SimFaith.daily(w, r, LIFE_SLOTS)
	var wk := minute - WEDDING_FROM
	if wk >= 0 and wk % SLOT_STEP == 0 and wk / SLOT_STEP < WEDDING_SLOTS:
		SimSocial.weddings_slice(w, (wk / SLOT_STEP * WEDDING_INV) % WEDDING_SLOTS, WEDDING_SLOTS)
	var mk := minute - MIGRATION_FROM
	if mk >= 0 and mk % SLOT_STEP == 0 and mk / SLOT_STEP < MIGRATION_SLOTS:
		for tid in World.sorted_ids(w.towns):
			if migration_minute(int(tid)) == minute:
				SimMigration.daily_town(w, w.towns[tid])
	if minute == LATE_MINUTE:
		for tid in World.sorted_ids(w.towns):
			SimTowns.update_tier(w, w.towns[tid])
		SimEcon.daily_late(w)
	if minute == FEUD_MINUTE:
		SimSocial.feuds_daily(w)
	SimCoop.daily_minute(w, minute)   # co-op visits and service fees, spread (economy.md §6b.7)


## The minute of the day a town runs its migration rules.
static func migration_minute(town_id: int) -> int:
	return MIGRATION_FROM + SLOT_STEP * ((town_id * MIGRATION_MULT) % MIGRATION_SLOTS)


## The minute of the day person (or household) `id` has their life rules.
static func life_minute(id: int) -> int:
	return DAY_FROM + 1 + SLOT_STEP * ((id * LIFE_MULT) % LIFE_SLOTS)


## The minute of the day person `id` may marry (from the lower id of a pair).
static func wedding_minute(id: int) -> int:
	return WEDDING_FROM + SLOT_STEP * ((id * WEDDING_MULT) % WEDDING_SLOTS)


## True when today runs the spread plan; false on the day an old save was
## loaded on (it finishes the old morning schedule) and on a new world's
## first day (it begins at 07:00, after that schedule).
static func spread_day(w: World) -> bool:
	if not w.econ.has(PLAN_KEY):
		var m := w.tick % World.TICKS_PER_DAY
		w.econ[PLAN_KEY] = w.day() if m <= LEGACY_START else w.day() + 1
	return w.day() >= int(w.econ[PLAN_KEY])


## The morning schedule of saves from before the spread plan, for the rest of
## the day such a save is loaded on.
static func _legacy_schedule(w: World, minute: int) -> void:
	if minute < LEGACY_START + 1 or minute > LEGACY_LATE:
		return
	var k := minute - LEGACY_START - 1
	if k < LEGACY_SLICES:
		SimLife.daily_slice(w, k, LEGACY_SLICES)
		SimSocial.weddings_slice(w, k, LEGACY_SLICES)
		SimFaith.daily(w, k, LEGACY_SLICES)
		return
	var ids := World.sorted_ids(w.towns)
	var t := minute - LEGACY_MIGRATION
	if t >= 0 and t < ids.size():
		SimMigration.daily_town(w, w.towns[ids[t]])
	if minute == LEGACY_LATE:
		SimSocial.feuds_daily(w)
		for tid in ids:
			SimTowns.update_tier(w, w.towns[tid])
		SimEcon.daily_late(w)


## Ids of `d` (people or households) in slot `slot` of `slots`
## (id % slots == slot), ascending. Steps through the slot's ids when that is
## cheaper than filtering all of them, so a slot costs about d.size() / slots.
static func slot_ids(w: World, d: Dictionary, slot: int, slots: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if slots > 1 and w.next_id / slots < d.size():
		for id in range(slot, w.next_id, slots):
			if d.has(id):
				out.append(id)
		return out
	var ids: PackedInt32Array = w.person_ids() if is_same(d, w.people) else PackedInt32Array(World.sorted_ids(d))
	for id in ids:
		if id % slots == slot:
			out.append(id)
	return out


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
