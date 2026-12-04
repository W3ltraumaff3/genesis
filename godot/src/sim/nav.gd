class_name SimNav
extends RefCounted
## Pathfinding for one town: an AStarGrid2D over the town's territory plus a
## margin. Water, rock and steep tiles are solid; roads are cheaper; finished
## buildings are expensive (people walk around them to their door).
## Terrain weights are computed once per terrain/nature revision; structure
## changes only touch the affected cells. Paths are cached until the grid
## changes.

var town_id: int = 0
var region := Rect2i()
var grid: AStarGrid2D
var _t_rev: int = -1
var _n_rev: int = -1
var _struct_rev: int = -1
var _base_w := PackedFloat32Array()
var _base_solid := PackedByteArray()
var _overlay: Dictionary = {}   ## cell index -> weight (structure cells currently applied)
var _cache: Dictionary = {}
var _cache_limit: int = 4096
var queries: int = 0
var cache_hits: int = 0


func _init(w: World, town: Town) -> void:
	town_id = town.id
	var m := SimCatalog.bali("nav.margin", 14)
	var r := town.radius + m
	region = Rect2i(town.center - Vector2i(r, r), Vector2i(2 * r + 1, 2 * r + 1)).intersection(Rect2i(0, 0, w.size, w.size))
	_cache_limit = SimCatalog.bali("nav.cache_limit", 4096)


static func for_town(w: World, town_id: int) -> SimNav:
	var nav: SimNav = w.navs.get(town_id)
	var town: Town = w.towns.get(town_id)
	if town == null:
		return null
	if nav == null:
		nav = SimNav.new(w, town)
		w.navs[town_id] = nav
	return nav


func contains(t: Vector2i) -> bool:
	return region.has_point(t)


func _ensure(w: World) -> void:
	if grid == null:
		_build_base(w)
	elif w.terrain_revision != _t_rev or w.nature_revision != _n_rev:
		# Known local changes (construction, cleared trees) refresh only their
		# cells; anything else (e.g. a miracle) rebuilds the whole grid.
		if w.terrain_changes_known(_t_rev, _n_rev):
			_refresh_cells(w, w.terrain_changes_since(_t_rev, _n_rev))
		else:
			_build_base(w)
		_t_rev = w.terrain_revision
		_n_rev = w.nature_revision
		_struct_rev = -1
	if w.structures_revision != _struct_rev:
		_apply_structures(w)
		_struct_rev = w.structures_revision
		_cache.clear()


func _build_base(w: World) -> void:
	grid = AStarGrid2D.new()
	grid.region = region
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var n := region.size.x * region.size.y
	_base_w.resize(n)
	_base_solid.resize(n)
	_overlay.clear()
	_t_rev = w.terrain_revision
	_n_rev = w.nature_revision
	_struct_rev = -1
	_update_rect(w, region)


## Recomputes the terrain part of the cells in `rects` (structure weights are
## re-applied afterwards by _ensure_structures).
func _refresh_cells(w: World, rects: Array[Rect2i]) -> void:
	for r in rects:
		var cut := r.grow(1).intersection(region)   # slope depends on neighbours
		if cut.has_area():
			_update_rect(w, cut)
			# These cells hold terrain values again; structures re-apply.
			for ty in range(cut.position.y, cut.end.y):
				for tx in range(cut.position.x, cut.end.x):
					_overlay.erase((ty - region.position.y) * region.size.x + (tx - region.position.x))


func _update_rect(w: World, rect: Rect2i) -> void:
	var slope_solid := SimCatalog.balf("nav.slope_solid_m", 1.6)
	var slope_cost := SimCatalog.balf("nav.slope_cost", 1.5)
	var forest_cost := SimCatalog.balf("nav.forest_cost", 1.25)
	var tree_cost := SimCatalog.balf("nav.tree_cost", 1.6)
	var road_dirt := SimCatalog.balf("walk.road_dirt_factor", 1.3)
	var road_paved := SimCatalog.balf("walk.road_paved_factor", 1.6)
	var trees := w.tree_mask()
	var rocks := w.rock_mask()
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			var wi := w.index(tx, ty)
			var li := (ty - region.position.y) * region.size.x + (tx - region.position.x)
			var g := w.ground[wi]
			var s := w.slope_at(tx, ty)
			var road := g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED
			# Roads and old trails stay walkable on any slope.
			var solid := g == World.Ground.WATER or g == World.Ground.ROCK or rocks[wi] != 0 or (s > slope_solid and not road)
			var c := 1.0 + s * slope_cost
			if g == World.Ground.ROAD_DIRT:
				c = 1.0 / road_dirt
			elif g == World.Ground.ROAD_PAVED:
				c = 1.0 / road_paved
			elif g == World.Ground.FOREST_FLOOR:
				c *= forest_cost
			if trees[wi] != 0:
				c *= tree_cost
			_base_w[li] = c
			_base_solid[li] = 1 if solid else 0
			var p := Vector2i(tx, ty)
			grid.set_point_solid(p, solid)
			grid.set_point_weight_scale(p, c)


## Re-applies structure weights: cells no longer covered return to terrain.
func _apply_structures(w: World) -> void:
	var building_cost := SimCatalog.balf("nav.building_cost", 8.0)
	var field_cost := SimCatalog.balf("nav.field_cost", 1.2)
	var road_dirt := SimCatalog.balf("walk.road_dirt_factor", 1.3)
	var road_paved := SimCatalog.balf("walk.road_paved_factor", 1.6)
	var fresh: Dictionary = {}
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.RUIN or not region.intersects(Rect2i(s.tile, s.footprint)):
			continue
		var b := SimCatalog.building(s.type)
		var c := building_cost
		if s.state == Structure.State.DONE:
			if SimCatalog.is_track(b):
				c = 1.0   # people may cross tracks; no road speed
			elif SimCatalog.is_road(b):
				c = 1.0 / (road_paved if s.type == "road_paved" or s.type == "road_avenue" else road_dirt)
			elif SimCatalog.is_field(b):
				c = field_cost
			elif SimCatalog.is_walkable(b):
				c = 1.5
		else:
			# Sites: walkable but slow; blueprints barely matter.
			c = 2.5 if s.state == Structure.State.BUILDING else 0.0
			if c == 0.0:
				continue
		for dy in s.footprint.y:
			for dx in s.footprint.x:
				var p := s.tile + Vector2i(dx, dy)
				if region.has_point(p):
					fresh[(p.y - region.position.y) * region.size.x + (p.x - region.position.x)] = c
	for li in _overlay:
		if not fresh.has(li) and li < _base_w.size():
			var p := Vector2i(region.position.x + li % region.size.x, region.position.y + li / region.size.x)
			grid.set_point_weight_scale(p, _base_w[li])
			grid.set_point_solid(p, _base_solid[li] != 0)
	for li in fresh:
		var p := Vector2i(region.position.x + li % region.size.x, region.position.y + li / region.size.x)
		var c: float = fresh[li]
		# Roads also make slopes and trees walkable (cleared when built).
		grid.set_point_solid(p, _base_solid[li] != 0 and c > 1.0)
		grid.set_point_weight_scale(p, c)
	_overlay = fresh


func is_walkable(w: World, t: Vector2i) -> bool:
	_ensure(w)
	return region.has_point(t) and not grid.is_point_solid(t)


## Nearest walkable tile to `t` within `max_r` rings (t itself first).
func nearest_walkable(w: World, t: Vector2i, max_r: int = 4) -> Vector2i:
	_ensure(w)
	var c := Vector2i(clampi(t.x, region.position.x, region.end.x - 1), clampi(t.y, region.position.y, region.end.y - 1))
	if not grid.is_point_solid(c):
		return c
	for r in range(1, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := c + Vector2i(dx, dy)
				if region.has_point(p) and not grid.is_point_solid(p):
					return p
	return c


## Tile path from `from` to `to` (both included), as tile coordinates.
## Unreachable targets give the path to the closest reachable tile.
func find_path(w: World, from: Vector2i, to: Vector2i) -> PackedVector2Array:
	_ensure(w)
	queries += 1
	var a := nearest_walkable(w, from, 3)
	var b := nearest_walkable(w, to, 4)
	var key := (a.y * w.size + a.x) * w.size * w.size + b.y * w.size + b.x
	var hit: Variant = _cache.get(key)
	if hit != null:
		cache_hits += 1
		return hit
	var ids := grid.get_id_path(a, b, true)
	var out := PackedVector2Array()
	out.resize(ids.size())
	for i in ids.size():
		out[i] = Vector2(ids[i])
	if out.is_empty():
		out.append(Vector2(b))
	if _cache.size() >= _cache_limit:
		_cache.clear()
	_cache[key] = out
	return out
