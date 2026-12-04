class_name GameUiData
extends RefCounted
## Read-only adapter between the World and the in-game UI.
##
## Everything the panels show goes through here, so one file knows which
## contract fields exist today and which ones SIM-LIFE and ECON add in this
## wave (settler offers, events, alerts, faith income, goals, coverage,
## devotion, petitions, ...). New fields are read defensively (`"x" in obj`)
## and every value has a fallback derived from the contract fields, so the
## panels work before those merges and light up after.

const NEED_ORDER: Array[String] = ["hunger", "energy", "health", "social", "fun", "comfort", "faith"]
const NEED_NAMES := {
	"hunger": "Food", "energy": "Rest", "health": "Health", "social": "Company", "fun": "Fun",
	"comfort": "Comfort", "faith": "Faith",
}
const STAGE_NAMES: Array[String] = ["Baby", "Child", "Teen", "Adult", "Elder"]
## Stage names (index == Town.tier; SimProgress.STAGE_NAMES).
const TIER_NAMES: Array[String] = ["Camp", "Hamlet", "Village", "Market town", "Town", "City", "Industrial city",
	"Electric city", "Metropolis", "Megacity"]
const GOOD_NAMES := {"food": "Food", "wood": "Wood", "stone": "Stone", "tools": "Tools", "goods": "Goods", "bricks": "Bricks",
	"steel": "Steel", "concrete": "Concrete", "coins": "Coins", "faith": "Faith", "clay": "Clay", "ore": "Iron ore",
	"sand": "Sand", "wool": "Wool", "coal": "Coal"}
const PROFESSION_NAMES := {
	"": "No job", "farmer": "Farmer", "woodcutter": "Woodcutter", "builder": "Builder", "miner": "Miner",
	"craftsman": "Craftsman", "merchant": "Merchant", "baker": "Baker", "healer": "Healer", "priest": "Priest",
	"teacher": "Teacher", "hauler": "Hauler",
}
## Status flags shown as icons in the register (plan §5).
const STATUS_GLYPHS := {
	"hungry": "hungry", "sick": "sick", "homeless": "homeless", "unemployed": "briefcase", "grieving": "tear",
	"courting": "heart", "feuding": "swords", "leaving": "exit",
}
const STATUS_TEXT := {
	"hungry": "Hungry", "sick": "Sick", "homeless": "Homeless", "unemployed": "Unemployed", "grieving": "Grieving",
	"courting": "Courting", "feuding": "Feuding", "leaving": "Leaving the valley",
}


static func t(text: String) -> String:
	return TranslationServer.translate(text)


# --- bridge to simulation classes that may not exist yet (ECON) -------------------

static var _scripts: Dictionary = {}


## A global script class by name, or null when the project does not have it.
static func sim_script(name: String) -> GDScript:
	if _scripts.has(name):
		return _scripts[name]
	var s: GDScript = null
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == name:
			s = load(str(c["path"])) as GDScript
			break
	_scripts[name] = s
	return s


## True when `cls.method` exists as a static function.
static func has_sim(cls: String, method: String) -> bool:
	var s := sim_script(cls)
	if s == null:
		return false
	for m in s.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


## Calls a static simulation function; `fallback` when it does not exist.
static func sim_call(cls: String, method: String, args: Array, fallback: Variant = null) -> Variant:
	if not has_sim(cls, method):
		return fallback
	return sim_script(cls).callv(method, args)


## A data file under res://src/data (cached), {} when missing.
static var _data: Dictionary = {}


static func data_file(name: String) -> Dictionary:
	if _data.has(name):
		return _data[name]
	var path := "res://src/data/%s.json" % name
	var d: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			d = parsed
	_data[name] = d
	return d


## Reads a field that may not exist yet (SIM-LIFE / ECON additions).
static func field(obj: Object, name: String, fallback: Variant = null) -> Variant:
	if obj == null or not (name in obj):
		return fallback
	var v: Variant = obj.get(name)
	return fallback if v == null else v


# --- towns ---------------------------------------------------------------------

static func town_ids(w: World) -> Array:
	return World.sorted_ids(w.towns) if w != null else []


## The town a player looks at first: their own, else the first one.
static func default_town(w: World, player: int) -> int:
	if w == null or w.towns.is_empty():
		return 0
	var home := home_town(w, player)
	return home if home != 0 else int(town_ids(w)[0])


## The town a player plays from (`World.player_homes`: own start, or the town
## they joined when the world was full), else the first they founded; 0 = none.
static func home_town(w: World, player: int) -> int:
	if w == null or player == 0:
		return 0
	var homes: Variant = field(w, "player_homes")
	if homes is Dictionary and w.towns.has(int((homes as Dictionary).get(player, 0))):
		return int(homes[player])
	for tid in town_ids(w):
		if (w.towns[tid] as Town).founder_player == player:
			return tid
	return 0


static func tier_name(tier: int) -> String:
	return t(TIER_NAMES[clampi(tier, 0, TIER_NAMES.size() - 1)])


static func building_name(type: String) -> String:
	var b := SimCatalog.building(type)
	return t(str(b.get("name", type.capitalize())))


static func structure_name(w: World, sid: int) -> String:
	var s: Structure = w.structures.get(sid) if w != null else null
	return building_name(s.type) if s != null else ""


## Faith of a god in a town. Co-op gives each god their own pool (ECON:
## `World.faith_pools` / `Town.faith_by_player`); otherwise the town pool.
static func faith_of(w: World, town: Town, player: int) -> float:
	var pools: Variant = field(w, "faith_pools")
	if pools is Dictionary and (pools as Dictionary).has(player):
		return float(pools[player])
	var by: Variant = field(town, "faith_by_player")
	if by is Dictionary and (by as Dictionary).has(player):
		return float(by[player])
	return town.faith if town != null else 0.0


## Faith a god earns per game day from prayer: the faith chip's "+N/day" and
## the Miracles header read only this. Goal rewards and other one-off grants
## are not income; SIM's prayer-only figure (`SimFaith.prayer_income_per_day`)
## is used as soon as it exists, else the rolling income below.
static func faith_income_per_day(w: World, god: int, town: Town = null) -> float:
	if w == null:
		return -1.0
	if has_sim("SimFaith", "prayer_income_per_day"):
		return float(sim_call("SimFaith", "prayer_income_per_day", [w, god]))
	return faith_income(w, town, god)


## Faith income per game day (ECON adds it; -1 = unknown).
static func faith_income(w: World, town: Town, player: int) -> float:
	var v0: Variant = sim_call("SimFaith", "income_per_day", [w, player])
	if v0 != null:
		return float(v0)
	for name in ["faith_income", "faith_per_day"]:
		var v: Variant = field(town, name)
		if v is Dictionary:
			return float((v as Dictionary).get(player, (v as Dictionary).get(0, -1.0)))
		if v != null:
			return float(v)
	if town != null and town.stats.has("faith_per_day"):
		return float(town.stats["faith_per_day"])
	return -1.0


## Soft cap of a god's faith pool (faith_and_goals.md §1b; 0 = unknown).
static func faith_cap(w: World, player: int) -> float:
	if w == null:
		return 0.0
	return SimFaith.cap(w, player)


## Faith fill levels for the HUD: 0 below the full-income line (60 % of the
## cap), 1 while income slows, 2 above the fading line (80 %).
static func faith_level(faith: float, cap: float) -> int:
	if cap <= 0.0:
		return 0
	var fill := faith / cap
	if fill > SimFaith.rv("decay_above", 0.8):
		return 2
	if fill > SimFaith.rv("full_income_below", 0.6):
		return 1
	return 0


## "420 / 950" (just the pool when the cap is unknown).
static func faith_text(faith: float, cap: float) -> String:
	if cap <= 0.0:
		return str(int(faith))
	return "%d / %d" % [int(faith), int(round(cap))]


## Tooltip for the faith display: pool, cap, income and how the reservoir works.
static func faith_tooltip(faith: float, cap: float, income: float) -> String:
	var tip := t("Faith: %d") % int(faith)
	if cap > 0.0:
		tip = t("Faith: %d of a soft cap of %d") % [int(faith), int(round(cap))]
	if income >= 0.0:
		tip += "\n" + t("Income: +%d per day") % int(round(income))
	tip += "\n" + t("Earned when villagers pray at shrines. Spend it on miracles (F).")
	if cap > 0.0:
		tip += "\n" + t("Income slows above 60%% of the cap (%d) and faith above 80%% (%d) slowly fades. Spend it: it is worth more as a miracle than in the pool.") % [
			int(round(cap * SimFaith.rv("full_income_below", 0.6))), int(round(cap * SimFaith.rv("decay_above", 0.8)))]
		tip += "\n" + t("Believers, shrines, chapels and consecrated places raise the cap.")
	return tip


## Ticks left of a town's blessed season (0 = not blessed).
static func blessing_left(w: World, town: Town) -> int:
	if w == null or town == null:
		return 0
	return maxi(0, int(town.stats.get("blessed_until", 0)) - w.tick)


## "2 days" / "5 hours" (whole days from one day up, else hours rounded up).
static func duration_text(ticks: int) -> String:
	if ticks >= World.TICKS_PER_DAY:
		var d := int(round(float(ticks) / float(World.TICKS_PER_DAY)))
		return t("1 day") if d == 1 else t("%d days") % d
	var h := maxi(1, int(ceil(float(ticks) / float(World.TICKS_PER_HOUR))))
	return t("1 hour") if h == 1 else t("%d hours") % h


## "2 days left" / "5 hours left".
static func time_left_text(ticks: int) -> String:
	return t("%s left") % duration_text(ticks)


## Everything the HUD shows for a town (cheap enough for 4 Hz).
static func summary(w: World, town: Town, player: int = 1) -> Dictionary:
	var out := {
		"people": 0, "beds": 0, "housed": 0, "free_beds": 0, "homeless": 0, "food_days": 0.0, "food": 0,
		"wood": 0, "stone": 0, "tools": 0, "coins": 0, "faith": 0.0, "faith_income": -1.0, "faith_cap": 0.0, "happiness": 0.0,
		"attractiveness": 0.0, "tier": 0, "jobs": 0, "workers": 0, "unemployed": 0, "sites": 0, "waiting_sites": 0,
		"children": 0, "elders": 0, "households": 0,
	}
	if w == null or town == null:
		return out
	var idx := SimTowns.index(w, town.id)
	var beds := 0
	for sid in idx["homes"]:
		beds += SimHomes.beds(w.structures[sid])
	var jobs := 0
	for sid in idx["workplaces"]:
		jobs += SimCatalog.job_slots(SimCatalog.building((w.structures[sid] as Structure).type))
	var people := 0
	var housed := 0
	var workers := 0
	var unemployed := 0
	var happy := 0.0
	var children := 0
	var elders := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		people += 1
		happy += p.happiness
		var hh: Household = w.households.get(p.household_id)
		if hh != null and hh.home_id != 0:
			housed += 1
		if p.workplace_id != 0:
			workers += 1
		elif is_unemployed(p):
			unemployed += 1
		if p.stage <= Person.Stage.CHILD:
			children += 1
		elif p.stage == Person.Stage.ELDER:
			elders += 1
	var hh_count := 0
	for hid in w.households:
		var hh: Household = w.households[hid]
		if hh.town_id == town.id and not SimTowns.members(w, hh).is_empty():
			hh_count += 1
	var waiting := 0
	for sid in idx["sites"]:
		if SimConstruction.status_text(w, w.structures[sid]).begins_with("Waiting"):
			waiting += 1
	out["people"] = people
	out["beds"] = beds
	out["housed"] = housed
	out["free_beds"] = maxi(0, beds - housed)
	out["homeless"] = people - housed
	out["food_days"] = town.food_days
	for g in SimCatalog.GOODS:
		out[g] = SimTowns.stock(town, g)
	out["coins"] = town.treasury
	out["faith"] = faith_of(w, town, player)
	out["faith_income"] = faith_income_per_day(w, player, town)
	out["faith_cap"] = faith_cap(w, player)
	out["happiness"] = happy / float(people) if people > 0 else 0.0
	out["attractiveness"] = town.attractiveness
	out["tier"] = town.tier
	out["jobs"] = jobs
	out["workers"] = workers
	out["unemployed"] = unemployed
	out["sites"] = (idx["sites"] as Array).size()
	out["waiting_sites"] = waiting
	out["children"] = children
	out["elders"] = elders
	out["households"] = hh_count
	return out


# --- tiers and goals ----------------------------------------------------------------

## Requirements of the next tier as a checklist:
## [{ "label", "done", "value", "target", "fraction" }].
static func tier_checklist(w: World, town: Town, sm: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w == null or town == null or SimProgress.at_top(town):
		return out
	var tp: Variant = sim_call("SimGoals", "tier_progress", [w, town])
	if tp is Dictionary and (tp as Dictionary).get("requirements") is Array:
		for r in tp["requirements"]:
			if r is Dictionary:
				var have := float(r.get("have", 0))
				var need := float(r.get("need", 1))
				var hv: Variant = r.get("have", 0)
				var text := ("%.1f / %d" % [have, int(need)]) if hv is float else ("%d / %d" % [int(have), int(need)])
				var kind := str(r.get("kind", ""))
				var rid := str(r.get("id", ""))
				if need == 1.0 and (rid.begins_with("building_") or kind == "landmark"):
					text = t("Built") if bool(r.get("ok", false)) else t("Missing")
				elif kind == "tech":
					text = t("Known") if bool(r.get("ok", false)) else t("Not yet")
				elif kind == "coverage":
					text = "%d%% / %d%%" % [int(have), int(need)]
				out.append({"label": t(str(r.get("text", ""))), "done": bool(r.get("ok", false)), "value": text,
					"fraction": clampf(have / need, 0.0, 1.0) if need > 0.0 else 1.0, "kind": kind, "id": rid})
		return out
	var s := sm if not sm.is_empty() else summary(w, town)
	var next := town.tier + 1
	var req: Dictionary = SimProgress.stage_req(next)
	if req.has("people"):
		var target := int(req["people"])
		out.append(_check(t("%d villagers") % target, float(s["people"]), float(target), "%d / %d" % [int(s["people"]), target]))
	if next == Town.Tier.HAMLET:
		out.append(_check(t("Everyone has a home"), 1.0 if int(s["homeless"]) == 0 and int(s["people"]) > 0 else 0.0, 1.0,
			t("%d outside") % int(s["homeless"]) if int(s["homeless"]) > 0 else t("Yes")))
	if req.has("food_days"):
		var fd := float(req["food_days"])
		out.append(_check(t("Food for %d days") % int(fd), float(s["food_days"]), fd, "%.1f / %d" % [float(s["food_days"]), int(fd)]))
	if req.has("happiness"):
		var hp := float(req["happiness"])
		out.append(_check(t("Happiness %d") % int(hp), float(s["happiness"]), hp, "%d / %d" % [int(s["happiness"]), int(hp)]))
	var have: Dictionary = {}
	for sid in SimTowns.index(w, town.id)["all"]:
		var st: Structure = w.structures[sid]
		if st.state == Structure.State.DONE:
			have[st.type] = true
	for b in req.get("buildings", []):
		var ok := have.has(str(b))
		out.append(_check(building_name(str(b)), 1.0 if ok else 0.0, 1.0, t("Built") if ok else t("Missing")))
	return out


static func _check(label: String, value: float, target: float, text: String) -> Dictionary:
	var f := clampf(value / target, 0.0, 1.0) if target > 0.0 else 1.0
	return {"label": label, "done": value >= target, "value": text, "fraction": f}


static func tier_progress(list: Array[Dictionary]) -> float:
	if list.is_empty():
		return 1.0
	var sum := 0.0
	for c in list:
		sum += float(c["fraction"])
	return sum / float(list.size())


## Families (surnames) with living members of three generations in a town.
static func three_generation_families(w: World, town_id: int) -> int:
	var count := 0
	var seen: Dictionary = {}
	for pid in SimTowns.residents(w, town_id):
		var p: Person = w.people[pid]
		if seen.has(p.family_name):
			continue
		var depth := _ancestor_depth(w, p, 0)
		if depth >= 2:
			seen[p.family_name] = true
			count += 1
	return count


static func _ancestor_depth(w: World, p: Person, d: int) -> int:
	if d > 6:
		return d
	var best := d
	for parent_id in p.parent_ids:
		var q: Person = w.people.get(parent_id)
		if q != null and q.alive:
			best = maxi(best, _ancestor_depth(w, q, d + 1))
	return best


## Active milestones: ECON's `Town.goals` when present, else built-in ones.
## [{ "id", "title", "text", "progress" 0..1, "value", "reward", "done" }]
static func goals(w: World, town: Town, sm: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w == null or town == null:
		return out
	var src: Variant = field(town, "goals")
	# ECON: Town.goals = {active, done, progress} with definitions in goals.json.
	if src is Dictionary and (src as Dictionary).has("active"):
		var act: Variant = sim_call("SimGoals", "active", [w, town], [])
		for g in act:
			if g is Dictionary:
				var target := float(g.get("target", 1.0))
				var value := float(g.get("progress", 0.0))
				var vt := ("%.1f / %d" % [value, int(target)]) if target < 10.0 and value != floor(value) else ("%d / %d" % [int(value), int(target)])
				if target <= 1.0 and value > 0.0 and value < 1.0:
					vt = "%d%%" % int(value / maxf(target, 0.001) * 100.0)
				out.append({"id": str(g.get("id", "")), "title": t(str(g.get("text", ""))), "text": "",
					"progress": clampf(value / target, 0.0, 1.0) if target > 0.0 else 0.0, "value": vt,
					"reward": t("+%d faith") % int(g.get("reward", 0)), "done": bool(g.get("done", false))})
		return out
	if src == null:
		src = field(w, "goals")
	if src is Array and not (src as Array).is_empty():
		for g in src:
			if g is Dictionary:
				var d: Dictionary = g
				if d.has("town") and int(d["town"]) != town.id:
					continue
				var target := float(d.get("target", 1.0))
				var value := float(d.get("value", d.get("progress", 0.0)))
				var prog := float(d.get("fraction", value / target if target > 0.0 else 0.0))
				out.append({"id": str(d.get("id", "")), "title": str(d.get("title", d.get("name", ""))),
					"text": str(d.get("text", d.get("desc", ""))), "progress": clampf(prog, 0.0, 1.0),
					"value": str(d.get("value_text", "%d / %d" % [int(value), int(target)])),
					"reward": str(d.get("reward_text", "+%d faith" % int(d.get("reward", 0)) if d.has("reward") else "")),
					"done": bool(d.get("done", prog >= 1.0))})
		return out
	var s := sm if not sm.is_empty() else summary(w, town)
	var homes_water := _homes_covered(w, town, "water")
	var biggest := 0
	for hid in w.households:
		var hh: Household = w.households[hid]
		if hh.town_id == town.id:
			biggest = maxi(biggest, SimTowns.members(w, hh).size())
	var born := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.birth_tick >= town.founded_tick and not p.parent_ids.is_empty():
			born += 1
	var done_work := (SimTowns.index(w, town.id)["workplaces"] as Array).size()
	var builtin := [
		["roof", "Give everyone a roof", "Every villager sleeps in a home.", 1.0 if int(s["homeless"]) == 0 and int(s["people"]) > 0 else float(s["housed"]) / maxf(1.0, float(s["people"])), "%d / %d" % [int(s["housed"]), int(s["people"])], 10],
		["fed", "Feed the hamlet", "Store food for 3 days.", float(s["food_days"]) / 3.0, "%.1f / 3 days" % float(s["food_days"]), 10],
		["water", "Every home has water", "A well within reach of every home.", homes_water.x / maxf(1.0, homes_water.y), "%d / %d homes" % [int(homes_water.x), int(homes_water.y)], 15],
		["work", "Busy hands", "Run 3 workplaces.", float(done_work) / 3.0, "%d / 3" % done_work, 10],
		["twelve", "Twelve souls", "Grow to 12 villagers.", float(s["people"]) / 12.0, "%d / 12" % int(s["people"]), 15],
		["child", "First child born in the valley", "A baby is born to one of your families.", float(mini(born, 1)), "%d / 1" % mini(born, 1), 20],
		["six", "A household with 6 members", "One family grows to six.", float(biggest) / 6.0, "%d / 6" % biggest, 20],
		["thirty", "A real village", "Grow to 30 villagers.", float(s["people"]) / 30.0, "%d / 30" % int(s["people"]), 25],
	]
	for g: Array in builtin:
		var prog := clampf(float(g[3]), 0.0, 1.0)
		out.append({"id": g[0], "title": t(g[1]), "text": t(g[2]), "progress": prog, "value": g[4],
			"reward": t("+%d faith") % int(g[5]), "done": prog >= 1.0})
	return out


## The three goals to show: unfinished first, in order.
static func active_goals(list: Array[Dictionary], count: int = 3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g in list:
		if not bool(g["done"]):
			out.append(g)
			if out.size() >= count:
				break
	return out


## Homes of a town with a coverage kind (x = covered, y = homes).
static func _homes_covered(w: World, town: Town, kind: String) -> Vector2:
	var homes: Array = SimTowns.index(w, town.id)["homes"]
	var providers: Array[Structure] = []
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE and (SimCatalog.building(s.type).get("coverage", {}) as Dictionary).has(kind):
			providers.append(s)
	var covered := 0
	for sid in homes:
		var h: Structure = w.structures[sid]
		var c := Vector2(h.tile) + Vector2(h.footprint) * 0.5
		for pv in providers:
			var r := float((SimCatalog.building(pv.type)["coverage"] as Dictionary)[kind])
			if c.distance_to(Vector2(pv.tile) + Vector2(pv.footprint) * 0.5) <= r:
				covered += 1
				break
	return Vector2(covered, homes.size())


# --- alerts with cause chains (plan §4.3 "every shortage is readable") ---------------

## [{ "id", "severity" ("alert"|"warn"|"info"), "glyph", "title", "chain": [String],
##    "focus": {"kind": "structure"|"person"|"town", "id": int} }]
static func alerts(w: World, town: Town, sm: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w == null or town == null:
		return out
	# ECON's alerts take over when present.
	var src: Variant = field(town, "alerts")
	if src == null:
		src = field(w, "alerts")
	if src is Array:
		for a in src:
			if a is Dictionary:
				var d: Dictionary = a
				if d.has("town") and int(d["town"]) != town.id:
					continue
				var chain: Array = (d.get("chain", d.get("causes", [])) as Array).duplicate()
				if str(d.get("fix", "")) != "":
					chain.append(t("Fix: %s") % str(d["fix"]))
				var title := str(d.get("title", d.get("text", "")))
				# ECON writes the whole chain in one line: "Food for 1.5 days: 2 of 4 farm slots empty; ...".
				if not d.has("title") and title.contains(": ") and not chain.is_empty():
					title = title.split(": ")[0]
				var sev := str(d.get("severity", d.get("level", "warn")))
				if sev == "danger":
					sev = "alert"
				var id := str(d.get("id", d.get("kind", "")))
				out.append({"id": id, "severity": sev, "glyph": str(d.get("glyph", _alert_glyph(id))), "title": title,
					"chain": chain, "focus": d.get("focus", {"kind": "town", "id": town.id})})
		return out
	var s := sm if not sm.is_empty() else summary(w, town)
	var idx := SimTowns.index(w, town.id)
	var people := int(s["people"])
	if people == 0:
		return out
	# Food.
	var fd := float(s["food_days"])
	if fd < 2.0:
		var chain: Array[String] = []
		var fields := 0
		var field_slots := 0
		var farmers := 0
		var field_sites := 0
		for sid in idx["all"]:
			var st: Structure = w.structures[sid]
			if st.type == "farm_field":
				if st.state == Structure.State.DONE:
					fields += 1
					field_slots += SimCatalog.job_slots(SimCatalog.building(st.type))
					farmers += SimTowns.workers_of(w, sid)
				else:
					field_sites += 1
		if fields == 0 and field_sites == 0:
			chain.append(t("No farm field yet: build one under Food"))
		elif fields == 0:
			chain.append(t("The first farm field is still being built"))
		elif farmers < field_slots:
			chain.append(t("%d of %d farm jobs are empty") % [field_slots - farmers, field_slots])
			if int(s["unemployed"]) == 0:
				chain.append(t("Nobody is free to hire"))
				if int(s["free_beds"]) == 0:
					chain.append(t("No free beds, so no new settlers can come"))
		else:
			chain.append(t("%d farmers can't keep up with %d mouths") % [farmers, people])
			chain.append(t("Build another farm field"))
		out.append({"id": "food", "severity": "alert" if fd < 1.0 else "warn", "glyph": "hungry",
			"title": t("Food for %.1f days") % fd, "chain": chain, "focus": {"kind": "town", "id": town.id}})
	# Homes.
	if int(s["homeless"]) > 0:
		var chain: Array[String] = [t("Free beds: %d") % int(s["free_beds"])]
		var home_site := 0
		for sid in idx["sites"]:
			var st: Structure = w.structures[sid]
			if SimCatalog.is_home(SimCatalog.building(st.type)):
				home_site = sid
				break
		if home_site != 0:
			var st: Structure = w.structures[home_site]
			chain.append(t("%s: %s") % [building_name(st.type), t(SimConstruction.status_text(w, st))])
		else:
			chain.append(t("Place a cottage under Homes"))
		out.append({"id": "homes", "severity": "warn", "glyph": "homeless",
			"title": t("%d sleep outside") % int(s["homeless"]), "chain": chain,
			"focus": {"kind": "structure", "id": home_site} if home_site != 0 else {"kind": "town", "id": town.id}})
	# Construction stalled for materials.
	var stalled: Dictionary = {}
	var first_stalled := 0
	for sid in idx["sites"]:
		var st: Structure = w.structures[sid]
		var txt := SimConstruction.status_text(w, st)
		if txt.begins_with("Waiting for "):
			if first_stalled == 0:
				first_stalled = sid
			for part in txt.trim_prefix("Waiting for ").split(", "):
				var bits := part.split(" ")
				if bits.size() == 2:
					stalled[bits[1]] = int(stalled.get(bits[1], 0)) + bits[0].to_int()
	if not stalled.is_empty():
		var chain: Array[String] = []
		var names: Array[String] = []
		for g in stalled:
			names.append("%d %s" % [int(stalled[g]), t(str(g))])
			chain.append(_supply_cause(w, town, str(g)))
		out.append({"id": "materials", "severity": "warn", "glyph": "crate",
			"title": t("Building sites wait for %s") % ", ".join(names), "chain": chain,
			"focus": {"kind": "structure", "id": first_stalled}})
	# Work.
	var open_jobs := int(s["jobs"]) - int(s["workers"])
	if int(s["unemployed"]) > 0 and open_jobs <= 0 and people >= 4:
		out.append({"id": "work", "severity": "info", "glyph": "briefcase",
			"title": t("%d without work") % int(s["unemployed"]),
			"chain": [t("All %d job slots are taken") % int(s["jobs"]), t("Build a workplace (Food or Industry)")],
			"focus": {"kind": "town", "id": town.id}})
	# Happiness.
	if float(s["happiness"]) < 40.0 and people > 0:
		var worst := _worst_needs(w, town)
		var chain: Array[String] = []
		for n in worst:
			chain.append(t("Low %s for many villagers") % t(str(NEED_NAMES.get(n, n))).to_lower())
		out.append({"id": "mood", "severity": "warn" if float(s["happiness"]) >= 25.0 else "alert", "glyph": "frown",
			"title": t("Spirits are low (%d)") % int(s["happiness"]), "chain": chain, "focus": {"kind": "town", "id": town.id}})
	# Leaving households (SIM-LIFE).
	for hid in w.households:
		var hh: Household = w.households[hid]
		if hh.town_id == town.id and household_leaving(hh):
			out.append({"id": "leaving_%d" % hid, "severity": "alert", "glyph": "exit",
				"title": t("The %s family wants to leave") % hh.name,
				"chain": household_mood_reasons(w, hh), "focus": {"kind": "household", "id": hid}})
	return out


static func _alert_glyph(kind: String) -> String:
	match kind:
		"food", "hunger":
			return "hungry"
		"homes", "homeless", "housing":
			return "homeless"
		"materials", "construction":
			return "crate"
		"work", "jobs":
			return "briefcase"
		"mood", "happiness":
			return "frown"
		"leaving", "emigration":
			return "exit"
		"water":
			return "drop"
		"faith":
			return "flame"
		"tools":
			return "tools"
		"wages":
			return "coins"
	return "exclaim"


## Why a good is short: no producer, empty jobs, or simply too slow.
static func _supply_cause(w: World, town: Town, good: String) -> String:
	var producers := 0
	var slots := 0
	var staff := 0
	for sid in SimTowns.index(w, town.id)["all"]:
		var st: Structure = w.structures[sid]
		var b := SimCatalog.building(st.type)
		if str(b.get("produces", "")) == good:
			if st.state == Structure.State.DONE:
				producers += 1
				slots += SimCatalog.job_slots(b)
				staff += SimTowns.workers_of(w, sid)
	var have := SimTowns.stock(town, good)
	var who := {"wood": "woodcutter's lodge", "stone": "quarry", "tools": "workshop", "food": "farm field"}
	if producers == 0:
		return t("%s in stock: %d. No %s yet") % [t(str(GOOD_NAMES.get(good, good))), have, t(str(who.get(good, "producer")))]
	if staff < slots:
		return t("%s in stock: %d. %d of %d jobs empty") % [t(str(GOOD_NAMES.get(good, good))), have, slots - staff, slots]
	return t("%s in stock: %d. Production is on its way") % [t(str(GOOD_NAMES.get(good, good))), have]


static func _worst_needs(w: World, town: Town) -> Array[String]:
	var sums: Dictionary = {}
	var n := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		n += 1
		for k in NEED_ORDER:
			sums[k] = float(sums.get(k, 0.0)) + float(p.needs.get(k, 50.0))
	var pairs: Array = []
	for k in sums:
		pairs.append([float(sums[k]) / maxf(1.0, float(n)), str(k)])
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array[String] = []
	for pr: Array in pairs:
		if float(pr[0]) < 45.0 and out.size() < 3:
			out.append(str(pr[1]))
	return out


# --- people -----------------------------------------------------------------------

static func display_name(p: Person) -> String:
	return "%s %s" % [p.first_name, p.family_name] if p != null else ""


static func age_years(w: World, p: Person) -> int:
	var end_tick := w.tick
	var dt: Variant = field(p, "death_tick")
	if not p.alive and dt != null and int(dt) > 0:
		end_tick = int(dt)
	return int(floor(float(end_tick - p.birth_tick) / float(World.TICKS_PER_DAY * World.DAYS_PER_YEAR)))


static func stage_name(stage: int) -> String:
	return t(STAGE_NAMES[clampi(stage, 0, STAGE_NAMES.size() - 1)])


## Game year (1-based) of a tick.
static func year_of(tick: int) -> int:
	return int(floor(float(tick) / float(World.TICKS_PER_DAY * World.DAYS_PER_YEAR))) + 1


static func is_unemployed(p: Person) -> bool:
	return p.alive and p.workplace_id == 0 and p.profession != "builder" \
		and (p.stage == Person.Stage.ADULT or p.stage == Person.Stage.ELDER)


static func job_text(w: World, p: Person) -> String:
	if p.stage <= Person.Stage.CHILD:
		var school: Variant = field(p, "school_id")
		return t("At school") if school != null and int(school) != 0 else (t("Too young to work") if p.stage == Person.Stage.CHILD else t("Baby"))
	if p.profession == "builder" and p.workplace_id == 0:
		return t("Builder")
	if p.workplace_id != 0:
		return "%s, %s" % [t(str(PROFESSION_NAMES.get(p.profession, p.profession.capitalize()))), structure_name(w, p.workplace_id)]
	return t("No job")


static func home_text(w: World, p: Person) -> String:
	var hh: Household = w.households.get(p.household_id)
	if hh == null or hh.home_id == 0:
		return t("No home")
	return structure_name(w, hh.home_id)


static func household_name(w: World, p: Person) -> String:
	var hh: Household = w.households.get(p.household_id)
	return hh.name if hh != null else ""


## Lowest need: [key, value].
static func top_need(p: Person) -> Array:
	var best := ""
	var low := INF
	for k in NEED_ORDER:
		var v := float(p.needs.get(k, 100.0))
		if v < low:
			low = v
			best = k
	return [best, low]


static func household_leaving(hh: Household) -> bool:
	for name in ["leaving", "emigrating"]:
		var v: Variant = field(hh, name)
		if v != null and bool(v):
			return true
	var lt: Variant = field(hh, "leaving_tick")
	return lt != null and int(lt) > 0


## Status flags (plan §5): hungry, sick, homeless, unemployed, grieving,
## courting, feuding, leaving.
static func status_flags(w: World, p: Person) -> Array[String]:
	var out: Array[String] = []
	if not p.alive:
		return out
	if float(p.needs.get("hunger", 100.0)) < 25.0:
		out.append("hungry")
	var sick: Variant = field(p, "sick")
	if (sick != null and bool(sick)) or float(p.needs.get("health", 100.0)) < 40.0:
		out.append("sick")
	var hh: Household = w.households.get(p.household_id)
	if hh == null or hh.home_id == 0:
		out.append("homeless")
	if is_unemployed(p):
		out.append("unemployed")
	# Grief from SIM-LIFE's temporary mood effects ("Grieving for Ada").
	var effects: Variant = field(p, "mood_effects")
	if effects is Array:
		for e in effects:
			if e is Dictionary and int((e as Dictionary).get("until", 0)) > w.tick:
				var label := str((e as Dictionary).get("label", "")).to_lower()
				if label.begins_with("grieving") or label.begins_with("mourning"):
					out.append("grieving")
					break
	# Courting: hours together with someone while unmarried.
	var rel: Variant = field(p, "relations")
	if p.partner_id == 0 and rel is Dictionary:
		for k in rel:
			var r: Variant = rel[k]
			if r is Dictionary and float((r as Dictionary).get("courtship", 0.0)) > 0.0:
				out.append("courting")
				break
	if household_feuds(w, p.household_id) > 0:
		out.append("feuding")
	var walking: Variant = field(p, "leaving")
	if (hh != null and household_leaving(hh)) or (walking != null and bool(walking)):
		out.append("leaving")
	return out


## Open feuds a household is part of (SIM-LIFE: World.feuds [{id, a, b, ...}]).
static func household_feuds(w: World, hid: int) -> int:
	var feuds: Variant = field(w, "feuds")
	var n := 0
	if feuds is Array and hid != 0:
		for f in feuds:
			if f is Dictionary and (int((f as Dictionary).get("a", 0)) == hid or int((f as Dictionary).get("b", 0)) == hid):
				n += 1
	return n


## A readable blocker from the simulation ("Waiting for a home with room to marry Ada").
static func status_note(p: Person) -> String:
	return str(field(p, "status_note", ""))


static func needs_attention(w: World, p: Person) -> bool:
	if p.happiness < 40.0:
		return true
	var flags := status_flags(w, p)
	for f in ["hungry", "sick", "homeless", "leaving", "grieving"]:
		if f in flags:
			return true
	return float(top_need(p)[1]) < 20.0


## Happiness breakdown: SIM's own reasons when present, else derived from
## the needs and situation. [{ "text", "value" (signed points) }], biggest first.
static func happiness_reasons(w: World, p: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for name in ["happiness_reasons", "mood_reasons", "reasons"]:
		var v: Variant = field(p, name)
		if v is Array and not (v as Array).is_empty():
			for r in v:
				if r is Dictionary:
					out.append({"text": str(r.get("text", r.get("label", ""))), "value": float(r.get("value", r.get("delta", 0.0)))})
				elif r is Array and (r as Array).size() >= 2:
					out.append({"text": str(r[1]), "value": float(r[0])})
			_sort_reasons(out)
			return out
		if v is Dictionary and not (v as Dictionary).is_empty():
			for k in v:
				out.append({"text": str(k), "value": float(v[k])})
			_sort_reasons(out)
			return out
	var texts := {
		"hunger": ["Well fed", "Hungry"], "energy": ["Well rested", "Exhausted"], "health": ["Healthy", "Unwell"],
		"social": ["Good company", "Lonely"], "fun": ["Enjoying life", "Bored"], "comfort": ["Comfortable", "Uncomfortable"],
		"faith": ["At peace with the gods", "Spiritually restless"],
	}
	for k in NEED_ORDER:
		var v := float(p.needs.get(k, 50.0))
		var delta := (v - 55.0) * 0.22
		if absf(delta) >= 2.0:
			var pair: Array = texts[k]
			out.append({"text": t(str(pair[0] if delta > 0.0 else pair[1])), "value": roundf(delta)})
	var hh: Household = w.households.get(p.household_id)
	if hh == null or hh.home_id == 0:
		out.append({"text": t("Sleeping outside"), "value": -10.0})
	else:
		out.append({"text": t("Has a home"), "value": 4.0})
	if is_unemployed(p):
		out.append({"text": t("No work to do"), "value": -4.0})
	_sort_reasons(out)
	return out


static func _sort_reasons(list: Array[Dictionary]) -> void:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return absf(float(a["value"])) > absf(float(b["value"])))


## Devotion per god (SIM-LIFE/ECON: Person.devotion {player_id: 0..100}).
static func devotion(p: Person) -> Dictionary:
	var v: Variant = field(p, "devotion")
	if v is Dictionary:
		return v
	if v is float or v is int:
		return {0: float(v)}
	return {}


static func children_of(w: World, pid: int) -> Array[int]:
	var out: Array[int] = []
	var p: Person = w.people.get(pid)
	var listed: Variant = field(p, "child_ids")
	if listed is PackedInt32Array or listed is Array:
		for c in listed:
			out.append(int(c))
		return out
	for qid in World.sorted_ids(w.people):
		var q: Person = w.people[qid]
		if pid in q.parent_ids:
			out.append(qid)
	return out


static func siblings_of(w: World, p: Person) -> Array[int]:
	var out: Array[int] = []
	if p.parent_ids.is_empty():
		return out
	for qid in World.sorted_ids(w.people):
		var q: Person = w.people[qid]
		if q.id == p.id:
			continue
		for par in p.parent_ids:
			if par in q.parent_ids:
				out.append(qid)
				break
	return out


## Relationships (SIM-LIFE): {other_id: {affection, trust, ...}} or {other_id: float}.
## Returns [{ "id", "kind" ("friend"|"rival"|"feud"|"partner"), "value" }] strongest first.
static func bonds(w: World, p: Person, limit: int = 8) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rel: Variant = field(p, "relations")
	if rel == null or (rel is Dictionary and (rel as Dictionary).is_empty()):
		rel = field(p, "relationships")
	if rel == null:
		rel = field(p, "bonds")
	if rel is Dictionary:
		for k in rel:
			var other := int(k)
			if not w.people.has(other):
				continue
			var v: Variant = rel[k]
			var aff := 0.0
			var res := 0.0
			var kind := ""
			if v is Dictionary:
				aff = float((v as Dictionary).get("affection", 0.0))
				res = float((v as Dictionary).get("resentment", 0.0))
				kind = str((v as Dictionary).get("kind", ""))
			else:
				aff = float(v)
			if kind == "":
				if other == p.partner_id:
					kind = "partner"
				elif aff >= SimCatalog.balf("social.friend_affection", 60.0):
					kind = "friend"
				elif res >= SimCatalog.balf("social.rival_resentment", 50.0) and aff < SimCatalog.balf("social.rival_affection", 20.0):
					kind = "rival"
					aff = -res
				elif p.partner_id == 0 and v is Dictionary and float((v as Dictionary).get("courtship", 0.0)) > 0.0:
					kind = "sweetheart"
			if kind != "":
				out.append({"id": other, "kind": kind, "value": aff})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return absf(float(a["value"])) > absf(float(b["value"])))
	if out.size() > limit:
		out.resize(limit)
	return out


# --- households ---------------------------------------------------------------------

static func pantry_days(w: World, hh: Household) -> float:
	var n := SimTowns.members(w, hh).size()
	if n == 0:
		return 0.0
	var town: Town = w.towns.get(hh.town_id)
	var per := SimTowns.daily_food_need(w, town) / maxf(1.0, float(SimTowns.residents(w, hh.town_id).size())) if town != null else 2.0
	return float(hh.pantry.get("food", 0)) / maxf(0.1, per * float(n))


## A household is short of food only when its pantry and the town's stock
## are both low: villagers eat from the stock whenever the pantry is empty,
## and before the market opens nobody keeps pantries full.
static func pantry_short(w: World, hh: Household) -> bool:
	var town: Town = w.towns.get(hh.town_id)
	var town_days := town.food_days if town != null else 0.0
	return pantry_days(w, hh) < 1.0 and town_days < SimEconData.f("economy.alerts.food_warn_days", 3.0)


## Why a household feels the way it does (SIM-LIFE's reasons when present).
static func household_mood_reasons(w: World, hh: Household) -> Array[String]:
	for name in ["mood_reasons", "reasons", "leave_reasons"]:
		var v: Variant = field(hh, name)
		if v is Array and not (v as Array).is_empty():
			var out: Array[String] = []
			for r in v:
				out.append(str(r.get("text", r)) if r is Dictionary else str(r))
			return out
	var out: Array[String] = []
	if hh.home_id == 0:
		out.append(t("No home of their own"))
	if pantry_short(w, hh):
		out.append(t("Pantry almost empty"))
	var members := SimTowns.members(w, hh)
	var worst := ""
	var low := INF
	for k in NEED_ORDER:
		var sum := 0.0
		for p in members:
			sum += float(p.needs.get(k, 50.0))
		var avg := sum / maxf(1.0, float(members.size()))
		if avg < low:
			low = avg
			worst = k
	if low < 45.0 and worst != "":
		out.append(t("Missing %s") % t(str(NEED_NAMES.get(worst, worst))).to_lower())
	if hh.mood >= 65.0:
		out.append(t("Content with life"))
	return out


# --- time ----------------------------------------------------------------------------

## "Year 2, day 3" (no seasons: plan §1).
static func date_text(tick: int) -> String:
	var day_total := tick / World.TICKS_PER_DAY
	return t("Year %d, day %d") % [day_total / World.DAYS_PER_YEAR + 1, day_total % World.DAYS_PER_YEAR + 1]


static func clock_text(tick: int) -> String:
	var m := tick % World.TICKS_PER_DAY
	return "%02d:%02d" % [m / 60, m % 60]


## Part of the day for the clock icon: night, dawn, day, dusk.
static func day_part(tick: int) -> String:
	var h := float(tick % World.TICKS_PER_DAY) / 60.0
	if h < 5.0 or h >= 21.5:
		return "night"
	if h < 8.0:
		return "dawn"
	if h < 18.5:
		return "day"
	return "dusk"
