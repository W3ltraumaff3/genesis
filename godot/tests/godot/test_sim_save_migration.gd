extends TestCase
## A save written by 0.2.x (file version 2, world format 1: four tiers, no
## deposits, trade, history, research or home levels beyond the old house)
## loads in the ten-stage game: tiers map to stages, deposits are placed,
## nothing built or born is lost, the world runs on for ten days and saves
## and reloads unchanged (simulation.md save migration, PROGRESSION_PLAN §2).
##
## The fixture is synthetic: a current world stripped to the fields a real
## 0.2.x save holds (lists taken from a day-194 co-op save of 0.2.x) and
## written in the 0.2.x file layout.

const AREAS := ["sim", "econ"]

const SAVE := "res://src/autoload/save.gd"

## Top-level world keys of a 0.2.x save.
const OLD_WORLD_KEYS: Array[String] = ["auto_accept", "caravans", "command_log", "difficulty", "econ", "events",
	"faith_caps", "faith_income", "faith_pools", "fertility", "feuds", "format", "ground", "height", "households",
	"max_players", "mode", "nature_revision", "next_event_id", "next_id", "own_towns", "pending_settlers", "people",
	"player_homes", "players", "reserved_sites", "rivals", "rng", "rock_tiles", "scenario", "seed", "size",
	"start_preset", "structures", "structures_revision", "terrain_revision", "tick", "town_sites", "towns",
	"tree_kinds", "tree_tiles", "water_level", "water_surface", "weather"]
## Entity fields of a 0.2.x save.
const OLD_FIELDS := {
	"towns": ["alerts", "attractiveness", "attractiveness_terms", "center", "econ", "faith", "faith_per_day",
		"festival_until", "food_days", "founded_tick", "founder_player", "goals", "homeless", "id",
		"immigration_progress", "last_festival_tick", "ledger", "lod", "name", "petitions", "policies", "population",
		"radius", "site_id", "stats", "stock", "tier", "trader", "treasury"],
	"households": ["arrived_tick", "founded_tick", "home_id", "id", "leave_reasons", "leaving_tick", "low_mood_days",
		"member_ids", "mood", "name", "pantry", "purse", "tent", "town_id"],
	"people": ["act_acc", "action", "activity", "alive", "anim", "appearance_seed", "arrived_tick", "backstory_seed",
		"birth_tick", "camp_tile", "carry_amount", "carry_good", "death_cause", "death_tick", "devotion", "facing",
		"family_name", "fear", "first_name", "god_resentment", "happiness", "happiness_reasons", "has_tool",
		"household_id", "id", "inside", "leaving", "memories", "mood_effects", "mood_target", "need_acc", "needs",
		"paid_minutes", "parent_ids", "partner_id", "path", "path_i", "pos", "prev_pos", "profession", "relations",
		"sex", "skills", "stage", "stats", "status_note", "steps", "target_id", "temperament", "timer", "town_id",
		"traits", "wage_acc", "wages_owed", "workplace_id"],
	"structures": ["blessed_until", "condition", "consecrated", "cost", "delivered", "entrance", "finished_tick",
		"footprint", "graves", "id", "incoming", "level", "owner_player", "placed_tick", "priority", "progress",
		"rotation", "stage", "state", "tile", "town_id", "type", "upgrade_from", "variant_seed", "work_accum"],
}
## 0.2.x tier index of a village (camp, hamlet, village, town).
const OLD_VILLAGE := 2
## What 0.2.x charged for a cottage; finished cottages keep these deliveries.
const OLD_COTTAGE_COST := {"wood": 20, "stone": 8}


## The 0.2.x shape of a world: format 1, old keys and entity fields only.
static func old_dict(w: World) -> Dictionary:
	var d := SimCodec.to_dict(w)
	var out := {}
	for k in d:
		if OLD_WORLD_KEYS.has(str(k)):
			out[k] = d[k]
	out["format"] = 1
	for kind in OLD_FIELDS:
		var keep: Array = OLD_FIELDS[kind]
		var list: Array = []
		for item in d[kind]:
			var e := {}
			for f in item:
				if keep.has(str(f)):
					e[f] = item[f]
			list.append(e)
		out[kind] = list
	return out


## A 0.2.x save file: "GNSW", version 2, header, session, then the world as
## u32 format, u32 raw size and zstd(var_to_bytes(dict)).
static func old_save_bytes(d: Dictionary, session: Dictionary) -> PackedByteArray:
	var out := "GNSW".to_ascii_buffer()
	var hb := var_to_bytes({"title": "Old valley", "modified": 1796335494, "mode": str(d["mode"]), "size": int(d["size"]),
		"towns": (d["towns"] as Array).size(), "people": (d["people"] as Array).size(), "tick": int(d["tick"]),
		"difficulty": str(d["difficulty"])})
	var sb := var_to_bytes(session)
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, 2)
	head.encode_u32(4, hb.size())
	out.append_array(head)
	out.append_array(hb)
	var sl := PackedByteArray()
	sl.resize(4)
	sl.encode_u32(0, sb.size())
	out.append_array(sl)
	out.append_array(sb)
	var raw := var_to_bytes(d)
	var wh := PackedByteArray()
	wh.resize(8)
	wh.encode_u32(0, 1)
	wh.encode_u32(4, raw.size())
	out.append_array(wh)
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## A free, dry rectangle of `size` tiles near `near` (hand-placed buildings).
static func _free_rect(w: World, near: Vector2i, size: Vector2i) -> Vector2i:
	for r in range(4, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := near + Vector2i(dx, dy)
				var ok := true
				for y in range(t.y - 1, t.y + size.y + 2):
					for x in range(t.x - 1, t.x + size.x + 1):
						if not w.in_bounds(x, y) or w.occupancy[w.index(x, y)] != 0 or w.ground[w.index(x, y)] == World.Ground.WATER:
							ok = false
				if ok:
					return t
	return Vector2i(-1, -1)


static func _alive(w: World) -> int:
	var n := 0
	for pid in w.people:
		if (w.people[pid] as Person).alive:
			n += 1
	return n


static func _types(w: World) -> Dictionary:
	var out := {}
	for sid in w.structures:
		var s: Structure = w.structures[sid]
		out[s.type] = int(out.get(s.type, 0)) + 1
	return out


## Invariant violations, without finished buildings whose deliveries follow
## an older price list (0.2.x cottages, wells and shrines cost more; the
## deliveries of a finished building are history, not a site's bookkeeping).
static func _violations(w: World) -> Array[String]:
	var out: Array[String] = []
	for v in SimInvariants.check(w):
		if v.contains("over/under-delivered"):
			var sid := v.trim_prefix("site ").get_slice(" ", 0).to_int()
			var s: Structure = w.structures.get(sid)
			if s != null and s.state == Structure.State.DONE:
				continue
		out.append(v)
	return out


func test_a_0_2_save_loads_runs_and_saves() -> void:
	# A working village (as a 0.2.x village had: market, school, houses).
	var w := SimSetup.start_new_world(192, 4242, "solo", [1], "big_valley")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.run(w, World.TICKS_PER_HOUR * 9)
	for type in ["market", "school", "tavern", "house"]:
		var at := _free_rect(w, town.center, SimCatalog.footprint(SimCatalog.building(type), 0))
		var s: Structure = SimConstruction.create_done(w, town, type, at, 0, 1) if at.x >= 0 else null
		assert_true(s != null, "%s placed" % type)
		if s != null and type == "house":
			s.level = 1   # 0.2.x homes had no levels
	var cottage: Structure = null
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.type == "cottage" and s.state == Structure.State.DONE:
			cottage = s
			break
	if cottage != null:
		cottage.delivered = OLD_COTTAGE_COST.duplicate()
	town.tier = OLD_VILLAGE
	town.econ["tier_seen"] = OLD_VILLAGE
	town.stats["tier_up_tick_2"] = 1234
	var before_alive := _alive(w)
	var before_people := w.people.size()
	var before_households := w.households.size()
	var before_types := _types(w)
	var homes_of := {}
	for hid in w.households:
		homes_of[hid] = (w.households[hid] as Household).home_id
	var d := old_dict(w)
	assert_false(d.has("deposits") or d.has("history"), "fixture has no 0.3 fields")
	var bytes := old_save_bytes(d, {"mode": "solo"})

	var script: GDScript = load(SAVE)
	var m: World = script.from_bytes(bytes)
	assert_true(m != null, "the 0.2.x save decodes")
	if m == null:
		return
	var mt: Town = m.towns[town.id]
	assert_eq(mt.tier, Town.Tier.MARKET_TOWN, "village -> market town")
	assert_eq(int(mt.econ["tier_seen"]), Town.Tier.MARKET_TOWN, "no second stage-up reward")
	assert_eq(int(mt.stats.get("tier_up_tick_3", 0)), 1234, "stage history renamed")
	assert_true(SimProgress.is_unlocked(mt, SimCatalog.building("market")), "markets stay buildable")
	assert_true(SimProgress.is_unlocked(mt, SimCatalog.building("school")), "schools stay buildable")
	assert_false(m.deposits.is_empty(), "deposits placed for the old world")
	assert_eq(_alive(m), before_alive, "nobody lost")
	assert_eq(m.people.size(), before_people, "the dead are remembered too")
	assert_eq(m.households.size(), before_households, "every household")
	for hid in homes_of:
		assert_eq((m.households[hid] as Household).home_id, int(homes_of[hid]), "household %d keeps its home" % hid)
	assert_eq(_types(m), before_types, "every building")
	for sid in m.structures:
		var s: Structure = m.structures[sid]
		var b := SimCatalog.building(s.type)
		if SimCatalog.is_home(b):
			assert_true(s.level >= SimHomes.start_level(b), "%s %d has its home level" % [s.type, sid])
	assert_eq(_violations(m), [] as Array[String], "invariants after loading")
	assert_eq(str(script.session_from_bytes(bytes).get("mode", "")), "solo", "session kept")

	# Ten days on with the current rules.
	for day in 10:
		Sim.run(m, World.TICKS_PER_DAY)
		var v := _violations(m)
		assert_eq(v, [] as Array[String], "invariants on day %d" % (day + 1))
		if not v.is_empty():
			break
	assert_true(_alive(m) > 0 and mt.population > 0, "the town lives on")
	assert_true(m.structures.size() >= before_types.size(), "buildings stand")

	# Saved in the current format and loaded again: the same world, and it
	# keeps running identically.
	var again: PackedByteArray = script.to_bytes(m, {"mode": "solo"}, "Old valley")
	var r: World = script.from_bytes(again)
	assert_true(r != null, "the migrated world reloads")
	if r == null:
		return
	assert_eq(int(SimCodec.to_dict(r)["format"]), SimCodec.FORMAT, "saved in the current format")
	assert_eq((r.towns[town.id] as Town).tier, Town.Tier.MARKET_TOWN, "not migrated twice")
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(m), "reload keeps the state")
	Sim.run(m, World.TICKS_PER_HOUR * 6)
	Sim.run(r, World.TICKS_PER_HOUR * 6)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(m), "and runs on identically")
