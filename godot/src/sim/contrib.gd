class_name SimContrib
extends RefCounted
## Contributions to other towns' construction sites, the shared Great Work
## and the valley progress (economy.md §6b.4). A small interface over
## SimConstruction: landmark and Great Work data come from the progression
## stream; here only the site's cost, its deliveries and the Great Work's
## catalog id (economy.json coop.great_work.id) matter.


static func great_work_id() -> String:
	return str(SimEconData.get_value("economy.coop.great_work.id", "sky_spire"))


static func is_great_work(s: Structure) -> bool:
	return s != null and s.type == great_work_id()


## True when a site takes materials from other towns: planned or being
## built, not a road or field.
static func accepts(w: World, s: Structure) -> bool:
	if s == null or not w.structures.has(s.id):
		return false
	if s.state != Structure.State.PLANNED and s.state != Structure.State.BUILDING:
		return false
	var b := SimCatalog.building(s.type)
	return not b.is_empty() and not SimCatalog.is_road(b) and not SimCatalog.is_field(b)


## Units of `good` a site still needs beyond what is delivered, hauled or on
## the road to it from other towns.
static func remaining(w: World, s: Structure, good: String) -> int:
	var need := int(SimConstruction.cost_of(s).get(good, 0)) - int(s.delivered.get(good, 0)) - int(s.incoming.get(good, 0))
	for c in w.caravans:
		if int(c.get("structure", 0)) == s.id and str(c["good"]) == good:
			need -= int(c["amount"])
	return maxi(0, need)


## Validation of contribute.
static func check(w: World, player: int, c: Dictionary) -> Dictionary:
	var town: Town = w.towns.get(int(c.get("town", 0)))
	if town == null:
		return SimCoop.fail("no_town")
	if not SimDeals.may_deal(w, player, town):
		return SimCoop.fail("not_your_town")
	var s: Structure = w.structures.get(int(c.get("structure", 0)))
	if s == null:
		return SimCoop.fail("no_structure")
	if not accepts(w, s):
		return SimCoop.fail("not_a_site")
	if s.town_id == town.id:
		return SimCoop.fail("same_town")
	var good := str(c.get("good", ""))
	if not SimDeals.goods().has(good):
		return SimCoop.fail("bad_good")
	var n := int(c.get("amount", 0))
	var left := remaining(w, s, good)
	if left <= 0:
		return SimCoop.fail("not_needed")
	if n < 1 or n > left:
		return SimCoop.fail("bad_amount", "at most %d" % left)
	var code := SimDeals.route_code(w, town, w.towns.get(s.town_id))
	if not code.is_empty():
		return SimCoop.fail(code)
	if SimTowns.stock(town, good) < n:
		return SimCoop.fail("not_enough_goods", "%d %s" % [n, good])
	return SimCommands.result(true)


static func contribute(w: World, c: Dictionary) -> Dictionary:
	var town: Town = w.towns[int(c["town"])]
	var s: Structure = w.structures[int(c["structure"])]
	var dst: Town = w.towns[s.town_id]
	var good := str(c["good"])
	var got := SimTowns.take_stock(town, good, int(c["amount"]), "towns")
	town.stats["exported_" + good] = int(town.stats.get("exported_" + good, 0)) + got
	var car := SimDeals.caravan(w, town, dst, good, got, 0, 0, "contribution", 0, s.id)
	var bname := str(SimCatalog.building(s.type).get("name", s.type)).to_lower()
	SimEcon.event(w, "contribution", dst.id, "%s sends %d %s for the %s of %s" % [town.name, got, good, bname, dst.name], [], [],
		{"from": town.id, "to": dst.id, "structure": s.id})
	return SimCommands.result(true, "", {"id": car["id"]})


## A contribution caravan arrived: what the site still takes goes into it
## (never above its cost), the rest into the town's stock.
static func arrive(w: World, c: Dictionary, dst: Town) -> void:
	var good := str(c["good"])
	var n := int(c["amount"])
	var s: Structure = w.structures.get(int(c.get("structure", 0)))
	var took := 0
	if s != null and s.town_id == dst.id and accepts(w, s):
		took = _deliver(w, s, int(c["from"]), good, n)
		if took > 0:
			var from := str(int(c["from"]))
			var mine: Dictionary = s.contributions.get(from, {})
			mine[good] = int(mine.get(good, 0)) + took
			s.contributions[from] = mine
			w.structures_revision += 1
	if n - took > 0:
		SimTowns.add_stock(dst, good, n - took, "towns")


## Hands materials to a site. The Great Work goes through the stage 7-10
## stream's API when it exists (`SimGreatWork.contribute(w, town_id,
## from_town_id, goods) -> int | {good: n}` taken), so that stream's phases
## and bookkeeping apply; everything else (and the Great Work until then)
## through SimConstruction.deliver. Returns the units the site took.
static func _deliver(w: World, s: Structure, from_town: int, good: String, n: int) -> int:
	if is_great_work(s):
		var api := great_work_api()
		if api != null:
			var r: Variant = api.call("contribute", w, s.town_id, from_town, {good: n})
			if r is Dictionary:
				# {ok, code, accepted: {good: n}, rest} (simulation.md §16f), or {good: n}.
				var took: Dictionary = (r as Dictionary).get("accepted", r)
				return clampi(int(took.get(good, 0)), 0, n)
			if typeof(r) == TYPE_INT or typeof(r) == TYPE_FLOAT:
				return clampi(int(r), 0, n)
	return SimConstruction.deliver(w, s, good, n, 0)


## The Great Work API of the stage 7-10 stream (class SimGreatWork with a
## static `contribute`), or null while it does not exist (thin adapter).
static func great_work_api() -> Script:
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == "SimGreatWork":
			var sc := load(str(c.get("path", ""))) as Script
			if sc != null and sc.has_method("contribute"):
				return sc
	return null


## Material units a town contributed to a site.
static func given(s: Structure, town_id: int) -> int:
	var n := 0
	var mine: Dictionary = s.contributions.get(str(town_id), {})
	for g in mine:
		n += int(mine[g])
	return n


# --- The Great Work -----------------------------------------------------------------

## Co-op with own towns: the Great Work needs a part from every active town.
static func needs_parts(w: World) -> bool:
	return w.mode == "coop" and w.own_towns


## Populated towns with a god (the ones that take part in the valley).
static func active_towns(w: World) -> Array[Town]:
	var out: Array[Town] = []
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if t.population > 0 and not SimDeals.gods_of(t).is_empty():
			out.append(t)
	return out


## Material units of the whole build: every phase of a landmark, else the cost.
static func total_units(w: World, s: Structure) -> int:
	var ph := SimConstruction.phases(s)
	if ph.is_empty():
		return SimConstruction.total_cost(s)
	var n := 0
	for i in ph.size():
		var c := SimConstruction.phase_cost(w, s, i)
		for g in c:
			n += int(c[g])
	return n


## Units each other active town must contribute (coop.great_work.share of all phases).
static func part_size(w: World, s: Structure) -> int:
	var share := SimEconData.f("economy.coop.great_work.share", 0.1)
	return maxi(1, int(ceil(float(total_units(w, s)) * share)))


## Active towns (other than the builder) still owing their part.
static func missing(w: World, s: Structure) -> Array[int]:
	var out: Array[int] = []
	if not is_great_work(s) or not needs_parts(w):
		return out
	var need := part_size(w, s)
	for t in active_towns(w):
		if t.id != s.town_id and given(s, t.id) < need:
			out.append(t.id)
	return out


## Whether a site may be finished now (SimConstruction.add_work).
static func may_finish(w: World, s: Structure) -> bool:
	return missing(w, s).is_empty()


## "Waiting for a part from Oakford and Elmstead" ("" when nothing is missing).
static func waiting_text(w: World, s: Structure) -> String:
	var names: Array[String] = []
	for tid in missing(w, s):
		names.append((w.towns[tid] as Town).name)
	if names.is_empty():
		return ""
	return "Waiting for a part from %s" % " and ".join(names)


## The valley as a whole: { stage, towns: [...], great_work: {...} }.
static func valley(w: World) -> Dictionary:
	var towns: Array[Dictionary] = []
	var stage := -1
	for t in active_towns(w):
		towns.append({"id": t.id, "name": t.name, "tier": t.tier, "population": t.population, "gods": SimDeals.gods_of(t)})
		stage = t.tier if stage < 0 else mini(stage, t.tier)
	var gw := {}
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if is_great_work(s):
			var parts := {}
			for t in active_towns(w):
				if t.id != s.town_id:
					parts[t.id] = given(s, t.id)
			gw = {"structure": s.id, "town": s.town_id, "done": s.state == Structure.State.DONE,
				"progress": s.progress if s.state != Structure.State.DONE else 1.0, "parts": parts, "part_size": part_size(w, s),
				"missing": missing(w, s)}
			break
	return {"stage": maxi(0, stage), "towns": towns, "great_work": gw}
