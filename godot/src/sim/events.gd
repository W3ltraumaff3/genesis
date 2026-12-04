class_name SimEvents
extends RefCounted
## The world's event log (UI cards, chronicle, AI) and personal memories.
## Entries: { id, tick, kind, town, text, people: [ids], households: [ids], data }.
## Ids grow monotonically (World.next_event_id), so a peer can sync by id.

const MAX_EVENTS := 200
const MAX_MEMORIES := 12


static func add(w: World, kind: String, town_id: int, text: String, people: Array = [], households: Array = [],
		data: Dictionary = {}) -> int:
	var e := {"id": w.next_event_id, "tick": w.tick, "kind": kind, "town": town_id, "text": text,
		"people": people.duplicate(), "households": households.duplicate(), "data": data.duplicate(true)}
	w.next_event_id += 1
	w.events.append(e)
	if w.events.size() > MAX_EVENTS:
		w.events = w.events.slice(w.events.size() - MAX_EVENTS)
	SimHistory.observe(w, e)
	return int(e["id"])


## Events after `since_id` (UI polling, NET deltas), optionally one kind.
static func since(w: World, since_id: int, kind: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in w.events:
		if int(e["id"]) > since_id and (kind.is_empty() or str(e["kind"]) == kind):
			out.append(e)
	return out


static func count(w: World, kind: String, town_id: int = -1) -> int:
	var n := 0
	for e in w.events:
		if str(e["kind"]) == kind and (town_id < 0 or int(e["town"]) == town_id):
			n += 1
	return n


## A memory line "Day 12: ..." on a person (newest last, bounded).
static func remember(w: World, p: Person, text: String) -> void:
	p.memories.append("Day %d: %s" % [w.day() + 1, text])
	if p.memories.size() > MAX_MEMORIES:
		p.memories = p.memories.slice(p.memories.size() - MAX_MEMORIES)


## Adds or refreshes a temporary happiness modifier (same label replaces).
static func mood(p: Person, label: String, value: float, until: int) -> void:
	for e in p.mood_effects:
		if str(e["label"]) == label:
			e["value"] = value
			e["until"] = maxi(int(e["until"]), until)
			return
	p.mood_effects.append({"label": label, "value": value, "until": until})


static func full_name(p: Person) -> String:
	return "%s %s" % [p.first_name, p.family_name]
