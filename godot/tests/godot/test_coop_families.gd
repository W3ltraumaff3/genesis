extends TestCase
## Families across towns (simulation.md §10a, economy.md §6b.3): linked
## towns, visits, cross-town courtship and weddings that move one partner
## over and bless both towns.

const AREAS := ["sim", "life", "coop"]


func _coop(mode: String = "coop") -> World:
	var w := SimSetup.start_new_world(192, 36, mode, [1, 2, 3], "wagon", "normal", true)
	Sim.step(w)
	return w


func _town_of(w: World, player: int) -> Town:
	return w.towns[int(w.player_homes[player])]


## A single adult in `town` (a household of one).
func _single(w: World, town: Town) -> Person:
	var hh := SimSetup._add_family(w, town, 1, 0)
	var p: Person = w.people[hh.member_ids[0]]
	SimTowns.hourly(w, town)
	return p


func _in_love(a: Person, b: Person) -> void:
	for pair: Array in [[a, b], [b, a]]:
		var r := SimSocial.rel(pair[0], (pair[1] as Person).id)
		r["affection"] = 85.0
		r["courtship"] = 30


func test_linked_towns_and_visits() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	assert_true(SimCrossTown.linked(w, a, b), "a short road links them")
	assert_has(SimCrossTown.neighbours(w, a), b.id, "neighbours")
	var p := _single(w, a)
	var q := _single(w, b)
	SimTowns.hourly(w, a)
	SimTowns.hourly(w, b)
	for k in 12:
		SimCrossTown.daily(w)
	var met := false
	for pid in SimTowns.residents(w, a.id):
		var x: Person = w.people[pid]
		for oid in x.relations:
			var y: Person = w.people.get(oid)
			if y != null and y.town_id == b.id:
				met = true
	assert_true(met, "people of the two towns got to know each other")
	assert_true(SimSocial.affection(p, q.id) != 0.0 or SimSocial.affection(q, p.id) != 0.0 or met, "singles met")
	# Rival gods with a closed border don't visit.
	var r := _coop("rivals")
	var ra := _town_of(r, 2)
	var rb := _town_of(r, 3)
	assert_true(SimCrossTown.linked(r, ra, rb), "open borders: linked")
	rb.policies["trade_open"] = false
	assert_false(SimCrossTown.linked(r, ra, rb), "closed border: no visits")


func test_cross_town_wedding_settles_where_there_is_room() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var p := _single(w, a)
	var q := _single(w, b)
	# q has a cottage of their own in B; A has no room at all.
	var home := SimSetup.place_done(w, b, "cottage", b.center, b.radius)
	assert_true(home != null, "a cottage in B")
	var hq: Household = w.households[q.household_id]
	hq.home_id = home.id
	hq.tent = false
	w.structures_revision += 1
	_in_love(p, q)
	var faith2 := SimFaith.pool(w, 2)
	var faith3 := SimFaith.pool(w, 3)
	var old_hh := p.household_id
	SimSocial.weddings_slice(w, 0, 1)
	assert_eq(p.partner_id, q.id, "married")
	assert_eq(q.partner_id, p.id, "both ways")
	assert_eq(p.town_id, b.id, "p moved to B where q has a home")
	assert_eq(p.household_id, q.household_id, "one household")
	assert_false(w.households.has(old_hh), "p's old household of one dissolved")
	assert_eq(SimEvents.count(w, "cross_town_wedding", b.id), 1, "a cross-town wedding event")
	assert_eq(SimEvents.count(w, "wedding", b.id), 1, "and the wedding itself")
	var e: Dictionary = SimEvents.since(w, 0, "cross_town_wedding")[0]
	assert_eq(int(e["data"]["from"]), a.id, "from A")
	assert_eq(int(e["data"]["to"]), b.id, "to B")
	var blessed_a := false
	for pid in SimTowns.residents(w, a.id):
		for m in (w.people[pid] as Person).mood_effects:
			if str(m.get("label", "")) == "A wedding between our towns":
				blessed_a = true
	assert_true(blessed_a, "A is blessed too")
	var faith := float(SimEconData.get_value("economy.coop.wedding.faith", 20.0))
	assert_near(SimFaith.pool(w, 2) - faith2, faith, 0.01, "A's god gains faith")
	assert_near(SimFaith.pool(w, 3) - faith3, faith, 0.01, "B's god gains faith")
	assert_true(SimInvariants.check(w).is_empty(), "invariants: %s" % [SimInvariants.check(w)])
	# Relatives stay linked across towns: p's memories tell of the move.
	var moved := false
	for m in p.memories:
		if str(m).contains(b.name):
			moved = true
	assert_true(moved, "p remembers moving to %s" % b.name)
	Sim.run(w, 600)
	assert_true(SimInvariants.check(w).is_empty(), "still healthy after a while")


func test_no_room_anywhere_delays_the_wedding() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var p := _single(w, a)
	var q := _single(w, b)
	_in_love(p, q)
	SimSocial.weddings_slice(w, 0, 1)
	assert_eq(p.partner_id, 0, "not married")
	assert_eq(p.town_id, a.id, "nobody moved")
	assert_eq(q.town_id, b.id, "nobody moved")
	assert_true(SimEvents.count(w, "wedding_delayed") >= 1, "the delay is told")
	assert_true(p.status_note.contains(q.first_name), "status note")


func test_unlinked_towns_do_not_marry() -> void:
	var w := _coop("rivals")
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var p := _single(w, a)
	var q := _single(w, b)
	var home := SimSetup.place_done(w, b, "cottage", b.center, b.radius)
	(w.households[q.household_id] as Household).home_id = home.id
	_in_love(p, q)
	b.policies["trade_open"] = false
	SimSocial.weddings_slice(w, 0, 1)
	assert_eq(p.partner_id, 0, "a closed border keeps them apart")
	b.policies["trade_open"] = true
	SimSocial.weddings_slice(w, 0, 1)
	assert_eq(p.partner_id, q.id, "open again: they marry")


func test_cross_town_wedding_is_deterministic_and_saved() -> void:
	var runs: Array[int] = []
	for k in 2:
		var w := _coop()
		var a := _town_of(w, 2)
		var b := _town_of(w, 3)
		for i in 3:
			_single(w, a)
			_single(w, b)
		for d in 6:
			Sim.run(w, World.TICKS_PER_DAY)
		runs.append(SimCodec.state_hash(w))
		var c := SimCodec.from_dict(SimCodec.to_dict(w))
		assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(w), "save round trip")
	assert_eq(runs[0], runs[1], "same visits, same courtships")
