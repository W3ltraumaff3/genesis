class_name ValleyBuildings
extends Node3D
## Renders world.structures with BuildingKit. Updated incrementally when
## world.structures_revision changes: only structures whose look-relevant
## fields changed are rebuilt. Flat structures (fields, roads, gardens,
## markets) are draped over the terrain. Collects night-light anchors and
## spawns chimney smoke and spinning parts (waterwheel, sails).

const HUG := ["farm_field", "garden", "road_dirt", "road_paved", "market", "stockpile", "cemetery", "rail", "road_avenue", "park_plaza"]

var world: World
var terrain: ValleyTerrain
var smoke_enabled := true
var lights := PackedVector3Array()   ## world positions of window/door lights
var glows := PackedVector3Array()    ## world positions of lanterns/forges (priority)
var _nodes: Dictionary = {}   ## id -> Node3D
var _sigs: Dictionary = {}    ## id -> String
var _anchors: Dictionary = {} ## id -> [PackedVector3Array lights, PackedVector3Array glows]
var _spinners: Array[Dictionary] = []
var _road_cache: Dictionary = {}
var _smoke_mat: StandardMaterial3D
var _smoke_process: ParticleProcessMaterial
var _smoke_mesh: QuadMesh
var smoke_tint := Color(0.85, 0.85, 0.85)
## Tile -> walking height (world metres) on bridge tiles (the deck, or the
## plank walkway / work platform while it is built), see _refresh_bridges().
var bridge_decks: Dictionary = {}
var _bridge_at: Dictionary = {}   ## tile -> id of the structure drawn as a bridge there
var _bridge_ctx: Dictionary = {}  ## id -> neighbours, axis, deck, look key (graphics.md §6)
var _ramps: Dictionary = {}       ## land tile -> Array of [Vector2i from bridge to land, deck height]
## Night window light per structure id (0 dark .. 1 lit), see update_occupancy.
var lit_state: Dictionary = {}
var show_banners := true
## Tools (screenshot galleries without villagers): every finished structure
## counts as lit at night.
var force_lit := false
var _meshes: Dictionary = {}    ## id -> MeshInstance3D (main mesh)
var _banners: Dictionary = {}   ## id -> {node, fill: MeshInstance3D}
var _banner_mat: StandardMaterial3D
var _pending := false
## Script time per frame for structure rebuilds after the first build (ms).
const SYNC_BUDGET_MS := 6.0
## Near-only building detail (sills, balconies, rooftop clutter; the kit's
## "detail" mesh) is hidden beyond this distance (graphics.md §8).
const DETAIL_RANGE := 120.0
## Landmark models switch to their `_lod` model beyond this distance.
const LANDMARK_LOD := 220.0
## Tall landmarks switch later: metres of distance per metre of height.
const LANDMARK_LOD_PER_M := 2.5
## Energy of a landmark floodlight at full night.
const FLOOD_ENERGY := 6.0
var _floods: Dictionary = {}    ## id -> floodlights of a finished landmark model
var _probes: Dictionary = {}    ## id -> ReflectionProbe over a landmark's reflecting pool
## Landmark sites whose GLB model rises bottom-up: id -> [MeshInstance3D, model height].
var _reveals: Dictionary = {}
## Services that keep their lights on in the evening when finished.
const EVENING_LIT := ["tavern", "chapel", "town_hall", "healer", "shrine"]

# --- merged blocks (draw calls) -------------------------------------------------
# Finished structures are drawn as one mesh per block and material (roads: one
# per smaller block) instead of a node per part: a town of ~150 structures went
# from ~1,250 draw calls per view (shadow passes included) to a few dozen.
# Repeated ASSETS parts (fence segments) become one MultiMesh per block and
# model. Per-building shader state (night windows, hover/selection glow, the
# building's origin for its colour variation) lives in a small data texture
# indexed by a slot that every merged vertex carries in CUSTOM0.x.
# A changed structure shows on its own at once; its block is rebuilt in the
# background within the frame budget and then takes over.
const BLOCK := 64.0            ## metres, buildings
const ROAD_BLOCK := 32.0       ## metres, roads (they fade out at ROAD_RANGE)
const ROAD_RANGE := 100.0
const STATE_W := 256           ## slots per row; two texels each (state, yaw)
var merge_enabled := true
var _parts: Dictionary = {}     ## id -> {"mesh": [[Mesh, Transform3D]], "multi": [[Mesh, Transform3D]], "key": Vector3i}
var _solo: Dictionary = {}      ## id -> Array of own instances shown until the block holds this version
var _key_ids: Dictionary = {}   ## block key -> {id: true}
var _blocks: Dictionary = {}    ## block key -> Array of instances
var _block_parts: Dictionary = {}  ## block key -> {id: parts dict it was built from}
var _dirty: Dictionary = {}     ## block key -> true
var _job: Dictionary = {}
var _slots: Dictionary = {}     ## id -> slot (>= 1)
var _free_slots: Array[int] = []
var _next_slot := 1
var _state_img: Image
var _state_tex: ImageTexture
var _state_changed := false
var _state_mats: Dictionary = {}


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	sync()
	while process_merge(-1.0):
		pass


static func signature(st: Structure) -> String:
	var sig := "%s|%d|%d|%d|%d,%d|%d|%d|%d,%d" % [st.type, st.stage, st.state, st.variant_seed, st.tile.x, st.tile.y, st.rotation,
		st.level, st.footprint.x, st.footprint.y]
	var lots := lots_of(st)
	if not lots.is_empty():
		sig += "|" + str(lots)
	if st.state == Structure.State.BUILDING and ViewCatalog.category_of(st.type) == "landmarks":
		sig += "|R%d" % int(st.progress * 10.0)   # scaffolding steps around a rising model
	return sig


## Original lots of a joined home as Rect2i in the kit's local (unrotated)
## tiles: from the SIM field `lots` ([[x, y, w, h], ...] in world tiles), or
## Rect2i metadata set by tools; [] for a single lot.
static func lots_of(st: Structure) -> Array:
	var raw: Array = st.lots if not st.lots.is_empty() else st.get_meta("lots", [])
	if raw.size() <= 1:
		return []
	var size := kit_size(st)
	var c := Vector2(st.tile) + Vector2(st.footprint) * 0.5
	var inv := Basis(Vector3.UP, -float(st.rotation) * PI * 0.5).inverse()
	var out: Array = []
	for l in raw:
		if l is Rect2i:
			out.append(l)
			continue
		if not (l is Array) or (l as Array).size() < 4:
			continue
		var a: Vector3 = inv * Vector3(float(l[0]) - c.x, 0.0, float(l[1]) - c.y)
		var e: Vector3 = inv * Vector3(float(l[0]) + float(l[2]) - c.x, 0.0, float(l[1]) + float(l[3]) - c.y)
		var mn := Vector2(minf(a.x, e.x), minf(a.z, e.z)) + Vector2(size) * 0.5
		var mx := Vector2(maxf(a.x, e.x), maxf(a.z, e.z)) + Vector2(size) * 0.5
		out.append(Rect2i(roundi(mn.x), roundi(mn.y), roundi(mx.x - mn.x), roundi(mx.y - mn.y)))
	return out


## Unrotated size in tiles the kit draws: the catalog size, except for homes
## whose lot differs (upgrade in place keeps the lot; joined lots, plan §4).
static func kit_size(st: Structure) -> Vector2i:
	var cat := ViewCatalog.size_of(st.type)
	if ViewCatalog.category_of(st.type) != "homes" or st.footprint.x * st.footprint.y <= 1:
		return cat
	return st.footprint if st.rotation % 2 == 0 else Vector2i(st.footprint.y, st.footprint.x)


## Neighbour mask (E1 W2 S4 N8) of a networked structure (rail, power line,
## avenue, monorail), -1 for others.
func links_of(st: Structure) -> int:
	if not ViewCatalog.LINKED.has(st.type):
		return -1
	var kinds: Array = ViewCatalog.LINKED[st.type]
	var mask := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for k in 4:
		var n: Vector2i = st.tile + dirs[k]
		if not world.in_bounds(n.x, n.y):
			continue
		var o := world.structure_at(n.x, n.y)
		if o == null:
			o = _structure_on(n)
		if o != null and o.id != st.id and kinds.has(o.type):
			mask |= 1 << k
	return mask


## Structure covering a tile when the world has no occupancy map (previews).
func _structure_on(t: Vector2i) -> Structure:
	if not world.occupancy.is_empty():
		return null
	for id in world.structures:
		var o: Structure = world.structures[id]
		if t.x >= o.tile.x and t.y >= o.tile.y and t.x < o.tile.x + o.footprint.x and t.y < o.tile.y + o.footprint.y:
			return o
	return null


## Brings the nodes in line with world.structures. `budget_ms` >= 0 spreads
## rebuilds over frames: at least one structure, then only while the budget
## lasts; the rest waits for sync_pending() on the next frames (a stage
## change appearing a frame later is invisible, a 60 ms frame is not).
func sync(budget_ms := -1.0) -> void:
	var t0 := Time.get_ticks_usec()
	var built := 0
	_pending = false
	_refresh_bridges()
	var seen: Dictionary = {}
	for id in world.structures:
		var st: Structure = world.structures[id]
		seen[id] = true
		var sig := signature(st)
		if _bridge_ctx.has(id):
			sig += str((_bridge_ctx[id] as Dictionary)["key"])
		elif ViewCatalog.LINKED.has(st.type):
			sig += "|L%d" % links_of(st)
		if _sigs.get(id, "") == sig:
			continue
		if budget_ms >= 0.0 and built > 0 and float(Time.get_ticks_usec() - t0) / 1000.0 >= budget_ms:
			_pending = true
			continue
		built += 1
		if _nodes.has(id):
			(_nodes[id] as Node3D).queue_free()
			_nodes.erase(id)
		_forget_parts(id)
		_sigs[id] = sig
		_nodes[id] = _build(st)
	for id in _nodes.keys():
		if not seen.has(id):
			(_nodes[id] as Node3D).queue_free()
			_nodes.erase(id)
			_sigs.erase(id)
			_anchors.erase(id)
			_meshes.erase(id)
			_forget_parts(id)
			_free_slot(id)
			if _banners.has(id):
				(_banners[id]["node"] as Node).queue_free()
				_banners.erase(id)
	_spinners = _spinners.filter(func(s: Dictionary) -> bool: return is_instance_valid(s["node"]))
	_rebuild_light_lists()


## Continues a budgeted sync(); true while structures were still waiting.
func sync_pending(budget_ms: float) -> bool:
	if not _pending:
		return false
	sync(budget_ms)
	return true


## Drops every structure node and rebuilds them (e.g. smoke toggled).
func rebuild_all() -> void:
	for id in _nodes:
		(_nodes[id] as Node3D).queue_free()
	_nodes.clear()
	_sigs.clear()
	_anchors.clear()
	_spinners.clear()
	bridge_decks.clear()
	_meshes.clear()
	_banners.clear()
	for key in _blocks:
		for n in (_blocks[key] as Array):
			(n as Node).queue_free()
	_blocks.clear()
	_block_parts.clear()
	_parts.clear()
	_solo.clear()
	_key_ids.clear()
	_dirty.clear()
	_job = {}
	sync()
	while process_merge(-1.0):
		pass


func node_for(id: int) -> Node3D:
	return _nodes.get(id, null)


func _structure_transform(st: Structure) -> Transform3D:
	var size := kit_size(st)
	var fp := st.footprint
	var cx := (float(st.tile.x) + float(fp.x) * 0.5) * World.TILE_SIZE
	var cz := (float(st.tile.y) + float(fp.y) * 0.5) * World.TILE_SIZE
	var base := _base_height(st, cx, cz, fp)
	var basis := Basis(Vector3.UP, -float(st.rotation) * PI * 0.5)
	var root := Transform3D(basis, Vector3(cx, base, cz))
	var offset := Transform3D(Basis.IDENTITY, Vector3(-float(size.x), 0, -float(size.y)))
	return root * offset


func _base_height(st: Structure, cx: float, cz: float, fp: Vector2i) -> float:
	var hw := float(fp.x) * World.TILE_SIZE * 0.5 - 0.5
	var hd := float(fp.y) * World.TILE_SIZE * 0.5 - 0.5
	var samples := [Vector2(cx, cz), Vector2(cx - hw, cz - hd), Vector2(cx + hw, cz - hd), Vector2(cx - hw, cz + hd), Vector2(cx + hw, cz + hd)]
	var mx := -INF
	var sum := 0.0
	for s in samples:
		var h := terrain.height_at(s.x, s.y)
		mx = maxf(mx, h)
		sum += h
	if HUG.has(st.type) or ViewCatalog.category_of(st.type) == "decoration":
		return sum / float(samples.size())
	return mx - 0.05


## Metres the ground falls from a building's base to its lowest corner (a
## hillside building's rock foot fills them).
func _ground_drop(st: Structure) -> float:
	var xf := _structure_transform(st)
	var fp := st.footprint
	var cx := (float(st.tile.x) + float(fp.x) * 0.5) * World.TILE_SIZE
	var cz := (float(st.tile.y) + float(fp.y) * 0.5) * World.TILE_SIZE
	var hw := float(fp.x) * World.TILE_SIZE * 0.5 - 0.2
	var hd := float(fp.y) * World.TILE_SIZE * 0.5 - 0.2
	var mn := INF
	for s in [Vector2(cx - hw, cz - hd), Vector2(cx + hw, cz - hd), Vector2(cx - hw, cz + hd), Vector2(cx + hw, cz + hd), Vector2(cx, cz)]:
		mn = minf(mn, terrain.height_at(s.x, s.y))
	return maxf(0.0, xf.origin.y - mn)


func _is_water(t: Vector2i) -> bool:
	return world.in_bounds(t.x, t.y) and terrain.surface[world.index(t.x, t.y)] > 0.0


## Walking height at a world position: terrain, a bridge deck, or a ramp from
## a deck end down to the bank.
func walk_height(x: float, z: float, ground: float) -> float:
	if bridge_decks.is_empty():
		return ground
	var t := Vector2i(floori(x / World.TILE_SIZE), floori(z / World.TILE_SIZE))
	if bridge_decks.has(t):
		return maxf(ground, float(bridge_decks[t]))
	var ramps: Variant = _ramps.get(t)
	if ramps == null:
		return ground
	var fx := x / World.TILE_SIZE - float(t.x)
	var fz := z / World.TILE_SIZE - float(t.y)
	var h := ground
	for r in (ramps as Array):
		var d: Vector2i = r[0]
		var into := fx if d.x > 0 else (1.0 - fx if d.x < 0 else (fz if d.y > 0 else 1.0 - fz))
		into *= World.TILE_SIZE
		if into < BuildingKit.BRIDGE_RAMP:
			h = maxf(h, lerpf(float(r[1]), ground, into / BuildingKit.BRIDGE_RAMP))
	return h


# --- bridges (graphics.md §6) ------------------------------------------------------

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]   ## E, W, S, N


## Drawn as a bridge: the `bridge` building (catalog on_water) or a road over water.
func is_bridge(st: Structure) -> bool:
	return ViewCatalog.is_bridge(st.type) or (ViewCatalog.is_road(st.type) and _is_water(st.tile))


## Water surface under a bridge tile (world metres).
func _bridge_surface(t: Vector2i) -> float:
	var s := terrain.surface[world.index(t.x, t.y)]
	return s if s > 0.0 else world.height[world.index(t.x, t.y)]


## Neighbour code of tile `n` for a bridge next to it.
func _side_code(n: Vector2i) -> int:
	if _bridge_at.has(n):
		return BuildingKit.SIDE_BRIDGE
	if not world.in_bounds(n.x, n.y) or _is_water(n):
		return BuildingKit.SIDE_WATER
	return BuildingKit.SIDE_LAND


## Ground height where a ramp from bridge tile `t` towards `d` meets the bank.
func _bank_height(t: Vector2i, d: Vector2i) -> float:
	var reach := World.TILE_SIZE * 0.5 + BuildingKit.BRIDGE_RAMP
	var x := (float(t.x) + 0.5) * World.TILE_SIZE + float(d.x) * reach
	var z := (float(t.y) + 0.5) * World.TILE_SIZE + float(d.y) * reach
	return terrain.height_at(x, z)


## Every bridge tile's neighbours (land, water, bridge), crossing axis, deck
## height and look key; the walking heights (`bridge_decks`) and the ramps
## onto the banks. Connected bridge tiles share one deck height and look.
func _refresh_bridges() -> void:
	_bridge_at.clear()
	_bridge_ctx.clear()
	bridge_decks.clear()
	_ramps.clear()
	for id in world.structures:
		var st: Structure = world.structures[id]
		if is_bridge(st):
			_bridge_at[st.tile] = id
	if _bridge_at.is_empty():
		return
	var tiles: Array = _bridge_at.keys()
	tiles.sort()
	# Sides and axis: the axis whose both ends reach land or bridge; ties keep
	# the structure's rotation (0 east-west, 1 north-south).
	var sides_of: Dictionary = {}
	var along: Dictionary = {}
	for t: Vector2i in tiles:
		var st: Structure = world.structures[_bridge_at[t]]
		var sides: Array[int] = []
		for d in _DIRS:
			sides.append(_side_code(t + d))
		var ax := int(sides[0] != BuildingKit.SIDE_WATER) + int(sides[1] != BuildingKit.SIDE_WATER)
		var az := int(sides[2] != BuildingKit.SIDE_WATER) + int(sides[3] != BuildingKit.SIDE_WATER)
		sides_of[t] = sides
		along[t] = ax > az or (ax == az and st.rotation % 2 == 0)
	# Connected bridges: one deck (highest surface + clearance, at least the
	# banks at its ends), one stone colour and colour variation.
	var comp: Dictionary = {}
	var comps: Array[Dictionary] = []
	for t: Vector2i in tiles:
		if comp.has(t):
			continue
		var idx := comps.size()
		var group: Array[Vector2i] = [t]
		comp[t] = idx
		var head := 0
		while head < group.size():
			var q := group[head]
			head += 1
			for d in _DIRS:
				var n := q + d
				if _bridge_at.has(n) and not comp.has(n):
					comp[n] = idx
					group.append(n)
		var surf := -INF
		var bank := -INF
		var first := 0
		var anchor := t
		for q in group:
			surf = maxf(surf, _bridge_surface(q))
			var qs: Array[int] = sides_of[q]
			for k in 4:
				if qs[k] == BuildingKit.SIDE_LAND:
					bank = maxf(bank, _bank_height(q, _DIRS[k]))
			var sid: int = _bridge_at[q]
			if first == 0 or sid < first:
				first = sid
				anchor = q
		var deck := surf + BuildingKit.BRIDGE_CLEARANCE
		deck = maxf(deck, minf(bank + 0.05, surf + 3.0))
		comps.append({"deck": deck, "seed": (world.structures[first] as Structure).variant_seed,
			"anchor": Vector2((float(anchor.x) + 0.5) * World.TILE_SIZE, (float(anchor.y) + 0.5) * World.TILE_SIZE)})
	for t: Vector2i in tiles:
		var id: int = _bridge_at[t]
		var st: Structure = world.structures[id]
		var c: Dictionary = comps[comp[t]]
		var sides: Array[int] = sides_of[t]
		var along_x: bool = along[t]
		var hi := t + (Vector2i(1, 0) if along_x else Vector2i(0, -1))
		var pier_hi := not (_bridge_at.has(hi) and bool(along[hi]) == along_x)
		var surf := _bridge_surface(t)
		var deck: float = c["deck"]
		var banks: Array[float] = []
		var bank_cm: Array[int] = []
		for k in 4:
			var bh := _bank_height(t, _DIRS[k]) - surf if sides[k] == BuildingKit.SIDE_LAND else 0.0
			banks.append(bh)
			bank_cm.append(roundi(bh * 20.0))
		var ruin := st.state == Structure.State.RUIN
		bridge_decks[t] = surf + BuildingKit.bridge_walk_y(st.stage, deck - surf, ruin)
		if st.stage >= 2 and not ruin:
			# Ramps at the deck ends only (the banks along the crossing axis).
			for k in ([0, 1] if along_x else [2, 3]):
				if sides[k] == BuildingKit.SIDE_LAND:
					var lt := t + _DIRS[k]
					if not _ramps.has(lt):
						_ramps[lt] = []
					(_ramps[lt] as Array).append([_DIRS[k], deck])
		_bridge_ctx[id] = {"sides": sides, "banks": banks, "along_x": along_x, "pier_hi": pier_hi, "surf": surf, "deck": deck,
			"seed": c["seed"], "anchor": c["anchor"],
			"key": "|b%s%s%s|%d|%d|%d|%s" % [str(sides), "x" if along_x else "z", "p" if pier_hi else "-", roundi(deck * 50.0),
				roundi(surf * 50.0), int(c["seed"]), str(bank_cm)]}


## A bridge tile (graphics.md §6): the shared stone bridge look, merged into
## the building blocks once finished.
func _build_bridge(st: Structure, node: Node3D) -> Node3D:
	var bc: Dictionary = _bridge_ctx[st.id]
	var surf: float = bc["surf"]
	var xf := Transform3D(Basis.IDENTITY, Vector3(float(st.tile.x) * World.TILE_SIZE, surf, float(st.tile.y) * World.TILE_SIZE))
	node.transform = xf
	var bed := world.height[world.index(st.tile.x, st.tile.y)] - surf
	var kit := BuildingKit.bridge(bool(bc["along_x"]), float(bc["deck"]) - surf, bed, int(bc["seed"]), {"sides": bc["sides"],
		"banks": bc["banks"], "pier_hi": bc["pier_hi"], "stage": st.stage, "ruin": st.state == Structure.State.RUIN})
	var mi := MeshInstance3D.new()
	mi.mesh = kit["mesh"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	node.add_child(mi)
	_meshes[st.id] = mi
	mi.set_instance_shader_parameter("lit", float(lit_state.get(st.id, 1.0)))
	if show_banners and st.state == Structure.State.BUILDING:
		_add_banner(st, node, kit)
	if merge_enabled and st.state != Structure.State.BUILDING:
		_add_parts(st, node, mi, xf, false)
		# One colour variation along the whole bridge.
		var a: Vector2 = bc["anchor"]
		_set_state(st.id, 2, a.x)
		_set_state(st.id, 3, a.y)
	_anchors[st.id] = [PackedVector3Array(), PackedVector3Array()]
	return node


func _near_water(st: Structure) -> bool:
	for y in range(st.tile.y - 3, st.tile.y + st.footprint.y + 3):
		for x in range(st.tile.x - 3, st.tile.x + st.footprint.x + 4):
			if world.in_bounds(x, y) and terrain.surface[world.index(x, y)] > 0.0:
				return true
	return false


func _build(st: Structure) -> Node3D:
	var node := Node3D.new()
	node.name = "S%d_%s" % [st.id, st.type]
	add_child(node)
	if _bridge_ctx.has(st.id):
		return _build_bridge(st, node)
	var xf := _structure_transform(st)
	node.transform = xf
	var kit: Dictionary
	# Network tiles (avenues too) are drawn like buildings: their look depends
	# on the neighbours and they stay visible at any distance.
	var road := ViewCatalog.is_road(st.type) and not ViewCatalog.LINKED.has(st.type)
	if road:
		var key := "%s|%d" % [st.type, st.variant_seed & 7]
		if not _road_cache.has(key):
			_road_cache[key] = BuildingKit.build(ViewCatalog.model_id(st.type), 3, st.variant_seed & 7)
		kit = _road_cache[key]
	else:
		var fenced := (st.type == "farm_field" or st.type == "garden") and ViewModels.has("fence")
		var opts := {"near_water": _near_water(st) if st.type == "mill_bakery" else false, "ruin": st.state == Structure.State.RUIN,
			"no_fence": fenced and st.stage >= 1, "level": st.level}
		var ks := kit_size(st)
		if ks != ViewCatalog.size_of(st.type):
			opts["size"] = ks
		var lots := lots_of(st)
		if not lots.is_empty():
			opts["lots"] = lots
		if ViewCatalog.LINKED.has(st.type):
			opts["links"] = links_of(st)
		if bool(SimCatalog.building(st.type).get("hillside", false)):
			opts["skirt"] = _ground_drop(st)
		var lm := _landmark_model(st)
		if not lm.is_empty():
			opts["model_height"] = lm["height"]
			opts["progress"] = st.progress
			if lm.has("summit"):
				opts["summit"] = lm["summit"]
				opts["summit_r"] = lm["summit_r"]
		var model := _model_for(st)
		if model != "":
			kit = _model_kit(st, model)
		else:
			kit = BuildingKit.build(ViewCatalog.model_id(st.type), st.stage, st.variant_seed, opts)
		if fenced and st.stage >= 1:
			_add_model_fence(st, node, xf)
	var mesh: ArrayMesh = kit["mesh"]
	if HUG.has(st.type) and not road:
		mesh = _drape(mesh, xf)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	if road:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 90.0
	node.add_child(mi)
	_meshes[st.id] = mi
	var detail: Variant = kit.get("detail")
	if detail is ArrayMesh:
		var dm := MeshInstance3D.new()
		dm.name = "Detail"
		dm.mesh = detail
		dm.visibility_range_end = DETAIL_RANGE
		dm.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		mi.add_child(dm)
		dm.set_instance_shader_parameter("lit", float(lit_state.get(st.id, 1.0)))
	mi.set_instance_shader_parameter("lit", float(lit_state.get(st.id, 1.0)))
	if show_banners and st.state == Structure.State.BUILDING and not road:
		_add_banner(st, node, kit)
	var landmark := _add_landmark_model(st, node)
	if st.state == Structure.State.DONE:
		_add_pool_probe(st, node)
		if not landmark and bool(ViewCatalog.landmark_shape(st.type).get("floods", false)):
			_add_floodlights(st, node, float(kit["height"]))
	if merge_enabled and st.state != Structure.State.BUILDING and not landmark:
		_add_parts(st, node, mi, xf, road)
	var wl := PackedVector3Array()
	for p in (kit["lights"] as PackedVector3Array):
		wl.append(xf * p)
	var wg := PackedVector3Array()
	for p in (kit["glows"] as PackedVector3Array):
		wg.append(xf * p)
	_anchors[st.id] = [wl, wg]
	if smoke_enabled and st.stage >= 3:
		for p in (kit["smoke"] as PackedVector3Array):
			node.add_child(_make_smoke(p, st.variant_seed))
	for s in (kit["spinners"] as Array):
		var sp := MeshInstance3D.new()
		sp.mesh = s["mesh"]
		sp.position = s["pos"]
		node.add_child(sp)
		_spinners.append({"node": sp, "axis": s["axis"], "speed": s["speed"]})
	return node


## The GLB model of a landmark id ({} when there is none: the KitLandmarks
## stand-in draws it; {} while only staked out).
func _landmark_model(st: Structure) -> Dictionary:
	if not (ViewCatalog.category_of(st.type) == "landmarks") and not KitLandmarks.IDS.has(st.type):
		return {}
	if st.state == Structure.State.RUIN or not ViewCatalog.landmark_uses_glb(st.type) or not LandmarkModels.has_model(st.type):
		return {}
	if st.stage < 1:
		# Staked out: build the model in the background until it rises.
		LandmarkModels.warm(st.type, kit_size(st))
		return {}
	return LandmarkModels.get_model(st.type, kit_size(st))


## Adds the landmark's model under `node`: the finished model (and its far
## LOD), or while it is built the reveal variant rising with the progress.
## True when a model was added (the node stays out of the merged blocks).
func _add_landmark_model(st: Structure, node: Node3D) -> bool:
	_reveals.erase(st.id)
	var lm := _landmark_model(st)
	if lm.is_empty() or st.stage < 1:
		return false
	var mi := MeshInstance3D.new()
	mi.name = "Model"
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	if st.state == Structure.State.BUILDING:
		mi.mesh = LandmarkModels.reveal_mesh(st.type, kit_size(st))
		node.add_child(mi)
		var h := float(lm["height"])
		mi.set_instance_shader_parameter("reveal_y", h * KitLandmarks.reveal_share(st.progress))
		_reveals[st.id] = [mi, h]
		return true
	mi.mesh = lm["mesh"]
	node.add_child(mi)
	# Floodlights wash the model (a hybrid's mountain, not its needle).
	_add_floodlights(st, node, float(lm.get("base_height", lm["height"])))
	var lod: Variant = lm.get("lod")
	if lod is ArrayMesh:
		# Tall landmarks keep the full model farther out; the far LOD has no
		# end, so the Sky Spire stays on the skyline across the valley.
		var at := landmark_lod_at(float(lm["height"]))
		mi.visibility_range_end = at
		var far := MeshInstance3D.new()
		far.name = "ModelLod"
		far.mesh = lod
		far.visibility_range_begin = at
		far.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		node.add_child(far)
	return true


## Two warm spotlights at the street front wash a finished landmark model
## at night (the model has no lit windows of its own), reaching its top.
func _add_floodlights(st: Structure, node: Node3D, h: float) -> void:
	var sz := kit_size(st)
	var w := float(sz.x) * World.TILE_SIZE
	var d := float(sz.y) * World.TILE_SIZE
	var aim := Vector3(w * 0.5, h * 0.5, d * 0.5)
	var lamps: Array = []
	for side in [-1.0, 1.0]:
		var sp := SpotLight3D.new()
		sp.name = "Flood%d" % lamps.size()
		var pos := Vector3(w * 0.5 + side * w * 0.3, 0.3, d + 1.2 + h * 0.08)
		sp.transform = Transform3D(Basis.looking_at(aim - pos, Vector3.UP), pos)
		sp.spot_range = pos.distance_to(Vector3(w * 0.5, h, d * 0.5)) * 1.1
		sp.spot_angle = clampf(rad_to_deg(atan2(maxf(w, h * 0.9) * 0.6, pos.distance_to(aim))), 12.0, 50.0)
		sp.spot_attenuation = 0.6
		sp.light_color = Color(1.0, 0.86, 0.66)
		sp.shadow_enabled = false
		sp.light_specular = 0.2
		sp.visible = false
		node.add_child(sp)
		lamps.append(sp)
	_floods[st.id] = lamps


## A reflection probe over the reflecting pool of "palace" grounds (over
## the whole lot for the "moat"), so the water mirrors the landmark and the
## sky (captured once, again when the light changes: see set_night).
func _add_pool_probe(st: Structure, node: Node3D) -> void:
	var g: Dictionary = ViewCatalog.landmark_shape(st.type).get("grounds", {})
	var style := str(g.get("style", ""))
	if style != "palace" and style != "moat":
		return
	var sz := kit_size(st)
	var w := float(sz.x) * World.TILE_SIZE
	var d := float(sz.y) * World.TILE_SIZE
	var glb := ViewCatalog.landmark_uses_glb(st.type) and LandmarkModels.has_model(st.type)
	var pool := Rect2(0.0, 0.0, w, d)
	if style == "palace":
		pool = KitGrounds.pool_rect(w, d, ViewCatalog.landmark_area(st.type, w, d), glb)
	var probe := ReflectionProbe.new()
	probe.name = "PoolProbe"
	probe.position = Vector3(pool.get_center().x, 0.6, pool.get_center().y)
	probe.size = Vector3(pool.size.x + 1.0, 2.0, pool.size.y + 1.0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.max_distance = 120.0
	probe.mesh_lod_threshold = 4.0
	probe.set_meta("night", -1.0)
	node.add_child(probe)
	_probes[st.id] = probe


## Night (0..1) for the landmark floodlights and pool reflections.
func set_night(night: float) -> void:
	for id in _probes.keys():
		var probe: Variant = _probes[id]
		if not is_instance_valid(probe) or (probe as Node).is_queued_for_deletion():
			_probes.erase(id)
			continue
		var p := probe as ReflectionProbe
		if absf(float(p.get_meta("night")) - night) > 0.2 or (night <= 0.01) != (float(p.get_meta("night")) <= 0.01):
			# A nudge re-captures an UPDATE_ONCE probe.
			p.set_meta("night", night)
			p.position.y = 0.6 if p.position.y > 0.6005 else 0.601
	for id in _floods.keys():
		for sp: Variant in _floods[id]:
			if not is_instance_valid(sp) or (sp as Node).is_queued_for_deletion():
				_floods.erase(id)
				break
			(sp as SpotLight3D).visible = night > 0.05
			(sp as SpotLight3D).light_energy = FLOOD_ENERGY * night


## Distance at which a landmark model of `height` metres switches to its
## far LOD.
static func landmark_lod_at(height: float) -> float:
	return maxf(LANDMARK_LOD, height * LANDMARK_LOD_PER_M)


## Moves the cut of rising landmark models to the current progress.
func _update_reveals() -> void:
	for id in _reveals.keys():
		var r: Array = _reveals[id]
		var st: Structure = world.structures.get(id)
		var mi: MeshInstance3D = r[0]
		if st == null or not is_instance_valid(mi):
			_reveals.erase(id)
			continue
		mi.set_instance_shader_parameter("reveal_y", float(r[1]) * KitLandmarks.reveal_share(st.progress))


## Offsets every vertex so the mesh follows the terrain under it.
func _drape(mesh: ArrayMesh, xf: Transform3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	var base := xf.origin.y
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			var wp := xf * verts[i]
			verts[i].y += terrain.height_at(wp.x, wp.z) - base
		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(si, mesh.surface_get_material(si))
		out.surface_set_name(si, mesh.surface_get_name(si))
	return out


func _smoke_resources() -> void:
	if _smoke_mat != null:
		return
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_smoke_mat.vertex_color_use_as_albedo = true
	_smoke_mat.albedo_texture = tex
	_smoke_mat.albedo_color = smoke_tint
	_smoke_mat.proximity_fade_enabled = true
	_smoke_mat.proximity_fade_distance = 1.0
	_smoke_mesh = QuadMesh.new()
	_smoke_mesh.size = Vector2(1.0, 1.0)
	_smoke_mesh.material = _smoke_mat
	_smoke_process = ParticleProcessMaterial.new()
	_smoke_process.direction = Vector3(0, 1, 0)
	_smoke_process.spread = 12.0
	_smoke_process.initial_velocity_min = 0.5
	_smoke_process.initial_velocity_max = 0.9
	_smoke_process.gravity = Vector3(0.35, 0.12, 0.15)
	_smoke_process.damping_min = 0.05
	_smoke_process.damping_max = 0.15
	_smoke_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_smoke_process.emission_sphere_radius = 0.12
	_smoke_process.angle_min = 0.0
	_smoke_process.angle_max = 360.0
	_smoke_process.scale_min = 0.5
	_smoke_process.scale_max = 0.8
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.45))
	sc.add_point(Vector2(1, 3.2))
	var sct := CurveTexture.new()
	sct.curve = sc
	_smoke_process.scale_curve = sct
	var cg := Gradient.new()
	cg.set_color(0, Color(0.75, 0.75, 0.75, 0.0))
	cg.add_point(0.12, Color(0.82, 0.82, 0.82, 0.42))
	cg.add_point(0.6, Color(0.88, 0.88, 0.9, 0.22))
	cg.set_color(cg.get_point_count() - 1, Color(0.92, 0.92, 0.95, 0.0))
	var cgt := GradientTexture1D.new()
	cgt.gradient = cg
	_smoke_process.color_ramp = cgt


func _make_smoke(p: Vector3, seed_i: int) -> GPUParticles3D:
	_smoke_resources()
	var ps := GPUParticles3D.new()
	ps.position = p
	ps.amount = 22
	ps.lifetime = 7.0
	ps.preprocess = 7.0
	ps.randomness = 0.4
	ps.process_material = _smoke_process
	ps.draw_pass_1 = _smoke_mesh
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(16, 16, 16))
	ps.seed = seed_i & 0x7fffffff
	ps.use_fixed_seed = false
	return ps


func set_smoke_tint(c: Color) -> void:
	smoke_tint = c
	if _smoke_mat != null:
		_smoke_mat.albedo_color = c


func animate(delta: float) -> void:
	for s in _spinners:
		var n: Node3D = s["node"]
		if is_instance_valid(n):
			n.rotate_object_local(s["axis"], float(s["speed"]) * delta)



func _rebuild_light_lists() -> void:
	lights = PackedVector3Array()
	glows = PackedVector3Array()
	for id in _anchors:
		if float(lit_state.get(id, 1.0)) > 0.5:
			lights.append_array(_anchors[id][0])
		glows.append_array(_anchors[id][1])


## Which windows glow at night: homes with someone awake inside or at home,
## workplaces with people working, evening services (tavern, chapel ...).
## Lanterns and forges always glow. Call every second or so.
func update_occupancy(hour: float) -> void:
	var home_awake: Dictionary = {}   ## structure id -> awake residents
	var home_any: Dictionary = {}     ## structure id -> living residents
	var busy: Dictionary = {}         ## structure id -> people inside / working
	for hid in world.households:
		var hh: Household = world.households[hid]
		if hh.home_id == 0:
			continue
		for pid in hh.member_ids:
			var p: Person = world.people.get(pid)
			if p == null or not p.alive:
				continue
			home_any[hh.home_id] = int(home_any.get(hh.home_id, 0)) + 1
			if p.anim != "sleep":
				home_awake[hh.home_id] = int(home_awake.get(hh.home_id, 0)) + 1
	for pid in world.people:
		var p: Person = world.people[pid]
		if not p.alive:
			continue
		var inside: Variant = p.get("inside")
		if inside is int and int(inside) != 0:
			busy[int(inside)] = int(busy.get(int(inside), 0)) + 1
	var late := hour >= 23.0 or hour < 5.0
	var changed := false
	for id in world.structures:
		var st: Structure = world.structures[id]
		var v := 0.0
		if st.stage >= 3 and force_lit:
			v = 1.0
		elif st.stage >= 3:
			var cat := ViewCatalog.category_of(st.type)
			if cat == "homes":
				v = 1.0 if (home_awake.has(id) or (home_any.has(id) and not late)) else 0.0
			elif EVENING_LIT.has(st.type) or cat == "landmarks":
				v = 1.0 if (not late or busy.has(id)) else 0.0
			else:
				v = 1.0 if busy.has(id) else 0.0
		if absf(float(lit_state.get(id, -1.0)) - v) > 0.01:
			lit_state[id] = v
			changed = true
			var mi: MeshInstance3D = _meshes.get(id)
			if mi != null and is_instance_valid(mi):
				mi.set_instance_shader_parameter("lit", v)
			_set_state(id, 0, v)
	if changed:
		_rebuild_light_lists()
	_update_reveals()
	_update_banners()
	_flush_state()


## Hover / selection glow on a structure (0 off .. 1 full).
func set_highlight(id: int, v: float) -> void:
	var mi: MeshInstance3D = _meshes.get(id)
	if mi != null and is_instance_valid(mi):
		mi.set_instance_shader_parameter("highlight", v)
	_set_state(id, 1, v)
	_flush_state()


# --- construction banners -----------------------------------------------------

func _add_banner(st: Structure, node: Node3D, kit: Dictionary) -> void:
	if _banner_mat == null:
		_banner_mat = StandardMaterial3D.new()
		_banner_mat.vertex_color_use_as_albedo = true
		_banner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_banner_mat.roughness = 0.9
	var size := kit_size(st)
	var root := Node3D.new()
	root.name = "Banner"
	# Front-left corner of the plot, a little taller than the site.
	root.position = Vector3(0.25, 0.0, float(size.y) * World.TILE_SIZE - 0.25)
	node.add_child(root)
	var b := MeshBuilder.new()
	var pole_h := 3.2
	b.cylinder("p", Vector3(0, -0.3, 0), 0.05, 0.04, pole_h + 0.3, 6, Color(0.45, 0.32, 0.2))
	b.blob("p", Vector3(0, pole_h + 0.02, 0), Vector3(0.08, 0.08, 0.08), Color(0.95, 0.78, 0.3))
	# Flag background (pale) - the fill grows over it with progress.
	b.quad_uv("p", Vector3(0.05, pole_h - 0.05, 0), Vector3(1.05, pole_h - 0.15, 0), Vector3(1.05, pole_h - 0.65, 0), Vector3(0.05, pole_h - 0.55, 0),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.92, 0.88, 0.78))
	var pole := MeshInstance3D.new()
	pole.mesh = b.commit({"p": _banner_mat})
	root.add_child(pole)
	var fb := MeshBuilder.new()
	fb.quad_uv("p", Vector3(0.0, pole_h - 0.05, 0.01), Vector3(1.0, pole_h - 0.15, 0.01), Vector3(1.0, pole_h - 0.65, 0.01), Vector3(0.0, pole_h - 0.55, 0.01),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.85, 0.6, 0.15))
	var fill := MeshInstance3D.new()
	fill.mesh = fb.commit({"p": _banner_mat})
	fill.position = Vector3(0.05, 0, 0)
	root.add_child(fill)
	_banners[st.id] = {"node": root, "fill": fill}
	_set_fill(fill, st.progress)


func _set_fill(fill: MeshInstance3D, progress: float) -> void:
	fill.scale = Vector3(clampf(progress, 0.02, 1.0), 1, 1)


func _update_banners() -> void:
	for id in _banners.keys():
		if not is_instance_valid(_banners[id]["node"]):
			_banners.erase(id)
	for id in _banners:
		var st: Structure = world.structures.get(id)
		if st == null:
			continue
		var fill: MeshInstance3D = _banners[id]["fill"]
		if is_instance_valid(fill):
			_set_fill(fill, st.progress)
		var node: Node3D = _banners[id]["node"]
		if is_instance_valid(node):
			node.visible = show_banners



# --- ASSETS models -----------------------------------------------------------------

## Finished decorations drawn with an ASSETS model instead of the kit.
const MODEL_TYPES := {"bench": "bench", "lantern": "lantern_post"}


func _model_for(st: Structure) -> String:
	if st.stage < 3 or not MODEL_TYPES.has(st.type):
		return ""
	var m: String = MODEL_TYPES[st.type]
	return m if ViewModels.has(m) else ""


## A kit-like result for a model structure (mesh + anchors).
func _model_kit(st: Structure, model: String) -> Dictionary:
	var info := ViewModels.get_model(model)
	var size := ViewCatalog.size_of(st.type)
	var c := Vector3(float(size.x), 0.0, float(size.y))
	var xf := Transform3D(Basis.IDENTITY, c) * (info["xform"] as Transform3D)
	var mesh := ArrayMesh.new()
	var src: Mesh = info["mesh"]
	for si in src.get_surface_count():
		var arrays := src.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] = xf * verts[i]
		arrays[Mesh.ARRAY_VERTEX] = verts
		var norms: Variant = arrays[Mesh.ARRAY_NORMAL]
		if norms is PackedVector3Array:
			var nn: PackedVector3Array = norms
			for i in nn.size():
				nn[i] = (xf.basis * nn[i]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = nn
		arrays[Mesh.ARRAY_TANGENT] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(si, src.surface_get_material(si))
	var glows := PackedVector3Array()
	if model == "lantern_post":
		glows.append(c + Vector3(0, float((info["size"] as Vector3).y) * 0.85, 0))
	return {"mesh": mesh, "lights": PackedVector3Array(), "glows": glows, "smoke": PackedVector3Array(), "spinners": [], "height": float((info["size"] as Vector3).y)}


## Fence segments (ASSETS model) around a field or garden, gate at the front.
func _add_model_fence(st: Structure, node: Node3D, xf: Transform3D) -> void:
	var size := ViewCatalog.size_of(st.type)
	var w := float(size.x) * World.TILE_SIZE
	var d := float(size.y) * World.TILE_SIZE
	var inset := 0.15
	var info := ViewModels.get_model("fence")
	var seg_len: float = (info["size"] as Vector3).x
	var sides := [[Vector3(inset, 0, inset), Vector3(w - inset, 0, inset), false], [Vector3(w - inset, 0, d - inset), Vector3(inset, 0, d - inset), true],
		[Vector3(inset, 0, d - inset), Vector3(inset, 0, inset), false], [Vector3(w - inset, 0, inset), Vector3(w - inset, 0, d - inset), false]]
	var inv := xf.affine_inverse()
	for side in sides:
		var a: Vector3 = side[0]
		var e: Vector3 = side[1]
		var length := a.distance_to(e)
		var n := maxi(1, roundi(length / seg_len))
		var dir := (e - a) / length
		var yaw := atan2(-dir.z, dir.x)
		for i in n:
			if bool(side[2]) and i == n / 2:
				continue   # gate
			var mid := a + dir * (length * (float(i) + 0.5) / float(n))
			var wp := xf * mid
			mid.y = terrain.height_at(wp.x, wp.z) - xf.origin.y
			var stretch := (length / float(n)) / seg_len
			var place := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(stretch, 1, 1)), mid)
			var mi := ViewModels.instance("fence", place)
			if mi != null:
				node.add_child(mi)


# --- merged blocks -----------------------------------------------------------------

static func block_key(p: Vector3, road: bool) -> Vector3i:
	var size := ROAD_BLOCK if road else BLOCK
	return Vector3i(floori(p.x / size), floori(p.z / size), 1 if road else 0)


## Records a finished structure's parts for its block (it stays visible on
## its own until the block has been rebuilt with it).
func _add_parts(st: Structure, node: Node3D, mi: MeshInstance3D, xf: Transform3D, road: bool) -> void:
	var solo: Array = [mi]
	var multi: Array = []
	for c in node.get_children():
		if c is MeshInstance3D and c != mi:
			var f := c as MeshInstance3D
			multi.append([f.mesh, xf * f.transform])
			solo.append(f)
	var key := block_key(xf * Vector3(float(kit_size(st).x), 0.0, float(kit_size(st).y)), road)
	var detail: Array = []
	var dm := mi.get_node_or_null("Detail") as MeshInstance3D
	if dm != null:
		detail.append([dm.mesh, xf])
	_parts[st.id] = {"mesh": [[mi.mesh, xf]], "multi": multi, "key": key, "detail": detail}
	_solo[st.id] = solo
	if not _key_ids.has(key):
		_key_ids[key] = {}
	(_key_ids[key] as Dictionary)[st.id] = true
	_dirty[key] = true
	_slot_of(st.id)
	_set_state(st.id, 0, float(lit_state.get(st.id, 1.0)))
	_set_state(st.id, 2, xf.origin.x)
	_set_state(st.id, 3, xf.origin.z)
	var yaw := xf.basis.x
	_set_state(st.id, 4, yaw.x)
	_set_state(st.id, 5, -yaw.z)


## A structure is rebuilt or gone: its block must be rebuilt without the old version.
func _forget_parts(id: int) -> void:
	_solo.erase(id)
	if not _parts.has(id):
		return
	var key: Vector3i = _parts[id]["key"]
	_parts.erase(id)
	if _key_ids.has(key):
		(_key_ids[key] as Dictionary).erase(id)
	_dirty[key] = true


## Rebuilds dirty blocks: `budget_ms` < 0 finishes everything now, otherwise at
## least one structure per call and then only while the budget lasts. True
## while work remains.
func process_merge(budget_ms: float) -> bool:
	var t0 := Time.get_ticks_usec()
	var steps := 0
	while true:
		if _job.is_empty():
			if _dirty.is_empty():
				break
			var key: Vector3i = _dirty.keys()[0]
			_dirty.erase(key)
			var ids: Array = (_key_ids.get(key, {}) as Dictionary).keys()
			ids.sort()
			_job = {"key": key, "ids": ids, "i": 0, "groups": {}, "dgroups": {}, "multi": {}, "used": {}}
		if budget_ms >= 0.0 and steps > 0 and float(Time.get_ticks_usec() - t0) / 1000.0 >= budget_ms:
			break
		var ids: Array = _job["ids"]
		var i: int = _job["i"]
		if i < ids.size():
			var id: int = ids[i]
			_job["i"] = i + 1
			if _parts.has(id):
				_append_parts(id)
			steps += 1
			continue
		if budget_ms >= 0.0 and steps > 0:
			break   # the mesh upload gets a frame of its own
		_commit_job()
		steps += 1
	_flush_state()
	return not _job.is_empty() or not _dirty.is_empty()


## True while merged blocks are still being rebuilt.
func merge_busy() -> bool:
	return not _job.is_empty() or not _dirty.is_empty()


class Group:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cu := PackedFloat32Array()
	var i := PackedInt32Array()
	## Tangents stay in the structure's own space (the shader turns them with
	## the building's yaw from the state texture): -1 unknown, 0 none, 1 kept.
	var t := PackedFloat32Array()
	var has_t := -1

	func add(arr: Array, xf: Transform3D, nb: Transform3D, slot: float) -> void:
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var count := verts.size()
		var off := v.size()
		var tan: Variant = arr[Mesh.ARRAY_TANGENT]
		var src_t := tan is PackedFloat32Array and (tan as PackedFloat32Array).size() == count * 4
		if has_t < 0:
			has_t = 1 if src_t else 0
		if has_t == 1:
			if src_t:
				t.append_array(tan)
			else:
				var base_t := t.size()
				t.resize(base_t + count * 4)
				for k in count:
					t[base_t + k * 4] = 1.0
					t[base_t + k * 4 + 3] = 1.0
		v.append_array(xf * verts)
		var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
		if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == count:
			n.append_array(nb * (nrm as PackedVector3Array))
		else:
			var up := PackedVector3Array()
			up.resize(count)
			up.fill(xf.basis.y)
			n.append_array(up)
		var col: Variant = arr[Mesh.ARRAY_COLOR]
		if col is PackedColorArray and (col as PackedColorArray).size() == count:
			c.append_array(col)
		else:
			var fc := PackedColorArray()
			fc.resize(count)
			fc.fill(Color.WHITE)
			c.append_array(fc)
		var t1: Variant = arr[Mesh.ARRAY_TEX_UV]
		if t1 is PackedVector2Array and (t1 as PackedVector2Array).size() == count:
			uv.append_array(t1)
		else:
			uv.resize(uv.size() + count)
		var t2: Variant = arr[Mesh.ARRAY_TEX_UV2]
		if t2 is PackedVector2Array and (t2 as PackedVector2Array).size() == count:
			uv2.append_array(t2)
		else:
			uv2.resize(uv2.size() + count)
		var fs := PackedFloat32Array()
		fs.resize(count)
		fs.fill(slot)
		cu.append_array(fs)
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		var base := i.size()
		if idx is PackedInt32Array and not (idx as PackedInt32Array).is_empty():
			var src: PackedInt32Array = idx
			if off == 0:
				i.append_array(src)
			else:
				i.resize(base + src.size())
				for k in src.size():
					i[base + k] = src[k] + off
		else:
			i.resize(base + count)
			for k in count:
				i[base + k] = off + k

	func arrays() -> Array:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_CUSTOM0] = cu
		a[Mesh.ARRAY_INDEX] = i
		if has_t == 1:
			a[Mesh.ARRAY_TANGENT] = t
		return a


func _append_parts(id: int) -> void:
	var parts: Dictionary = _parts[id]
	(_job["used"] as Dictionary)[id] = parts
	var slot := float(_slot_of(id))
	var groups: Dictionary = _job["groups"]
	for pair in (parts["mesh"] as Array):
		var mesh: Mesh = pair[0]
		var xf: Transform3D = pair[1]
		var nb := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
				continue
			var mat := mesh.surface_get_material(si)
			if not groups.has(mat):
				groups[mat] = Group.new()
			(groups[mat] as Group).add(arr, xf, nb, slot)
	var dgroups: Dictionary = _job["dgroups"]
	var to_block := Transform3D(Basis.IDENTITY, -_block_origin(_job["key"]))
	for pair in (parts.get("detail", []) as Array):
		var mesh: Mesh = pair[0]
		var xf: Transform3D = to_block * (pair[1] as Transform3D)
		var nb := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
				continue
			var mat := mesh.surface_get_material(si)
			if not dgroups.has(mat):
				dgroups[mat] = Group.new()
			(dgroups[mat] as Group).add(arr, xf, nb, slot)
	var multi: Dictionary = _job["multi"]
	for pair in (parts["multi"] as Array):
		var mesh: Mesh = pair[0]
		if not multi.has(mesh):
			multi[mesh] = []
		(multi[mesh] as Array).append(pair[1])


func _commit_job() -> void:
	var key: Vector3i = _job["key"]
	var road := key.z == 1
	for n in (_blocks.get(key, []) as Array):
		(n as Node).queue_free()
	var made: Array = []
	var groups: Dictionary = _job["groups"]
	if not groups.is_empty():
		var mesh := ArrayMesh.new()
		var flags := Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		for mat in groups:
			var arrays := (groups[mat] as Group).arrays()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
			var sm := mat as Material
			mesh.surface_set_material(mesh.get_surface_count() - 1, sm)
			_bind_state(sm)
		var mi := MeshInstance3D.new()
		mi.name = "Block%d_%d%s" % [key.x, key.y, "_roads" if road else ""]
		mi.mesh = mesh
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		if road:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = ROAD_RANGE
		add_child(mi)
		made.append(mi)
	var dgroups: Dictionary = _job["dgroups"]
	if not dgroups.is_empty():
		var dmesh := ArrayMesh.new()
		var dflags := Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		for mat in dgroups:
			dmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (dgroups[mat] as Group).arrays(), [], {}, dflags)
			var sm := mat as Material
			dmesh.surface_set_material(dmesh.get_surface_count() - 1, sm)
			_bind_state(sm)
		var dmi := MeshInstance3D.new()
		dmi.name = "Block%d_%d_detail" % [key.x, key.y]
		dmi.mesh = dmesh
		dmi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		dmi.visibility_range_end = DETAIL_RANGE
		# Placed at the block centre: the visibility range is measured from it.
		dmi.position = _block_origin(key)
		add_child(dmi)
		made.append(dmi)
	var multi: Dictionary = _job["multi"]
	for m in multi:
		var xforms: Array = multi[m]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = m
		mm.instance_count = xforms.size()
		for k in xforms.size():
			mm.set_instance_transform(k, xforms[k])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mmi)
		made.append(mmi)
	if made.is_empty():
		_blocks.erase(key)
	else:
		_blocks[key] = made
	# Structures whose current version is now in the block stop drawing themselves.
	var used: Dictionary = _job["used"]
	for id in used:
		if is_same(_parts.get(id), used[id]) and _solo.has(id):
			for n in (_solo[id] as Array):
				if is_instance_valid(n):
					(n as Node).queue_free()
			_solo.erase(id)
			_meshes.erase(id)
	_block_parts[key] = used
	_job = {}


## Centre of a building block on the ground plane (metres).
static func _block_origin(key: Vector3i) -> Vector3:
	var size := ROAD_BLOCK if key.z == 1 else BLOCK
	return Vector3((float(key.x) + 0.5) * size, 0.0, (float(key.y) + 0.5) * size)


## Building-shader materials read the per-building state from the data texture.
func _bind_state(m: Material) -> void:
	if m == null or _state_mats.has(m) or not (m is ShaderMaterial):
		return
	_state_mats[m] = true
	_ensure_state()
	(m as ShaderMaterial).set_shader_parameter("state_tex", _state_tex)


func _ensure_state() -> void:
	if _state_img != null:
		return
	_state_img = Image.create_empty(STATE_W * 2, 4, false, Image.FORMAT_RGBAF)
	_state_tex = ImageTexture.create_from_image(_state_img)


func _slot_of(id: int) -> int:
	if _slots.has(id):
		return _slots[id]
	var s: int
	if not _free_slots.is_empty():
		s = _free_slots.pop_back()
	else:
		s = _next_slot
		_next_slot += 1
	_slots[id] = s
	_ensure_state()
	var rows := s / STATE_W + 1
	if rows > _state_img.get_height():
		var bigger := Image.create_empty(STATE_W * 2, maxi(rows, _state_img.get_height() * 2), false, Image.FORMAT_RGBAF)
		bigger.blit_rect(_state_img, Rect2i(0, 0, STATE_W * 2, _state_img.get_height()), Vector2i.ZERO)
		_state_img = bigger
		_state_tex.set_image(_state_img)
	_state_img.set_pixel((s % STATE_W) * 2, s / STATE_W, Color(1.0, 0.0, 0.0, 0.0))
	_state_img.set_pixel((s % STATE_W) * 2 + 1, s / STATE_W, Color(1.0, 0.0, 0.0, 0.0))
	_state_changed = true
	return s


func _free_slot(id: int) -> void:
	if _slots.has(id):
		_free_slots.append(int(_slots[id]))
		_slots.erase(id)


## Channel 0 lit, 1 highlight, 2/3 the building's origin x/z, 4/5 cos/sin
## of its yaw (second texel).
func _set_state(id: int, channel: int, v: float) -> void:
	if not merge_enabled or (channel < 2 and not _slots.has(id)):
		return
	var s := _slot_of(id)
	var px := Vector2i((s % STATE_W) * 2 + channel / 4, s / STATE_W)
	var c := _state_img.get_pixelv(px)
	c[channel % 4] = v
	_state_img.set_pixelv(px, c)
	_state_changed = true


func _flush_state() -> void:
	if _state_changed and _state_tex != null:
		_state_tex.update(_state_img)
	_state_changed = false


## Draw-relevant instances under the layer (tests, stats).
func instance_count() -> int:
	var n := 0
	for c in find_children("*", "GeometryInstance3D", true, false):
		if not c.is_queued_for_deletion() and not c.get_parent().is_queued_for_deletion():
			n += 1
	return n
