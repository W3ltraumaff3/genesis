class_name OverlayGrids
extends RefCounted
## Per-tile overlay images for the terrain projection (GameUi.ghost).
##
## Coverage uses ECON's grids when the world has them (`World.coverage`:
## kind -> PackedByteArray/PackedFloat32Array of size*size, 0..255 or 0..1),
## else it is derived from the catalog radii of finished buildings. Beauty,
## happiness, jobs and territory/devotion are derived from contract fields.
## Deposits (economy.md §6b.1, ui.md §11c) are World.deposits patches drawn as
## tinted discs: solid when rich, hatched and lighter when poor.

## Every overlay, in strip order (needs, city services, the land).
const KINDS: Array[String] = ["water", "running_water", "market", "bakery", "faith", "health", "school", "fun",
	"power", "transport", "safety", "beauty", "happiness", "jobs", "territory", "deposits"]
## Overlays drawn from a coverage grid (SimCoverage.KINDS).
const COVERAGE: Array[String] = ["water", "running_water", "market", "bakery", "faith", "health", "school", "fun",
	"power", "transport", "safety"]
## Categories of the folded strip (OverlayBar) in order.
const GROUPS := {"needs": ["water", "running_water", "market", "bakery", "faith", "health", "school", "fun"],
	"city": ["power", "transport", "safety"], "land": ["beauty", "happiness", "jobs", "territory", "deposits"]}
const GROUP_NAMES := {"needs": "Needs", "city": "City", "land": "Land"}
const GROUP_GLYPHS := {"needs": "house", "city": "bolt", "land": "map"}
## Overlays always there, whatever the town has unlocked.
const ALWAYS: Array[String] = ["water", "faith", "beauty", "happiness", "jobs", "territory", "deposits"]
const NAMES := {
	"water": "Water", "running_water": "Running water", "market": "Market", "bakery": "Bakery", "faith": "Faith",
	"health": "Healer", "school": "School", "fun": "Entertainment", "power": "Power", "transport": "Transport",
	"safety": "Safety", "beauty": "Beauty", "happiness": "Happiness", "jobs": "Jobs", "territory": "Territory",
	"deposits": "Deposits",
}
const GLYPHS := {
	"water": "drop", "running_water": "tap", "market": "stall", "bakery": "bread", "faith": "flame", "health": "cross",
	"school": "book", "fun": "mug", "power": "bolt", "transport": "wagon", "safety": "shield",
	"beauty": "flower", "happiness": "smile", "jobs": "briefcase", "territory": "flag", "deposits": "stone",
}
const COLORS := {
	"water": Color("#4f9fe0"), "running_water": Color("#5ed0e0"), "market": Color("#e07a4a"), "bakery": Color("#d8a050"),
	"faith": Color("#f0c050"), "health": Color("#e05a6a"), "school": Color("#6a8ad8"), "fun": Color("#c060d0"),
	"power": Color("#f0e040"), "transport": Color("#60c0a0"), "safety": Color("#5a78e8"),
	"beauty": Color("#d070c0"), "happiness": Color("#8fd060"), "jobs": Color("#f0b040"),
	"territory": Color("#ffffff"), "deposits": Color("#c8873a"),
}
## Deposit tints (also the world map's markers): clay ochre, ore rust, coal
## charcoal, sand pale yellow, fertile soil green, river power blue.
const DEPOSIT_COLORS := {
	"clay": Color("#c8873a"), "ore": Color("#a5452a"), "coal": Color("#3e3a36"), "sand": Color("#eadb8a"),
	"fertile": GameUiStyle.LEAF, "river": Color("#4f8fc4"),
}
const HINTS := {
	"water": "Homes need a well within reach. Green homes are served, red ones are not.",
	"running_water": "Aqueducts bring running water to the homes around them. Bigger homes need it.",
	"bakery": "Farm fields within reach of a working mill and bakery grow half again as much food.",
	"fun": "Taverns, the opera and the stadium entertain the homes around them.",
	"power": "Power plants and the lines connected to them. Bigger homes and some services need power.",
	"transport": "Rail stations, tram stops and the monorail carry people from the homes around them.",
	"safety": "Fire and police stations keep the homes around them safe.",
	"faith": "Shrines and chapels reach the homes around them. Prayer is easier nearby.",
	"market": "Households buy food and goods at a market within reach.",
	"health": "A healer nearby treats the sick and eases births.",
	"school": "Children within reach of a school learn skills.",
	"beauty": "Gardens, fountains, flowers and paved roads make streets lovely. Workshops and quarries don't.",
	"happiness": "How happy the people living in each home are.",
	"jobs": "Green: workplaces with free jobs. Amber: full.",
	"territory": "Each town's land, coloured by its god. Homes show whom their people believe in most.",
	"deposits": "Clay, iron ore, coal, sand, fertile soil and river power. Solid patches are rich, striped ones poor. Pits, mines and mills need one nearby.",
}


## SimDeposits.describe with translated words: "Rich: clay, iron ore · Poor: sand · None: river power".
static func deposit_text(grades: Dictionary) -> String:
	var rich: Array[String] = []
	var poor: Array[String] = []
	var none: Array[String] = []
	for k in SimDeposits.kinds():
		var g := int(grades.get(k, 0))
		var name := TranslationServer.translate(SimDeposits.name_of(k))
		if g >= 2:
			rich.append(name)
		elif g == 1:
			poor.append(name)
		else:
			none.append(name)
	var parts: Array[String] = []
	if not rich.is_empty():
		parts.append(TranslationServer.translate("Rich: %s") % ", ".join(rich))
	if not poor.is_empty():
		parts.append(TranslationServer.translate("Poor: %s") % ", ".join(poor))
	if not none.is_empty():
		parts.append(TranslationServer.translate("None: %s") % ", ".join(none))
	return " · ".join(parts)


## Tint of a deposit kind (faint ink for an unknown kind).
static func deposit_color(kind: String) -> Color:
	return DEPOSIT_COLORS.get(kind, GameUiStyle.INK_FAINT)


## Tile rectangle the overlay covers: the towns' land (all of it for territory).
static func area(w: World, kind: String) -> Rect2i:
	if kind == "territory" or kind == "deposits" or w.towns.is_empty():
		return Rect2i(0, 0, w.size, w.size)
	var r := Rect2i()
	var first := true
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		var tr_ := Rect2i(t.center - Vector2i(t.radius + 4, t.radius + 4), Vector2i(2 * t.radius + 9, 2 * t.radius + 9))
		r = tr_ if first else r.merge(tr_)
		first = false
	return r.intersection(Rect2i(0, 0, w.size, w.size))


static func stride_for(w: World, rect: Rect2i) -> int:
	return 2 if rect.size.x * rect.size.y > 200 * 200 else 1


## Builds the overlay: { "rect": Rect2i, "image": Image, "stride": int }.
static func build(w: World, kind: String, player_colors: Callable = Callable()) -> Dictionary:
	var rect := area(w, kind)
	var stride := stride_for(w, rect)
	var nx := int(ceil(float(rect.size.x) / stride))
	var ny := int(ceil(float(rect.size.y) / stride))
	var img := Image.create(maxi(1, nx), maxi(1, ny), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var econ := GameUiData.has_sim("SimCoverage", "grid")
	match kind:
		_ when COVERAGE.has(kind):
			if econ:
				_econ_coverage(w, kind, rect, stride, img)
			else:
				_coverage(w, kind, rect, stride, img)
		"beauty":
			if econ:
				_econ_beauty(w, rect, stride, img)
			else:
				_heat(w, rect, stride, img, beauty_grid(w), 12.0, Color("#6a5a8a"), COLORS["beauty"])
		"happiness":
			_happiness(w, rect, stride, img)
		"jobs":
			_jobs(w, rect, stride, img)
		"territory":
			_territory(w, rect, stride, img, player_colors)
		"deposits":
			_deposits(w, rect, stride, img)
	return {"rect": rect, "image": img, "stride": stride}


## Every deposit patch as a disc: rich solid with a darker rim, poor lighter
## and hatched (diagonal stripes).
static func _deposits(w: World, rect: Rect2i, stride: int, img: Image) -> void:
	for d in w.deposits:
		var c: Vector2i = d["tile"]
		var r := int(d["radius"])
		var rich := int(d["grade"]) >= 2
		var col := deposit_color(str(d["kind"]))
		var light := col.lightened(0.25)
		var y0 := c.y - r - ((c.y - r - rect.position.y) % stride + stride) % stride
		var x0 := c.x - r - ((c.x - r - rect.position.x) % stride + stride) % stride
		for y in range(y0, c.y + r + 1, stride):
			for x in range(x0, c.x + r + 1, stride):
				if not w.in_bounds(x, y):
					continue
				var dist := Vector2(Vector2i(x, y) - c).length()
				if dist > float(r):
					continue
				var rim := dist > float(r) - 1.2
				var a: float
				var tint := col
				if rich:
					a = 0.85 if rim else 0.55
				else:
					tint = light
					var stripe := ((x + y) / stride) % 3 == 0
					a = 0.7 if rim else (0.5 if stripe else 0.14)
				_px(img, rect, stride, Vector2i(x, y), Color(tint, a))


static func _px(img: Image, rect: Rect2i, stride: int, tile: Vector2i, c: Color) -> void:
	var x := (tile.x - rect.position.x) / stride
	var y := (tile.y - rect.position.y) / stride
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


static func _fill_rect(img: Image, rect: Rect2i, stride: int, r: Rect2i, c: Color) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			_px(img, rect, stride, Vector2i(x, y), c)


## Kinds of coverage each catalog key feeds ("health" overlay <- "health" coverage).
static func providers(w: World, kind: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		var r := reach_of(SimCatalog.building(s.type), kind)
		if r > 0.0:
			out.append({"c": Vector2(s.tile) + Vector2(s.footprint) * 0.5, "r": r, "id": sid})
	return out


## The catalog reach of building `b` for overlay `kind` (power lines and
## monorail tracks carry theirs in power_reach / transport_reach); 0 = none.
static func reach_of(b: Dictionary, kind: String) -> float:
	var cov: Dictionary = b.get("coverage", {})
	if cov.has(kind):
		return float(cov[kind])
	if kind == "power" and b.has("power_reach"):
		return float(b["power_reach"])
	if kind == "transport" and b.has("transport_reach"):
		return float(b["transport_reach"])
	return 0.0


## Overlays building `b` feeds, in strip order.
static func kinds_of(b: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in COVERAGE:
		if reach_of(b, k) > 0.0:
			out.append(k)
	return out


## The overlay that shows what building `b` is for (running water rather
## than plain water for the aqueduct); "" when it covers nothing.
static func primary_kind(b: Dictionary) -> String:
	var ks := kinds_of(b)
	if ks.is_empty():
		return ""
	if ks.has("running_water"):
		return "running_water"
	return ks[0]


## Overlays worth a button for `town`: the land views and every coverage
## the town can build (or already has), so a hamlet isn't shown power.
static func available(w: World, town: Town) -> Array[String]:
	var have := {}
	for k in ALWAYS:
		have[k] = true
	if town != null:
		for id in SimCatalog.building_ids():
			var b := SimCatalog.building(id)
			if SimProgress.is_unlocked(town, b):
				for k in kinds_of(b):
					have[k] = true
		if w != null:
			for sid in SimTowns.index(w, town.id)["all"]:
				var s: Structure = w.structures[sid]
				for k in kinds_of(SimCatalog.building(s.type)):
					have[k] = true
	var out: Array[String] = []
	for k in KINDS:
		if have.has(k):
			out.append(k)
	return out


## The lowest home level that needs coverage `kind` (0: no home needs it).
static func home_level_needing(kind: String) -> int:
	for l in SimHomes.levels():
		if (l.get("coverage", []) as Array).has(kind):
			return int(l.get("level", 0))
	return 0


## Coverage value 0..1 at a tile (ECON's grid when present).
static func coverage_at(w: World, kind: String, tile: Vector2i, provs: Array[Dictionary] = []) -> float:
	if GameUiData.has_sim("SimCoverage", "at"):
		var best := 0
		for tid in World.sorted_ids(w.towns):
			best = maxi(best, int(GameUiData.sim_call("SimCoverage", "at", [w, int(tid), kind, tile], 0)))
		return float(best) / 255.0
	var grids: Variant = GameUiData.field(w, "coverage")
	if grids is Dictionary and (grids as Dictionary).has(kind):
		var g: Variant = grids[kind]
		var i := w.index(tile.x, tile.y)
		if g is PackedByteArray and (g as PackedByteArray).size() > i:
			return float((g as PackedByteArray)[i]) / 255.0
		if g is PackedFloat32Array and (g as PackedFloat32Array).size() > i:
			return clampf((g as PackedFloat32Array)[i], 0.0, 1.0)
	var best := 0.0
	var p := Vector2(tile) + Vector2(0.5, 0.5)
	for pv in provs:
		var d := p.distance_to(pv["c"])
		var r := float(pv["r"])
		if d <= r:
			best = maxf(best, 1.0 - 0.5 * (d / r))
	return best


static func _coverage(w: World, kind: String, rect: Rect2i, stride: int, img: Image) -> void:
	var provs := providers(w, kind)
	var col: Color = COLORS[kind]
	for y in range(rect.position.y, rect.end.y, stride):
		for x in range(rect.position.x, rect.end.x, stride):
			var v := coverage_at(w, kind, Vector2i(x, y), provs)
			if v > 0.0:
				_px(img, rect, stride, Vector2i(x, y), Color(col, 0.18 + 0.32 * v))
	# Homes: green when served, red when not.
	for tid in World.sorted_ids(w.towns):
		for sid in SimTowns.index(w, tid)["homes"]:
			var h: Structure = w.structures[sid]
			var c := Vector2i(Vector2(h.tile) + Vector2(h.footprint) * 0.5)
			var ok := coverage_at(w, kind, c, provs) > 0.0
			_fill_rect(img, rect, stride, Rect2i(h.tile, h.footprint), Color(GameUiStyle.LEAF_LIGHT, 0.85) if ok else Color(GameUiStyle.BERRY_LIGHT, 0.85))
	for pv in provs:
		var s: Structure = w.structures[int(pv["id"])]
		_fill_rect(img, rect, stride, Rect2i(s.tile, s.footprint), Color(col.lightened(0.3), 0.95))


## Beauty per tile (decoration and paved roads add, industry subtracts).
static func beauty_grid(w: World) -> PackedFloat32Array:
	var grids: Variant = GameUiData.field(w, "beauty")
	if grids is PackedFloat32Array and (grids as PackedFloat32Array).size() == w.size * w.size:
		return grids
	var out := PackedFloat32Array()
	out.resize(w.size * w.size)
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		var b := SimCatalog.building(s.type)
		var val := float(b.get("beauty", 0))
		var reach := 4
		if str(b.get("category", "")) == "industry" and not bool(b.get("storage", false)):
			val = -6.0
			reach = 5
		if val == 0.0:
			continue
		var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5
		for y in range(s.tile.y - reach, s.tile.y + s.footprint.y + reach):
			for x in range(s.tile.x - reach, s.tile.x + s.footprint.x + reach):
				if not w.in_bounds(x, y):
					continue
				var d := c.distance_to(Vector2(x, y) + Vector2(0.5, 0.5))
				var f := clampf(1.0 - d / float(reach + 1), 0.0, 1.0)
				out[w.index(x, y)] += val * f
	return out


static func _heat(w: World, rect: Rect2i, stride: int, img: Image, grid: PackedFloat32Array, full: float, low: Color, high: Color) -> void:
	for y in range(rect.position.y, rect.end.y, stride):
		for x in range(rect.position.x, rect.end.x, stride):
			var v := grid[w.index(x, y)]
			if absf(v) < 0.4:
				continue
			var t := clampf(absf(v) / full, 0.0, 1.0)
			var c := high if v > 0.0 else Color("#7a5a3a")
			_px(img, rect, stride, Vector2i(x, y), Color(low.lerp(c, t), 0.2 + 0.45 * t))


static func _happiness(w: World, rect: Rect2i, stride: int, img: Image) -> void:
	for tid in World.sorted_ids(w.towns):
		var per_home: Dictionary = {}
		for pid in SimTowns.residents(w, tid):
			var p: Person = w.people[pid]
			var hh: Household = w.households.get(p.household_id)
			if hh == null or hh.home_id == 0:
				continue
			var acc: Vector2 = per_home.get(hh.home_id, Vector2.ZERO)
			per_home[hh.home_id] = acc + Vector2(p.happiness, 1)
		for sid in per_home:
			var s: Structure = w.structures[sid]
			var acc: Vector2 = per_home[sid]
			var hp := acc.x / maxf(1.0, acc.y)
			var col := GameUiStyle.mood_color(hp)
			var r := 3
			for y in range(s.tile.y - r, s.tile.y + s.footprint.y + r):
				for x in range(s.tile.x - r, s.tile.x + s.footprint.x + r):
					if not w.in_bounds(x, y):
						continue
					var inside := Rect2i(s.tile, s.footprint).has_point(Vector2i(x, y))
					var d := (Vector2(s.tile) + Vector2(s.footprint) * 0.5).distance_to(Vector2(x, y) + Vector2(0.5, 0.5))
					var a := 0.85 if inside else clampf(0.45 - d * 0.08, 0.0, 0.45)
					if a > 0.02:
						_px(img, rect, stride, Vector2i(x, y), Color(col, a))
	# People sleeping outside: red dots.
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		var hh: Household = w.households.get(p.household_id)
		if p.alive and (hh == null or hh.home_id == 0):
			_px(img, rect, stride, Vector2i(p.pos.round()), Color(GameUiStyle.BERRY_LIGHT, 0.9))


static func _jobs(w: World, rect: Rect2i, stride: int, img: Image) -> void:
	for tid in World.sorted_ids(w.towns):
		for sid in SimTowns.index(w, tid)["workplaces"]:
			var s: Structure = w.structures[sid]
			var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
			var used := SimTowns.workers_of(w, sid)
			var col := GameUiStyle.LEAF_LIGHT if used < slots else GameUiStyle.AMBER_LIGHT
			_fill_rect(img, rect, stride, Rect2i(s.tile, s.footprint), Color(col, 0.85))
			var ring := Rect2i(s.tile - Vector2i(2, 2), s.footprint + Vector2i(4, 4))
			for y in range(ring.position.y, ring.end.y):
				for x in range(ring.position.x, ring.end.x):
					if w.in_bounds(x, y) and not Rect2i(s.tile, s.footprint).has_point(Vector2i(x, y)):
						_px(img, rect, stride, Vector2i(x, y), Color(col, 0.22))


static func _territory(w: World, rect: Rect2i, stride: int, img: Image, player_colors: Callable) -> void:
	var tids := World.sorted_ids(w.towns)
	var cols: Dictionary = {}
	for tid in tids:
		var t: Town = w.towns[tid]
		var c := Color("#e8d8b0")
		if t.founder_player != 0 and player_colors.is_valid():
			c = player_colors.call(t.founder_player)
		cols[tid] = c
	for y in range(rect.position.y, rect.end.y, stride):
		for x in range(rect.position.x, rect.end.x, stride):
			var best := 0
			var best_d := INF
			for tid in tids:
				var t: Town = w.towns[tid]
				var d := Vector2(Vector2i(x, y) - t.center).length_squared()
				if d <= float(t.radius * t.radius) and d < best_d:
					best_d = d
					best = tid
			if best == 0:
				continue
			var t: Town = w.towns[best]
			var edge := sqrt(best_d) > float(t.radius) - 1.5
			_px(img, rect, stride, Vector2i(x, y), Color(cols[best], 0.75 if edge else 0.16))
	# Homes by their residents' strongest devotion (rival gods).
	for tid in tids:
		for sid in SimTowns.index(w, tid)["homes"]:
			var s: Structure = w.structures[sid]
			var sums: Dictionary = {}
			for hid in World.sorted_ids(w.households):
				var hh: Household = w.households[hid]
				if hh.home_id != sid:
					continue
				for p in SimTowns.members(w, hh):
					var dev := GameUiData.devotion(p)
					for god in dev:
						sums[god] = float(sums.get(god, 0.0)) + float(dev[god])
			if sums.is_empty():
				continue
			var top: Variant = null
			var top_v := -1.0
			for god in sums:
				if float(sums[god]) > top_v:
					top_v = float(sums[god])
					top = god
			var col := GameUiStyle.GOLD
			if int(top) != 0 and player_colors.is_valid():
				col = player_colors.call(int(top))
			_fill_rect(img, rect, stride, Rect2i(s.tile, s.footprint), Color(col, 0.9))


## ECON's coverage grids (SimCoverage.grid: origin, size, data 0..255).
static func _econ_coverage(w: World, kind: String, rect: Rect2i, stride: int, img: Image) -> void:
	var col: Color = COLORS[kind]
	for tid in World.sorted_ids(w.towns):
		var g: Dictionary = GameUiData.sim_call("SimCoverage", "grid", [w, int(tid), kind], {})
		var o: Vector2i = g.get("origin", Vector2i.ZERO)
		var sz: Vector2i = g.get("size", Vector2i.ZERO)
		var data: PackedByteArray = g.get("data", PackedByteArray())
		for y in range(0, sz.y, stride):
			for x in range(0, sz.x, stride):
				var i := y * sz.x + x
				if i < data.size() and data[i] > 0:
					_px(img, rect, stride, o + Vector2i(x, y), Color(col, 0.18 + 0.32 * float(data[i]) / 255.0))
		for sid in SimTowns.index(w, int(tid))["homes"]:
			var h: Structure = w.structures[sid]
			var ok := int(GameUiData.sim_call("SimCoverage", "at", [w, int(tid), kind, h.entrance], 0)) > 0 				or int(GameUiData.sim_call("SimCoverage", "at", [w, int(tid), kind, Vector2i(Vector2(h.tile) + Vector2(h.footprint) * 0.5)], 0)) > 0
			_fill_rect(img, rect, stride, Rect2i(h.tile, h.footprint), Color(GameUiStyle.LEAF_LIGHT, 0.85) if ok else Color(GameUiStyle.BERRY_LIGHT, 0.85))
	for pv in providers(w, kind):
		var s: Structure = w.structures[int(pv["id"])]
		_fill_rect(img, rect, stride, Rect2i(s.tile, s.footprint), Color(col.lightened(0.3), 0.95))


## ECON's beauty 0..100 (base 30; 70+ counts as beautiful).
static func _econ_beauty(w: World, rect: Rect2i, stride: int, img: Image) -> void:
	for tid in World.sorted_ids(w.towns):
		var g: Dictionary = GameUiData.sim_call("SimCoverage", "grid", [w, int(tid), "beauty"], {})
		var o: Vector2i = g.get("origin", Vector2i.ZERO)
		var sz: Vector2i = g.get("size", Vector2i.ZERO)
		var data: PackedByteArray = g.get("data", PackedByteArray())
		for y in range(0, sz.y, stride):
			for x in range(0, sz.x, stride):
				var i := y * sz.x + x
				if i >= data.size():
					continue
				var v := float(data[i])
				if absf(v - 30.0) < 4.0:
					continue
				var c: Color
				if v >= 70.0:
					c = Color(COLORS["beauty"], 0.6)
				elif v > 30.0:
					c = Color(Color("#e0a0d8"), 0.15 + 0.35 * (v - 30.0) / 40.0)
				else:
					c = Color(Color("#7a5a3a"), 0.2 + 0.4 * (30.0 - v) / 30.0)
				_px(img, rect, stride, o + Vector2i(x, y), c)
