class_name SimCodec
extends RefCounted
## World <-> plain data (Variant dictionaries of ints, floats, strings,
## vectors and packed arrays) for saves, network snapshots and the state hash.
##
## Entities are serialized from their script properties, so fields added by
## later waves are saved automatically. Properties starting with "_" are
## transient and skipped. Output is canonical (ids ascending, declaration
## order), so var_to_bytes of it is stable for hashing.

## 1: four tiers (camp, hamlet, village, town). 2: ten stages (plans/PROGRESSION_PLAN.md §2).
const FORMAT := 2
## Old tier index -> stage index (village became a market town so nothing
## unlocked is lost; town stays town).
const TIER_TO_STAGE_V1: Array[int] = [0, 1, 3, 4]

## World fields that are serialized (everything else is transient or handled
## explicitly: entities, rng, caches).
const WORLD_FIELDS: Array[String] = ["seed", "size", "tick", "water_level", "terrain_revision", "town_sites",
	"structures_revision", "next_id", "mode", "players", "nature_revision", "weather", "start_preset", "own_towns",
	"player_homes", "max_players", "reserved_sites"]
## ECON world fields (economy.md), kept apart so SIM and ECON edit different lines.
const ECON_WORLD_FIELDS: Array[String] = ["difficulty", "scenario", "faith_pools", "faith_income", "faith_caps", "caravans", "rivals", "econ"]
## Life simulation world fields (simulation.md §10): saved and hashed too.
const LIFE_WORLD_FIELDS: Array[String] = ["events", "next_event_id", "pending_settlers", "feuds", "auto_accept"]
## Co-op world fields (economy.md §6b): saved and hashed.
const COOP_WORLD_FIELDS: Array[String] = ["deposits", "deals", "contracts", "merges"]
## The valley's history (simulation.md §15).
const HISTORY_WORLD_FIELDS: Array[String] = ["history"]
const TERRAIN_FIELDS: Array[String] = ["height", "ground", "fertility", "water_surface"]
const NATURE_FIELDS: Array[String] = ["tree_tiles", "tree_kinds", "rock_tiles"]


static func obj_to_dict(o: Object) -> Dictionary:
	var d := {}
	for prop in o.get_property_list():
		if not (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var n: String = prop["name"]
		if n.begins_with("_"):
			continue
		var v: Variant = o.get(n)
		if v is Array or v is Dictionary:
			v = v.duplicate(true)
		elif v is Object:
			continue
		d[n] = v
	return d


static func dict_to_obj(o: Object, d: Dictionary) -> void:
	for n in d:
		if not (n in o):
			continue   # field from another version: ignore
		var cur: Variant = o.get(n)
		var v: Variant = d[n]
		if cur is Array and v is Array:
			(cur as Array).assign((v as Array).duplicate(true))
		elif cur is Dictionary and v is Dictionary:
			o.set(n, (v as Dictionary).duplicate(true))
		elif cur is Vector2i and v is Array:
			o.set(n, Vector2i(int(v[0]), int(v[1])))
		else:
			o.set(n, v)


## Full world state. `terrain` false skips the big per-tile arrays.
static func to_dict(w: World, terrain: bool = true, with_log: bool = true) -> Dictionary:
	var d := {"format": FORMAT}
	for f in WORLD_FIELDS + ECON_WORLD_FIELDS + LIFE_WORLD_FIELDS + COOP_WORLD_FIELDS + HISTORY_WORLD_FIELDS:
		var v: Variant = w.get(f)
		d[f] = v.duplicate(true) if (v is Array or v is Dictionary) else v
	if terrain:
		for f in TERRAIN_FIELDS + NATURE_FIELDS:
			d[f] = w.get(f)
		d["deposits_all"] = true   # saves since every site holds every kind outside co-op
	d["rng"] = w.rng.to_dict()
	for kind in ["towns", "households", "people", "structures"]:
		var src: Dictionary = w.get(kind)
		var list: Array = []
		for id in World.sorted_ids(src):
			list.append(obj_to_dict(src[id]))
		d[kind] = list
	if with_log:
		d["command_log"] = w.command_log.duplicate(true)
	return d


static func from_dict(d: Dictionary) -> World:
	var w := World.new()
	for f in WORLD_FIELDS + ECON_WORLD_FIELDS + LIFE_WORLD_FIELDS + COOP_WORLD_FIELDS + HISTORY_WORLD_FIELDS:
		if d.has(f):
			if w.get(f) is Array:
				(w.get(f) as Array).assign(d[f])
			else:
				w.set(f, d[f])
	for f in TERRAIN_FIELDS + NATURE_FIELDS:
		if d.has(f):
			w.set(f, d[f])
	w.rng = SimRng.from_dict(d.get("rng", {}))
	for item in d.get("towns", []):
		var t := Town.new()
		dict_to_obj(t, item)
		w.towns[t.id] = t
	for item in d.get("households", []):
		var h := Household.new()
		dict_to_obj(h, item)
		w.households[h.id] = h
	for item in d.get("people", []):
		var p := Person.new()
		dict_to_obj(p, item)
		w.people[p.id] = p
	for item in d.get("structures", []):
		var s := Structure.new()
		dict_to_obj(s, item)
		w.structures[s.id] = s
	if d.has("command_log"):
		w.command_log.assign(d["command_log"])
	if int(d.get("format", 1)) < 2:
		migrate_v1(w)
	drop_retired(w)
	w.mark_people_changed()
	w.rebuild_occupancy()
	# Saves from before resource sites: place them now (pure, from terrain and sites).
	if not d.has("deposits") and d.has("ground"):
		SimDeposits.generate(w)
	if d.has("ground") and (not d.has("deposits_all") or not d.has("deposits")):
		SimDeposits.complete_kinds(w)   # older solo/rival saves: the missing kinds, once
	SimHistory.publish(w, true, true)   # clients read the published copy (simulation.md §15)
	return w


## Buildings the game no longer has, with the cost they had (0.3.1: power
## reaches by radius and trains run underground, so no tracks to lay).
const RETIRED := {"rail": {"steel": 1, "wood": 1}, "power_line": {"steel": 1}, "monorail": {"steel": 3, "concrete": 2}}


## Removes retired structures from a loaded world (simulation.md §16e): a
## finished one refunds its old cost to its town's stock, a site what was
## delivered. Deterministic (ascending ids); a no-op for current saves.
static func drop_retired(w: World) -> void:
	var gone := false
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if not RETIRED.has(s.type):
			continue
		var town: Town = w.towns.get(s.town_id)
		var back: Dictionary = RETIRED[s.type] if s.state == Structure.State.DONE else s.delivered
		if town != null:
			for g in back:
				if int(back[g]) > 0:
					SimTowns.add_stock(town, str(g), int(back[g]), "returned")
		w.structures.erase(sid)
		gone = true
	if gone:
		w.structures_revision += 1
		w.road_revision += 1


## A world saved with four tiers (format 1) in the ten-stage progression:
## tiers map to stages (camp, hamlet, market town, town), the required
## research of the stages already passed counts as known, homes get the
## level their type stands for, and goals keep their meaning.
static func migrate_v1(w: World) -> void:
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		var old := clampi(t.tier, 0, TIER_TO_STAGE_V1.size() - 1)
		t.tier = TIER_TO_STAGE_V1[old]
		if t.econ.has("tier_seen"):
			t.econ["tier_seen"] = TIER_TO_STAGE_V1[clampi(int(t.econ["tier_seen"]), 0, TIER_TO_STAGE_V1.size() - 1)]
		var stats := {}
		for k in t.stats:
			var key := str(k)
			if key.begins_with("tier_up_tick_"):
				var n := key.trim_prefix("tier_up_tick_").to_int()
				stats["tier_up_tick_%d" % TIER_TO_STAGE_V1[clampi(n, 0, TIER_TO_STAGE_V1.size() - 1)]] = t.stats[k]
			else:
				stats[key] = t.stats[k]
		t.stats = stats
		var r := SimProgress.research_rw(t)
		for st in range(0, t.tier):
			for tech in SimProgress.required_techs(st):
				if not (r["done"] as Array).has(tech):
					(r["done"] as Array).append(tech)
		t.radius = SimProgress.territory_radius(w, t)
		if not t.policies.has("auto_upgrade_homes"):
			t.policies["auto_upgrade_homes"] = false
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		var b := SimCatalog.building(s.type)
		if SimCatalog.is_home(b):
			# Old upgrades rebuilt cottages as houses (level 2) already.
			s.level = maxi(s.level, SimHomes.start_level(b))


## 64-bit hash of the canonical simulation state (terrain included through a
## cached per-revision hash). Equal worlds give equal hashes; the replay log
## and transient caches are not part of it.
static func state_hash(w: World) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(var_to_bytes(to_dict(w, false, false)))
	var th := terrain_hash(w)
	var tb := PackedByteArray()
	tb.resize(8)
	tb.encode_s64(0, th)
	ctx.update(tb)
	return ctx.finish().decode_s64(0)


static func terrain_hash(w: World) -> int:
	var key := "%d_%d" % [w.terrain_revision, w.nature_revision]
	if str(w.cache.get("terrain_hash_key", "")) == key:
		return int(w.cache["terrain_hash"])
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for f in TERRAIN_FIELDS + NATURE_FIELDS:
		ctx.update(var_to_bytes(w.get(f)))
	var h := ctx.finish().decode_s64(0)
	w.cache["terrain_hash_key"] = key
	w.cache["terrain_hash"] = h
	return h


## Compressed bytes of the whole world (saves, join snapshots).
static func encode(w: World) -> PackedByteArray:
	var raw := var_to_bytes(to_dict(w))
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.resize(8)
	out.encode_u32(0, FORMAT)
	out.encode_u32(4, raw.size())
	out.append_array(packed)
	return out


static func decode(bytes: PackedByteArray) -> World:
	if bytes.size() < 8:
		return null
	var raw_size := bytes.decode_u32(4)
	var raw := bytes.slice(8).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return null
	var d: Variant = bytes_to_var(raw)
	if not (d is Dictionary):
		return null
	return from_dict(d)
