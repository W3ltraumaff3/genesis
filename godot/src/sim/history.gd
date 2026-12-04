class_name SimHistory
extends RefCounted
## The valley's history for the Book of the Valley and the finale
## (docs/specs/simulation.md §15). `World.events` keeps only the last 200
## entries; this keeps a compact, bounded record of the whole game in
## `World.history`: founders, milestones (founding, stages, landmarks, firsts),
## one era per stage with counts and a few lines per category, the people
## behind feuds and peace, chapter prose and the finale.
##
## Fed by SimEvents.add (one hook), so every stream's events count; the
## categories come from src/data/history.json. Pure and deterministic.

const DATA_PATH := "res://src/data/history.json"
const VERSION := 1
const COMMANDS: Array[String] = ["complete_valley", "book_chapter"]

const REASONS := {
	"already_complete": "The valley is already complete",
	"bad_chapter": "There is no such chapter in the book",
	"bad_text": "The chapter text is empty",
}

static var _data: Dictionary = {}


# --- data ------------------------------------------------------------------------

static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		_data = parsed if parsed is Dictionary else {"categories": {}}
	return _data


static func cfg_i(key: String, fallback: int) -> int:
	return int(data().get(key, fallback))


## History category of an event kind ("" = not recorded).
static func category(kind: String) -> String:
	return str((data().get("categories", {}) as Dictionary).get(kind, ""))


static func is_milestone(cat: String) -> bool:
	return (data().get("milestones", []) as Array).has(cat)


# --- the record ------------------------------------------------------------------

## The history dictionary of a world, created on first use.
static func of(w: World) -> Dictionary:
	var h := w.history
	if int(h.get("v", 0)) != VERSION:
		h["v"] = VERSION
		for k in ["rev", "peak", "peak_tick"]:
			if not h.has(k):
				h[k] = 0
		for k in ["towns", "folk", "prose", "done"]:
			if not (h.get(k) is Dictionary):
				h[k] = {}
		for k in ["ms", "last_insult"]:
			if not (h.get(k) is Array):
				h[k] = []
	return h


static func is_complete(w: World) -> bool:
	return not (record(w).get("done", {}) as Dictionary).is_empty()


## The history to read: the host's own record, or on a client the copy the
## host published (World.history_view).
static func record(w: World) -> Dictionary:
	return w.history if not w.history.is_empty() else w.history_view


## Publishes the record for clients when chapters changed (rev) or a new
## game day began, so the network resends it rarely (simulation.md §15).
## `keep_record`: leave the record untouched (after loading a save, so the
## loaded world hashes exactly like the saved one).
static func publish(w: World, force: bool = false, keep_record: bool = false) -> void:
	var h := w.history
	if h.is_empty():
		return
	var mark := [int(h.get("rev", 0)), w.tick / World.TICKS_PER_DAY]
	if not force and h.get("pub") is Array and (h["pub"] as Array) == mark:
		return
	if not keep_record:
		h["pub"] = mark
	var view := h.duplicate(true)
	view.erase("last_insult")
	w.history_view = view


## A town's record (adds every town the world has and the record lacks).
static func town_record(w: World, town_id: int) -> Dictionary:
	var h := of(w)
	_ensure_towns(w, h)
	return (h["towns"] as Dictionary).get(town_id, {})


static func _ensure_towns(w: World, h: Dictionary) -> void:
	var rec: Dictionary = h["towns"]
	if rec.size() == w.towns.size():
		var same := true
		for tid in w.towns:
			if not rec.has(tid):
				same = false
				break
		if same:
			return
	for tid in World.sorted_ids(w.towns):
		if not rec.has(tid):
			rec[tid] = _new_town(w, w.towns[tid])


static func _new_town(w: World, town: Town) -> Dictionary:
	var founders: Array = []
	var adults: Array = []
	var young: Array = []
	var cutoff := town.founded_tick + World.TICKS_PER_DAY
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.town_id != town.id or p.arrived_tick > cutoff or p.birth_tick > town.founded_tick:
			continue
		(adults if p.stage >= Person.Stage.ADULT else young).append(p)
	for p: Person in adults + young:
		if founders.size() >= cfg_i("max_founders", 8):
			break
		founders.append({"id": p.id, "name": SimEvents.full_name(p)})
	return {"name": town.name, "founded": town.founded_tick, "player": town.founder_player, "founders": founders,
		"stage": town.tier, "peak": town.population, "peak_tick": w.tick, "stage_tick": town.founded_tick, "ms": [],
		"eras": [_new_era(town.tier, town.founded_tick, town.population)]}


static func _new_era(stage: int, from: int, pop: int) -> Dictionary:
	return {"s": stage, "from": from, "to": -1, "pop": pop, "peak": pop, "n": {}, "lines": []}


static func _cut(text: String) -> String:
	var t := clean(text, cfg_i("max_text", 160), false)
	return t


static func _line(e: Dictionary, cat: String) -> Dictionary:
	var ids: Array = []
	for pid in e.get("people", []):
		if ids.size() < 4:
			ids.append(int(pid))
	return {"t": int(e.get("tick", 0)), "k": cat, "x": _cut(str(e.get("text", ""))), "p": ids}


## SimEvents.add hands every new event here (host only).
static func observe(w: World, e: Dictionary) -> void:
	var h := of(w)
	_ensure_towns(w, h)
	_update_peaks(w, h)
	var cat := category(str(e.get("kind", "")))
	if cat.is_empty():
		publish(w)
		return
	_record_event(w, h, e, cat)
	publish(w)


static func _record_event(w: World, h: Dictionary, e: Dictionary, cat: String) -> void:
	var tid := int(e.get("town", 0))
	var rec: Dictionary = (h["towns"] as Dictionary).get(tid, {})
	if rec.is_empty():
		# Valley-wide news (rival gods' win, town 0).
		if is_milestone(cat):
			_add_milestone(h["ms"], e, cat)
		return
	match cat:
		"stage":
			var stage := stage_of(e, int(rec["stage"]) + 1)
			_add_milestone(rec["ms"], e, cat, {"stage": stage})
			if stage > int(rec["stage"]):
				var eras: Array = rec["eras"]
				var last: Dictionary = eras.back()
				if int(last["to"]) < 0:
					last["to"] = w.tick
				var town: Town = w.towns.get(tid)
				eras.append(_new_era(stage, w.tick, town.population if town != null else 0))
				rec["stage"] = stage
				rec["stage_tick"] = w.tick
			h["rev"] = int(h["rev"]) + 1
			return
		"landmark", "founding", "first", "milestone", "complete", "bonus", "research":
			var d: Dictionary = e.get("data", {})
			if cat == "complete" and not is_complete(w):
				# The Great Work stream may raise valley_complete itself.
				_finalize(w, h, tid, int(d.get("by", d.get("player", 0))))
			var extra := {}
			for k in ["landmark", "type", "structure", "bonus", "tech"]:
				if d.has(k) and (d[k] is String or d[k] is int):
					extra[k] = d[k]
			_add_milestone(rec["ms"], e, cat, extra)
			if cat == "landmark" or cat == "bonus":
				h["rev"] = int(h["rev"]) + 1
			return
	var era := _current_era(w, rec, tid)
	var n: Dictionary = era["n"]
	n[cat] = int(n.get(cat, 0)) + 1
	match cat:
		"insult":
			var ppl: Array = e.get("people", [])
			if not ppl.is_empty():
				_folk_add(h, int(ppl[0]), 0)
				h["last_insult"] = [w.tick, int(ppl[0])]
			return
		"feud":
			var li: Array = h["last_insult"]
			var hhs: Array = e.get("households", [])
			if li.size() == 2 and int(li[0]) == w.tick:
				_folk_add(h, int(li[1]), 1)
			elif not hhs.is_empty():
				var head := household_head(w, int(hhs[0]))
				if head != 0:
					_folk_add(h, head, 1)
		"peace":
			for hid in e.get("households", []):
				var head := household_head(w, int(hid))
				if head != 0:
					_folk_add(h, head, 2)
	var quota := int((data().get("era_quota", {}) as Dictionary).get(cat, 0))
	var lines: Array = era["lines"]
	var have := 0
	for l: Dictionary in lines:
		if str(l["k"]) == cat:
			have += 1
	if have < quota:
		lines.append(_line(e, cat))


## The era events are counted in: the open one; after the finale a closed
## last era gets an "after" era (play continues).
static func _current_era(w: World, rec: Dictionary, tid: int) -> Dictionary:
	var eras: Array = rec["eras"]
	var last: Dictionary = eras.back()
	if int(last["to"]) >= 0 and is_complete(w):
		var town: Town = w.towns.get(tid)
		var e := _new_era(int(rec["stage"]), w.tick, town.population if town != null else 0)
		e["after"] = 1
		eras.append(e)
		return e
	return last


static func _add_milestone(ms: Array, e: Dictionary, cat: String, extra: Dictionary = {}) -> void:
	var always := (data().get("always_kept", []) as Array).has(cat)
	if not always:
		if ms.size() >= cfg_i("max_milestones", 60):
			return
		if cat == "first" or cat == "research":
			var same := 0
			for m: Dictionary in ms:
				if str(m["k"]) == cat:
					same += 1
			if same >= cfg_i("max_" + cat, 12):
				return
	var m := {"t": int(e.get("tick", 0)), "k": cat, "x": _cut(str(e.get("text", ""))), "d": extra}
	ms.append(m)


static func _update_peaks(w: World, h: Dictionary) -> void:
	var total := 0
	var rec: Dictionary = h["towns"]
	for tid in rec:
		var town: Town = w.towns.get(tid)
		if town == null:
			continue
		total += town.population
		var r: Dictionary = rec[tid]
		if town.population > int(r["peak"]):
			r["peak"] = town.population
			r["peak_tick"] = w.tick
		var era: Dictionary = (r["eras"] as Array).back()
		if int(era["to"]) < 0 and town.population > int(era["peak"]):
			era["peak"] = town.population
	if total > int(h["peak"]):
		h["peak"] = total
		h["peak_tick"] = w.tick


## Folk counts: slot 0 insults, 1 feuds started, 2 feuds ended. Bounded:
## when full, the entry with the smallest total (then the highest id) goes.
static func _folk_add(h: Dictionary, pid: int, slot: int) -> void:
	var folk: Dictionary = h["folk"]
	if not folk.has(pid):
		if folk.size() >= cfg_i("max_folk", 300):
			var drop := -1
			var low := 1 << 30
			for k in folk:
				var a: Array = folk[k]
				var tot := int(a[0]) + int(a[1]) + int(a[2])
				if tot < low or (tot == low and int(k) > drop):
					low = tot
					drop = int(k)
			folk.erase(drop)
		folk[pid] = [0, 0, 0]
	var arr: Array = folk[pid]
	arr[slot] = int(arr[slot]) + 1


## The eldest living adult of a household (0 = none).
static func household_head(w: World, hid: int) -> int:
	var hh: Household = w.households.get(hid)
	if hh == null:
		return 0
	var best := 0
	var born := 1 << 62
	for mid in hh.member_ids:
		var p: Person = w.people.get(mid)
		if p != null and p.alive and p.stage >= Person.Stage.ADULT and p.birth_tick < born:
			born = p.birth_tick
			best = p.id
	return best


# --- the finale --------------------------------------------------------------------

## Completes the valley once (the Great Work is finished). The Great Work
## stream calls this when `sky_spire` is done; QA uses the system command
## `complete_valley`. Returns {ok, code, reason, stats}.
static func valley_complete(w: World, town_id: int, by_player: int = 0) -> Dictionary:
	var town: Town = w.towns.get(town_id)
	if town == null:
		return SimCommands.fail("no_town")
	if is_complete(w):
		return _fail("already_complete")
	var h := of(w)
	_ensure_towns(w, h)
	_update_peaks(w, h)
	_finalize(w, h, town_id, by_player)
	SimEvents.add(w, "valley_complete", town_id, "%s finished the Great Work: the valley is complete" % town.name,
		[], [], {"town": town_id, "by": by_player})
	publish(w, true)
	return {"ok": true, "code": "", "reason": "", "stats": h["done"]["stats"]}


## Closes every era and stores the finale with its statistics (once).
static func _finalize(w: World, h: Dictionary, town_id: int, by_player: int) -> void:
	for tid in h["towns"]:
		var era: Dictionary = ((h["towns"][tid] as Dictionary)["eras"] as Array).back()
		if int(era["to"]) < 0:
			era["to"] = w.tick
	h["done"] = {"t": w.tick, "town": town_id, "by": by_player, "stats": {}}
	h["done"]["stats"] = SimBook.valley_stats(w)
	h["rev"] = int(h["rev"]) + 1


## Stage index of a stage event: data.tier (int), else data.stage (an index
## or a stage id such as "market_town"), else `fallback`.
static func stage_of(e: Dictionary, fallback: int) -> int:
	var d: Dictionary = e.get("data", {}) if e.get("data") is Dictionary else {}
	for k in ["tier", "stage"]:
		var v: Variant = d.get(k)
		if v is int or v is float:
			return int(v)
		if v is String and SimCatalog.TIER_IDS.has(v):
			return SimCatalog.TIER_IDS.find(v)
	return fallback


# --- commands ----------------------------------------------------------------------

static func handles(type: String) -> bool:
	return COMMANDS.has(type)


static func _fail(code: String) -> Dictionary:
	return {"ok": false, "code": code, "reason": str(REASONS.get(code, SimCommands.REASONS.get(code, code)))}


static func validate_command(w: World, player: int, c: Dictionary) -> Dictionary:
	if player != 0:
		return SimCommands.fail("system_only")
	match str(c.get("type", "")):
		"complete_valley":
			if not w.towns.has(SimCommands.as_int(c.get("town", -1))):
				return SimCommands.fail("no_town")
			if is_complete(w):
				return _fail("already_complete")
		"book_chapter":
			var text := clean(str(c.get("text", "")), cfg_i("prose_max_chars", 1400), true)
			if text.is_empty():
				return _fail("bad_text")
			if not SimBook.chapter_keys(w).has(str(c.get("key", ""))):
				return _fail("bad_chapter")
	return SimCommands.result(true)


static func execute_command(w: World, player: int, c: Dictionary) -> Dictionary:
	match str(c.get("type", "")):
		"complete_valley":
			return valley_complete(w, SimCommands.as_int(c["town"]), player)
		"book_chapter":
			var h := of(w)
			(h["prose"] as Dictionary)[str(c["key"])] = {"x": clean(str(c["text"]), cfg_i("prose_max_chars", 1400), true),
				"t": w.tick}
			h["rev"] = int(h["rev"]) + 1
			publish(w, true)
	return SimCommands.result(true)


## Canonical form of a history command (replay log, network).
static func normalize(c: Dictionary) -> Dictionary:
	var out := {"type": str(c.get("type", ""))}
	if c.has("town"):
		out["town"] = SimCommands.as_int(c["town"])
	if c.has("key"):
		out["key"] = str(c["key"]).left(80)
	if c.has("text"):
		out["text"] = str(c["text"]).left(cfg_i("prose_max_chars", 1400) * 2)
	return out


# --- text ------------------------------------------------------------------------

## Removes control, zero-width and bidi characters, turns BBCode brackets into
## parentheses, collapses spaces (and more than one blank line), and cuts to
## `max_chars` at a sentence or word boundary.
static func clean(s: String, max_chars: int, newlines: bool) -> String:
	var out := ""
	var prev_space := false
	var nl := 0
	for i in s.length():
		var ch := s.unicode_at(i)
		if ch == 10 and newlines:
			nl += 1
			prev_space = false
			continue
		if ch < 32 or ch == 127 or (ch >= 0x200B and ch <= 0x200F) or (ch >= 0x202A and ch <= 0x202E) \
				or (ch >= 0x2066 and ch <= 0x2069) or ch == 0xFEFF:
			ch = 32
		if ch == 32:
			if not prev_space and not out.is_empty() and nl == 0:
				out += " "
			prev_space = true
			continue
		if nl > 0:
			out = out.strip_edges(false, true) + ("\n\n" if nl >= 2 else "\n")
			nl = 0
		if ch == 91:
			ch = 40
		elif ch == 93:
			ch = 41
		out += String.chr(ch)
		prev_space = false
	out = out.strip_edges()
	if out.length() <= max_chars:
		return out
	var cut := out.left(max_chars)
	var best := -1
	for p in [". ", "! ", "? ", ".\n", "!\n", "?\n"]:
		best = maxi(best, cut.rfind(p))
	if best >= max_chars / 2:
		return cut.left(best + 1).strip_edges()
	var sp := cut.rfind(" ")
	return (cut.left(sp) if sp > 0 else cut).strip_edges() + "…"
