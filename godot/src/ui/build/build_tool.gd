class_name BuildTool
extends Node
## The active world tool: placing a building (ghost with reason, R rotates,
## Shift keeps placing), dragging roads in straight or L-shaped segments,
## demolish (click twice), upgrade, area selection for both (drag a
## rectangle, release to arm, click to apply), and targeting for god powers.
## Commands go through GameUi.submit (Net in game, Game in tests).

const MAX_ROAD := 96
## Unlock failures a bulk upgrade counts as "locked" (SimProgress.unlock_fail, SimHomes.upgrade_fail).
const LOCK_CODES: Array[String] = ["locked", "needs_tech", "coming_later"]
const VOLUME := {"homes": 4.6, "industry": 3.6, "services": 4.2, "faith": 5.2, "food": 0.0, "roads": 0.0, "decoration": 0.9}

var ui: GameUi

var building: String = ""
var rotation: int = 0
var hover := Vector2i(-1, -1)
## {id, target: "site"|"field"|"structure"|"holy"|"person"|"tile"|"household"|"town", cost_text, name,
##  radius?, check?: Callable(target) -> {ok, reason, cost_text} for single-step powers}
var power: Dictionary = {}
var power_done: Callable = Callable()

var _drag_from := Vector2i(-1, -1)
var _dragging := false
var _last_check: Dictionary = {}
var _armed := 0                  ## structure id awaiting a second demolish click
## Area selection (demolish/upgrade): drag from `_area_from` to `_area_to`;
## released after a real drag it is armed until the next click.
var _area_from := Vector2i(-1, -1)
var _area_to := Vector2i(-1, -1)
var _area_dragging := false
var _area_armed := false
var _area_cache: Dictionary = {}
var _tip: PanelContainer
var _tip_icon: TextureRect
var _tip_title: Label
var _tip_text: Label
var _mouse := Vector2.ZERO


func _ready() -> void:
	_tip = PanelContainer.new()
	_tip.theme_type_variation = "HudFloat"
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	var h := GameUiStyle.hbox(8)
	_tip_icon = TextureRect.new()
	_tip_icon.custom_minimum_size = Vector2(26, 26)
	_tip_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tip_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(_tip_icon)
	var v := GameUiStyle.vbox(0)
	_tip_title = GameUiStyle.label("", "HudValue")
	_tip_text = GameUiStyle.label("", "HudCaption")
	v.add_child(_tip_title)
	v.add_child(_tip_text)
	h.add_child(v)
	_tip.add_child(h)


## The floating hint near the cursor (GameUi adds it on top of the panels).
func tip_panel() -> Control:
	return _tip


func active() -> bool:
	return ui != null and ui.tool != ""


func start_place(id: String) -> void:
	if ui.world() == null:
		return
	cancel()
	building = id
	var b := SimCatalog.building(id)
	ui.set_tool("road" if SimCatalog.is_road(b) else "place")
	# A service shows its coverage while it is placed (Anno, Cities: Skylines).
	if ui.overlay_bar != null:
		ui.overlay_bar.show_auto(OverlayGrids.primary_kind(b))
	_update_ghost()


func start_tool(t: String) -> void:
	if ui.tool == t:
		cancel()
		return
	cancel()
	if t == "upgrade" and GameUi.command_type(["upgrade", "upgrade_structure"]) == "":
		ui.toast(tr("Upgrades arrive with the economy update"), "info")
		return
	ui.set_tool(t)
	_update_ghost()


## Targeting mode for a god power; `done` gets {kind, id, tile}.
func start_power(p: Dictionary, done: Callable) -> void:
	cancel()
	power = p
	power_done = done
	if p.has("carry"):
		rotation = int((p["carry"] as Dictionary).get("rotation", 0))
	ui.set_tool("power")
	_update_ghost()


func cancel() -> void:
	building = ""
	power = {}
	power_done = Callable()
	_dragging = false
	_armed = 0
	_area_reset()
	if ui != null:
		if ui.overlay_bar != null:
			ui.overlay_bar.end_auto()
		if ui.tool != "":
			ui.set_tool("")
		if ui.ghost != null:
			ui.ghost.clear_ghost()
			ui.ghost.clear_hover()
	if _tip != null:
		_tip.visible = false


func rotate(step: int = 1) -> void:
	rotation = (rotation + step + 4) % 4
	_update_ghost()


func refresh() -> void:
	if active():
		_area_cache = {}
		_update_ghost()


# --- input ------------------------------------------------------------------------------

func handle_input(event: InputEvent) -> bool:
	if not active():
		return false
	if event is InputEventMouseMotion:
		_mouse = (event as InputEventMouseMotion).position
		var t := ui.ghost.pick_tile(_mouse)
		if t != hover:
			hover = t
			if _armed != 0:
				var s := ui.world().structure_at(t.x, t.y) if t.x >= 0 else null
				if s == null or s.id != _armed:
					_armed = 0
			_update_ghost()
		else:
			_place_tip()
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse = mb.position
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			# An area selection is dropped first; the tool stays.
			if not cancel_area():
				cancel()
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		hover = ui.ghost.pick_tile(_mouse)
		if mb.pressed:
			if _area_tool():
				if _area_armed:
					apply_area(mb.shift_pressed)
					return true
				return area_begin(hover)
			return _click(mb.shift_pressed)
		if _area_dragging:
			return area_end(hover, mb.shift_pressed)
		if _dragging:
			_finish_road(mb.shift_pressed)
			return true
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.keycode == KEY_R and (ui.tool == "place" or ui.tool == "road" or (ui.tool == "power" and power.has("carry"))):
			rotate(-1 if k.shift_pressed else 1)
			return true
	return false


func _click(shift: bool) -> bool:
	var w := ui.world()
	if hover.x < 0 or w == null:
		return true
	match ui.tool:
		"place":
			var res := _check_at(hover)
			if not bool(res["ok"]):
				ui.toast(str(res["reason"]), "error")
				return true
			# The answer may come after cancel() cleared `building` (Net is async).
			var placed := GameUiData.building_name(building)
			ui.submit(_place_cmd(building, res["tile"], rotation, int(res["town"])), func(r: Dictionary) -> void:
				if bool(r.get("ok", false)):
					ui.toast(tr("%s planned. Villagers will haul and build it.") % placed, "ok"))
			if not shift:
				cancel()
			return true
		"road":
			_drag_from = hover
			_dragging = true
			_update_ghost()
			return true
		"demolish":
			var s := w.structure_at(hover.x, hover.y)
			if s == null:
				return true
			if _armed != s.id:
				_armed = s.id
				_update_ghost()
				return true
			_armed = 0
			demolish(s.id)
			if not shift:
				cancel()
			return true
		"upgrade":
			var s := w.structure_at(hover.x, hover.y)
			if s != null:
				upgrade(s.id)
				if not shift:
					cancel()
			return true
		"power":
			var target := _power_target(hover)
			if target.is_empty():
				ui.toast(tr("Pick a valid target for %s") % str(power.get("name", "")), "error")
				return true
			var check := power_check(target)
			if not bool(check.get("ok", true)):
				ui.toast(str(check.get("reason", "")), "error")
				return true
			var done := power_done
			cancel()
			if done.is_valid():
				done.call(target)
			return true
	return false


# --- actions (also used by the inspector) -------------------------------------------------

func demolish(sid: int) -> void:
	var w := ui.world()
	var s: Structure = w.structures.get(sid) if w != null else null
	if s == null:
		return
	var name := GameUiData.building_name(s.type)
	if s.state == Structure.State.DONE:
		ui.submit({"type": "demolish", "structure": sid}, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("%s will be torn down (half the materials come back)") % name, "ok"))
	else:
		ui.submit({"type": "cancel_blueprint", "structure": sid}, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("%s cancelled, materials returned") % name, "ok"))
	if ui.selection["kind"] == "structure" and int(ui.selection["id"]) == sid:
		ui.select("", 0)


## Catalog entry this structure upgrades to ("" = none).
static func upgrade_target(type: String) -> String:
	for id in SimCatalog.building_ids():
		if str(SimCatalog.building(id).get("upgrade_of", "")) == type:
			return id
	if type == "road_dirt":
		return "road_paved"
	return ""


func upgrade(sid: int) -> void:
	var w := ui.world()
	var s: Structure = w.structures.get(sid) if w != null else null
	if s == null:
		return
	if SimCatalog.is_home(SimCatalog.building(s.type)):
		upgrade_home(sid)
		return
	var to := upgrade_target(s.type)
	var type := GameUi.command_type(["upgrade", "upgrade_structure"])
	if to == "" or type == "":
		ui.toast(tr("%s can't be upgraded") % GameUiData.building_name(s.type) if to == "" else tr("Upgrades arrive with the economy update"), "info")
		return
	ui.submit({"type": type, "structure": sid, "building": to}, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(tr("Upgrading to %s") % GameUiData.building_name(to), "ok"))


## A home goes up one level in place (simulation.md §14c): the reason
## comes back as a toast when it can't yet.
func upgrade_home(sid: int) -> void:
	var w := ui.world()
	var s: Structure = w.structures.get(sid) if w != null else null
	if s == null:
		return
	var next := SimHomes.level_name(s.level + 1, SimHomes.lots_of(s).size(), SimHomes.is_block(s))
	ui.submit({"type": "upgrade", "structure": sid}, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(tr("Upgrading to %s") % tr(next).to_lower(), "ok"))


func _place_cmd(id: String, tile: Vector2i, rot: int, town_id: int) -> Dictionary:
	return {"type": "place_blueprint", "building": id, "tile": [tile.x, tile.y], "rotation": rot, "town": town_id}


## Town that owns a tile: the nearest one whose territory holds it, else the selected town.
func town_for_tile(tile: Vector2i) -> int:
	var w := ui.world()
	var best := ui.town_id
	var best_d := INF
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var d := Vector2(tile - t.center).length_squared()
		if d <= float(t.radius * t.radius) and d < best_d:
			if w.mode == "rivals" and t.founder_player != ui.player_id():
				continue
			best_d = d
			best = tid
	return best


## The reach in tiles of building `id` for its main coverage in town `tid`
## (techs and landmark bonuses included); 0 when it covers nothing.
func reach_at(id: String, tid: int) -> float:
	var b := SimCatalog.building(id)
	var kind := OverlayGrids.primary_kind(b)
	if kind == "":
		return 0.0
	var w := ui.world()
	var town: Town = w.towns.get(tid) if w != null else null
	var k := 1.0
	if town != null:
		k = float(SimCoverage._reach(w, town).get(kind, 1.0))
	return OverlayGrids.reach_of(b, kind) * k


## Top-left tile for a footprint centred on the cursor.
func anchor_tile(center: Vector2i, id: String, rot: int) -> Vector2i:
	var fp := SimCatalog.footprint(SimCatalog.building(id), rot)
	return center - Vector2i((fp.x - 1) / 2, (fp.y - 1) / 2)


## Placement check at the cursor: {ok, code, reason, tile, town, short (missing goods)}.
func _check_at(center: Vector2i) -> Dictionary:
	var w := ui.world()
	var tile := anchor_tile(center, building, rotation)
	var tid := town_for_tile(center)
	var town: Town = w.towns.get(tid)
	if town == null:
		return {"ok": false, "code": "no_town", "reason": tr("Found a town first"), "tile": tile, "town": tid, "short": []}
	var res := SimCommands.check_placement(w, town, building, tile, rotation)
	res["tile"] = tile
	res["town"] = tid
	res["reason"] = tr(str(res.get("reason", "")))
	var short: Array[String] = []
	var cost: Dictionary = SimCatalog.building(building).get("cost_int", {})
	for g in cost:
		var have := SimTowns.stock(town, str(g))
		if have < int(cost[g]):
			short.append("%d %s" % [int(cost[g]) - have, tr(str(g))])
	res["short"] = short
	return res


# --- ghost --------------------------------------------------------------------------------

func _update_ghost() -> void:
	var w := ui.world()
	if w != null and (_area_dragging or _area_armed):
		if _area_dragging and hover.x >= 0:
			_area_to = hover
		_ghost_area()
		return
	if w == null or hover.x < 0:
		ui.ghost.clear_ghost()
		ui.ghost.clear_hover()
		_tip.visible = false
		return
	match ui.tool:
		"place":
			_ghost_building()
		"road":
			_ghost_road()
		"demolish":
			_ghost_target(GameUiStyle.BERRY_LIGHT, "x")
		"upgrade":
			_ghost_target(GameUiStyle.LEAF_LIGHT, "up")
		"power":
			_ghost_power()


func _ghost_building() -> void:
	var res := _check_at(hover)
	_last_check = res
	var b := SimCatalog.building(building)
	var fp := SimCatalog.footprint(b, rotation)
	var ok := bool(res["ok"])
	var short: Array = res["short"]
	var col := GameUiStyle.LEAF_LIGHT
	var power_note := _power_note(b, res["tile"], fp, int(res["town"])) if ok else ""
	if not ok:
		col = GameUiStyle.BERRY_LIGHT
	elif not short.is_empty() or power_note != "":
		col = GameUiStyle.AMBER_LIGHT
	var door := Vector2i(-1, -1)
	if not SimCatalog.is_walkable(b):
		door = SimConstruction.entrance_for(res["tile"], fp, rotation)
	ui.ghost.show_ghost([{"rect": Rect2i(res["tile"], fp), "color": col}], float(VOLUME.get(str(b.get("category", "")), 3.0)), door,
		reach_at(building, int(res["town"])))
	var title := GameUiData.building_name(building)
	var text := ""
	if not ok:
		text = str(res["reason"])
		_tip_icon.texture = UiIcons.glyph("x", 32)
	elif not short.is_empty():
		text = tr("Short of %s: villagers will wait for it") % ", ".join(short)
		_tip_icon.texture = UiIcons.glyph("hourglass", 32)
	elif power_note != "":
		text = power_note + "
" + tr("Click to place anyway · R rotate")
		_tip_icon.texture = UiIcons.glyph("bolt", 32)
	else:
		text = tr("Click to place · R rotate · Shift place more")
		_tip_icon.texture = UiIcons.building(building, 48)
	_show_tip(title, text, col)


## A warning when the spot lacks power (simulation.md §16d): a substation
## outside powered land passes nothing on; a building that needs power
## stays closed until power reaches it. "" when all is well.
func _power_note(b: Dictionary, tile: Vector2i, fp: Vector2i, tid: int) -> String:
	var w := ui.world()
	if w == null or not w.towns.has(tid):
		return ""
	if b.has("power_relay"):
		if not SimServices.relay_would_connect(w, tid, tile, fp):
			return tr("Not connected: place it inside powered land (yellow on the Power overlay)")
		return ""
	if bool(b.get("needs_power", false)):
		var c := tile + fp / 2
		if not SimCoverage.covered(w, tid, "power", c):
			return tr("No power here yet: it stays closed until a power plant or substation reaches it")
	return ""


func _road_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var horizontal_first := absi(b.x - a.x) >= absi(b.y - a.y)
	if rotation % 2 == 1:
		horizontal_first = not horizontal_first
	var corner := Vector2i(b.x, a.y) if horizontal_first else Vector2i(a.x, b.y)
	for seg: Array in [[a, corner], [corner, b]]:
		var from: Vector2i = seg[0]
		var to: Vector2i = seg[1]
		var d := Vector2i(signi(to.x - from.x), signi(to.y - from.y))
		var p := from
		while true:
			if out.is_empty() or out[out.size() - 1] != p:
				out.append(p)
			if p == to or out.size() > MAX_ROAD:
				break
			p += d
	return out


func road_tiles() -> Array[Vector2i]:
	if _dragging:
		return _road_path(_drag_from, hover)
	return [hover]


func _is_road_tile(w: World, t: Vector2i) -> bool:
	var g := w.ground[w.index(t.x, t.y)]
	if g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
		return building != "road_paved" or g == World.Ground.ROAD_PAVED
	var s := w.structure_at(t.x, t.y)
	return s != null and SimCatalog.is_road(SimCatalog.building(s.type))


func _ghost_road() -> void:
	var w := ui.world()
	var cells: Array = []
	var ok_n := 0
	var bad_reason := ""
	for t in road_tiles():
		if not w.in_bounds(t.x, t.y):
			continue
		if _is_road_tile(w, t):
			cells.append({"rect": Rect2i(t, Vector2i.ONE), "color": GameUiStyle.CREAM_SOFT})
			continue
		var town: Town = w.towns.get(town_for_tile(t))
		var res := SimCommands.check_placement(w, town, building, t, 0) if town != null else {"ok": false, "reason": "no_town"}
		if bool(res["ok"]):
			ok_n += 1
			cells.append({"rect": Rect2i(t, Vector2i.ONE), "color": GameUiStyle.LEAF_LIGHT})
		else:
			if bad_reason == "":
				bad_reason = tr(str(res.get("reason", "")))
			cells.append({"rect": Rect2i(t, Vector2i.ONE), "color": GameUiStyle.BERRY_LIGHT})
	ui.ghost.show_ghost(cells)
	_tip_icon.texture = UiIcons.building(building, 48)
	if _dragging:
		var txt := tr("%d tiles to build") % ok_n
		if bad_reason != "":
			txt += " · " + tr("some blocked: %s") % bad_reason
		_show_tip(GameUiData.building_name(building), txt + " · " + tr("R flips the corner"), GameUiStyle.LEAF_LIGHT if ok_n > 0 else GameUiStyle.BERRY_LIGHT)
	else:
		_show_tip(GameUiData.building_name(building), bad_reason if bad_reason != "" else tr("Drag to lay a road · R flips the corner"),
			GameUiStyle.BERRY_LIGHT if bad_reason != "" else GameUiStyle.LEAF_LIGHT)


func _finish_road(shift: bool) -> void:
	var w := ui.world()
	_dragging = false
	var n := 0
	for t in _road_path(_drag_from, hover):
		if not w.in_bounds(t.x, t.y) or _is_road_tile(w, t):
			continue
		var tid := town_for_tile(t)
		var town: Town = w.towns.get(tid)
		if town == null or not bool(SimCommands.check_placement(w, town, building, t, 0)["ok"]):
			continue
		ui.submit(_place_cmd(building, t, 0, tid), Callable(), n > 0)
		n += 1
	if n > 0:
		ui.toast(tr("%d road tiles planned") % n, "ok")
	else:
		ui.toast(tr("No road could be placed there"), "error")
	if not shift:
		cancel()
	else:
		_update_ghost()


# --- area selection (demolish / upgrade) ----------------------------------------------------

func _area_tool() -> bool:
	return ui != null and (ui.tool == "demolish" or ui.tool == "upgrade")


func _area_reset() -> void:
	_area_from = Vector2i(-1, -1)
	_area_to = Vector2i(-1, -1)
	_area_dragging = false
	_area_armed = false
	_area_cache = {}


## True while a released area selection waits for the confirming click.
func area_armed() -> bool:
	return _area_armed


func area_dragging() -> bool:
	return _area_dragging


## The dragged tile rectangle (both corners included), clipped to the world.
func area_rect() -> Rect2i:
	var a := _area_from
	var b := _area_to if _area_to.x >= 0 else _area_from
	var r := Rect2i(Vector2i(mini(a.x, b.x), mini(a.y, b.y)), (a - b).abs() + Vector2i.ONE)
	var w := ui.world() if ui != null else null
	return r.intersection(Rect2i(0, 0, w.size, w.size)) if w != null else r


## Left button down in the demolish/upgrade tool: the drag starts here.
func area_begin(tile: Vector2i) -> bool:
	if tile.x < 0 or ui.world() == null:
		return true
	_area_from = tile
	_area_to = tile
	_area_dragging = true
	_area_armed = false
	_area_cache = {}
	hover = tile
	return true


## The cursor over `tile` while dragging (tests drive this; the mouse goes through handle_input).
func area_move(tile: Vector2i) -> void:
	hover = tile
	_update_ghost()


## Left button up: a plain click (the same tile) acts on one structure as
## before; a real drag arms the area when it holds anything to act on.
func area_end(tile: Vector2i, shift: bool) -> bool:
	if not _area_dragging:
		return false
	_area_dragging = false
	if tile.x < 0:
		tile = _area_to
	if tile.x < 0 or tile == _area_from:
		hover = _area_from
		_area_reset()
		return _click(shift)
	_area_to = tile
	hover = tile
	_armed = 0
	_area_cache = {}
	if (area_selection()["cmds"] as Array).is_empty():
		ui.toast(_nothing_text(), "info")
		_area_reset()
	else:
		_area_armed = true
	_update_ghost()
	return true


## Right-click / Esc: drops an area being dragged or armed; false when there was none.
func cancel_area() -> bool:
	if not _area_dragging and not _area_armed:
		return false
	_area_reset()
	if active():
		_update_ghost()
	return true


func _nothing_text() -> String:
	return tr("Nothing to demolish here") if ui.tool == "demolish" else tr("Nothing to upgrade here")


## The command the single demolish/upgrade action sends for `s` ({} = none).
func _single_cmd(s: Structure) -> Dictionary:
	if ui.tool == "demolish":
		return {"type": "demolish" if s.state == Structure.State.DONE else "cancel_blueprint", "structure": s.id}
	if SimCatalog.is_home(SimCatalog.building(s.type)):
		return {"type": "upgrade", "structure": s.id}
	var to := upgrade_target(s.type)
	var type := GameUi.command_type(["upgrade", "upgrade_structure"])
	if to == "" or type == "":
		return {}
	return {"type": type, "structure": s.id, "building": to}


## What the area would do: {cmds: [command], ids: [structure id], done, sites,
## landmarks, locked, roads_only, target ("" = mixed), cost {good: n}, short [text]}.
## Every command is validated like the host will (SimCommands.validate).
func area_selection() -> Dictionary:
	var key := [area_rect(), ui.tool]
	if not _area_cache.is_empty() and _area_cache.get("key") == key:
		return _area_cache
	var w := ui.world()
	var out := {"key": key, "cmds": [], "ids": [], "done": 0, "sites": 0, "landmarks": 0, "locked": 0,
		"roads_only": true, "target": "", "cost": {}, "short": []}
	if w == null or _area_from.x < 0 or w.occupancy.size() != w.size * w.size:
		return out
	var r := area_rect()
	var seen := {}
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var sid := w.occupancy[w.index(x, y)]
			if sid != 0:
				seen[sid] = true
	var cmds: Array = out["cmds"]
	var ids: Array = out["ids"]
	var cost_by_town := {}
	var target := ""
	var mixed := false
	for sid: int in World.sorted_ids(seen):
		var s: Structure = w.structures.get(sid)
		if s == null:
			continue
		var b := SimCatalog.building(s.type)
		if ui.tool == "demolish" and SimCatalog.is_landmark(b):
			out["landmarks"] = int(out["landmarks"]) + 1
			continue
		var cmd := _single_cmd(s)
		if cmd.is_empty():
			continue
		var res := SimCommands.validate(w, ui.player_id(), cmd)
		if not bool(res.get("ok", false)):
			if ui.tool == "upgrade" and str(res.get("code", "")) in LOCK_CODES:
				out["locked"] = int(out["locked"]) + 1
			continue
		cmds.append(cmd)
		ids.append(sid)
		if not SimCatalog.is_road(b):
			out["roads_only"] = false
		if ui.tool == "demolish":
			var k := "done" if s.state == Structure.State.DONE else "sites"
			out[k] = int(out[k]) + 1
			continue
		var to := str(cmd.get("building", ""))
		if to == "" or (target != "" and to != target):
			mixed = true
		target = to
		var tc: Dictionary = cost_by_town.get(s.town_id, {})
		var c := _upgrade_cost(s, to)
		for g in c:
			tc[g] = int(tc.get(g, 0)) + int(c[g])
		cost_by_town[s.town_id] = tc
	out["target"] = "" if mixed else target
	var cost: Dictionary = out["cost"]
	var short := {}
	for tid in cost_by_town:
		var town: Town = w.towns.get(tid)
		var tc: Dictionary = cost_by_town[tid]
		for g in tc:
			cost[g] = int(cost.get(g, 0)) + int(tc[g])
			var have := SimTowns.stock(town, str(g)) if town != null else 0
			if have < int(tc[g]):
				short[g] = int(short.get(g, 0)) + int(tc[g]) - have
	out["short"] = _goods_list(short)
	_area_cache = out
	return out


## What an upgrade really takes from the stores: homes their level cost, other
## buildings the target's cost minus what the old building already holds
## (SimConstruction.start_upgrade credits it).
static func _upgrade_cost(s: Structure, to: String) -> Dictionary:
	if to == "":
		return SimHomes.upgrade_cost(s, s.level + 1)
	var old_cost: Dictionary = SimCatalog.building(s.type).get("cost_int", {})
	var new_cost: Dictionary = SimCatalog.building(to).get("cost_int", {})
	var out := {}
	for g in new_cost:
		var n := int(new_cost[g]) - mini(int(new_cost[g]), int(old_cost.get(g, 0)))
		if n > 0:
			out[g] = n
	return out


## "76 stone, 4 tools" in catalog order (any other good after them).
static func _goods_list(amounts: Dictionary) -> Array[String]:
	var parts: Array[String] = []
	var keys: Array[String] = []
	for g in SimCatalog.GOODS:
		if amounts.has(g):
			keys.append(g)
	var rest: Array[String] = []
	for g in amounts:
		if not keys.has(str(g)):
			rest.append(str(g))
	rest.sort()
	keys.append_array(rest)
	for g in keys:
		if int(amounts[g]) > 0:
			parts.append("%d %s" % [int(amounts[g]), TranslationServer.translate(g)])
	return parts


## "1 building", "14 buildings", "38 road tiles".
func _count_text(n: int, roads: bool) -> String:
	if roads:
		return tr("%d road tile") % n if n == 1 else tr("%d road tiles") % n
	return tr("%d building") % n if n == 1 else tr("%d buildings") % n


## The area tip: {title, text, color}.
func area_tip() -> Dictionary:
	var sel := area_selection()
	var n := (sel["cmds"] as Array).size()
	var parts: Array[String] = []
	var col := GameUiStyle.BERRY_LIGHT if ui.tool == "demolish" else GameUiStyle.LEAF_LIGHT
	var title := ""
	var count := _count_text(n, bool(sel["roads_only"]))
	if ui.tool == "demolish":
		title = tr("Demolish %s") % count
		if int(sel["done"]) > 0:
			parts.append(tr("half the materials back"))
		if int(sel["sites"]) > 0:
			parts.append(tr("%d unfinished: materials return") % int(sel["sites"]))
		if int(sel["landmarks"]) > 0:
			parts.append(tr("%d landmarks kept") % int(sel["landmarks"]) if int(sel["landmarks"]) != 1 else tr("the landmark is kept"))
	else:
		var to := str(sel["target"])
		title = tr("Upgrade %s to %s") % [count, GameUiData.building_name(to).to_lower()] if to != "" else tr("Upgrade %s") % count
		if n > 0:
			var cost := _goods_list(sel["cost"])
			parts.append(", ".join(cost) if not cost.is_empty() else tr("Free"))
		var short: Array = sel["short"]
		if not short.is_empty():
			parts.append(tr("short of %s") % ", ".join(short))
			col = GameUiStyle.AMBER_LIGHT
		if int(sel["locked"]) > 0:
			parts.append(tr("%d locked") % int(sel["locked"]))
	if n == 0:
		title = _nothing_text()
		col = GameUiStyle.CREAM_SOFT
	elif _area_armed:
		parts.append(tr("click to confirm, right-click cancels"))
	else:
		parts.append(tr("release to select"))
	return {"title": title, "text": " · ".join(parts), "color": col}


func _ghost_area() -> void:
	var w := ui.world()
	var sel := area_selection()
	var tip := area_tip()
	var col: Color = GameUiStyle.BERRY_LIGHT if ui.tool == "demolish" else GameUiStyle.LEAF_LIGHT
	var fps: Array[Rect2i] = []
	for sid: int in sel["ids"]:
		var s: Structure = w.structures.get(sid)
		if s != null:
			fps.append(Rect2i(s.tile, s.footprint))
	var tip_col: Color = tip["color"]
	if tip_col == GameUiStyle.AMBER_LIGHT:
		col = tip_col
	ui.ghost.clear_hover()
	ui.ghost.show_area(area_rect(), fps, col)
	_tip_icon.texture = UiIcons.glyph("x" if ui.tool == "demolish" else "up", 32)
	_show_tip(str(tip["title"]), str(tip["text"]), tip_col)


## Applies the area: one command per structure (later failures quiet, like a
## dragged road) and one summary toast. Returns how many were sent.
func apply_area(shift: bool) -> int:
	var sel := area_selection()
	var cmds: Array = sel["cmds"]
	var n := cmds.size()
	var demolishing := ui.tool == "demolish"
	for i in n:
		ui.submit(cmds[i], Callable(), i > 0)
	var count := _count_text(n, bool(sel["roads_only"]))
	if n == 0:
		ui.toast(_nothing_text(), "info")
	elif demolishing:
		if int(sel["sites"]) == 0:
			ui.toast(tr("%s will be torn down (half the materials come back)") % count, "ok")
		elif int(sel["done"]) == 0:
			ui.toast(tr("%s cancelled, materials returned") % count, "ok")
		else:
			ui.toast(tr("%s will be torn down or cancelled") % count, "ok")
		if ui.selection["kind"] == "structure" and (sel["ids"] as Array).has(int(ui.selection["id"])):
			ui.select("", 0)
	else:
		var to := str(sel["target"])
		ui.toast(tr("Upgrading %s to %s") % [count, GameUiData.building_name(to).to_lower()] if to != "" else tr("Upgrading %s") % count, "ok")
	_area_reset()
	if not shift:
		cancel()
	else:
		_update_ghost()
	return n


func _ghost_target(col: Color, glyph: String) -> void:
	var w := ui.world()
	ui.ghost.clear_ghost()
	var s := w.structure_at(hover.x, hover.y)
	if s == null:
		ui.ghost.clear_hover()
		_show_tip(tr("Demolish") if ui.tool == "demolish" else tr("Upgrade"), tr("Point at a building, or drag over an area"), col)
		_tip_icon.texture = UiIcons.glyph(glyph, 32)
		return
	ui.ghost.show_hover(s.id, col)
	_tip_icon.texture = UiIcons.glyph(glyph, 32)
	var name := GameUiData.building_name(s.type)
	if ui.tool == "demolish":
		var what := tr("Cancel this blueprint (materials return)") if s.state != Structure.State.DONE else tr("Half the materials come back")
		if _armed == s.id:
			_show_tip(tr("Click again to remove the %s") % name, what, GameUiStyle.BERRY_LIGHT)
		else:
			_show_tip(tr("Remove %s?") % name, what, col)
	elif SimCatalog.is_home(SimCatalog.building(s.type)):
		var t: Town = ui.world().towns.get(s.town_id)
		var why := SimHomes.upgrade_fail(ui.world(), t, s) if t != null else {"code": "no_town"}
		var next := SimHomes.level_name(s.level + 1, SimHomes.lots_of(s).size(), SimHomes.is_block(s))
		if why.is_empty():
			_show_tip(tr("Upgrade to %s (level %d)") % [tr(next).to_lower(), s.level + 1], _cost_text({"cost_int": SimHomes.upgrade_cost(s, s.level + 1)}), col)
		else:
			_show_tip(name, tr(str(SimCommands.REASONS.get(str(why["code"]), why["code"]))) + ((" (%s)" % str(why["detail"])) if str(why.get("detail", "")) != "" else ""), GameUiStyle.CREAM_SOFT)
	else:
		var to := upgrade_target(s.type)
		if to == "":
			_show_tip(name, tr("No upgrade for this building"), GameUiStyle.CREAM_SOFT)
		else:
			_show_tip(tr("Upgrade to %s") % GameUiData.building_name(to), _cost_text(SimCatalog.building(to)), col)


func _power_target(tile: Vector2i) -> Dictionary:
	var w := ui.world()
	var kind := str(power.get("target", "tile"))
	match kind:
		"town":
			var tid := town_at(tile)
			return {} if tid == 0 else {"kind": "town", "id": tid, "tile": tile}
		"structure", "field", "site", "holy":
			var s := w.structure_at(tile.x, tile.y)
			if s == null:
				return {}
			if kind == "field" and s.type != "farm_field":
				return {}
			if kind == "site" and s.state == Structure.State.DONE:
				return {}
			return {"kind": "structure", "id": s.id, "tile": tile}
		"person":
			var best := 0
			var best_d := 1.6
			for pid in w.person_ids():
				var p: Person = w.people[pid]
				if p.alive and p.inside == 0:
					var d := p.pos.distance_to(Vector2(tile))
					if d < best_d:
						best_d = d
						best = pid
			if best == 0:
				var s := w.structure_at(tile.x, tile.y)
				if s != null:
					return {"kind": "structure", "id": s.id, "tile": tile}
				return {}
			return {"kind": "person", "id": best, "tile": tile}
		"household":
			var s := w.structure_at(tile.x, tile.y)
			if s == null:
				return {}
			for hid in World.sorted_ids(w.households):
				if (w.households[hid] as Household).home_id == s.id:
					return {"kind": "household", "id": hid, "tile": tile}
			return {}
	if power.has("carry"):
		# A lifted building: the tile is its corner, centred on the cursor
		# like placing a new one.
		var ty := str((power["carry"] as Dictionary).get("type", ""))
		return {"kind": "tile", "id": 0, "tile": anchor_tile(tile, ty, rotation), "rotation": rotation}
	return {"kind": "tile", "id": 0, "tile": tile}


func _ghost_power() -> void:
	var w := ui.world()
	var target := _power_target(hover)
	var col := GameUiStyle.GOLD_BRIGHT
	_tip_icon.texture = UiIcons.glyph(str(power.get("glyph", "sparkle")), 32)
	ui.ghost.clear_hover()
	ui.ghost.clear_ghost()
	if target.is_empty():
		_show_tip(str(power.get("name", "")), tr("Pick a target: %s") % tr(str(power.get("target_text", ""))), GameUiStyle.CREAM_SOFT)
		return
	var check := power_check(target)
	var ok := bool(check.get("ok", true))
	if not ok:
		col = GameUiStyle.BERRY_LIGHT
	if str(target["kind"]) == "structure":
		ui.ghost.show_hover(int(target["id"]), col)
	elif str(target["kind"]) == "tile" and power.has("carry"):
		var b := SimCatalog.building(str((power["carry"] as Dictionary).get("type", "")))
		var fp := SimCatalog.footprint(b, rotation)
		var at: Vector2i = target["tile"]
		var door := Vector2i(-1, -1) if SimCatalog.is_walkable(b) else SimConstruction.entrance_for(at, fp, rotation)
		ui.ghost.show_ghost([{"rect": Rect2i(at, fp), "color": col}], float(VOLUME.get(str(b.get("category", "")), 3.0)), door)
	elif str(target["kind"]) == "tile":
		var r := int(power.get("radius", 4))
		ui.ghost.show_ghost([{"rect": Rect2i(hover - Vector2i(r, r), Vector2i(2 * r + 1, 2 * r + 1)), "color": col}])
	elif str(target["kind"]) == "town":
		var t: Town = w.towns.get(int(target["id"]))
		var r := int(power.get("radius", 0))
		if r <= 0:
			r = t.radius
		ui.ghost.show_ghost([{"rect": Rect2i(t.center - Vector2i(r, r), Vector2i(2 * r + 1, 2 * r + 1)), "color": col}])
	var title := str(power.get("name", ""))
	if str(target["kind"]) == "town":
		title += " · " + (w.towns[int(target["id"])] as Town).name
	if not ok:
		_show_tip(title, str(check.get("reason", "")), col)
		return
	var cost := str(check.get("cost_text", "")) if str(check.get("cost_text", "")) != "" else str(power.get("cost_text", ""))
	if power.has("carry"):
		_show_tip(title, tr("Click to set it down · R rotate · %s") % cost, col)
		return
	_show_tip(title, tr("Click to use · %s") % cost, col)


## The power's own validation of a target ({ok: true} without one).
func power_check(target: Dictionary) -> Dictionary:
	var c: Variant = power.get("check")
	if c is Callable and (c as Callable).is_valid():
		var r: Variant = (c as Callable).call(target)
		if r is Dictionary:
			return r
	return {"ok": true}


## The town whose radius holds `tile` (nearest centre), any god's; 0 = none.
func town_at(tile: Vector2i) -> int:
	var w := ui.world()
	var best := 0
	var best_d := INF
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var d := Vector2(tile - t.center).length_squared()
		if d <= float(t.radius * t.radius) and d < best_d:
			best_d = d
			best = tid
	return best


static func _cost_text(b: Dictionary) -> String:
	var parts: Array[String] = []
	var cost: Dictionary = b.get("cost_int", {})
	for g in SimCatalog.GOODS:
		if cost.has(g):
			parts.append("%d %s" % [int(cost[g]), TranslationServer.translate(g)])
	return ", ".join(parts) if not parts.is_empty() else TranslationServer.translate("Free")


func _show_tip(title: String, text: String, col: Color) -> void:
	if _tip == null:
		return
	_tip_title.text = title
	_tip_text.text = text
	_tip_title.add_theme_color_override("font_color", col.lightened(0.15))
	_tip.visible = true
	_tip.reset_size()
	_place_tip()


func _place_tip() -> void:
	if _tip == null or not _tip.visible:
		return
	var vp := ui.view_size()
	var pos := ui.to_local_ui(_mouse) + Vector2(22, 18)
	var sz := _tip.get_combined_minimum_size()
	pos.x = minf(pos.x, vp.x - sz.x - 8.0)
	pos.y = minf(pos.y, vp.y - sz.y - 8.0)
	_tip.position = pos
