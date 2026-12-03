extends SceneTree
## Renders generated worlds to PNG maps and prints generation timings.
##   godot --headless --path godot -s res://tools/balance_worldmap.gd -- [size=192] [seed=1] [out=user://maps]
## One pixel per tile: shaded height, water, forest, rock, trails, town sites.


func _initialize() -> void:
	var sizes: Array[int] = [192, 384, 512]
	var seeds: Array[int] = [1]
	var out := "user://maps"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("size="):
			sizes = [int(a.trim_prefix("size="))]
		elif a.begins_with("seed="):
			seeds.clear()
			for s in a.trim_prefix("seed=").split(","):
				seeds.append(int(s))
		elif a.begins_with("out="):
			out = a.trim_prefix("out=")
	DirAccess.make_dir_recursive_absolute(out)
	for size in sizes:
		for seed_value in seeds:
			var t0 := Time.get_ticks_msec()
			var w := WorldGen.generate(size, seed_value)
			var ms := Time.get_ticks_msec() - t0
			var water := 0
			var roads := 0
			for g in w.ground:
				if g == World.Ground.WATER:
					water += 1
				elif g == World.Ground.ROAD_DIRT:
					roads += 1
			var hmin := INF
			var hmax := -INF
			for h in w.height:
				hmin = minf(hmin, h)
				hmax = maxf(hmax, h)
			var scores: Array = []
			for s in w.town_sites:
				scores.append(s["score"])
			print("size %d seed %d: %d ms, sites %d %s, trees %d, rocks %d, water %d, trail %d, h %.1f..%.1f, water_level %.2f" % [
				size, seed_value, ms, w.town_sites.size(), scores, w.tree_tiles.size(), w.rock_tiles.size(), water, roads, hmin, hmax, w.water_level])
			var path := out.path_join("world_%d_%d.png" % [size, seed_value])
			render(w).save_png(path)
			print("  -> ", ProjectSettings.globalize_path(path))
	quit()


static func render(w: World) -> Image:
	var size := w.size
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var colors := {
		World.Ground.GRASS: Color(0.45, 0.62, 0.3),
		World.Ground.MEADOW: Color(0.6, 0.72, 0.35),
		World.Ground.DIRT: Color(0.55, 0.45, 0.3),
		World.Ground.ROCK: Color(0.55, 0.53, 0.5),
		World.Ground.SAND: Color(0.85, 0.8, 0.6),
		World.Ground.WATER: Color(0.2, 0.4, 0.75),
		World.Ground.FIELD: Color(0.7, 0.6, 0.3),
		World.Ground.FOREST_FLOOR: Color(0.3, 0.45, 0.22),
		World.Ground.ROAD_DIRT: Color(0.75, 0.6, 0.4),
		World.Ground.ROAD_PAVED: Color(0.7, 0.7, 0.7),
	}
	for y in size:
		for x in size:
			var i := w.index(x, y)
			var c: Color = colors.get(w.ground[i], Color.MAGENTA)
			var shade := clampf(1.0 + (w.height_at(x - 1, y - 1) - w.height[i]) * 0.35, 0.6, 1.4)
			var alt := w.height[i] / 40.0
			c = c.lerp(Color(0.95, 0.95, 0.95), maxf(0.0, alt - 0.8) * 2.0)
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade, c.b * shade))
	var tree_colors := [Color(0.15, 0.35, 0.12), Color(0.45, 0.55, 0.25), Color(0.08, 0.25, 0.15), Color(0.7, 0.3, 0.25)]
	for k in w.tree_tiles.size():
		var t := w.tree_tiles[k]
		img.set_pixel(int(t.x), int(t.y), tree_colors[w.tree_kinds[k]])
	for t in w.rock_tiles:
		img.set_pixel(int(t.x), int(t.y), Color(0.35, 0.33, 0.32))
	for s in w.town_sites:
		var c: Vector2i = s["tile"]
		var rad: int = s["radius"]
		for a in 64:
			var ang := TAU * a / 64.0
			var p := c + Vector2i(roundi(cos(ang) * rad), roundi(sin(ang) * rad))
			if w.in_bounds(p.x, p.y):
				img.set_pixel(p.x, p.y, Color(1, 0.9, 0.2))
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if w.in_bounds(c.x + dx, c.y + dy):
					img.set_pixel(c.x + dx, c.y + dy, Color(1, 0.1, 0.1))
	for sid in World.sorted_ids(w.structures):
		var st: Structure = w.structures[sid]
		for dy in st.footprint.y:
			for dx in st.footprint.x:
				if w.in_bounds(st.tile.x + dx, st.tile.y + dy):
					img.set_pixel(st.tile.x + dx, st.tile.y + dy, Color(0.9, 0.3, 0.9) if st.state == Structure.State.DONE else Color(1, 1, 1))
	return img
