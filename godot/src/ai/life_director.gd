class_name AiLifeDirector
extends RefCounted
## Host-side driver of the living villagers' AI (ai.md §12), owned by the Ai
## autoload and polled from its _process (every 0.5 s while a world runs on
## the host). It words new prayers and reactions (P1), asks the model to pick
## offered life goals (P2) and fills speech bubbles in batches (P3), all as
## background work through the one scheduler, rate-capped here as well. Since
## the 0.3.0 playtest only prayers are on by default: goals and bubbles run
## only when their purpose ("strategy", "bubble") is in the Ai autoload's
## background purposes (ai_profiles.json). Model output never changes the
## world: a chosen goal id becomes the validated command choose_life_goal,
## everything else is display text.

const PETITIONS_PER_MINUTE := 12
const BUBBLE_CALLS_PER_MINUTE := 2
const BUBBLE_CACHE := 64
const BUBBLE_QUEUE := 8
const PETITION_CACHE := 64
## Worded prayers remembered per town (the newest are listed to the model as
## "do not repeat these words or images").
const TOWN_PRAYERS := 8
const STATES: Array[String] = ["open", "answered", "fulfilled", "expired"]

## The Ai autoload (or a test double with the same methods).
var ai: Object
## "petition_id:state" -> AI text (host: from its own requests; client: host answers).
var petition_texts: Dictionary = {}
var _petition_order: Array[String] = []
var _petition_asked: Dictionary = {}
var _petition_starts: Array[int] = []
## Town id -> the newest AI-worded open prayers of that town (oldest first).
var town_prayers: Dictionary = {}
## Person id -> [day, asks] for strategy requests.
var _goal_asked: Dictionary = {}
var _goal_busy := false
## Bubble key -> AI line; queue of items waiting for a batch.
var bubble_cache: Dictionary = {}
var _bubble_order: Array[String] = []
var bubble_queue: Array[Dictionary] = []
var _bubble_busy := false
var _bubble_calls: Array[int] = []
## Keys already sent in a batch (never queued twice).
var _bubble_tried: Dictionary = {}
## Counters for tests and diagnostics.
## The last bubble call: {ok, error, raw (clipped), lines, ms} (smoke, debugging).
var last_bubble: Dictionary = {}
var stats := {"petition_asks": 0, "goal_asks": 0, "goal_commands": 0, "goal_invalid": 0, "bubble_calls": 0, "bubble_lines": 0}


func _init(owner: Object = null) -> void:
	ai = owner


## Background work waits while the scheduler already has work queued (the
## queue would only expire it on slow profiles).
func _room() -> bool:
	return not ai.has_method("background_room") or bool(ai.call("background_room"))


## True when the owner's policy lets `purpose` reach the model (ai.md §12.1).
func _allowed(purpose: String) -> bool:
	return not ai.has_method("background_allowed") or bool(ai.call("background_allowed", purpose))


func update(world: World, now_ms: int, submit: Callable) -> void:
	if world == null or ai == null:
		return
	if str(ai.call("background_block_reason")) != "":
		return
	_petitions(world, now_ms)
	if _allowed("strategy"):
		_goals(world, submit)
	if _allowed("bubble"):
		_bubbles(world, now_ms)


# --- prayers ----------------------------------------------------------------------

static func petition_key(petition_id: int, state: String) -> String:
	return "%d:%s" % [petition_id, state]


func cache_petition(key: String, text: String) -> void:
	if text == "":
		return
	if not petition_texts.has(key):
		_petition_order.append(key)
	petition_texts[key] = text
	while _petition_order.size() > PETITION_CACHE:
		petition_texts.erase(_petition_order.pop_front())


## Remembers an AI-worded open prayer of `town_id` (bounded).
func remember_prayer(town_id: int, text: String) -> void:
	if text == "":
		return
	var list: Array = town_prayers.get(town_id, [])
	list.erase(text)
	list.append(text)
	while list.size() > TOWN_PRAYERS:
		list.pop_front()
	town_prayers[town_id] = list


## The town's newest prayer texts the model should not repeat (`pe` itself
## left out): its petitions' worded texts, then remembered ones.
func prayers_to_avoid(world: World, pe: Dictionary) -> Array[String]:
	var town_id := AiLifePrompts.town_of(world, pe)
	return AiLifePrompts.recent_prayers(world, pe, petition_texts, town_prayers.get(town_id, []))


func _rate_ok(starts: Array[int], now_ms: int, per_minute: int) -> bool:
	while not starts.is_empty() and now_ms - starts[0] > 60_000:
		starts.pop_front()
	return starts.size() < per_minute


func _petitions(world: World, now_ms: int) -> void:
	for tid in World.sorted_ids(world.towns):
		for pe in (world.towns[tid] as Town).petitions:
			var state := str(pe.get("state", ""))
			if not STATES.has(state):
				continue
			var key := petition_key(int(pe["id"]), state)
			if _petition_asked.has(key) or petition_texts.has(key):
				continue
			if not _rate_ok(_petition_starts, now_ms, PETITIONS_PER_MINUTE) or not _room():
				return
			_petition_asked[key] = true
			_petition_starts.append(now_ms)
			stats["petition_asks"] = int(stats["petition_asks"]) + 1
			ai.call("petition_text", world, int(pe["id"]), state)


# --- life goals ----------------------------------------------------------------------

func _goals(world: World, submit: Callable) -> void:
	if _goal_busy or not _room():
		return
	var limit := 1
	var prof: Variant = ai.call("profile")
	if prof is Dictionary:
		limit = maxi(0, int((prof as Dictionary).get("max_strategic_requests_per_citizen_per_game_day", 1)))
	var day := world.day()
	for pid in world.person_ids():
		var p: Person = world.people[pid]
		if not p.alive or p.goal_offer.is_empty() or int(p.goal_offer.get("until", 0)) <= world.tick + 10:
			continue
		var asked: Array = _goal_asked.get(pid, [-1, 0])
		var n := int(asked[1]) if int(asked[0]) == day else 0
		if n >= limit:
			continue
		_goal_asked[pid] = [day, n + 1]
		_goal_busy = true
		stats["goal_asks"] = int(stats["goal_asks"]) + 1
		var t: AiTicket = ai.call("life_goal_choice", world, pid)
		var person_id := pid
		var settle := func(_ok: bool, _text: String, _err: String) -> void:
			_goal_busy = false
			var id := t.text
			if t.source == "ai" and id != "":
				stats["goal_commands"] = int(stats["goal_commands"]) + 1
				if submit.is_valid():
					submit.call({"type": "choose_life_goal", "person": person_id, "goal": id})
			elif t.source == "ai":
				stats["goal_invalid"] = int(stats["goal_invalid"]) + 1
		if t.done:
			settle.call(t.ok, t.text, t.error)
		else:
			t.completed.connect(settle, CONNECT_ONE_SHOT)
		return


# --- bubbles ------------------------------------------------------------------------

## A cached AI line for `key`, else "" and the item is queued for a batch
## (item: {key, kind, speaker, other, about}).
func bubble_line(item: Dictionary) -> String:
	var key := str(item.get("key", ""))
	if key == "":
		return ""
	if bubble_cache.has(key):
		return str(bubble_cache[key])
	if _bubble_tried.has(key):
		return ""
	for q in bubble_queue:
		if str(q["key"]) == key:
			return ""
	bubble_queue.append(item)
	while bubble_queue.size() > BUBBLE_QUEUE:
		bubble_queue.pop_front()
	return ""


func cache_bubble(key: String, text: String) -> void:
	if not bubble_cache.has(key):
		_bubble_order.append(key)
	bubble_cache[key] = text
	while _bubble_order.size() > BUBBLE_CACHE:
		bubble_cache.erase(_bubble_order.pop_front())


func _bubbles(world: World, now_ms: int) -> void:
	if _bubble_busy or bubble_queue.is_empty() or not _room() or not _rate_ok(_bubble_calls, now_ms, BUBBLE_CALLS_PER_MINUTE):
		return
	var batch: Array = bubble_queue.slice(0, AiLifePrompts.BUBBLE_BATCH)
	bubble_queue = bubble_queue.slice(batch.size())
	for it in batch:
		_bubble_tried[str(it["key"])] = true
	if _bubble_tried.size() > BUBBLE_CACHE * 4:
		_bubble_tried.clear()
	var spec := AiLifePrompts.bubbles(world, batch)
	if spec.is_empty():
		return
	var speakers := {}
	for it in batch:
		speakers[int(it.get("speaker", 0))] = true
		speakers[int(it.get("other", 0))] = true
	var forbidden: Array = []
	for pid in world.person_ids():
		var q: Person = world.people[pid]
		if q.alive and not speakers.has(pid) and not forbidden.has(q.first_name):
			forbidden.append(q.first_name)
	_bubble_busy = true
	_bubble_calls.append(now_ms)
	stats["bubble_calls"] = int(stats["bubble_calls"]) + 1
	var t: AiTicket = ai.call("request", spec["purpose"], spec["priority"], 0, spec["subject_key"], spec["system"], spec["prompt"],
		spec["schema"], {"max_output_tokens": spec["max_output_tokens"], "temperature": spec["temperature"]})
	var keys: Array = spec["keys"]
	var started := Time.get_ticks_msec()
	var settle := func(ok: bool, text: String, err: String) -> void:
		_bubble_busy = false
		last_bubble = {"ok": ok, "error": err, "raw": text.left(400), "lines": 0, "ms": Time.get_ticks_msec() - started}
		if not ok:
			return
		var lines := AiLifePrompts.parse_bubbles(text, keys, forbidden, spec.get("tags", []))
		last_bubble["lines"] = lines.size()
		for k in lines:
			cache_bubble(str(k), str(lines[k]))
			stats["bubble_lines"] = int(stats["bubble_lines"]) + 1
	if t.done:
		settle.call(t.ok, t.text, t.error)
	else:
		t.completed.connect(settle, CONNECT_ONE_SHOT)
