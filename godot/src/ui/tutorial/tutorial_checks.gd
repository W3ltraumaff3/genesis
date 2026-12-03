class_name TutorialChecks
extends RefCounted
## Completion checks of guided steps (tutorial.md §1.4.1). Pure functions of
## a context dictionary that TutorialGuided builds from the world replica and
## the HUD (tests build it by hand):
##
##   {world, town, cam: {target: Vector3, yaw, distance}, selection: {kind, id},
##    category, panels: {register, register_tab, powers, world_map, help, goals,
##    inspector}, overlay, speed, speeds: [int], speed_locked, commands: [types
##    applied since the step started], save_info: {modified, tick}, menu_open,
##    camera_left_home}
##
## Counters compare against a baseline taken when the step starts, so
## chapters that continue in one world still need a fresh action.

## Baseline for a check, taken when the step starts.
static func baseline(check: Dictionary, ctx: Dictionary) -> Dictionary:
	var w: World = ctx.get("world")
	var t: Town = ctx.get("town")
	var cam: Dictionary = ctx.get("cam", {})
	match str(check.get("type", "")):
		"placed":
			return {"count": count(w, t, _types(check), false)}
		"built":
			return {"count": count(w, t, _types(check), true)}
		"roads":
			return {"count": roads(w, t)}
		"camera_moved", "camera_turned", "camera_zoomed":
			return {"cam": cam.duplicate()}
		"morning":
			return {"tick": next_morning(w.tick) if w != null else 0}
		"saved":
			return {"save": (ctx.get("save_info", {}) as Dictionary).duplicate()}
	return {}


## {done: bool, value: 0..1, text: "1 / 2" or ""}.
static func evaluate(check: Dictionary, ctx: Dictionary, base: Dictionary) -> Dictionary:
	var w: World = ctx.get("world")
	var t: Town = ctx.get("town")
	var cam: Dictionary = ctx.get("cam", {})
	var c0: Dictionary = base.get("cam", {})
	match str(check.get("type", "")):
		"camera_moved":
			if cam.is_empty() or c0.is_empty():
				return _res(false)
			var d := Vector3(cam["target"]).distance_to(Vector3(c0["target"]))
			return _frac(d, float(check.get("metres", 16.0)))
		"camera_turned":
			if cam.is_empty() or c0.is_empty():
				return _res(false)
			var dy := absf(angle_difference(float(cam["yaw"]), float(c0["yaw"])))
			return _frac(dy, float(check.get("radians", 0.6)))
		"camera_zoomed":
			if cam.is_empty() or c0.is_empty():
				return _res(false)
			return _frac(absf(float(cam["distance"]) - float(c0["distance"])), float(check.get("metres", 12.0)))
		"camera_home":
			if cam.is_empty() or t == null:
				return _res(false)
			var centre := Vector2((t.center.x + 0.5) * World.TILE_SIZE, (t.center.y + 0.5) * World.TILE_SIZE)
			var tg: Vector3 = cam["target"]
			return _res(Vector2(tg.x, tg.z).distance_to(centre) <= float(check.get("metres", 14.0)))
		"select":
			var sel: Dictionary = ctx.get("selection", {})
			if str(sel.get("kind", "")) != str(check.get("kind", "")):
				return _res(false)
			if str(check.get("kind", "")) == "structure" and w != null:
				var s: Structure = w.structures.get(int(sel.get("id", 0)))
				if s == null:
					return _res(false)
				if check.has("building") and s.type != str(check["building"]):
					return _res(false)
				var want := str(check.get("state", ""))
				if want == "site" and s.state == Structure.State.DONE or want == "done" and s.state != Structure.State.DONE:
					return _res(false)
			return _res(true)
		"placed", "built":
			var have := count(w, t, _types(check), str(check["type"]) == "built") - int(base.get("count", 0))
			var need := int(check.get("count", 1))
			var r := _frac(float(have), float(need))
			r["text"] = "%d / %d" % [clampi(have, 0, need), need]
			return r
		"roads":
			var have := roads(w, t) - int(base.get("count", 0))
			var need := int(check.get("count", 3))
			var r := _frac(float(have), float(need))
			r["text"] = "%d / %d" % [clampi(have, 0, need), need]
			return r
		"category":
			return _res(str(ctx.get("category", "")) == str(check.get("category", "")))
		"panel":
			var panels: Dictionary = ctx.get("panels", {})
			var p := str(check.get("panel", ""))
			if not bool(panels.get(p, false)):
				return _res(false)
			if check.has("tab") and int(panels.get(p + "_tab", -1)) != int(check["tab"]):
				return _res(false)
			return _res(true)
		"overlay":
			return _res(str(ctx.get("overlay", "")) != "")
		"command":
			var types: Array = check.get("types", [])
			for c in ctx.get("commands", []):
				for want in types:
					var ws := str(want)
					if str(c) == ws or (ws.ends_with("*") and str(c).begins_with(ws.trim_suffix("*"))):
						return _res(true)
			return _res(false)
		"settlers_answered":
			return _res(t != null and w != null and waiting_groups(w, t.id) == 0)
		"speed":
			var sp := int(ctx.get("speed", 1))
			match str(check.get("speed", "")):
				"paused":
					return _res(sp == 0)
				"faster":
					return _res(sp > 1)
				"fastest":
					return _res(sp > 0 and sp >= fastest(ctx.get("speeds", [])))
				_:
					return _res(sp == int(check.get("speed", 1)))
		"speed_locked":
			return _res(bool(ctx.get("speed_locked", false)))
		"morning":
			return _res(w != null and w.tick >= int(base.get("tick", 0)))
		"saved":
			var now: Dictionary = ctx.get("save_info", {})
			var was: Dictionary = base.get("save", {})
			if now.is_empty():
				return _res(false)
			if was.is_empty():
				return _res(true)
			return _res(int(now.get("modified", 0)) != int(was.get("modified", 0)) or int(now.get("tick", 0)) != int(was.get("tick", 0)))
		"menu_open":
			return _res(bool(ctx.get("menu_open", false)))
		"tier":
			return _res(t != null and t.tier >= int(check.get("tier", 1)))
	return _res(false)


static func _types(check: Dictionary) -> Array:
	if check.has("buildings"):
		return check["buildings"]
	return [str(check.get("building", ""))]


static func _res(done: bool) -> Dictionary:
	return {"done": done, "value": 1.0 if done else 0.0, "text": ""}


static func _frac(have: float, need: float) -> Dictionary:
	var v := clampf(have / maxf(need, 0.0001), 0.0, 1.0)
	return {"done": have >= need, "value": v, "text": ""}


## Structures of the given types in the town (finished only, or any state).
static func count(w: World, t: Town, types: Array, done_only: bool) -> int:
	if w == null or t == null:
		return 0
	var n := 0
	for sid in SimTowns.index(w, t.id)["all"]:
		var s: Structure = w.structures[sid]
		if types.has(s.type) and (not done_only or s.state == Structure.State.DONE):
			n += 1
	return n


## Road tiles (blueprints included) in the town.
static func roads(w: World, t: Town) -> int:
	if w == null or t == null:
		return 0
	return (SimTowns.index(w, t.id)["roads"] as Array).size()


static func waiting_groups(w: World, town_id: int) -> int:
	return TutorialWorld._waiting_groups(w, town_id)


## The first tick at the wake hour (07:00, where a skip to morning ends,
## balance.json speed.wake_hour) after `tick`.
static func next_morning(tick: int) -> int:
	var day := tick / World.TICKS_PER_DAY
	var wake := day * World.TICKS_PER_DAY + SimCatalog.bali("speed.wake_hour", 7) * World.TICKS_PER_HOUR
	return wake if wake > tick else wake + World.TICKS_PER_DAY


static func fastest(speeds: Array) -> int:
	var top := 1
	for s in speeds:
		top = maxi(top, int(s))
	return top
