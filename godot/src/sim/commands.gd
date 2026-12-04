class_name SimCommands
extends RefCounted
## Player commands: typed dictionaries, validated on the host with a clear
## reason, applied at a tick boundary and recorded in the replay log.
##
## Every command has "type". Fields per type:
##   found_town           site: int, name: String (optional, generated if empty)
##   join_player          player: int, name: String (host/world only, acting
##                        player 0): own start for a joining player (SimSetup.join_player)
##   place_blueprint      building: String (catalog id), tile: Vector2i | [x, y],
##                        rotation: int 0..3 (optional), town: int
##   cancel_blueprint     structure: int
##   demolish             structure: int
##   prioritize_blueprint structure: int, priority: int (optional; default = top)
##   assign_job           person: int, workplace: int (0 = none),
##                        profession: "builder" (optional, with workplace 0)
##   upgrade              structure: int (a home goes up one level in place;
##                        a dirt road becomes paved)
##   research             town: int, tech: String (tech.json id)
##   choose_landmark_bonus town: int, landmark: String, bonus: String
##   join_homes           structures: [int] (neighbouring homes, same level)
##   offer_faith          structure: int (the Great Work), amount: int (faith
##                        from the acting god's pool for the current phase)
##   choose_life_goal     person: int, goal: String (player 0 only: the host's
##                        AI picks one of the offered ambitions, SimLifeGoals)
## The acting player id is passed separately (Game.submit_command).
##
## Results: { "ok": bool, "code": String, "reason": String, ... } where `code`
## is machine-readable ("water", "occupied", ...) and `reason` is English text
## for the UI (wrap in tr()). Successful results may carry "id" (new entity).

const TYPES: Array[String] = ["found_town", "place_blueprint", "cancel_blueprint", "demolish", "prioritize_blueprint", "assign_job",
	"accept_settlers", "decline_settlers", "set_auto_accept", "hold_festival", "upgrade", "move_household", "join_player",
	"research", "choose_landmark_bonus", "join_homes", "offer_faith", "choose_life_goal"]
const MAX_SITES_PER_TOWN := 250
const MAX_NAME := 32

const REASONS := {
	"bad_command": "That command is not understood",
	"no_world": "No world is running",
	"unknown_type": "Unknown command",
	"unknown_player": "Unknown player",
	"no_site": "There is no such town site",
	"system_only": "Only the world itself can do that",
	"site_taken": "A town already stands here",
	"site_reserved": "This site is kept for a player who has not arrived yet",
	"reserved_site": "This land is kept for a player who has not arrived yet",
	"valley_full": "Every town spot in this valley is taken: one per player",
	"already_founded": "You already lead a town; founding more comes later",
	"bad_name": "Town names need 1 to 32 characters",
	"no_town": "There is no such town",
	"not_your_town": "This town belongs to another god",
	"unknown_building": "Unknown building",
	"bad_rotation": "Rotation must be 0 to 3",
	"locked": "Unlocks at a later stage",
	"coming_later": "Comes with a later update",
	"needs_tech": "Needs research first",
	"landmark_built": "The town already has this landmark",
	"needs_clay": "Needs a clay deposit nearby (overlay Deposits)",
	"needs_ore": "Needs an iron ore deposit nearby (overlay Deposits)",
	"needs_sand": "Needs a sand deposit nearby (overlay Deposits)",
	"needs_coal": "Needs a coal deposit nearby (overlay Deposits)",
	"needs_fertile": "Needs fertile soil nearby (overlay Deposits)",
	"needs_river": "Needs river power nearby (overlay Deposits)",
	"unknown_tech": "Unknown research",
	"tech_known": "Already known",
	"tech_locked": "This research comes with a later stage",
	"tech_after": "Research what it builds on first",
	"unknown_landmark": "Unknown landmark",
	"landmark_unfinished": "The landmark is not finished yet",
	"unknown_bonus": "Unknown bonus",
	"same_bonus": "That bonus is already chosen",
	"not_enough_faith": "Not enough faith",
	"top_level": "This home can't grow further yet",
	"needs_services": "The home needs services nearby first",
	"join_needs_two": "Choose at least two homes",
	"join_levels": "Only homes of the same level can be joined",
	"join_too_big": "Too many homes to join into one building",
	"join_shape": "The homes must touch and together form a rectangle",
	"not_enough_goods": "Not enough materials in store",
	"out_of_bounds": "Outside the world",
	"outside_territory": "Outside the town's land",
	"other_territory": "This land belongs to another town",
	"water": "Can't build on water",
	"rock": "Can't build on rock",
	"slope": "Too steep here",
	"occupied": "Something is already here",
	"on_road": "Keep the road clear",
	"no_road": "Needs a road within 2 tiles",
	"blocks_door": "Would block another building's door",
	"door_blocked": "The door would face water, rock or a wall",
	"needs_forest": "Needs forest nearby",
	"needs_water": "Bridges are built over water",
	"bridge_unanchored": "A bridge must start from the bank or another bridge",
	"needs_rock": "Needs rock nearby",
	"too_many_sites": "Too many blueprints at once",
	"no_structure": "There is no such building",
	"not_blueprint": "Only unfinished buildings can be cancelled or prioritized",
	"not_finished": "Only finished buildings can be demolished (cancel blueprints instead)",
	"no_person": "There is no such person",
	"too_young": "Children and babies can't work",
	"not_workplace": "That building has no jobs",
	"other_town": "That workplace is in another town",
	"no_free_slot": "No free job there",
	"bad_profession": "Unknown profession",
	"no_group": "Those settlers are no longer waiting",
	"cannot_upgrade": "This can't be upgraded to that",
	"busy_upgrading": "This building is already being rebuilt",
	"no_household": "There is no such household",
	"not_a_home": "That building is not a finished home",
	"same_home": "They already live there",
	"no_room": "Not enough room there",
	"leaving": "This family is leaving the valley",
	"festival_running": "A festival is already under way",
	"festival_too_soon": "The last festival was too recent",
	"not_enough_food": "Not enough food in store",
	"not_enough_coins": "Not enough coins in the treasury",
	"not_great_work": "Only the Great Work takes offerings of faith",
	"faith_complete": "This phase has all the faith it needs",
	"bad_amount": "Choose an amount above zero",
	"no_power": "Needs power: build a power plant or lines nearby",
	"no_offer": "They are not choosing a dream right now",
	"not_offered": "That dream was not among their choices",
}


static func result(ok: bool, code: String = "", extra: Dictionary = {}) -> Dictionary:
	var out := {"ok": ok, "code": code, "reason": str(REASONS.get(code, code)) if not ok else ""}
	out.merge(extra)
	return out


static func fail(code: String, detail: String = "") -> Dictionary:
	var r := result(false, code)
	if not detail.is_empty():
		r["reason"] = "%s (%s)" % [r["reason"], detail]
	return r


## Integer from any Variant (numbers, numeric strings); -1 otherwise. Network
## input may hold anything, and a bad field must give a reason, not a crash.
static func as_int(v: Variant) -> int:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT, TYPE_BOOL:
			var f := float(v)
			return int(f) if not is_nan(f) and absf(f) < 1e15 else -1
		TYPE_STRING, TYPE_STRING_NAME:
			var t := str(v)
			return t.to_int() if t.is_valid_int() else -1
	return -1


## Tile from Vector2i, Vector2, [x, y] or {x, y}; Vector2i(-1, -1) if invalid.
static func to_tile(v: Variant) -> Vector2i:
	if v is Vector2i:
		return v
	if v is Vector2:
		return Vector2i(as_int(roundf((v as Vector2).x)), as_int(roundf((v as Vector2).y)))
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(as_int(v[0]), as_int(v[1]))
	if v is Dictionary and (v as Dictionary).has("x") and (v as Dictionary).has("y"):
		return Vector2i(as_int(v["x"]), as_int(v["y"]))
	return Vector2i(-1, -1)


## Copy of `cmd` with normalized field types (ints, Vector2i tiles), so the
## replay log and network peers see one canonical form.
static func normalize(cmd: Dictionary) -> Dictionary:
	var c := cmd.duplicate(true)
	for k in ["site", "town", "structure", "person", "workplace", "rotation", "priority", "group", "household", "home",
			"player"]:
		if c.has(k):
			c[k] = as_int(c[k])
	if c.has("tile"):
		c["tile"] = to_tile(c["tile"])
	if c.has("structures"):
		var list: Array = []
		if c["structures"] is Array:
			for v in c["structures"]:
				list.append(as_int(v))
		c["structures"] = list
	for k in ["type", "building", "name", "profession", "tech", "landmark", "bonus", "goal"]:
		if c.has(k):
			c[k] = str(c[k])
	if c.has("enabled"):
		c["enabled"] = bool(c["enabled"]) if typeof(c["enabled"]) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT] else false
	return c


## Validates without changing the world.
static func validate(w: World, player: int, cmd: Dictionary) -> Dictionary:
	if not cmd.has("type"):
		return fail("bad_command")
	var c := normalize(cmd)
	if not _known_player(w, player):
		return fail("unknown_player")
	if SimEconCommands.handles(str(c["type"])):
		return _econ_validate(w, player, cmd)
	if SimCoop.handles(str(c["type"])):
		return SimCoop.validate(w, player, cmd)   # co-op (economy.md §6b)
	if SimHistory.handles(str(c["type"])):
		return SimHistory.validate_command(w, player, SimHistory.normalize(cmd))
	match str(c["type"]):
		"found_town":
			return _check_found(w, player, c)
		"choose_life_goal":
			return SimLifeGoals.validate_choice(w, player, c)
		"join_player":
			if player != 0:
				return fail("system_only")
			if int(c.get("player", -1)) <= 0:
				return fail("bad_command")
			return result(true)
		"place_blueprint":
			if not c.has("building") or not c.has("tile") or not c.has("town"):
				return fail("bad_command")
			var town: Town = w.towns.get(int(c["town"]))
			if town == null:
				return fail("no_town")
			if not _may_act(w, player, town):
				return fail("not_your_town")
			if (SimTowns.index(w, town.id)["sites"] as Array).size() >= MAX_SITES_PER_TOWN:
				return fail("too_many_sites")
			return check_placement(w, town, str(c["building"]), c["tile"], int(c.get("rotation", 0)))
		"cancel_blueprint", "prioritize_blueprint":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return fail("no_structure")
			if s.state == Structure.State.DONE or s.state == Structure.State.RUIN:
				return fail("not_blueprint")
			if not _may_act(w, player, w.towns.get(s.town_id)):
				return fail("not_your_town")
			return result(true)
		"demolish":
			var s: Structure = w.structures.get(int(c.get("structure", 0)))
			if s == null:
				return fail("no_structure")
			if s.state != Structure.State.DONE:
				return fail("not_finished")
			if not _may_act(w, player, w.towns.get(s.town_id)):
				return fail("not_your_town")
			return result(true)
		"assign_job":
			return _check_job(w, player, c)
		"upgrade":
			return _check_upgrade(w, player, c)
		"move_household":
			return _check_move(w, player, c)
		"research":
			var town: Town = w.towns.get(int(c.get("town", -1)))
			if town == null:
				return fail("no_town")
			if not _may_act(w, player, town):
				return fail("not_your_town")
			var tid := str(c.get("tech", ""))
			var code := SimProgress.research_fail(w, town, tid)
			if not code.is_empty():
				return fail(code, ("%d needed" % SimProgress.coins_for_tech(w, town, tid)) if code == "not_enough_coins" else "")
			return result(true, "", {"coins": SimProgress.coins_for_tech(w, town, tid)})
		"choose_landmark_bonus":
			return SimProgress.check_choice(w, player, c)
		"offer_faith":
			return SimGreatWork.check_offer(w, player, c)
		"join_homes":
			var pv := SimHomes.join_preview(w, c.get("structures", []))
			if not bool(pv["ok"]):
				return fail(str(pv["code"]))
			if not _may_act(w, player, w.towns.get(int(pv["town"]))):
				return fail("not_your_town")
			var jt: Town = w.towns[int(pv["town"])]
			for g in pv["cost"]:
				if SimTowns.stock(jt, str(g)) < int(pv["cost"][g]):
					return fail("not_enough_goods", "%d %s" % [int(pv["cost"][g]), g])
			return result(true, "", {"preview": pv})
		"accept_settlers", "decline_settlers":
			var town: Town = w.towns.get(int(c.get("town", -1)))
			if town == null:
				return fail("no_town")
			if not _may_act(w, player, town):
				return fail("not_your_town")
			if SimMigration.find_group(w, town.id, int(c.get("group", -1))).is_empty():
				return fail("no_group")
			return result(true)
		"set_auto_accept":
			return result(true)
		"hold_festival":
			var town: Town = w.towns.get(int(c.get("town", -1)))
			if town == null:
				return fail("no_town")
			if not _may_act(w, player, town):
				return fail("not_your_town")
			if town.festival_until > w.tick:
				return fail("festival_running")
			if w.tick - town.last_festival_tick < SimCatalog.bali("festival.cooldown_days", 2) * World.TICKS_PER_DAY:
				return fail("festival_too_soon")
			var cost := SimSocial.festival_cost(w, town)
			if SimTowns.stock(town, "food") < int(cost["food"]):
				return fail("not_enough_food", "%d needed" % int(cost["food"]))
			if town.treasury < int(cost["coins"]):
				return fail("not_enough_coins", "%d needed" % int(cost["coins"]))
			return result(true)
	return fail("unknown_type")


## Validates and applies. Returns the validation result plus effects.
static func execute(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var v := validate(w, player, cmd)
	if not bool(v["ok"]):
		return v
	var c := normalize(cmd)
	if SimEconCommands.handles(str(c["type"])):
		return _econ_execute(w, player, cmd)
	if SimCoop.handles(str(c["type"])):
		var co := SimCoop.execute(w, player, cmd)
		if bool(co["ok"]):
			w.command_log.append({"tick": w.tick, "player": player, "cmd": SimCoop.normalize(cmd)})
		return co
	if SimHistory.handles(str(c["type"])):
		var hc := SimHistory.normalize(cmd)
		var hr := SimHistory.execute_command(w, player, hc)
		w.command_log.append({"tick": w.tick, "player": player, "cmd": hc})
		return hr
	var out := result(true)
	match str(c["type"]):
		"found_town":
			var name := str(c.get("name", "")).strip_edges()
			SimSetup.ensure_player(w, player)
			var town := SimSetup.found_wagon_town(w, int(c["site"]), name, player)
			out["id"] = town.id
		"join_player":
			out.merge(SimSetup.join_player(w, int(c["player"]), str(c.get("name", ""))), true)
		"place_blueprint":
			var town: Town = w.towns[int(c["town"])]
			var fee := SimCoins.build_fee(w, town, str(c["building"]))
			var s := SimConstruction.create(w, town, str(c["building"]), c["tile"], int(c.get("rotation", 0)), player)
			if fee > 0:
				s.fee_paid = SimEconomy.spend(w, town, "construction", fee)
				out["coins"] = s.fee_paid
			out["id"] = s.id
		"cancel_blueprint":
			out["refund"] = SimConstruction.cancel(w, w.structures[int(c["structure"])])
		"demolish":
			out["refund"] = SimConstruction.demolish(w, w.structures[int(c["structure"])])
		"prioritize_blueprint":
			var s: Structure = w.structures[int(c["structure"])]
			var top := 0
			for sid in SimTowns.index(w, s.town_id)["sites"]:
				top = maxi(top, (w.structures[sid] as Structure).priority)
			s.priority = int(c["priority"]) if c.has("priority") else top + 1
			out["priority"] = s.priority
		"assign_job":
			var p: Person = w.people[int(c["person"])]
			var wp := int(c.get("workplace", 0))
			if wp == 0:
				p.workplace_id = 0
				p.profession = str(c.get("profession", ""))
			else:
				SimTowns.take_job(w, p, wp)
			out["profession"] = p.profession
		"upgrade":
			var s: Structure = w.structures[int(c["structure"])]
			if SimCatalog.is_home(SimCatalog.building(s.type)):
				SimHomes.start_upgrade(w, s)
				out["level"] = s.level
			else:
				SimConstruction.start_upgrade(w, s, str(c.get("building", upgrade_target(s.type))))
			out["id"] = s.id
		"research":
			SimProgress.start_research(w, w.towns[int(c["town"])], str(c["tech"]))
		"choose_landmark_bonus":
			out.merge(SimProgress.choose(w, player, c), true)
		"offer_faith":
			out.merge(SimGreatWork.offer_faith(w, player, c), true)
		"join_homes":
			var j := SimHomes.join(w, c["structures"])
			out["id"] = j.id
		"move_household":
			var hh: Household = w.households[int(c["household"])]
			SimTowns.move_household(w, hh, int(c["home"]))
		"accept_settlers":
			var hh := SimMigration.accept(w, w.towns[int(c["town"])], int(c["group"]))
			out["household"] = hh.id if hh != null else 0
		"decline_settlers":
			SimMigration.decline(w, w.towns[int(c["town"])], int(c["group"]))
		"set_auto_accept":
			w.auto_accept[player] = bool(c.get("enabled", true))
			out["enabled"] = w.auto_accept[player]
		"hold_festival":
			SimSocial.hold_festival(w, w.towns[int(c["town"])])
		"choose_life_goal":
			SimLifeGoals.choose(w, w.people[int(c["person"])], str(c["goal"]), "ai")
	w.command_log.append({"tick": w.tick, "player": player, "cmd": c})
	return out


## Player ids are Session ids (NET checks roles and permissions before a
## command reaches the simulation); 0 is the world itself.
static func _known_player(_w: World, player: int) -> bool:
	return player >= 0


## Solo and co-op: every player may act in every town. Rival gods only in
## their own town.
static func _may_act(w: World, player: int, town: Town) -> bool:
	if town == null:
		return false
	if w.mode == "rivals":
		# Their own town, or the town they joined as a builder (world full).
		return town.founder_player == player or int(w.player_homes.get(player, 0)) == town.id or town.co_gods.has(player)
	return true


static func _check_found(w: World, player: int, c: Dictionary) -> Dictionary:
	var site := int(c.get("site", -1))
	if site < 0 or site >= w.town_sites.size():
		return fail("no_site")
	if SimSetup.is_reserved(w, site):
		return fail("site_reserved")
	if SimMerge.site_absorbed(w, site):
		return fail("site_taken")
	for tid in w.towns:
		var t: Town = w.towns[tid]
		if t.site_id == site:
			return fail("site_taken")
		if t.founder_player == player and player != 0:
			return fail("already_founded")
	if SimSetup.town_spots_full(w):
		return fail("valley_full")
	var name := str(c.get("name", "")).strip_edges()
	if name.length() > MAX_NAME:
		return fail("bad_name")
	return result(true)


static func _check_job(w: World, _player: int, c: Dictionary) -> Dictionary:
	var p: Person = w.people.get(int(c.get("person", 0)))
	if p == null or not p.alive:
		return fail("no_person")
	if not _may_act(w, _player, w.towns.get(p.town_id)):
		return fail("not_your_town")
	if not SimTowns.can_work(p):
		return fail("too_young")
	var wp := int(c.get("workplace", 0))
	if wp == 0:
		var prof := str(c.get("profession", ""))
		if prof != "" and prof != "builder":
			return fail("bad_profession")
		return result(true)
	var s: Structure = w.structures.get(wp)
	if s == null:
		return fail("no_structure")
	if s.town_id != p.town_id:
		return fail("other_town")
	var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
	if slots == 0:
		return fail("not_workplace")
	if s.state != Structure.State.DONE:
		return fail("not_finished")
	if p.workplace_id != wp and SimTowns.workers_of(w, wp) >= slots:
		return fail("no_free_slot")
	return result(true)


## Full placement check for a building at `tile` (top-left of the rotated
## footprint). Usable by UI ghosts, AI players and presets.
## The catalog building `type` can be upgraded to ("" = none): the entry
## whose `upgrade_of` is it, or a paved road for a dirt road.
static func upgrade_target(type: String) -> String:
	for id in SimCatalog.building_ids():
		if str(SimCatalog.building(id).get("upgrade_of", "")) == type:
			return id
	return "road_paved" if type == "road_dirt" else ""


static func _check_upgrade(w: World, player: int, c: Dictionary) -> Dictionary:
	var s: Structure = w.structures.get(int(c.get("structure", 0)))
	if s == null:
		return fail("no_structure")
	var town: Town = w.towns.get(s.town_id)
	if not _may_act(w, player, town):
		return fail("not_your_town")
	if SimCatalog.is_home(SimCatalog.building(s.type)):
		var why := SimHomes.upgrade_fail(w, town, s)
		if not why.is_empty():
			return fail(str(why["code"]), str(why["detail"]))
		return result(true, "", {"level": s.level + 1, "cost": SimHomes.upgrade_cost(s, s.level + 1)})
	if s.state != Structure.State.DONE:
		return fail("busy_upgrading" if not s.upgrade_from.is_empty() else "not_finished")
	var to := str(c.get("building", upgrade_target(s.type)))
	if to.is_empty() or to != upgrade_target(s.type):
		return fail("cannot_upgrade")
	return check_placement(w, town, to, s.tile, s.rotation, s.id)


static func _check_move(w: World, player: int, c: Dictionary) -> Dictionary:
	var hh: Household = w.households.get(int(c.get("household", 0)))
	if hh == null or SimTowns.members(w, hh).is_empty():
		return fail("no_household")
	if not _may_act(w, player, w.towns.get(hh.town_id)):
		return fail("not_your_town")
	if SimMigration.departed(w, hh) or hh.leaving_tick >= 0:
		return fail("leaving")
	var home: Structure = w.structures.get(int(c.get("home", 0)))
	if home == null or home.state != Structure.State.DONE or not SimCatalog.is_home(SimCatalog.building(home.type)):
		return fail("not_a_home")
	if home.town_id != hh.town_id:
		return fail("other_town")
	if home.id == hh.home_id:
		return fail("same_home")
	var cap := SimHomes.capacity(home)
	var load := SimTowns.home_load(w, home.id)
	if load.y >= cap.y or load.x + SimTowns.members(w, hh).size() > cap.x:
		return fail("no_room")
	return result(true)


## `ignore_id`: a structure whose own tiles and door don't count (upgrades in place).
static func check_placement(w: World, town: Town, building_id: String, tile: Vector2i, rotation: int, ignore_id: int = 0) -> Dictionary:
	var b := SimCatalog.building(building_id)
	if b.is_empty():
		return fail("unknown_building")
	if rotation < 0 or rotation > 3:
		return fail("bad_rotation")
	var lock := SimProgress.unlock_fail(town, b)
	if not lock.is_empty():
		return fail(str(lock["code"]), str(lock["detail"]))
	if ignore_id == 0 and SimCatalog.is_landmark(b):
		for sid in SimTowns.index(w, town.id)["all"]:
			if (w.structures[sid] as Structure).type == building_id:
				return fail("landmark_built")
	if ignore_id == 0:
		var fee := SimCoins.build_fee(w, town, building_id)
		if fee > town.treasury:
			return fail("not_enough_coins", "%d needed" % fee)
	var fp := SimCatalog.footprint(b, rotation)
	if tile.x < 0 or tile.y < 0 or tile.x + fp.x > w.size or tile.y + fp.y > w.size:
		return fail("out_of_bounds")
	var r2 := float(town.radius * town.radius)
	for corner: Vector2i in [tile, tile + Vector2i(fp.x - 1, 0), tile + Vector2i(0, fp.y - 1), tile + fp - Vector2i.ONE]:
		if Vector2(corner - town.center).length_squared() > r2:
			return fail("outside_territory")
		# Where territories overlap, land belongs to the nearer town.
		for tid in w.towns:
			var other: Town = w.towns[tid]
			if other.id == town.id:
				continue
			var d_other := Vector2(corner - other.center).length_squared()
			if d_other <= float(other.radius * other.radius) and d_other < Vector2(corner - town.center).length_squared():
				return fail("other_territory")
		# Land kept for a player still to come (simulation.md §11a).
		if not w.reserved_sites.is_empty() and SimSetup.reserved_at(w, corner, town) >= 0:
			return fail("reserved_site")
	var is_road := SimCatalog.is_road(b)
	var is_field := SimCatalog.is_field(b)
	var hillside := bool(b.get("hillside", false))
	var rocks := w.rock_mask()
	if bool(b.get("on_water", false)):
		return _check_bridge(w, tile, fp)
	var lo := INF
	var hi := -INF
	for dy in fp.y:
		for dx in fp.x:
			var x := tile.x + dx
			var y := tile.y + dy
			var i := w.index(x, y)
			var g := w.ground[i]
			if g == World.Ground.WATER:
				return fail("water")
			if (g == World.Ground.ROCK and not hillside) or rocks[i] != 0:
				return fail("rock")
			if w.occupancy.size() == w.size * w.size and w.occupancy[i] != 0 and w.occupancy[i] != ignore_id:
				return fail("occupied")
			if (not is_road or SimCatalog.is_track(b)) and (g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED):
				return fail("on_road")
			lo = minf(lo, w.height[i])
			hi = maxf(hi, w.height[i])
	var limit := SimCatalog.balf("placement.max_slope_building_m", 1.5)
	if is_road:
		limit = SimCatalog.balf("placement.max_slope_road_m", 2.0)
	elif is_field:
		limit = SimCatalog.balf("placement.max_slope_field_m", 2.5)
	elif hillside:
		limit = SimCatalog.balf("placement.max_slope_hillside_m", 6.0)
	# Height range over the footprint; single tiles use their local slope.
	var rise := hi - lo
	if fp == Vector2i.ONE:
		rise = w.slope_at(tile.x, tile.y)
	if rise > limit:
		return fail("slope")
	if not is_road and not SimCatalog.is_walkable(b):
		var rect := Rect2i(tile, fp)
		# A door lies next to its own footprint, so only structures touching
		# the ring around the rectangle can have a door inside it.
		var seen := {}
		for y in range(tile.y - 1, tile.y + fp.y + 1):
			for x in range(tile.x - 1, tile.x + fp.x + 1):
				if not w.in_bounds(x, y) or w.occupancy.size() != w.size * w.size:
					continue
				var sid := w.occupancy[w.index(x, y)]
				if sid == 0 or sid == ignore_id or seen.has(sid):
					continue
				seen[sid] = true
				var other: Structure = w.structures.get(sid)
				if other != null and rect.has_point(other.entrance) and not SimCatalog.is_walkable(SimCatalog.building(other.type)):
					return fail("blocks_door")
		var door := SimConstruction.entrance_for(tile, fp, rotation)
		if not w.in_bounds(door.x, door.y):
			return fail("door_blocked")
		var di := w.index(door.x, door.y)
		var blocker := w.structure_at(door.x, door.y)
		if blocker != null and blocker.id == ignore_id:
			blocker = null
		if w.ground[di] == World.Ground.WATER or w.ground[di] == World.Ground.ROCK or rocks[di] != 0 \
				or (blocker != null and not SimCatalog.is_walkable(SimCatalog.building(blocker.type))):
			return fail("door_blocked")
	if SimCatalog.needs_road_access(b) and not has_road_access(w, tile, fp, SimCatalog.bali("placement.road_access_tiles", 2)):
		return fail("no_road")
	var need := str(b.get("needs_nearby", ""))
	if need == "forest":
		if count_nearby(w, w.tree_mask(), tile, fp, SimCatalog.bali("nearby.forest_radius", 8)) < SimCatalog.bali("nearby.forest_min_trees", 6):
			return fail("needs_forest")
	elif need == "rock":
		if count_rock_nearby(w, tile, fp, SimCatalog.bali("nearby.rock_radius", 8)) < SimCatalog.bali("nearby.rock_min_tiles", 3):
			return fail("needs_rock")
	elif SimDeposits.KINDS.has(need):
		if not SimDeposits.site_ok(w, need, tile, fp):
			return fail(SimDeposits.fail_code(need))
	return result(true)


## Bridges go on water only, next to land, a road or another bridge.
static func _check_bridge(w: World, tile: Vector2i, fp: Vector2i) -> Dictionary:
	var touches := false
	for dy in fp.y:
		for dx in fp.x:
			var i := w.index(tile.x + dx, tile.y + dy)
			if w.ground[i] != World.Ground.WATER:
				return fail("needs_water")
			if w.occupancy.size() == w.size * w.size and w.occupancy[i] != 0:
				return fail("occupied")
	for o: Vector2i in [Vector2i(-1, 0), Vector2i(fp.x, 0), Vector2i(0, -1), Vector2i(0, fp.y)]:
		var t := tile + o
		if w.in_bounds(t.x, t.y) and (w.ground[w.index(t.x, t.y)] != World.Ground.WATER or w.structure_at(t.x, t.y) != null):
			touches = true
	if not touches:
		return fail("bridge_unanchored")
	return result(true)


## A road (finished or planned road structure, or road ground) within
## `reach` tiles (Chebyshev) of the footprint.
static func has_road_access(w: World, tile: Vector2i, fp: Vector2i, reach: int) -> bool:
	for y in range(tile.y - reach, tile.y + fp.y + reach):
		for x in range(tile.x - reach, tile.x + fp.x + reach):
			if not w.in_bounds(x, y):
				continue
			if x >= tile.x and x < tile.x + fp.x and y >= tile.y and y < tile.y + fp.y:
				continue
			var g := w.ground[w.index(x, y)]
			if g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
				return true
			var s := w.structure_at(x, y)
			if s != null and SimCatalog.is_road(SimCatalog.building(s.type)) and not SimCatalog.is_track(SimCatalog.building(s.type)):
				return true
	return false


static func count_nearby(w: World, mask: PackedByteArray, tile: Vector2i, fp: Vector2i, radius: int) -> int:
	var n := 0
	for y in range(tile.y - radius, tile.y + fp.y + radius):
		for x in range(tile.x - radius, tile.x + fp.x + radius):
			if w.in_bounds(x, y) and mask[w.index(x, y)] != 0:
				n += 1
	return n


static func count_rock_nearby(w: World, tile: Vector2i, fp: Vector2i, radius: int) -> int:
	var rocks := w.rock_mask()
	var n := 0
	for y in range(tile.y - radius, tile.y + fp.y + radius):
		for x in range(tile.x - radius, tile.x + fp.x + radius):
			if w.in_bounds(x, y):
				var i := w.index(x, y)
				if rocks[i] != 0 or w.ground[i] == World.Ground.ROCK:
					n += 1
	return n


# --- ECON commands (stream SIM-ECON; economy.md §7, faith_and_goals.md §3) ---
# configure_world, set_policy, trade, send_founders, power_*, answer_petition.
# Validation and effects live in SimEconCommands / SimPowers.

static func _econ_validate(w: World, player: int, cmd: Dictionary) -> Dictionary:
	return SimEconCommands.validate(w, player, cmd)


static func _econ_execute(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var out := SimEconCommands.execute(w, player, cmd)
	if bool(out["ok"]):
		w.command_log.append({"tick": w.tick, "player": player, "cmd": SimEconCommands.normalize(cmd)})
	return out
