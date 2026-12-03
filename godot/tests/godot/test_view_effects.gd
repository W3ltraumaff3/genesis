extends TestCase
## VIEW wave 3: divine effects and their state watcher, weather, window
## occupancy, water surfaces, alerts and the valley API (headless).

const AREAS := ["view"]

var _tree: SceneTree


func _valley() -> Node3D:
	_tree = Engine.get_main_loop() as SceneTree
	var v: Node3D = (load("res://src/view/valley.tscn") as PackedScene).instantiate()
	v.set("force_demo", true)
	_tree.root.add_child(v)
	return v


func _done(v: Node) -> void:
	v.free()


func test_every_effect_plays() -> void:
	var v := _valley()
	var fx: ValleyEffects = v.get("effects")
	for k in ValleyEffects.KINDS:
		v.call("play_power_effect", k, Vector2i(90, 100))
	v.call("play_power_effect", "power_bless_field", Vector2(92, 101))
	assert_eq(fx.played.size(), ValleyEffects.KINDS.size() + 1, "every kind played")
	assert_has(fx.played, "bless", "power_ prefix mapped")
	assert_true(fx.get_child_count() >= ValleyEffects.KINDS.size(), "effect nodes spawned")
	_done(v)


func test_watcher_follows_synced_state() -> void:
	var v := _valley()
	var fx: ValleyEffects = v.get("effects")
	var w: World = v.get("world")
	fx.played.clear()
	var field: Structure = null
	var house: Structure = null
	for id in w.structures:
		var st: Structure = w.structures[id]
		if st.type == "farm_field" and field == null:
			field = st
		if st.type == "cottage" and st.stage >= 3 and house == null:
			house = st
	field.blessed_until = w.tick + 2000
	house.tile += Vector2i(0, 1)
	var p: Person = w.people[w.people.keys()[0]]
	SimEvents.add(w, "miracle", 1, "%s %s was healed" % [p.first_name, p.family_name], [p.id])
	SimEvents.add(w, "smite", 1, "The god struck someone", [p.id])
	fx.scan()
	assert_has(fx.played, "bless", "blessing seen")
	assert_has(fx.played, "move", "moved building seen")
	assert_has(fx.played, "heal", "heal event seen")
	assert_has(fx.played, "smite", "smite event seen")
	# A rain miracle shows up as a fertility rise around a spot.
	var old := w.fertility.duplicate()
	for y in range(95, 105):
		for x in range(80, 90):
			w.fertility[w.index(x, y)] = mini(255, w.fertility[w.index(x, y)] + 40)
	fx.on_fertility_changed(old, w.fertility)
	assert_has(fx.played, "rain", "rain miracle seen")
	_done(v)


func test_weather_from_world_and_forced() -> void:
	var wx := ValleyWeather.new()
	var w := World.new()
	wx.world = w
	assert_near(wx.target().y, 0.0, 0.001, "no weather field: dry")
	w.set_meta("unused", 1)
	wx.set_weather("rain")
	assert_true(wx.target().y > 0.5, "forced rain")
	wx.settle()
	assert_true(wx.rain > 0.5 and wx.wetness > 0.5, "settles")
	wx.set_weather("")
	assert_true(wx.target().x < 0.1, "back to the world (clear)")
	wx.free()


func test_valley_weather_api_and_alerts() -> void:
	var v := _valley()
	v.call("set_weather", "storm", 1.0, true)
	var atm: ValleyAtmosphere = v.get("atmosphere")
	assert_true(atm.weather_cloud > 0.9, "storm clouds reach the sky")
	v.call("set_weather", "clear", 1.0, true)
	assert_true(atm.weather_cloud < 0.05, "clears")
	var pv: ValleyPeople = v.get("people")
	var w: World = v.get("world")
	var p: Person = w.people[w.people.keys()[0]]
	p.needs["hunger"] = 5.0
	assert_eq(pv.alert_for(p), "food", "hungry villager shows the food icon")
	p.needs["health"] = 10.0
	assert_eq(pv.alert_for(p), "healer", "sickness first")
	v.set("show_alerts", false)
	assert_false(pv.show_alerts, "alerts toggle")
	_done(v)


func test_windows_follow_occupancy() -> void:
	var v := _valley()
	var b: ValleyBuildings = v.get("buildings")
	var w: World = v.get("world")
	var home_id := 0
	for hid in w.households:
		var hh: Household = w.households[hid]
		if hh.home_id != 0 and not hh.member_ids.is_empty():
			home_id = hh.home_id
			break
	b.update_occupancy(21.0)
	assert_eq(float(b.lit_state.get(home_id, 0.0)), 1.0, "occupied home lit in the evening")
	var empty_home := 0
	for id in w.structures:
		var st: Structure = w.structures[id]
		if ViewCatalog.category_of(st.type) == "homes" and st.stage >= 3:
			var used := false
			for hid in w.households:
				if (w.households[hid] as Household).home_id == id:
					used = true
			if not used:
				empty_home = id
	if empty_home != 0:
		assert_eq(float(b.lit_state.get(empty_home, 1.0)), 0.0, "empty home stays dark")
	for pid in w.people:
		(w.people[pid] as Person).anim = "sleep"
	b.update_occupancy(23.5)
	assert_eq(float(b.lit_state.get(home_id, 1.0)), 0.0, "everyone asleep late at night: dark")
	_done(v)


func test_water_follows_water_surface() -> void:
	var w := World.new()
	w.size = 16
	w.water_level = 5.0
	w.height.resize(256)
	w.height.fill(20.0)
	w.ground.resize(256)
	w.fertility.resize(256)
	w.water_surface.resize(256)
	# A descending river along x = 8: surface from 18 m down to 12 m.
	for y in 16:
		var i := w.index(8, y)
		w.ground[i] = World.Ground.WATER
		w.height[i] = 17.0 - float(y) * 0.4
		w.water_surface[i] = 18.0 - float(y) * 0.4
	var surf := ValleyWater.surfaces(w)
	assert_near(surf[w.index(8, 0)], 18.0, 0.001, "surface from water_surface")
	assert_near(surf[w.index(2, 2)], 0.0, 0.001, "dry land")
	var t := ValleyTerrain.new()
	t.build(w)
	var water := ValleyWater.new()
	water.build(w, t)
	assert_true(water.mesh_instance != null, "river mesh built above the global water level")
	var aabb := water.mesh_instance.mesh.get_aabb()
	assert_true(aabb.position.y > 10.0, "surface sits at the river height, not at water_level")
	water.free()
	t.free()


func test_land_below_the_river_mouth_stays_dry() -> void:
	# water_level is the lowest surface (the river mouth); a hollow lower than
	# that elsewhere is land in SIM (walkable, grass) and must not render as a
	# sheet of shallow water (it showed as white shore foam).
	var w := World.new()
	w.size = 16
	w.water_level = 2.0
	w.height.resize(256)
	w.height.fill(3.0)
	w.ground.resize(256)
	w.fertility.resize(256)
	w.water_surface.resize(256)
	for y in 16:
		var i := w.index(8, y)
		w.ground[i] = World.Ground.WATER
		w.height[i] = 1.2
		w.water_surface[i] = 2.0
	for y in range(2, 6):
		for x in range(2, 6):
			w.height[w.index(x, y)] = 0.5   # a dry hollow below the mouth
	var surf := ValleyWater.surfaces(w)
	assert_near(surf[w.index(3, 3)], 0.0, 0.001, "dry hollow below water_level stays land")
	assert_near(surf[w.index(8, 3)], 2.0, 0.001, "the river keeps its surface")
	# Worlds without a ground layer still flood below water_level.
	var bare := World.new()
	bare.size = 4
	bare.water_level = 2.0
	bare.height.resize(16)
	bare.height.fill(1.0)
	assert_near(ValleyWater.surfaces(bare)[5], 2.0, 0.001, "no ground layer: water_level floods")


func test_pick_and_selection() -> void:
	var v := _valley()
	var rig: CameraRig = v.get("camera_rig")
	rig.snap()
	var r: Dictionary = v.call("pick", Vector2(10, 10))
	assert_true(r.has("kind") and r.has("tile"), "pick returns a dictionary")
	var w: World = v.get("world")
	var sid: int = w.structures.keys()[3]
	v.call("set_selection", "structure", sid)
	v.call("set_hover", "person", w.people.keys()[0])
	v.call("set_selection", "", 0)
	v.call("set_overlay_texture", null, 0.0)
	_done(v)


func test_yard_props_scatter() -> void:
	var v := _valley()
	var props: ValleyProps = v.get("props")
	assert_true(props.count() > 10, "props around buildings (%d)" % props.count())
	for name in BuildingKit.PROPS:
		assert_true(BuildingKit.prop_mesh(name).get_surface_count() > 0, "prop %s" % name)
	_done(v)


func test_rendered_height_is_bilinear_world_height() -> void:
	var d := DemoWorld.create(5)
	var w := d.world
	var t := ValleyTerrain.new()
	t.build(w)
	for q: Vector2 in [Vector2(40.3, 77.8), Vector2(101.5, 99.25), Vector2(150.9, 20.1)]:
		var x0 := int(q.x)
		var y0 := int(q.y)
		var fx := q.x - float(x0)
		var fy := q.y - float(y0)
		var h := lerpf(lerpf(w.height_at(x0, y0), w.height_at(x0 + 1, y0), fx), lerpf(w.height_at(x0, y0 + 1), w.height_at(x0 + 1, y0 + 1), fx), fy)
		assert_near(t.height_at(q.x * 2.0 + 1.0, q.y * 2.0 + 1.0), h, 0.02, "bilinear at %s" % q)
	t.free()


func test_camera_focus_and_follow() -> void:
	var v := _valley()
	var rig: CameraRig = v.get("camera_rig")
	assert_true(rig.is_in_group("camera_rig"), "rig in group camera_rig")
	v.call("focus_on", Vector3(100, 10, 120), 30.0)
	assert_eq(rig.target, Vector3(100, 10, 120), "focus target")
	assert_near(rig.distance, 30.0, 0.001, "focus zoom")
	var w: World = v.get("world")
	var pid: int = w.people.keys()[0]
	rig.input_enabled = false   # no edge pan from the headless mouse at (0, 0)
	v.call("follow", pid)
	rig._process(0.016)
	var pp: Vector3 = v.call("person_world_position", pid)
	assert_true(rig.target.distance_to(pp) < 0.01, "camera follows the villager")
	_done(v)
