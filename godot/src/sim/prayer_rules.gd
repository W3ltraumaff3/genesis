class_name SimPrayerRules
extends RefCounted
## The rules behind prayers.json `town_notes` (faith_and_goals.md §4a "The
## town in the prayer"): each `when` names a rule and its numbers; check()
## says whether it holds for the town and which goods fill {plenty} and
## {scarce}. `facts` come from SimPrayers.town_facts.

## Goods a note may name (never "goods": "goods pile up" reads badly).
const NAMED: Array[String] = ["food", "wood", "stone", "tools", "bricks", "steel", "concrete"]


## {ok: bool, slots: {plenty?, scarce?}}.
static func check(when: Dictionary, facts: Dictionary, town: Town) -> Dictionary:
	var rule := str(when.get("rule", ""))
	match rule:
		"food_below":
			return _ok(float(facts["food_days"]) < _n(when, "days", 3.0), {"scarce": "food"})
		"site_waits":
			return _site_waits(when, facts)
		"glut_famine":
			return _glut_famine(when, facts, town)
		"imbalance":
			return _imbalance(when, facts, town)
		"behind_age":
			return _behind_age(when, town)
		"homeless":
			return _ok(int(facts["homeless"]) >= int(_n(when, "min", 1.0)))
		"unemployed":
			var adults := int(facts["adults"])
			var idle := int(facts["jobless"])
			return _ok(idle >= int(_n(when, "min", 3.0)) and float(idle) >= _n(when, "share", 0.25) * float(adults))
		"deaths":
			return _ok(int(facts["deaths"]) >= int(_n(when, "min", 2.0)))
		"fire":
			var at := int(facts["fire_tick"])
			return _ok(at >= 0 and at >= int(facts.get("tick", at)) - int(_n(when, "days", 2.0)) * World.TICKS_PER_DAY)
		"treasury":
			return _ok(int(facts["treasury"]) <= int(_n(when, "max", 0.0)) and int(facts["population"]) >= int(_n(when, "min_pop", 8.0)))
		"unhappy":
			return _ok(float(facts["happiness"]) < _n(when, "max", 40.0))
		"no_shrine":
			return _ok(int(facts["shrines"]) == 0 and int(facts["population"]) >= int(_n(when, "min_pop", 6.0)))
		"stock_zero":
			var g := str(when.get("good", "tools"))
			return _ok(SimTowns.stock(town, g) <= 0 and int(facts["population"]) >= int(_n(when, "min_pop", 6.0)), {"scarce": g})
		"plenty":
			return _ok(float(facts["food_days"]) >= _n(when, "days", 10.0) and int(facts["treasury"]) >= int(_n(when, "coins", 300.0)))
		"stage_up":
			var at := int(town.stats.get("tier_up_tick_%d" % town.tier, -1))
			return _ok(town.tier > 0 and at >= 0 and int(facts.get("tick", at)) - at <= int(_n(when, "days", 2.0)) * World.TICKS_PER_DAY)
	return _ok(false)


static func _ok(yes: bool, slots: Dictionary = {}) -> Dictionary:
	return {"ok": yes, "slots": slots if yes else {}}


static func _n(when: Dictionary, key: String, fallback: float) -> float:
	return float(when.get(key, fallback))


## The good the open sites miss most beyond the stock (at least `min`).
static func _site_waits(when: Dictionary, facts: Dictionary) -> Dictionary:
	var short: Dictionary = facts["short"]
	var best := ""
	var most := int(_n(when, "min", 5.0)) - 1
	for g in NAMED:
		if int(short.get(g, 0)) > most:
			most = int(short[g])
			best = g
	return _ok(not best.is_empty(), {"scarce": best})


## A pile of one material (>= `min`) while food runs out (< `days`).
static func _glut_famine(when: Dictionary, facts: Dictionary, town: Town) -> Dictionary:
	if float(facts["food_days"]) >= _n(when, "days", 3.0):
		return _ok(false)
	var g := _most(when.get("goods", ["wood", "stone"]), town)
	return _ok(not g.is_empty() and SimTowns.stock(town, g) >= int(_n(when, "min", 1000.0)), {"plenty": g, "scarce": "food"})


## A pile of one material (>= `plenty`) while an open site waits for another
## that is (nearly) gone (<= `scarce`).
static func _imbalance(when: Dictionary, facts: Dictionary, town: Town) -> Dictionary:
	var rich := _most(when.get("goods", ["wood", "stone"]), town)
	if rich.is_empty() or SimTowns.stock(town, rich) < int(_n(when, "plenty", 500.0)):
		return _ok(false)
	var short: Dictionary = facts["short"]
	for g in NAMED:
		if g != rich and int(short.get(g, 0)) > 0 and SimTowns.stock(town, g) <= int(_n(when, "scarce", 5.0)):
			return _ok(true, {"plenty": rich, "scarce": g})
	return _ok(false)


## The newest material of the age at 0 while an older one piles up (>= `min`):
## `ages` [{good, stage, old: [goods]}], newest first wins.
static func _behind_age(when: Dictionary, town: Town) -> Dictionary:
	var ages: Array = when.get("ages", [])
	for k in range(ages.size() - 1, -1, -1):
		var a: Dictionary = ages[k]
		var g := str(a.get("good", ""))
		if town.tier < int(a.get("stage", 99)) or SimTowns.stock(town, g) > 0:
			continue
		var old := _most(a.get("old", []), town)
		if not old.is_empty() and SimTowns.stock(town, old) >= int(_n(when, "min", 300.0)):
			return _ok(true, {"plenty": old, "scarce": g})
	return _ok(false)


## The good of `goods` with the largest stock (ties: list order); "" if none.
static func _most(goods: Array, town: Town) -> String:
	var best := ""
	var most := 0
	for g in goods:
		var n := SimTowns.stock(town, str(g))
		if n > most:
			most = n
			best = str(g)
	return best
