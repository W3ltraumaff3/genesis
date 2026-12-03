class_name ViewModels
extends RefCounted
## ASSETS props (res://assets/models/<name>/*.glb, Pixal3D) normalised for the
## view: base centred at the origin, the longest horizontal side along +X,
## scaled to a real-world size. `get(name)` returns {} when the model is
## missing, so callers fall back to procedural kit meshes.

## name -> [measure, metres]: "h" = height, "l" = longest horizontal side.
const SIZES := {
	"barrel": ["h", 0.9],
	"bench": ["l", 1.5],
	"fence": ["l", 2.0],
	"lantern_post": ["h", 2.6],
	"wheelbarrow": ["l", 1.4],
	"crate": ["h", 0.6],
	"cart": ["l", 2.2],
	"haybale": ["h", 0.9],
	"sack": ["h", 0.55],
	"firewood": ["l", 1.4],
}

static var _cache: Dictionary = {}


## {mesh: Mesh, xform: Transform3D (apply before placement), size: Vector3}
static func get_model(name: String) -> Dictionary:
	if _cache.has(name):
		return _cache[name]
	var out := {}
	var dir := "res://assets/models/%s" % name
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if not (f.ends_with(".glb") or f.ends_with(".gltf")):
				continue
			var scene := load(dir.path_join(f)) as PackedScene
			if scene == null:
				continue
			var inst := scene.instantiate()
			var found := _first_mesh(inst, Transform3D.IDENTITY)
			inst.free()
			if found.is_empty():
				continue
			var mesh: Mesh = found["mesh"]
			var node_xf: Transform3D = found["xform"]
			var aabb: AABB = node_xf * mesh.get_aabb()
			var rot := Basis.IDENTITY
			var sx := aabb.size.x
			var sz := aabb.size.z
			if sz > sx:
				rot = Basis(Vector3.UP, PI * 0.5)
				var t := sx
				sx = sz
				sz = t
			var spec: Array = SIZES.get(name, ["h", 1.0])
			var have: float = aabb.size.y if spec[0] == "h" else sx
			var s: float = float(spec[1]) / maxf(have, 0.001)
			var center := aabb.get_center()
			var base := Vector3(center.x, aabb.position.y, center.z)
			var xf := Transform3D(rot.scaled(Vector3(s, s, s)), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -base) * node_xf
			out = {"mesh": mesh, "xform": xf, "size": Vector3(sx, aabb.size.y, sz) * s}
			break
	_cache[name] = out
	return out


static func has(name: String) -> bool:
	return not get_model(name).is_empty()


static func _first_mesh(n: Node, parent: Transform3D) -> Dictionary:
	var xf := parent
	if n is Node3D:
		xf = parent * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return {"mesh": (n as MeshInstance3D).mesh, "xform": xf}
	for c in n.get_children():
		var r := _first_mesh(c, xf)
		if not r.is_empty():
			return r
	return {}


## A MeshInstance3D of the model at a local transform (null when missing).
static func instance(name: String, at: Transform3D) -> MeshInstance3D:
	var m := get_model(name)
	if m.is_empty():
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = m["mesh"]
	mi.transform = at * (m["xform"] as Transform3D)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi
