class_name BubblePicker
extends RefCounted
## Which villagers say something on the map right now (ui.md §11). Pure:
## reads the (replica) world, the villagers the view sees on screen and a
## real-time clock in seconds; keeps the active bubbles. Sources are things
## that actually happen: two people together (chat, gossip, flirt, grumble)
## and fresh events (insults, feuds, miracles, prayers, thanks, a dream come
## true, a newborn, a wedding). Rules: a few bubbles at once, one per person,
## a cooldown per person, a gap between new bubbles, events before chats,
## the selected villager first.

const MAX_VISIBLE := 3
const PERSON_COOLDOWN_S := 25.0
const MIN_GAP_S := 1.5
const LIFE_S := 5.0
const LIFE_MAX_S := 7.0
const EVENT_MAX_AGE_TICKS := 2 * World.TICKS_PER_HOUR
## Real seconds an event waits for its speaker to come on screen.
const EVENT_WAIT_S := 30.0
const CHAT_RANGE := 2.5
const WITNESS_RANGE := 12.0
const MAX_CHARS := 90
const CHAT_ACTIONS: Array[String] = ["socialize", "rest", "pray", "play", "festival", "idle", "eat"]

var max_visible := MAX_VISIBLE
## Active bubbles: {pid, other, kind, key, text, born, life}.
var active: Array[Dictionary] = []
## Event bubbles waiting for their speaker: {pid, other, kind, key, text, about, until, rank}.
var pending: Array[Dictionary] = []
var _seen_event := -1
var _last_spoke: Dictionary = {}
var _last_new := -1000.0


func reset() -> void:
	active.clear()
	pending.clear()
	_seen_event = -1
	_last_spoke.clear()
	_last_new = -1000.0


## Is `pid` speaking right now?
func speaking(pid: int) -> bool:
	for b in active:
		if int(b["pid"]) == pid:
			return true
	return false


## One selection pass. `visible`: person id -> distance in metres of the
## villagers on screen (already distance-limited by the view). `selected`:
## the focused villager (0 = none). `line_fn(key, kind, speaker, other,
## fallback, about) -> String` may replace the template (the host's AI cache).
func step(w: World, now: float, visible: Dictionary, selected: int = 0, line_fn: Callable = Callable()) -> void:
	if w == null:
		return
	# Bubbles end after their life or when the speaker left the screen.
	var keep: Array[Dictionary] = []
	for b in active:
		if now - float(b["born"]) < float(b["life"]) and visible.has(int(b["pid"])):
			keep.append(b)
	active = keep
	_collect_events(w, now)
	if active.size() >= max_visible or now - _last_new < MIN_GAP_S:
		return
	var cands: Array[Dictionary] = []
	var still: Array[Dictionary] = []
	for e in pending:
		if now > float(e["until"]):
			continue
		still.append(e)
		if visible.has(int(e["pid"])):
			cands.append(e)
	pending = still
	for c in _chats(w, visible):
		cands.append(c)
	var best: Dictionary = {}
	var best_rank := -INF
	for c in cands:
		var pid := int(c["pid"])
		if speaking(pid) or (c.has("other") and speaking(int(c["other"]))):
			continue
		if now - float(_last_spoke.get(pid, -1000.0)) < PERSON_COOLDOWN_S:
			continue
		var rank := float(c["rank"]) - float(visible.get(pid, 0.0))
		if pid == selected or int(c.get("other", 0)) == selected:
			rank += 10000.0
		if rank > best_rank:
			best_rank = rank
			best = c
	if best.is_empty():
		return
	pending.erase(best)
	var text := str(best["text"])
	if line_fn.is_valid():
		text = str(line_fn.call(str(best["key"]), str(best["kind"]), int(best["pid"]), int(best.get("other", 0)), text,
			str(best.get("about", ""))))
	text = _clip(text)
	if text == "":
		return
	var b := {"pid": int(best["pid"]), "other": int(best.get("other", 0)), "kind": best["kind"], "key": best["key"], "text": text,
		"born": now, "life": clampf(LIFE_S + 0.03 * float(text.length()), LIFE_S, LIFE_MAX_S)}
	active.append(b)
	_last_spoke[int(b["pid"])] = now
	_last_new = now


## Refreshes the text of an active bubble (an AI line arrived meanwhile).
func retext(line_fn: Callable) -> void:
	if not line_fn.is_valid():
		return
	for b in active:
		var t := _clip(str(line_fn.call(str(b["key"]), str(b["kind"]), int(b["pid"]), int(b["other"]), str(b["text"]), "")))
		if t != "":
			b["text"] = t


static func _clip(text: String) -> String:
	var t := " ".join(text.strip_edges().split(" ", false))
	if t.length() > MAX_CHARS:
		t = t.left(MAX_CHARS - 1).strip_edges() + "…"
	return t


static func _first(w: World, hid: int) -> int:
	var hh: Household = w.households.get(hid)
	if hh == null:
		return 0
	var p := SimPetitions.eldest_adult(w, hh)
	if p == null:
		for m in SimTowns.members(w, hh):
			return m.id
		return 0
	return p.id


static func _name(w: World, pid: int) -> String:
	var p: Person = w.people.get(pid)
	return p.first_name if p != null else ""


static func _quoted(text: String) -> String:
	var a := text.find("\"")
	var b := text.rfind("\"")
	return text.substr(a + 1, b - a - 1) if a >= 0 and b > a else ""


## New events become pending bubbles (only events younger than two game hours).
func _collect_events(w: World, now: float) -> void:
	if _seen_event < 0:
		_seen_event = w.next_event_id - 1   # don't replay the past when the view starts
		return
	if w.events.is_empty():
		return
	var last_id := int(w.events[-1]["id"])
	for i in range(w.events.size() - 1, -1, -1):
		var e: Dictionary = w.events[i]
		if int(e["id"]) <= _seen_event:
			break
		if w.tick - int(e.get("tick", 0)) > EVENT_MAX_AGE_TICKS:
			continue
		for b in from_event(w, e):
			b["until"] = now + EVENT_WAIT_S
			pending.append(b)
	_seen_event = last_id
	while pending.size() > 24:
		pending.pop_front()


## Bubbles an event gives: [{pid, other, kind, key, text, about, rank}].
static func from_event(w: World, e: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var people: Array = e.get("people", [])
	var hhs: Array = e.get("households", [])
	var data: Dictionary = e.get("data", {})
	var eid := int(e["id"])
	var kind := ""
	var pid := 0
	var other := 0
	var text := ""
	match str(e.get("kind", "")):
		"insult":
			if people.size() >= 2:
				kind = "insult"
				pid = int(people[0])
				other = int(people[1])
		"feud_started":
			if hhs.size() >= 2:
				kind = "feud"
				pid = _first(w, int(hhs[0]))
				other = _first(w, int(hhs[1]))
		"feud_ended":
			if hhs.size() >= 2:
				kind = "peace"
				pid = _first(w, int(hhs[0]))
				other = _first(w, int(hhs[1]))
		"nudge":
			if people.size() >= 2:
				kind = "flirt"
				pid = int(people[0])
				other = int(people[1])
		"miracle", "smite":
			kind = "miracle"
			pid = _witness(w, e)
		"petition":
			if not people.is_empty():
				kind = "prayer"
				pid = int(people[0])
				text = _quoted(str(e.get("text", "")))
		"petition_answered":
			if not people.is_empty():
				kind = "thanks"
				pid = int(people[0])
				text = str(data.get("thanks", ""))
		"petition_expired":
			if not people.is_empty():
				kind = "sigh"
				pid = int(people[0])
				text = str(data.get("sigh", ""))
		"goal_fulfilled":
			if not people.is_empty():
				kind = "dream"
				pid = int(people[0])
		"birth":
			if not people.is_empty():
				var baby: Person = w.people.get(int(people[0]))
				if baby != null and not baby.parent_ids.is_empty():
					kind = "newborn"
					pid = int(baby.parent_ids[0])
					other = int(baby.parent_ids[1]) if baby.parent_ids.size() > 1 else 0
		"wedding":
			if people.size() >= 2:
				kind = "wedding"
				pid = int(people[0])
				other = int(people[1])
	if kind == "" or pid == 0:
		return out
	var p: Person = w.people.get(pid)
	if p == null or not p.alive or p.stage == Person.Stage.BABY:
		return out
	var key := "ev:%d:%d" % [eid, pid]
	if text == "":
		text = AiLifePrompts.bubble_template(kind, key, _name(w, other))
	out.append({"pid": pid, "other": other, "kind": kind, "key": key, "text": text,
		"about": str(e.get("text", "")).left(120), "rank": 1000.0 + float(eid) * 0.001})
	return out


## The nearest awake, outdoor villager to a miracle's place (or its target).
static func _witness(w: World, e: Dictionary) -> int:
	var people: Array = e.get("people", [])
	if not people.is_empty():
		return int(people[0])
	var data: Dictionary = e.get("data", {})
	var t: Variant = data.get("tile", null)
	var at := Vector2(-1, -1)
	if t is Vector2i:
		at = Vector2(t)
	elif t is Array and (t as Array).size() >= 2:
		at = Vector2(float(t[0]), float(t[1]))
	elif data.has("structure"):
		var s: Structure = w.structures.get(int(data["structure"]))
		if s != null:
			at = Vector2(s.tile + s.footprint / 2)
	if at.x < 0:
		return 0
	var best := 0
	var best_d := WITNESS_RANGE
	for pid in SimTowns.residents(w, int(e.get("town", 0))):
		var p: Person = w.people[pid]
		if p.inside != 0 or p.action == "sleep" or p.stage == Person.Stage.BABY:
			continue
		var d := p.pos.distance_to(at)
		if d < best_d:
			best_d = d
			best = pid
	return best


## Pairs of visible villagers together right now: one candidate per pair.
static func _chats(w: World, visible: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array = visible.keys()
	ids.sort()
	var used := {}
	for i in ids.size():
		var a: Person = w.people.get(int(ids[i]))
		if a == null or used.has(a.id) or not _chatty(a):
			continue
		var best: Person = null
		var best_d := CHAT_RANGE
		for j in range(i + 1, ids.size()):
			var b: Person = w.people.get(int(ids[j]))
			if b == null or used.has(b.id) or not _chatty(b):
				continue
			var d := a.pos.distance_to(b.pos)
			if d < best_d:
				best_d = d
				best = b
		if best == null:
			continue
		used[a.id] = true
		used[best.id] = true
		var kind := chat_kind(w, a, best)
		var key := "chat:%d:%d:%d" % [a.id, best.id, w.tick / World.TICKS_PER_HOUR]
		var rank := 100.0 + (20.0 if kind == "flirt" or kind == "grumble" else 0.0)
		out.append({"pid": a.id, "other": best.id, "kind": kind, "key": key,
			"text": AiLifePrompts.bubble_template(kind, key, best.first_name), "about": "", "rank": rank})
	return out


static func _chatty(p: Person) -> bool:
	return p.alive and p.inside == 0 and p.stage >= Person.Stage.CHILD and CHAT_ACTIONS.has(p.action) and not p.leaving


## chat, gossip (friends), flirt (both may court and like each other) or
## grumble (one resents the other).
static func chat_kind(w: World, a: Person, b: Person) -> String:
	if SimSocial.is_rival(a, b.id) or SimSocial.is_rival(b, a.id):
		return "grumble"
	var crush := SimCatalog.balf("social.crush_affection", 25.0)
	if SimSocial.can_court(w, a) and SimSocial.can_court(w, b) and not SimSocial.are_kin(a, b) \
			and SimSocial.affection(a, b.id) >= crush and SimSocial.affection(b, a.id) >= crush:
		return "flirt"
	if SimSocial.is_friend(a, b.id):
		return "gossip"
	return "chat"
