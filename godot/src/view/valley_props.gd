class_name ValleyProps
extends Node3D
## Yard props scattered on free tiles around buildings and construction sites
## (barrels, crates, carts, wheelbarrows, hay, sacks, firewood). ASSETS models
## (ViewModels) when they exist, procedural kit meshes otherwise. One
## MultiMesh per prop.

## Building type -> [[prop, chance], ...]
## Construction sites get a wheelbarrow and a barrel.
const SITE := [["wheelbarrow", 0.9], ["barrel", 0.4]]
const BY_TYPE := {
	"cottage": [["barrel", 0.5], ["firewood", 0.35], ["crate", 0.25]],
	"house": [["barrel", 0.5], ["crate", 0.35], ["sack", 0.2]],
	"townhouse": [["barrel", 0.4], ["crate", 0.3]],
	"tavern": [["barrel", 1.0], ["barrel", 0.8], ["crate", 0.5]],
	"storehouse": [["crate", 1.0], ["sack", 0.9], ["cart", 0.7], ["barrel", 0.6]],
	"stockpile": [["crate", 0.8], ["sack", 0.8], ["cart", 0.5]],
	"farm_field": [["haybale", 0.6], ["wheelbarrow", 0.5], ["cart", 0.2]],
	"garden": [["wheelbarrow", 0.5], ["barrel", 0.3]],
	"mill_bakery": [["sack", 1.0], ["sack", 0.7], ["cart", 0.5]],
	"woodcutter": [["firewood", 0.8], ["cart", 0.4]],
	"workshop": [["crate", 0.7], ["barrel", 0.5]],
	"market": [["crate", 0.8], ["barrel", 0.6], ["sack", 0.6]],
	"quarry": [["cart", 0.6]],
}

var world: World
var terrain: ValleyTerrain
var _key := -1
var _meshes: Dictionary = {}


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	sync()


## [mesh, model transform] for a prop: the ASSETS model when present, else
## the procedural kit mesh.
func _mesh(name: String) -> Array:
	if _meshes.has(name):
		return _meshes[name]
	var m := ViewModels.get_model(name)
	if not m.is_empty():
		_meshes[name] = [m["mesh"], m["xform"]]
	else:
		_meshes[name] = [BuildingKit.prop_mesh(name), Transform3D.IDENTITY]
	return _meshes[name]


## Rebuilds when structures change (cheap; a few hundred props at most).
func sync() -> void:
	var key := world.structures.size()
	for id in world.structures:
		var st: Structure = world.structures[id]
		key = (key * 31 + st.id * 3 + st.stage * 7 + st.tile.x * 13 + st.tile.y) & 0x7fffffff
	if key == _key:
		return
	_key = key
	for c in get_children():
		c.queue_free()
	var occupied: Dictionary = {}
	for id in world.structures:
		var st: Structure = world.structures[id]
		for y in range(st.tile.y, st.tile.y + st.footprint.y):
			for x in range(st.tile.x, st.tile.x + st.footprint.x):
				occupied[Vector2i(x, y)] = true
	var buckets: Dictionary = {}   ## prop -> Array[Transform3D]
	var used: Dictionary = {}
	for id in World.sorted_ids(world.structures):
		var st: Structure = world.structures[id]
		var site := st.stage < 3 and not ViewCatalog.is_road(st.type)
		if not site and (not BY_TYPE.has(st.type)):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = st.variant_seed ^ 0x5bd1
		var ring: Array[Vector2i] = []
		for y in range(st.tile.y - 1, st.tile.y + st.footprint.y + 1):
			for x in range(st.tile.x - 1, st.tile.x + st.footprint.x + 1):
				var t := Vector2i(x, y)
				if occupied.has(t) or used.has(t) or not world.in_bounds(x, y):
					continue
				if terrain.surface.size() > 0 and terrain.surface[world.index(x, y)] > 0.0:
					continue
				ring.append(t)
		for spec in (SITE if site else BY_TYPE[st.type]):
			if ring.is_empty() or rng.randf() > float(spec[1]):
				continue
			var t: Vector2i = ring.pop_at(rng.randi_range(0, ring.size() - 1))
			used[t] = true
			var px := float(t.x) * World.TILE_SIZE + 1.0 + rng.randf_range(-0.4, 0.4)
			var pz := float(t.y) * World.TILE_SIZE + 1.0 + rng.randf_range(-0.4, 0.4)
			var name: String = spec[0]
			var info := _mesh(name)
			var model_xf: Transform3D = info[1]
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(px, terrain.height_at(px, pz) - 0.03, pz)) * model_xf
			if not buckets.has(name):
				buckets[name] = []
			(buckets[name] as Array).append(xf)
	for name in buckets:
		var list: Array = buckets[name]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _mesh(name)[0]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 160.0
		add_child(mi)


func count() -> int:
	var n := 0
	for c in get_children():
		if c is MultiMeshInstance3D and not c.is_queued_for_deletion():
			n += (c as MultiMeshInstance3D).multimesh.instance_count
	return n
