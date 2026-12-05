extends TestCase
## VIEW: landmark GLB models stand plumb (graphics.md §8). Generated models
## can lean a few degrees; the loader levels a clean base so the building
## meets the ground all round (the cathedral leaned back 5° and its nave
## hung in the air).

const AREAS := ["view"]


func after_each() -> void:
	LandmarkModels.clear_cache()


func test_plane_fit_finds_a_tilt_and_ignores_overhangs() -> void:
	var pts: Array = []
	for x in 6:
		for z in 6:
			pts.append(Vector3(x, 0.5 + 0.1 * z, z))
	pts.append(Vector3(2, 9.0, 2))   # an overhang above the base
	var pl := LandmarkModels._fit_plane(pts)
	assert_near(float(pl["c"]), 0.1, 0.001, "slope along z")
	assert_near(float(pl["b"]), 0.0, 0.001, "none along x")
	assert_true(float(pl["rms"]) < 0.01, "the overhang is dropped")


func test_cathedral_stands_level_on_the_ground() -> void:
	if not LandmarkModels.has_model("cathedral"):
		return
	var m := LandmarkModels.get_model("cathedral", Vector2i(6, 8))
	var mesh: ArrayMesh = m["mesh"]
	var box := mesh.get_aabb()
	assert_near(box.position.y, 0.0, 0.001, "base at the ground")
	# The lowest point of each end of the nave touches the ground (it hung
	# up to ~1.9 m in the air at the back before levelling).
	var ends := [INF, INF]
	for si in mesh.get_surface_count():
		for q in (mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			var f := (q.z - box.position.z) / box.size.z
			if f < 0.2:
				ends[0] = minf(ends[0], q.y)
			elif f > 0.8:
				ends[1] = minf(ends[1], q.y)
	assert_true(float(ends[0]) < 0.3, "back on the ground: %.2f" % float(ends[0]))
	assert_true(float(ends[1]) < 0.3, "front on the ground: %.2f" % float(ends[1]))


func test_ragged_bases_are_left_alone() -> void:
	for id in ["bell_tower", "stone_circle", "crystal_palace"]:
		if not LandmarkModels.has_model(id):
			continue
		var src := LandmarkModels._load_merged(LandmarkModels.path_for(id))
		assert_eq(float(LandmarkModels._level(id, src)["deg"]), 0.0, "%s keeps its shape" % id)
