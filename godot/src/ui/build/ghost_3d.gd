class_name UiGhost3D
extends Node3D
## The UI's small 3D helper: mouse picking on the terrain, the placement
## ghost (green/amber/red footprint and a translucent volume), the overlay
## texture projected on the terrain, the selection ring and tinted markers
## for other players' blueprints.
##
## Uses VIEW only through duck typing: the current Camera3D, and when the
## camera rig exposes `terrain.height_at(x, z)` (ValleyTerrain) its exact
## surface; otherwise heights come from World.height (bilinear between tile
## centres, like VIEW's grid). Draws above the terrain with a small lift.

const LIFT := 0.12
const OVERLAY_LIFT := 0.22

var ui: GameUi
var last_pick_frac := Vector2(0.5, 0.5)

var _ghost: MeshInstance3D
var _volume: MeshInstance3D
var _overlay: MeshInstance3D
var _select: MeshInstance3D
var _markers: MeshInstance3D
var _hover: MeshInstance3D
var _overlay_mat: StandardMaterial3D
var _sel_kind := ""
var _sel_id := 0
var _markers_rev := -1
var _time := 0.0


func _ready() -> void:
	name = "UiGhost3D"
	_ghost = _mesh_node("Ghost", _vertex_material(true))
	_volume = _mesh_node("Volume", _vertex_material(false, 0.0))
	_select = _mesh_node("Selection", _vertex_material(true))
	_markers = _mesh_node("Markers", _vertex_material(false))
	_hover = _mesh_node("Hover", _vertex_material(true))
	_overlay_mat = StandardMaterial3D.new()
	_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_overlay_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_overlay_mat.render_priority = 1
	_overlay = _mesh_node("Overlay", _overlay_mat)


func _mesh_node(n: String, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = n
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	add_child(m)
	return m


func _vertex_material(on_top: bool, priority: int = 2) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = on_top
	m.render_priority = priority
	return m


func reset() -> void:
	clear_ghost()
	clear_overlay()
	clear_hover()
	_sel_kind = ""
	_sel_id = 0
	_markers_rev = -1
	if _select != null:
		_select.visible = false
	if _markers != null:
		_markers.visible = false


func _world() -> World:
	return ui.world() if ui != null else null


# --- heights and picking ---------------------------------------------------------------

func _terrain() -> Object:
	if ui == null:
		return null
	var rig := ui.camera_rig()
	if rig != null and "terrain" in rig:
		var t: Variant = rig.get("terrain")
		if t is Object and (t as Object).has_method("height_at"):
			return t
	return null


## Surface height at a world position (metres).
func height_at(x: float, z: float) -> float:
	var terr := _terrain()
	if terr != null:
		return float(terr.call("height_at", x, z))
	var w := _world()
	if w == null:
		return 0.0
	var gx := clampf((x - 1.0) / World.TILE_SIZE, 0.0, float(w.size - 1))
	var gz := clampf((z - 1.0) / World.TILE_SIZE, 0.0, float(w.size - 1))
	var i := mini(int(gx), w.size - 2)
	var j := mini(int(gz), w.size - 2)
	var tx := gx - float(i)
	var tz := gz - float(j)
	var h00 := w.height[j * w.size + i]
	var h10 := w.height[j * w.size + i + 1]
	var h01 := w.height[(j + 1) * w.size + i]
	var h11 := w.height[(j + 1) * w.size + i + 1]
	var h := lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)
	# Water surface where VIEW draws water.
	var ti := w.index(clampi(int(x / World.TILE_SIZE), 0, w.size - 1), clampi(int(z / World.TILE_SIZE), 0, w.size - 1))
	if w.ground[ti] == World.Ground.WATER and w.water_surface.size() == w.size * w.size:
		h = maxf(h, w.water_surface[ti])
	return h


## World point under a screen position (Vector3.INF when nothing is hit).
func pick_point(screen: Vector2) -> Vector3:
	var w := _world()
	if w == null or not is_inside_tree():
		return Vector3.INF
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.INF
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var extent := float(w.size) * World.TILE_SIZE
	var step := 1.0
	var prev := o
	var t := 0.0
	var max_t := 3000.0
	while t < max_t:
		var p := o + d * t
		var inside := p.x >= 0.0 and p.z >= 0.0 and p.x < extent and p.z < extent
		if inside and p.y <= height_at(p.x, p.z):
			# Refine between prev and p.
			var a := prev
			var b := p
			for k in 10:
				var m := (a + b) * 0.5
				if m.y <= height_at(m.x, m.z):
					b = m
				else:
					a = m
			return b
		if p.y < -50.0 and d.y < 0.0:
			break
		prev = p
		step = clampf(t * 0.01, 0.5, 4.0)
		t += step
	return Vector3.INF


## Tile under a screen position (Vector2i(-1, -1) when none).
func pick_tile(screen: Vector2) -> Vector2i:
	var p := pick_point(screen)
	if p == Vector3.INF:
		return Vector2i(-1, -1)
	var fx := p.x / World.TILE_SIZE
	var fz := p.z / World.TILE_SIZE
	var tile := Vector2i(int(floor(fx)), int(floor(fz)))
	last_pick_frac = Vector2(fx - floor(fx), fz - floor(fz)) - Vector2(0.5, 0.5)
	var w := _world()
	if w == null or not w.in_bounds(tile.x, tile.y):
		return Vector2i(-1, -1)
	return tile


## Screen position of a tile centre (for labels following the ghost).
func tile_to_screen(tile: Vector2, lift: float = 0.0) -> Vector2:
	if not is_inside_tree():
		return Vector2(-1000, -1000)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(-1000, -1000)
	var x := (tile.x + 0.5) * World.TILE_SIZE
	var z := (tile.y + 0.5) * World.TILE_SIZE
	var p := Vector3(x, height_at(x, z) + lift, z)
	if cam.is_position_behind(p):
		return Vector2(-1000, -1000)
	return cam.unproject_position(p)


# --- mesh helpers ------------------------------------------------------------------------

func _corner(x: float, z: float, lift: float) -> Vector3:
	return Vector3(x, height_at(x, z) + lift, z)


## Adds a terrain-hugging quad for the tile rectangle [x0, x1) x [y0, y1) in
## tile units, subdivided per tile so it follows the ground.
func _add_area(st: SurfaceTool, r: Rect2, col: Color, lift: float, inset: float = 0.0) -> void:
	var x0 := r.position.x + inset
	var y0 := r.position.y + inset
	var x1 := r.end.x - inset
	var y1 := r.end.y - inset
	var nx := maxi(1, int(ceil(x1 - x0)))
	var ny := maxi(1, int(ceil(y1 - y0)))
	for j in ny:
		for i in nx:
			var ax := lerpf(x0, x1, float(i) / nx) * World.TILE_SIZE
			var bx := lerpf(x0, x1, float(i + 1) / nx) * World.TILE_SIZE
			var az := lerpf(y0, y1, float(j) / ny) * World.TILE_SIZE
			var bz := lerpf(y0, y1, float(j + 1) / ny) * World.TILE_SIZE
			var p00 := _corner(ax, az, lift)
			var p10 := _corner(bx, az, lift)
			var p01 := _corner(ax, bz, lift)
			var p11 := _corner(bx, bz, lift)
			for v in [p00, p10, p11, p00, p11, p01]:
				st.set_color(col)
				st.add_vertex(v)


## Outline strips around a tile rectangle.
func _add_outline(st: SurfaceTool, r: Rect2, col: Color, lift: float, width: float = 0.14) -> void:
	var w := width
	_add_area(st, Rect2(r.position.x, r.position.y, r.size.x, w), col, lift + 0.01)
	_add_area(st, Rect2(r.position.x, r.end.y - w, r.size.x, w), col, lift + 0.01)
	_add_area(st, Rect2(r.position.x, r.position.y + w, w, r.size.y - 2.0 * w), col, lift + 0.01)
	_add_area(st, Rect2(r.end.x - w, r.position.y + w, w, r.size.y - 2.0 * w), col, lift + 0.01)


# --- placement ghost -------------------------------------------------------------------

## cells: [{ "rect": Rect2i (tiles), "color": Color }]; `volume` > 0 adds a
## translucent box of that height over the first cell (building preview).
## `reach` > 0 adds a ring of that many tiles around the first cell (a
## service's coverage while it is placed).
func show_ghost(cells: Array, volume: float = 0.0, door: Vector2i = Vector2i(-1, -1), reach: float = 0.0) -> void:
	if _ghost == null or cells.is_empty():
		clear_ghost()
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c: Dictionary in cells:
		var r: Rect2i = c["rect"]
		var col: Color = c["color"]
		var rf := Rect2(r)
		_add_area(st, rf, Color(col, 0.55), LIFT, 0.04)
		_add_outline(st, rf, Color(col.darkened(0.15), 1.0), LIFT, 0.16)
	if door.x >= 0:
		var dc: Color = (cells[0] as Dictionary)["color"]
		_add_area(st, Rect2(Vector2(door) + Vector2(0.3, 0.3), Vector2(0.4, 0.4)), Color(dc.lightened(0.5), 0.9), LIFT + 0.02)
	if reach > 0.0:
		var r0: Rect2 = Rect2((cells[0] as Dictionary)["rect"])
		var rc: Color = (cells[0] as Dictionary)["color"]
		var cw := r0.get_center() * World.TILE_SIZE
		var rr := reach * World.TILE_SIZE
		_add_ring(st, cw, rr - 0.35, rr, Color(rc.lightened(0.3), 0.9), maxi(48, int(rr * 1.5)))
	_ghost.mesh = st.commit()
	_ghost.visible = true
	if volume > 0.0:
		var c0: Dictionary = cells[0]
		var r0: Rect2i = c0["rect"]
		_volume.mesh = _box_mesh(Rect2(r0), volume, Color(c0["color"], 0.32))
		_volume.visible = true
	else:
		_volume.visible = false


func _box_mesh(r: Rect2, h: float, col: Color) -> ArrayMesh:
	var x0 := r.position.x * World.TILE_SIZE + 0.15
	var z0 := r.position.y * World.TILE_SIZE + 0.15
	var x1 := r.end.x * World.TILE_SIZE - 0.15
	var z1 := r.end.y * World.TILE_SIZE - 0.15
	var base := INF
	for p: Vector2 in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x0, z1), Vector2(x1, z1), Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)]:
		base = minf(base, height_at(p.x, p.y))
	var top := base + h
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := [Vector3(x0, base, z0), Vector3(x1, base, z0), Vector3(x1, base, z1), Vector3(x0, base, z1)]
	var u := [Vector3(x0, top, z0), Vector3(x1, top, z0), Vector3(x1, top, z1), Vector3(x0, top, z1)]
	var faces := [[c[0], c[1], u[1], u[0]], [c[1], c[2], u[2], u[1]], [c[2], c[3], u[3], u[2]], [c[3], c[0], u[0], u[3]]]
	for f: Array in faces:
		var fade := Color(col, col.a * 0.5)
		for v in [[f[0], col], [f[1], col], [f[2], fade], [f[0], col], [f[2], fade], [f[3], fade]]:
			st.set_color(v[1])
			st.add_vertex(v[0])
	# Roof ridge (a simple gable hint).
	var ridge_h := top + minf(3.0, (x1 - x0) * 0.35)
	var mid_z := (z0 + z1) * 0.5
	var r0 := Vector3(x0, ridge_h, mid_z)
	var r1 := Vector3(x1, ridge_h, mid_z)
	var roof := Color(col.lightened(0.2), col.a * 1.3)
	for v in [u[0], u[1], r1, u[0], r1, r0, u[3], r0, r1, u[3], r1, u[2], u[0], r0, u[3], u[1], u[2], r1]:
		st.set_color(roof)
		st.add_vertex(v)
	return st.commit()


## Area selection (demolish/upgrade drag): the outline of `rect` and every
## footprint in `footprints` filled in `col`. Only the footprints are filled,
## so a wide rectangle stays cheap (the outline is a few strips).
func show_area(rect: Rect2i, footprints: Array[Rect2i], col: Color) -> void:
	if _ghost == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in footprints:
		var rf := Rect2(r)
		_add_area(st, rf, Color(col, 0.5), LIFT, 0.04)
		_add_outline(st, rf, Color(col.darkened(0.1), 0.95), LIFT, 0.12)
	_add_outline(st, Rect2(rect).grow(0.05), Color(col.lightened(0.2), 0.95), LIFT + 0.02, 0.2)
	_ghost.mesh = st.commit()
	_ghost.visible = true
	if _volume != null:
		_volume.visible = false


func clear_ghost() -> void:
	if _ghost != null:
		_ghost.visible = false
	if _volume != null:
		_volume.visible = false


## Red/gold highlight over a structure (demolish/upgrade/power targeting).
func show_hover(sid: int, col: Color) -> void:
	var w := _world()
	var s: Structure = w.structures.get(sid) if w != null else null
	if s == null or _hover == null:
		clear_hover()
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := Rect2(Rect2i(s.tile, s.footprint))
	_add_area(st, r, Color(col, 0.3), LIFT)
	_add_outline(st, r.grow(0.1), Color(col, 0.95), LIFT, 0.16)
	_hover.mesh = st.commit()
	_hover.visible = true


func clear_hover() -> void:
	if _hover != null:
		_hover.visible = false


# --- selection ---------------------------------------------------------------------------

func set_selection(kind: String, id: int) -> void:
	_sel_kind = kind
	_sel_id = id
	_update_selection()


func _process(delta: float) -> void:
	_time += delta
	if _sel_kind == "person":
		_update_selection()


func _update_selection() -> void:
	if _select == null:
		return
	var w := _world()
	if w == null or _sel_kind == "" or _sel_id == 0:
		_select.visible = false
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gold := Color(GameUiStyle.GOLD_BRIGHT, 0.95)
	if _sel_kind == "structure":
		var s: Structure = w.structures.get(_sel_id)
		if s == null:
			_select.visible = false
			return
		_add_outline(st, Rect2(Rect2i(s.tile, s.footprint)).grow(0.18), gold, LIFT, 0.16)
	elif _sel_kind == "person":
		var p: Person = w.people.get(_sel_id)
		if p == null or not p.alive:
			_select.visible = false
			return
		var f := 1.0
		if ui != null and ui.game != null and ui.game.has_method("tick_fraction"):
			f = float(ui.game.call("tick_fraction"))
		var pos := p.prev_pos.lerp(p.pos, f)
		var c := Vector2((pos.x + 0.5) * World.TILE_SIZE, (pos.y + 0.5) * World.TILE_SIZE)
		var pulse := 0.9 + 0.12 * sin(_time * 4.0)
		_add_ring(st, c, 0.75 * pulse, 0.95 * pulse, gold)
	else:
		_select.visible = false
		return
	_select.mesh = st.commit()
	_select.visible = true


func _add_ring(st: SurfaceTool, c: Vector2, r0: float, r1: float, col: Color, n: int = 28) -> void:
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var p0 := _corner(c.x + cos(a0) * r0, c.y + sin(a0) * r0, LIFT)
		var p1 := _corner(c.x + cos(a0) * r1, c.y + sin(a0) * r1, LIFT)
		var p2 := _corner(c.x + cos(a1) * r1, c.y + sin(a1) * r1, LIFT)
		var p3 := _corner(c.x + cos(a1) * r0, c.y + sin(a1) * r0, LIFT)
		for v in [p0, p1, p2, p0, p2, p3]:
			st.set_color(col)
			st.add_vertex(v)


# --- other players' blueprints (multiplayer) ----------------------------------------------

## Tints blueprints placed by other players with their colour.
func refresh_markers() -> void:
	var w := _world()
	if w == null or _markers == null or ui == null:
		return
	if w.structures_revision == _markers_rev:
		return
	_markers_rev = w.structures_revision
	var me := ui.player_id()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE or s.state == Structure.State.RUIN:
			continue
		if s.owner_player == 0 or s.owner_player == me:
			continue
		var col := ui.player_color(s.owner_player)
		var r := Rect2(Rect2i(s.tile, s.footprint))
		_add_area(st, r, Color(col, 0.22), LIFT * 0.5, 0.05)
		_add_outline(st, r, Color(col, 0.9), LIFT * 0.5, 0.12)
		any = true
	_markers.mesh = st.commit() if any else null
	_markers.visible = any


# --- overlay projection -----------------------------------------------------------------

## Projects an RGBA image (one pixel per `stride` tiles) over the tile
## rectangle `rect`, following the terrain.
func show_overlay(rect: Rect2i, img: Image, stride: int = 1) -> void:
	if _overlay == null or img == null:
		return
	var tex := ImageTexture.create_from_image(img)
	_overlay_mat.albedo_texture = tex
	_overlay_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := maxi(1, stride)
	var nx := int(ceil(float(rect.size.x) / step))
	var ny := int(ceil(float(rect.size.y) / step))
	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	for j in ny + 1:
		for i in nx + 1:
			var tx := float(rect.position.x + mini(i * step, rect.size.x))
			var tz := float(rect.position.y + mini(j * step, rect.size.y))
			verts.append(_corner(tx * World.TILE_SIZE, tz * World.TILE_SIZE, OVERLAY_LIFT))
			uvs.append(Vector2(float(i) / nx, float(j) / ny))
	for j in ny:
		for i in nx:
			var a := j * (nx + 1) + i
			var b := a + 1
			var c := a + nx + 1
			var d := c + 1
			for k in [a, b, d, a, d, c]:
				st.set_uv(uvs[k])
				st.add_vertex(verts[k])
	_overlay.mesh = st.commit()
	_overlay.visible = true


func clear_overlay() -> void:
	if _overlay != null:
		_overlay.visible = false
