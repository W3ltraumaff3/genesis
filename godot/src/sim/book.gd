class_name SimBook
extends RefCounted
## The Book of the Valley (docs/specs/simulation.md §15): chapters assembled
## from World.history and the people of the world, each with fact lines (for
## the chronicler's prompt and the reader's left page) and a deterministic,
## templated fallback prose. Pure and read-only: works on the host and on a
## client's replica, never changes the world.

const TPD := World.TICKS_PER_DAY
const ERA_OF_STAGE: Array[String] = ["medieval", "medieval", "medieval", "medieval", "medieval", "early_modern",
	"industrial", "electric", "modern", "modern"]
const NUMBERS: Array[String] = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
	"eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]
## Milestone kinds in the order an era's prose tells them.
const MS_ORDER: Array[String] = ["founding", "landmark", "bonus", "milestone", "complete", "research", "first", "stage"]
const LINE_ART := {"birth": "birth", "death": "funeral", "wedding": "wedding", "feud": "feud", "peace": "feud",
	"miracle": "petition", "prayer": "petition", "settlers": "arrival", "festival": "festival"}


# --- reading the record --------------------------------------------------------------

## A read-only view of the history: the world's record plus towns it has not
## recorded yet (a fresh world, an old save). Never written back.
static func view(w: World) -> Dictionary:
	var h: Dictionary = SimHistory.record(w).duplicate(true)
	for k in ["towns", "folk", "prose", "done"]:
		if not (h.get(k) is Dictionary):
			h[k] = {}
	if not (h.get("ms") is Array):
		h["ms"] = []
	for k in ["rev", "peak", "peak_tick"]:
		h[k] = int(h.get(k, 0))
	var towns: Dictionary = h["towns"]
	for tid in World.sorted_ids(w.towns):
		if not towns.has(tid):
			towns[tid] = SimHistory._new_town(w, w.towns[tid])
	return h


static func day_of(tick: int) -> int:
	return tick / TPD + 1


static func year_of(tick: int) -> int:
	return tick / (TPD * World.DAYS_PER_YEAR) + 1


static func stage_name(s: int) -> String:
	if s >= 0 and s < SimCatalog.TIER_IDS.size():
		return SimCatalog.TIER_IDS[s].replace("_", " ")
	return "stage %d" % (s + 1)


static func era_id(s: int) -> String:
	return ERA_OF_STAGE[clampi(s, 0, ERA_OF_STAGE.size() - 1)]


static func num(n: int) -> String:
	return NUMBERS[n] if n >= 0 and n < NUMBERS.size() else str(n)


static func plural(n: int, one: String, many: String) -> String:
	return "%s %s" % [num(n), one if n == 1 else many]


const ORDINALS: Array[String] = ["zeroth", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth",
	"ninth", "tenth", "eleventh", "twelfth"]


static func ordinal(n: int) -> String:
	if n >= 0 and n < ORDINALS.size():
		return ORDINALS[n]
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


## "five days" below a year, else "three years".
static func span_text(days: int) -> String:
	if days < World.DAYS_PER_YEAR:
		return plural(maxi(1, days), "day", "days")
	return plural(days / World.DAYS_PER_YEAR, "year", "years")


## "that single day" / "those six days".
static func _those(days: int) -> String:
	return "that single day" if days <= 1 else "those %s" % plural(days, "day", "days")


## Founders as families: "the Wren, Mason and Miller families" (or names).
static func founders_phrase(founders: Array) -> String:
	var fams: Array = []
	for f: Dictionary in founders:
		var parts := str(f["name"]).split(" ", false)
		var sur := parts[parts.size() - 1] if parts.size() > 1 else ""
		if not sur.is_empty() and not fams.has(sur):
			fams.append(sur)
	if fams.size() >= 2:
		return "the %s families" % _join_names(fams)
	var names: Array = []
	for f: Dictionary in founders.slice(0, 3):
		names.append(str(f["name"]))
	if names.is_empty():
		return "a handful of settlers"
	return _join_names(names) + (" and their kin" if founders.size() > 3 else "")


static func player_name(w: World, pid: int) -> String:
	for p in w.players:
		if int(p.get("id", 0)) == pid:
			var n := str(p.get("name", "")).strip_edges()
			if not n.is_empty():
				return SimHistory.clean(n, 32, false)
	return "the god" if pid <= 0 else "God %d" % pid


static func _pick(key: String, options: Array) -> String:
	return str(options[posmod(key.md5_text().substr(0, 7).hex_to_int(), options.size())])


static func _lower_first(s: String) -> String:
	return s.left(1).to_lower() + s.substr(1) if not s.is_empty() else s


static func _sentence(s: String) -> String:
	var t := s.strip_edges()
	if t.is_empty():
		return t
	if not (t.ends_with(".") or t.ends_with("!") or t.ends_with("?")):
		t += "."
	return t.left(1).to_upper() + t.substr(1)


static func _join_names(names: Array) -> String:
	if names.is_empty():
		return ""
	if names.size() == 1:
		return str(names[0])
	return ", ".join(names.slice(0, names.size() - 1)) + " and " + str(names.back())


static func lifespan_years(w: World, p: Person) -> int:
	var end := p.death_tick if not p.alive and p.death_tick >= 0 else w.tick
	return maxi(0, (end - p.birth_tick) / (TPD * World.DAYS_PER_YEAR))


## Generation of every person (founders and settlers 1, their children 2 ...).
static func generations(w: World) -> Dictionary:
	var gen := {}
	for pid in w.person_ids():
		_gen(w, pid, gen, 0)
	return gen


static func _gen(w: World, pid: int, gen: Dictionary, depth: int) -> int:
	if gen.has(pid):
		return int(gen[pid])
	var p: Person = w.people.get(pid)
	if p == null:
		return 0
	var best := 0
	if depth < 64:
		for par in p.parent_ids:
			best = maxi(best, _gen(w, par, gen, depth + 1))
	gen[pid] = best + 1
	return best + 1


static func _children(w: World) -> Dictionary:
	var kids := {}
	for pid in w.person_ids():
		for par in (w.people[pid] as Person).parent_ids:
			kids[par] = int(kids.get(par, 0)) + 1
	return kids


# --- statistics ---------------------------------------------------------------------

static func _sum_counts(h: Dictionary) -> Dictionary:
	var total := {}
	for tid in h["towns"]:
		for era: Dictionary in (h["towns"][tid] as Dictionary)["eras"]:
			var n: Dictionary = era["n"]
			for k in n:
				total[k] = int(total.get(k, 0)) + int(n[k])
	return total


## The valley's statistics now (the finale stores a copy in history.done).
static func valley_stats(w: World) -> Dictionary:
	var h := view(w)
	var alive := 0
	for pid in w.people:
		if (w.people[pid] as Person).alive:
			alive += 1
	var peak := maxi(int(h["peak"]), alive)
	var gen := generations(w)
	var gens := 0
	for pid in gen:
		gens = maxi(gens, int(gen[pid]))
	var c := _sum_counts(h)
	var landmarks := 0
	for tid in h["towns"]:
		for m: Dictionary in (h["towns"][tid] as Dictionary)["ms"]:
			if str(m["k"]) == "landmark":
				landmarks += 1
	var stages := {}
	for tid in World.sorted_ids(w.towns):
		stages[tid] = (w.towns[tid] as Town).tier
	# Miracles per god from the host's replay log (clients have none).
	var by_player := {}
	for entry in w.command_log:
		var t := str((entry["cmd"] as Dictionary).get("type", ""))
		if SimPowers.TYPES.has(t) or (t == "answer_petition" and not bool((entry["cmd"] as Dictionary).get("decline", false))):
			var pl := int(entry["player"])
			by_player[pl] = int(by_player.get(pl, 0)) + 1
	var devotees := {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive:
			var g := SimFaith.congregation(w, p)
			if g != 0:
				devotees[g] = int(devotees.get(g, 0)) + 1
	var players: Array = []
	for pl in w.players:
		var id := int(pl.get("id", 0))
		var towns: Array = []
		for tid in World.sorted_ids(w.towns):
			var t: Town = w.towns[tid]
			if t.founder_player == id or int(w.player_homes.get(id, 0)) == tid:
				towns.append(t.name)
		players.append({"id": id, "name": player_name(w, id), "towns": towns, "devotees": int(devotees.get(id, 0)),
			"faith": int(round(float(w.faith_pools.get(id, 0.0)))), "miracles": int(by_player.get(id, 0))})
	var days := w.tick / TPD
	return {"days": days, "years": days / World.DAYS_PER_YEAR, "towns": w.towns.size(), "population": alive,
		"peak": peak, "peak_tick": int(h["peak_tick"]), "people_ever": w.people.size(), "generations": gens,
		"births": int(c.get("birth", 0)), "deaths": int(c.get("death", 0)), "weddings": int(c.get("wedding", 0)),
		"feuds": int(c.get("feud", 0)), "peace": int(c.get("peace", 0)), "landmarks": landmarks, "stages": stages,
		"miracles": int(c.get("miracle", 0)) + int(c.get("wrath", 0)), "prayers": int(c.get("prayer", 0)),
		"miracles_known": not w.command_log.is_empty(), "players": players}


# --- the plan of chapters ---------------------------------------------------------------

## Chapter stubs in book order: {key, kind, town, era (index), surname}.
static func plan(w: World, h: Dictionary = {}) -> Array[Dictionary]:
	if h.is_empty():
		h = view(w)
	var out: Array[Dictionary] = [{"key": "valley", "kind": "valley", "town": 0}]
	for tid in _towns_in_order(w, h):
		var rec: Dictionary = h["towns"][tid]
		var eras: Array = rec["eras"]
		for i in eras.size():
			var era: Dictionary = eras[i]
			if i > 0 and int(era["to"]) == int(era["from"]) and (era["lines"] as Array).is_empty():
				continue   # a stage passed in the same hour as the next one
			out.append({"key": "era:%d:%d" % [tid, i], "kind": "era", "town": tid, "era": i})
		for name in families(w, tid, rec):
			out.append({"key": "family:%d:%s" % [tid, name], "kind": "family", "town": tid, "surname": name})
	out.append({"key": "lives", "kind": "lives", "town": 0})
	var c := _sum_counts(h)
	if int(c.get("miracle", 0)) + int(c.get("wrath", 0)) + int(c.get("prayer", 0)) > 0:
		out.append({"key": "miracles", "kind": "miracles", "town": 0})
	if not (h["done"] as Dictionary).is_empty():
		out.append({"key": "epilogue", "kind": "epilogue", "town": int(h["done"].get("town", 0))})
	return out


static func chapter_keys(w: World) -> Array[String]:
	var out: Array[String] = []
	for s in plan(w):
		out.append(str(s["key"]))
	return out


static func _towns_in_order(w: World, h: Dictionary) -> Array:
	var ids: Array = (h["towns"] as Dictionary).keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool:
		var fa := int(h["towns"][a]["founded"])
		var fb := int(h["towns"][b]["founded"])
		return fa < fb or (fa == fb and int(a) < int(b)))
	return ids


## The families a town's book tells: the founders' surnames first, then the
## largest lineages (people ever recorded with that surname in the town).
static func families(w: World, tid: int, rec: Dictionary) -> Array[String]:
	var counts := {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.town_id == tid and not p.family_name.is_empty():
			counts[p.family_name] = int(counts.get(p.family_name, 0)) + 1
	var out: Array[String] = []
	var limit := SimHistory.cfg_i("families_per_town", 4)
	for f: Dictionary in rec.get("founders", []):
		var parts := str(f["name"]).split(" ", false)
		var sur := parts[parts.size() - 1] if parts.size() > 1 else ""
		if not sur.is_empty() and counts.has(sur) and not out.has(sur) and out.size() < limit:
			out.append(sur)
	var rest: Array = counts.keys()
	rest.sort_custom(func(a: Variant, b: Variant) -> bool:
		return int(counts[a]) > int(counts[b]) or (int(counts[a]) == int(counts[b]) and str(a) < str(b)))
	for sur in rest:
		if out.size() >= limit:
			break
		if not out.has(str(sur)) and int(counts[sur]) >= 2:
			out.append(str(sur))
	return out


# --- assembly -----------------------------------------------------------------------------

## The whole book: {title, subtitle, complete, stats, chapters: [chapter]}.
static func assemble(w: World) -> Dictionary:
	var h := view(w)
	var ctx := _context(w, h)
	var chapters: Array[Dictionary] = []
	for stub in plan(w, h):
		chapters.append(_chapter(w, h, ctx, stub))
	var done: Dictionary = h["done"]
	var names: Array = []
	for tid in _towns_in_order(w, h):
		names.append(str(h["towns"][tid]["name"]))
	var stats: Dictionary = done.get("stats", {}) if not done.is_empty() else valley_stats(w)
	return {"title": "The Book of the Valley", "subtitle": "The chronicle of %s · %s" % [_join_names(names),
		span_text(int(stats.get("days", 0)))], "complete": not done.is_empty(), "stats": stats, "chapters": chapters}


## One chapter by key ({} when the book has no such chapter).
static func chapter(w: World, key: String) -> Dictionary:
	var h := view(w)
	for stub in plan(w, h):
		if str(stub["key"]) == key:
			return _chapter(w, h, _context(w, h), stub)
	return {}


static func _context(w: World, h: Dictionary) -> Dictionary:
	return {"gen": generations(w), "kids": _children(w)}


static func _chapter(w: World, h: Dictionary, ctx: Dictionary, stub: Dictionary) -> Dictionary:
	var ch: Dictionary
	match str(stub["kind"]):
		"valley":
			ch = _valley(w, h)
		"era":
			ch = _era(w, h, int(stub["town"]), int(stub["era"]))
		"family":
			ch = _family(w, h, ctx, int(stub["town"]), str(stub["surname"]))
		"lives":
			ch = _lives(w, h, ctx)
		"miracles":
			ch = _miracles(w, h)
		_:
			ch = _epilogue(w, h)
	ch["key"] = str(stub["key"])
	ch["kind"] = str(stub["kind"])
	ch["town"] = int(stub["town"])
	var prose: Dictionary = (h["prose"] as Dictionary).get(ch["key"], {})
	ch["stale"] = _stale(h, stub, prose)
	if not prose.is_empty() and not str(prose.get("x", "")).is_empty():
		ch["prose"] = str(prose["x"])
		ch["source"] = "chronicle"
	else:
		ch["prose"] = ch["fallback"]
		ch["source"] = "written"
	return ch


## Whether a chapter needs (new) chronicle prose.
static func _stale(h: Dictionary, stub: Dictionary, prose: Dictionary) -> bool:
	var done := not (h["done"] as Dictionary).is_empty()
	match str(stub["kind"]):
		"era":
			var era: Dictionary = h["towns"][int(stub["town"])]["eras"][int(stub["era"])]
			return int(era["to"]) >= 0 and prose.is_empty()
		"family":
			var rec: Dictionary = h["towns"][int(stub["town"])]
			if int(rec["stage_tick"]) <= int(rec["founded"]) and not done:
				return false   # wait for the first stage-up
			return prose.is_empty() or int(prose.get("t", 0)) < int(rec["stage_tick"]) \
				or (done and int(prose.get("t", 0)) < int(h["done"]["t"]))
		_:
			return done and (prose.is_empty() or int(prose.get("t", 0)) < int(h["done"]["t"]))


## Chapter keys that need chronicle prose, in the order the scribe writes
## them: closed eras, then (after the finale) epilogue, lives, miracles and
## the valley, then families written before their town's last stage-up.
static func pending_prose(w: World) -> Array[String]:
	var h := view(w)
	var first: Array[String] = []
	var finale: Array[String] = []
	var fams: Array[String] = []
	for stub in plan(w, h):
		var key := str(stub["key"])
		var prose: Dictionary = (h["prose"] as Dictionary).get(key, {})
		if not _stale(h, stub, prose):
			continue
		match str(stub["kind"]):
			"era":
				first.append(key)
			"family":
				fams.append(key)
			_:
				finale.append(key)
	var order := ["epilogue", "lives", "miracles", "valley"]
	finale.sort_custom(func(a: String, b: String) -> bool: return order.find(a) < order.find(b))
	return first + finale + fams


# --- chapters ---------------------------------------------------------------------------

static func _art(ids: Array) -> Array[String]:
	var out: Array[String] = []
	for i in ids:
		out.append(str(i))
	out.append("book_of_the_valley")
	return out


static func _valley(w: World, h: Dictionary) -> Dictionary:
	var facts: Array[String] = []
	var towns := _towns_in_order(w, h)
	var names: Array = []
	for tid in towns:
		var rec: Dictionary = h["towns"][tid]
		names.append(str(rec["name"]))
		facts.append("%s was founded on day %d by followers of %s" % [rec["name"], day_of(int(rec["founded"])),
			player_name(w, int(rec["player"]))])
	var mode := {"coop": "Several gods watched over the valley together", "rivals": "Rival gods competed for the valley's faith"}
	if mode.has(w.mode):
		facts.append(str(mode[w.mode]))
	var stats := valley_stats(w)
	facts.append("The record spans %d days (%s)" % [int(stats["days"]), span_text(int(stats["days"]))])
	facts.append("%s were recorded in the register" % plural(int(stats["people_ever"]), "soul", "souls"))
	if int(stats["generations"]) > 1:
		facts.append("%s lived in the valley" % plural(int(stats["generations"]), "generation", "generations"))
	var k := "valley:%d" % w.seed
	var p1 := _pick(k + "a", [
		"This is the book of the valley, kept so that none of its people are forgotten.",
		"Here begins the book of the valley, written for those who come after.",
		"What follows is the story of a valley and the families who made it home."])
	var p2 := "It tells of %s, %s, of the families who settled there, of their weddings and quarrels, their births and their graves, and of the gods who answered their prayers." % [
		"the town of " + str(names[0]) if names.size() == 1 else "the towns of " + _join_names(names),
		"over %s" % span_text(int(stats["days"])) if int(stats["days"]) > 0 else "from its first days"]
	var p3 := "In all, %s were written into the register and %s lived side by side." % [
		plural(int(stats["people_ever"]), "soul", "souls"), plural(maxi(1, int(stats["generations"])), "generation", "generations")]
	return {"title": "The Book of the Valley", "subtitle": _join_names(names), "facts": facts,
		"fallback": "%s %s\n\n%s" % [p1, p2, p3], "art": _art(["book_of_the_valley"]), "portraits": []}


static func _lines_of(era: Dictionary, cats: Array) -> Array:
	var out: Array = []
	for l: Dictionary in era["lines"]:
		if cats.has(str(l["k"])):
			out.append(l)
	return out


static func _era(w: World, h: Dictionary, tid: int, idx: int) -> Dictionary:
	var rec: Dictionary = h["towns"][tid]
	var era: Dictionary = rec["eras"][idx]
	var town_name := str(rec["name"])
	var s := int(era["s"])
	var from := int(era["from"])
	var to := int(era["to"])
	var closed := to >= 0
	var end := to if closed else w.tick
	var n: Dictionary = era["n"]
	var after := int(era.get("after", 0)) == 1
	var title := ""
	if after:
		title = "After the Great Work"
	elif idx == 0:
		title = "The founding of %s" % town_name
	else:
		title = "%s becomes a %s" % [town_name, stage_name(s)]
	var subtitle := "%s · day %d%s" % [town_name, day_of(from), " to day %d" % day_of(end) if end > from else ""]
	if not closed:
		subtitle = "%s · since day %d" % [town_name, day_of(from)]
	var facts: Array[String] = ["Town: %s" % town_name, "Stage: %s" % stage_name(s),
		"From day %d to day %d (%s)%s" % [day_of(from), day_of(end), plural(maxi(1, (end - from) / TPD), "day", "days"),
		"" if closed else ", still going on"]]
	var founders: Array = rec.get("founders", [])
	var portraits: Array = []
	if idx == 0:
		var fn: Array = []
		for f: Dictionary in founders:
			fn.append(str(f["name"]))
			if portraits.size() < SimHistory.cfg_i("portraits_per_chapter", 4) and w.people.has(int(f["id"])):
				portraits.append(int(f["id"]))
		if not fn.is_empty():
			facts.append("Founders: %s" % _join_names(fn))
		facts.append("Founding god: %s" % player_name(w, int(rec["player"])))
	var labels := {"birth": ["child was born", "children were born"], "wedding": ["wedding", "weddings"],
		"death": ["death", "deaths"], "feud": ["feud began", "feuds began"], "peace": ["feud ended in peace", "feuds ended in peace"],
		"miracle": ["miracle", "miracles"], "wrath": ["act of divine wrath", "acts of divine wrath"],
		"prayer": ["prayer was answered", "prayers were answered"], "settlers": ["family of settlers arrived", "families of settlers arrived"],
		"departure": ["family left", "families left"], "festival": ["festival", "festivals"], "goal": ["goal reached", "goals reached"]}
	for cat in ["birth", "wedding", "death", "settlers", "departure", "feud", "peace", "miracle", "wrath", "prayer", "festival", "goal"]:
		var c := int(n.get(cat, 0))
		if c > 0:
			facts.append("%d %s" % [c, labels[cat][0] if c == 1 else labels[cat][1]])
	var ms_lines: Array = []
	var dated: Array = []
	for m: Dictionary in rec["ms"]:
		var t := int(m["t"])
		if t >= from and (t < end or (not closed and t <= end) or (t == end and str(m["k"]) == "complete")) \
				and not (str(m["k"]) == "stage" and t == from and idx > 0):
			if str(m["k"]) != "founding" or idx == 0:
				ms_lines.append([MS_ORDER.find(str(m["k"])), str(m["x"])])
				dated.append([t, str(m["x"])])
	for l: Dictionary in era["lines"]:
		dated.append([int(l["t"]), str(l["x"])])
	dated.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	# Prose tells the big things first: landmarks, bonuses, wins, research.
	ms_lines.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for i in ms_lines.size():
		ms_lines[i] = ms_lines[i][1]
	for e in dated:
		facts.append("Day %d: %s" % [day_of(int(e[0])), e[1]])
	for l: Dictionary in era["lines"]:
		for pid in l["p"]:
			if portraits.size() < SimHistory.cfg_i("portraits_per_chapter", 4) and w.people.has(int(pid)) and not portraits.has(int(pid)):
				portraits.append(int(pid))
	var pop0 := int(era["pop"])
	var pop1 := int(era["peak"])
	if pop1 > pop0:
		facts.append("Population grew from %d to %d" % [pop0, pop1])
	# Fallback prose.
	var k := "era:%d:%d:%d" % [w.seed, tid, idx]
	var paras: Array[String] = []
	var p: Array[String] = []
	if after:
		p.append(_pick(k + "o", ["After the Great Work was finished, life in %s went on." % town_name,
			"The Great Work stood finished, and %s went on living in its shadow." % town_name]))
	elif idx == 0:
		var who := founders_phrase(founders)
		p.append(_pick(k + "o", [
			"%s began on day %d, when %s unloaded their wagon in the valley." % [town_name, day_of(from), who],
			"On day %d %s lit the first fire of %s." % [day_of(from), who, town_name],
			"It was day %d when %s chose this place and named it %s." % [day_of(from), who, town_name]]))
		p.append(_pick(k + "g", ["They prayed to %s, and %s listened." % [player_name(w, int(rec["player"])), player_name(w, int(rec["player"]))],
			"%s watched over them from the first night." % player_name(w, int(rec["player"]))]))
	else:
		p.append(_pick(k + "o", [
			"On day %d %s became a %s." % [day_of(from), town_name, stage_name(s)],
			"By day %d %s had grown into a %s." % [day_of(from), town_name, stage_name(s)],
			"Day %d marked a new age: %s was now a %s." % [day_of(from), town_name, stage_name(s)]]))
	var b := int(n.get("birth", 0))
	var wd := int(n.get("wedding", 0))
	var d := int(n.get("death", 0))
	var days := maxi(1, (end - from) / TPD)
	var span := plural(days, "day", "days")
	if b + wd + d > 0:
		var parts: Array = []
		if b > 0:
			parts.append(plural(b, "child was born", "children were born"))
		if wd > 0:
			parts.append(plural(wd, "couple married", "couples married"))
		if d > 0:
			parts.append(plural(d, "soul was laid to rest", "souls were laid to rest"))
		var lead := "On that single day " if days <= 1 else _pick(k + "c", ["In those %s " % span, "Over %s " % span, "During these %s " % span])
		p.append(_sentence(lead + _join_names(parts)))
	else:
		p.append(_pick(k + "c", ["No child was born and no one was buried in %s." % _those(days),
			"The register of births and burials stayed quiet in %s." % _those(days)]))
	paras.append(" ".join(p))
	p = []
	for line in ms_lines.slice(0, 4):
		# Event texts may end in a hint for the player ("! Choose its bonus").
		p.append(_sentence(str(line).split("! ")[0]))
	for l in _lines_of(era, ["wedding", "birth", "settlers"]).slice(0, 3):
		p.append(_sentence(str(l["x"])))
	if not p.is_empty():
		paras.append(" ".join(p))
	p = []
	var feuds := _lines_of(era, ["feud"])
	var peace := _lines_of(era, ["peace"])
	if not feuds.is_empty():
		p.append(_pick(k + "f", ["Not all was peace: ", "There were quarrels too: ", "Tempers ran hot: "]) + _lower_first(_sentence(str(feuds[0]["x"]))))
	if not peace.is_empty():
		p.append(_pick(k + "p", ["In time, ", "At last, ", "Later, "]) + _lower_first(_sentence(str(peace[0]["x"]))))
	var mir := _lines_of(era, ["miracle", "wrath", "prayer"])
	var mc := int(n.get("miracle", 0)) + int(n.get("wrath", 0))
	if mc > 0:
		var first_m := "" if mir.is_empty() else " " + _sentence(str(mir[0]["x"]))
		p.append(_pick(k + "m", ["The god's hand was seen %s." % ("once" if mc == 1 else plural(mc, "time", "times")),
			"People counted %s." % ("a miracle" if mc == 1 else plural(mc, "miracle", "miracles"))]) + first_m)
	var deaths := _lines_of(era, ["death"])
	if not deaths.is_empty():
		p.append(_pick(k + "d", ["The valley mourned: ", "Among those laid to rest: "]) + _lower_first(_sentence(str(deaths[0]["x"]))))
	if not p.is_empty():
		paras.append(" ".join(p))
	if closed and pop1 > pop0:
		paras.append(_pick(k + "e", ["When the era ended, %s counted %d people, where there had been %d." % [town_name, pop1, pop0],
			"From %d people the town had grown to %d." % [pop0, pop1]]))
	elif not closed:
		paras.append(_pick(k + "e", ["This chapter is still being written.", "The story of these days is not over yet."]))
	var art: Array = ["arrival"] if idx == 0 else ["stage_up_" + era_id(s), "tierup"]
	if after:
		art = ["great_work"]
	return {"title": title, "subtitle": subtitle, "facts": facts, "fallback": "\n\n".join(paras), "art": _art(art),
		"portraits": portraits}


static func _family(w: World, h: Dictionary, ctx: Dictionary, tid: int, surname: String) -> Dictionary:
	var rec: Dictionary = h["towns"][tid]
	var members: Array[Person] = []
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.town_id == tid and p.family_name == surname:
			members.append(p)
	var gen: Dictionary = ctx["gen"]
	var kids: Dictionary = ctx["kids"]
	var living := 0
	var g_lo := 1 << 30
	var g_hi := 0
	var married := 0
	var born_here := 0
	var eldest: Person = null
	var oldest: Person = null
	var youngest: Person = null
	var most_kids: Person = null
	for p in members:
		var g := int(gen.get(p.id, 1))
		g_lo = mini(g_lo, g)
		g_hi = maxi(g_hi, g)
		if p.alive:
			living += 1
			if eldest == null or p.birth_tick < eldest.birth_tick:
				eldest = p
			if youngest == null or p.birth_tick > youngest.birth_tick:
				youngest = p
		if p.partner_id != 0:
			married += 1
		if not p.parent_ids.is_empty():
			born_here += 1
		if oldest == null or lifespan_years(w, p) > lifespan_years(w, oldest):
			oldest = p
		if int(kids.get(p.id, 0)) > 0 and (most_kids == null or int(kids.get(p.id, 0)) > int(kids.get(most_kids.id, 0))):
			most_kids = p
	var gens := maxi(1, g_hi - g_lo + 1) if not members.is_empty() else 1
	var founders: Array = []
	for f: Dictionary in rec.get("founders", []):
		if str(f["name"]).ends_with(" " + surname):
			founders.append(str(f["name"]))
	var town_name := str(rec["name"])
	var facts: Array[String] = ["Family: the %s family of %s" % [surname, town_name]]
	if not founders.is_empty():
		facts.append("Among the founders: %s" % _join_names(founders))
	facts.append("%d people of this name in the register, %d living, %d at rest" % [members.size(), living, members.size() - living])
	facts.append("%s of the family" % plural(gens, "generation", "generations"))
	if born_here > 0:
		facts.append("%d born in the valley" % born_here)
	if married > 0:
		facts.append("%d married" % married)
	if eldest != null:
		facts.append("Eldest living: %s, aged %d" % [SimEvents.full_name(eldest), lifespan_years(w, eldest)])
	if oldest != null and not oldest.alive:
		facts.append("Longest life: %s, who died aged %d (%s)" % [SimEvents.full_name(oldest), lifespan_years(w, oldest),
			oldest.death_cause if not oldest.death_cause.is_empty() else "in time"])
	if most_kids != null:
		facts.append("Most children: %s, with %d" % [SimEvents.full_name(most_kids), int(kids.get(most_kids.id, 0))])
	var quarrels: Array = []
	var peace: Array = []
	for era: Dictionary in rec["eras"]:
		for l: Dictionary in era["lines"]:
			var x := str(l["x"])
			if x.contains(surname):
				if str(l["k"]) == "feud":
					quarrels.append(x)
				elif str(l["k"]) == "peace":
					peace.append(x)
				elif l["k"] in ["wedding", "birth", "death"]:
					facts.append("Day %d: %s" % [day_of(int(l["t"])), x])
	for x in quarrels.slice(0, 2):
		facts.append("Feud: %s" % x)
	for x in peace.slice(0, 2):
		facts.append("Peace: %s" % x)
	var portraits: Array = []
	for p in [_first_founder(w, rec, surname), eldest, oldest, youngest, most_kids]:
		if p != null and not portraits.has(p.id) and portraits.size() < SimHistory.cfg_i("portraits_per_chapter", 4):
			portraits.append(p.id)
	# Fallback prose.
	var k := "family:%d:%d:%s" % [w.seed, tid, surname]
	var paras: Array[String] = []
	var p1: Array[String] = []
	if not founders.is_empty():
		p1.append(_pick(k + "o", ["The %s family came with the founders of %s: %s." % [surname, town_name, _join_names(founders)],
			"%s were among the first to settle %s, and the %s name has been part of the town ever since." % [_join_names(founders), town_name, surname]]))
	else:
		p1.append(_pick(k + "o", ["The %s family made its home in %s." % [surname, town_name],
			"In %s the %s name became a familiar one." % [town_name, surname]]))
	p1.append("The register lists %s of the name across %s; %s." % [plural(members.size(), "person", "people"),
		plural(gens, "generation", "generations"), "%s still living" % num(living) if living != 1 else "one still living"])
	paras.append(" ".join(p1))
	var p2: Array[String] = []
	if most_kids != null and int(kids.get(most_kids.id, 0)) >= 2:
		p2.append(_pick(k + "k", ["%s raised %s." % [SimEvents.full_name(most_kids), plural(int(kids.get(most_kids.id, 0)), "child", "children")],
			"%s's house was never quiet: %s grew up there." % [most_kids.first_name, plural(int(kids.get(most_kids.id, 0)), "child", "children")]]))
	if oldest != null and not oldest.alive and lifespan_years(w, oldest) > 0:
		p2.append(_pick(k + "l", ["%s lived to %d, longer than anyone else of the name." % [SimEvents.full_name(oldest), lifespan_years(w, oldest)],
			"Of them all, %s lived longest, %s." % [oldest.first_name, plural(lifespan_years(w, oldest), "year", "years")]]))
	if eldest != null and eldest != oldest:
		p2.append("Today %s, at %d, is the eldest of the family." % [SimEvents.full_name(eldest), lifespan_years(w, eldest)])
	if not p2.is_empty():
		paras.append(" ".join(p2))
	var p3: Array[String] = []
	if not quarrels.is_empty():
		p3.append(_pick(k + "f", ["The family had its quarrels. ", "Not every neighbour was a friend. "]) + _sentence(str(quarrels[0])))
	if not peace.is_empty():
		p3.append(_sentence(str(peace[0])))
	if married > 0 and p3.is_empty():
		p3.append(_pick(k + "w", ["Their weddings joined them to the other families of %s." % town_name,
			"Through marriage the %s name is tied to half the town." % surname]))
	if not p3.is_empty():
		paras.append(" ".join(p3))
	return {"title": "The %s family" % surname, "subtitle": town_name, "facts": facts, "fallback": "\n\n".join(paras),
		"art": _art(["wedding", "birth"]), "portraits": portraits}


static func _first_founder(w: World, rec: Dictionary, surname: String) -> Person:
	for f: Dictionary in rec.get("founders", []):
		if str(f["name"]).ends_with(" " + surname):
			return w.people.get(int(f["id"]))
	return null


## The notable lives of the whole valley.
static func notables(w: World, h: Dictionary, ctx: Dictionary) -> Dictionary:
	var kids: Dictionary = ctx["kids"]
	var out := {}
	var best_age := -1
	var best_kids := 0
	var best_dev := -1.0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		var age := lifespan_years(w, p)
		if age > best_age:
			best_age = age
			out["longest"] = p.id
		if int(kids.get(p.id, 0)) > best_kids:
			best_kids = int(kids.get(p.id, 0))
			out["children"] = p.id
		var dev := 0.0
		for g in p.devotion:
			dev = maxf(dev, float(p.devotion[g]))
		if dev > best_dev + 0.001 and dev > 0.0:
			best_dev = dev
			out["devoted"] = p.id
	var folk: Dictionary = h["folk"]
	var ids: Array = folk.keys()
	ids.sort()
	var best_f := 0
	var best_p := 0
	for pid in ids:
		if not w.people.has(int(pid)):
			continue
		var a: Array = folk[pid]
		var f := int(a[1]) * 3 + int(a[0])
		if f > best_f:
			best_f = f
			out["feuds"] = int(pid)
		if int(a[2]) > best_p:
			best_p = int(a[2])
			out["peace"] = int(pid)
	return out


static func _lives(w: World, h: Dictionary, ctx: Dictionary) -> Dictionary:
	var nb := notables(w, h, ctx)
	var kids: Dictionary = ctx["kids"]
	var facts: Array[String] = []
	var paras: Array[String] = []
	var portraits: Array = []
	var k := "lives:%d" % w.seed
	var folk: Dictionary = h["folk"]
	for role in ["longest", "children", "devoted", "feuds", "peace"]:
		if not nb.has(role):
			continue
		var p: Person = w.people.get(int(nb[role]))
		if p == null:
			continue
		var name := SimEvents.full_name(p)
		var town: Town = w.towns.get(p.town_id)
		var of_town := " of %s" % town.name if town != null else ""
		var fact := ""
		var line := ""
		match role:
			"longest":
				var age := lifespan_years(w, p)
				fact = "Longest life: %s%s, %s" % [name, of_town, ("died aged %d" % age) if not p.alive else ("aged %d and still living" % age)]
				line = _pick(k + "a", ["No one in the valley lived longer than %s%s, who %s." % [name, of_town,
					("reached %d" % age) if not p.alive else ("is %d and still going" % age)],
					"%s%s saw more seasons than anyone: %s." % [name, of_town, plural(age, "year", "years")]])
			"children":
				var c := int(kids.get(p.id, 0))
				fact = "Most children: %s%s, with %d" % [name, of_town, c]
				line = _pick(k + "c", ["%s raised %s, more than anyone else in the valley." % [name, plural(c, "child", "children")],
					"The largest brood belonged to %s: %s." % [name, plural(c, "child", "children")]])
			"devoted":
				var dev := 0.0
				var god := 0
				for g in World.sorted_ids(p.devotion):
					if float(p.devotion[g]) > dev:
						dev = float(p.devotion[g])
						god = int(g)
				fact = "Most devoted: %s%s, faithful to %s (%d of 100)" % [name, of_town, player_name(w, god), int(dev)]
				line = _pick(k + "d", ["None prayed more faithfully than %s, whose devotion to %s never wavered." % [name, player_name(w, god)],
					"%s kept the faith of %s above all others." % [name, player_name(w, god)]])
			"feuds":
				var a: Array = folk.get(p.id, [0, 0, 0])
				fact = "Feud-starter: %s%s (%d insults, %d feuds started)" % [name, of_town, int(a[0]), int(a[1])]
				line = _pick(k + "f", ["%s had a sharp tongue: %s and %s began with them." % [name, plural(int(a[0]), "insult", "insults"),
					plural(int(a[1]), "feud", "feuds")], "Where there was a quarrel, %s was rarely far away." % name])
			"peace":
				var a2: Array = folk.get(p.id, [0, 0, 0])
				fact = "Peacemaker: %s%s (%d feuds ended)" % [name, of_town, int(a2[2])]
				line = _pick(k + "p", ["%s mended more feuds than anyone: %s ended in peace." % [name, plural(int(a2[2]), "feud", "feuds")],
					"When families quarrelled, it was often %s's household that made peace first." % name])
		facts.append(fact)
		paras.append(line)
		if not portraits.has(p.id) and portraits.size() < SimHistory.cfg_i("portraits_per_chapter", 4):
			portraits.append(p.id)
	if paras.is_empty():
		paras.append("The valley is young; its notable lives are still being lived.")
	var text := " ".join(paras.slice(0, 3))
	if paras.size() > 3:
		text += "\n\n" + " ".join(paras.slice(3))
	return {"title": "Notable lives", "subtitle": "Remembered by the whole valley", "facts": facts, "fallback": text,
		"art": _art(["funeral", "wedding"]), "portraits": portraits}


static func _miracles(w: World, h: Dictionary) -> Dictionary:
	var c := _sum_counts(h)
	var facts: Array[String] = []
	var mir := int(c.get("miracle", 0))
	var wrath := int(c.get("wrath", 0))
	var pr := int(c.get("prayer", 0))
	if mir > 0:
		facts.append("%d miracles" % mir)
	if wrath > 0:
		facts.append("%d acts of divine wrath" % wrath)
	if pr > 0:
		facts.append("%d prayers answered" % pr)
	var samples: Array = []
	var seen := {}
	for tid in _towns_in_order(w, h):
		for era: Dictionary in h["towns"][tid]["eras"]:
			for l: Dictionary in era["lines"]:
				if l["k"] in ["miracle", "wrath", "prayer"] and not seen.has(str(l["x"])):
					seen[str(l["x"])] = true
					samples.append(l)
	for l in samples.slice(0, 10):
		facts.append("Day %d: %s" % [day_of(int(l["t"])), l["x"]])
	var k := "miracles:%d" % w.seed
	var paras: Array[String] = []
	paras.append(_pick(k + "o", ["The gods were not silent in the valley.", "The people of the valley did not pray in vain."])
		+ " " + _sentence("%s %s" % [_pick(k + "n", ["They counted", "The register counts"]), _join_names(_count_parts(mir, wrath, pr))]))
	var p: Array[String] = []
	for l in samples.slice(0, 4):
		p.append(_sentence(str(l["x"])))
	if not p.is_empty():
		paras.append(" ".join(p))
	if wrath > 0:
		paras.append(_pick(k + "w", ["Not every sign was gentle, and the people learned to fear as well as to love.",
			"Some remembered the god's anger longer than its gifts."]))
	return {"title": "Miracles and prayers", "subtitle": "What the gods did", "facts": facts, "fallback": "\n\n".join(paras),
		"art": _art(["prayer_answered", "petition"]), "portraits": []}


static func _count_parts(mir: int, wrath: int, pr: int) -> Array:
	var parts: Array = []
	if mir > 0:
		parts.append(plural(mir, "miracle", "miracles"))
	if wrath > 0:
		parts.append(plural(wrath, "act of wrath", "acts of wrath"))
	if pr > 0:
		parts.append(plural(pr, "answered prayer", "answered prayers"))
	return parts


static func _epilogue(w: World, h: Dictionary) -> Dictionary:
	var done: Dictionary = h["done"]
	var stats: Dictionary = done.get("stats", {})
	var tid := int(done.get("town", 0))
	var town_name := str((h["towns"] as Dictionary).get(tid, {}).get("name", "the valley"))
	var t := int(done.get("t", w.tick))
	var facts: Array[String] = ["The Great Work was finished in %s on day %d, in the %s year" % [town_name, day_of(t), ordinal(year_of(t))],
		"Peak population: %d" % int(stats.get("peak", 0)), "Generations: %d" % int(stats.get("generations", 1)),
		"Births %d, weddings %d, deaths %d" % [int(stats.get("births", 0)), int(stats.get("weddings", 0)), int(stats.get("deaths", 0))],
		"Landmarks raised: %d" % int(stats.get("landmarks", 0)), "Miracles: %d" % int(stats.get("miracles", 0))]
	for pl: Dictionary in stats.get("players", []):
		facts.append("%s: %d devotees, %d faith" % [pl.get("name", ""), int(pl.get("devotees", 0)), int(pl.get("faith", 0))])
	var k := "epilogue:%d" % w.seed
	var paras: Array[String] = []
	paras.append(_pick(k + "o", [
		"On day %d, in the %s year of the valley, the last stone of the Great Work was set in %s, and the whole valley came to see it." % [day_of(t), ordinal(year_of(t)), town_name],
		"In the %s year of the valley, on day %d, %s finished the Great Work. Bells rang in every street." % [ordinal(year_of(t)), day_of(t), town_name]]))
	var seen_parts: Array = []
	for pair in [["births", "birth", "births"], ["weddings", "wedding", "weddings"], ["deaths", "funeral", "funerals"]]:
		if int(stats.get(pair[0], 0)) > 0:
			seen_parts.append(plural(int(stats.get(pair[0], 0)), pair[1], pair[2]))
	var p2 := "Across %s the valley had seen %s." % [plural(maxi(1, int(stats.get("generations", 1))), "generation", "generations"),
		_join_names(seen_parts) if not seen_parts.is_empty() else "quiet years"]
	p2 += " At its height %s lived here" % plural(int(stats.get("peak", 0)), "soul", "people")
	var lm := int(stats.get("landmarks", 0))
	p2 += (", and they raised %s that will outlast them all." % plural(lm, "landmark", "landmarks")) if lm > 0 else "."
	paras.append(p2)
	paras.append(_pick(k + "e", ["The book ends here, but the valley does not. Tomorrow the bakers will bake and the children will run, and someone will begin a new page.",
		"Here the chronicler lays down the pen. The valley lives on."]))
	return {"title": "The Great Work", "subtitle": "%s · day %d" % [town_name, day_of(t)], "facts": facts,
		"fallback": "\n\n".join(paras), "art": _art(["great_work"]), "portraits": []}


# --- export --------------------------------------------------------------------------------

## The book as Markdown (export to a file).
static func to_markdown(book: Dictionary) -> String:
	var out: Array[String] = ["# %s" % book.get("title", "The Book of the Valley"), "", "*%s*" % book.get("subtitle", ""), ""]
	var stats: Dictionary = book.get("stats", {})
	if not stats.is_empty():
		out.append("%s · peak population %d · %s · %s" % [plural(maxi(1, int(stats.get("years", 0))), "year", "years"),
			int(stats.get("peak", 0)), plural(maxi(1, int(stats.get("generations", 1))), "generation", "generations"),
			plural(int(stats.get("landmarks", 0)), "landmark", "landmarks")])
		out.append("")
	out.append("## Contents")
	out.append("")
	var i := 1
	for ch: Dictionary in book.get("chapters", []):
		out.append("%d. %s" % [i, ch.get("title", "")])
		i += 1
	for ch: Dictionary in book.get("chapters", []):
		out.append("")
		out.append("## %s" % ch.get("title", ""))
		if not str(ch.get("subtitle", "")).is_empty():
			out.append("")
			out.append("*%s*" % ch.get("subtitle", ""))
		out.append("")
		out.append(str(ch.get("prose", "")))
		var facts: Array = ch.get("facts", [])
		if not facts.is_empty():
			out.append("")
			for f in facts:
				out.append("- %s" % f)
	out.append("")
	return "\n".join(out)
