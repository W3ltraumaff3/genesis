extends TestCase
## Coverage and beauty grids (economy.md §2): radii, strength, caching,
## per-home lookups, overlays.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]


func test_well_radius_and_strength() -> void:
	var well := SimSetup.place_done(w, town, "well", town.center, 12)
	assert_true(well != null, "well placed")
	var t := well.tile
	assert_eq(SimCoverage.at(w, town.id, "water", t), 255, "full strength at the well")
	var near := t + Vector2i(9, 0)
	var far := t + Vector2i(11, 0)
	assert_eq(SimCoverage.at(w, town.id, "water", near), int(255.0 * (1.0 - 9.0 / 10.0)), "falls off linearly")
	assert_eq(SimCoverage.at(w, town.id, "water", far), 0, "nothing beyond the radius")
	assert_true(SimCoverage.covered(w, town.id, "water", t + Vector2i(6, 6)), "diagonal 8.5 tiles is covered")
	assert_false(SimCoverage.covered(w, town.id, "water", t + Vector2i(8, 8)), "diagonal 11.3 tiles is not")
	assert_true(SimHooks.has_coverage(w, town.id, t, "water"), "hook uses the grid")
	# The wagon's shrine covers faith around it.
	var shrine: Structure = null
	for sid in w.structures:
		if (w.structures[sid] as Structure).type == "shrine":
			shrine = w.structures[sid]
	assert_true(SimCoverage.covered(w, town.id, "faith", shrine.entrance), "shrine serves its door")
	assert_eq(SimCoverage.at(w, town.id, "market", t), 0, "no market yet")
	var g := SimCoverage.grid(w, town.id, "water")
	var sz: Vector2i = g["size"]
	assert_eq((g["data"] as PackedByteArray).size(), sz.x * sz.y, "grid bytes match its size")
	var img := SimCoverage.overlay(w, town.id, "water")
	assert_eq(img.get_size(), sz, "overlay image has the grid size")


func test_only_finished_buildings_count_and_cache() -> void:
	var spot := SimSetup.find_spot(w, town, "well", town.center, 12)
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "well", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	var well: Structure = w.structures[int(res["id"])]
	assert_eq(SimCoverage.at(w, town.id, "water", well.tile), 0, "a blueprint gives no coverage")
	var d1 := SimCoverage.data(w, town.id)
	w.structures_revision += 1
	var d2 := SimCoverage.data(w, town.id)
	assert_true(is_same(d1, d2), "no rebuild while the finished set is unchanged")
	well.delivered = SimConstruction.cost_of(well).duplicate()
	SimConstruction.add_work(w, well, 100.0)
	assert_eq(well.state, Structure.State.DONE, "finished")
	var d3 := SimCoverage.data(w, town.id)
	assert_false(is_same(d1, d3), "rebuilt once it finished")
	assert_eq(SimCoverage.at(w, town.id, "water", well.tile), 255, "now covered")


func test_beauty_from_decoration_and_noise() -> void:
	var spot := SimSetup.find_spot(w, town, "garden", town.center + Vector2i(6, 0), 10)
	var tile: Vector2i = spot["tile"]
	var before := SimCoverage.at(w, town.id, "beauty", tile)
	SimConstruction.create_done(w, town, "garden", tile, 0, 1)
	var after := SimCoverage.at(w, town.id, "beauty", tile)
	assert_true(after >= before + 10, "a garden makes it prettier (%d -> %d)" % [before, after])
	var q := SimSetup.find_spot(w, town, "stockpile", town.center + Vector2i(-6, 0), 10)
	var qt: Vector2i = q["tile"]
	var b0 := SimCoverage.at(w, town.id, "beauty", qt)
	SimConstruction.create_done(w, town, "stockpile", qt, 0, 1)
	assert_true(SimCoverage.at(w, town.id, "beauty", qt) < b0, "industry is noisy")
	for k in ["water", "faith", "beauty"]:
		var v := SimCoverage.at(w, town.id, k, Vector2i(0, 0))
		assert_eq(v, 0, "outside the window is 0 (%s)" % k)


func test_home_lookup_and_share() -> void:
	var well := SimSetup.place_done(w, town, "well", town.center, 12)
	var near := SimSetup.place_done(w, town, "cottage", well.tile, 6)
	assert_true(near != null, "cottage near the well")
	var h := SimCoverage.home(w, near.id)
	assert_true(bool(h["water"]), "home by the well has water")
	assert_true(h.has("beauty") and int(h["beauty"]) > 0, "home has a beauty value")
	assert_true(h.has("faith") and h.has("market"), "every kind is reported")
	var share := SimCoverage.homes_share(w, town.id, "water")
	assert_eq(share, Vector2i(1, 1), "one of one homes has water")
	var mods := SimHooks.happiness_modifiers(w, w.people[w.person_ids()[0]])
	assert_true(mods is Array, "modifiers are a list")
	var terms := SimHooks.attractiveness_terms(w, town)
	var labels: Array = []
	for t in terms:
		labels.append(str(t["label"]))
	assert_has(labels, "Water for the homes", "attractiveness counts water")
