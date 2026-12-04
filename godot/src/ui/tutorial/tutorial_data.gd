class_name TutorialData
extends RefCounted
## Read access to res://src/data/tutorial.json (docs/specs/tutorial.md):
## guided chapters and their steps, the goal cards of normal games, the
## contextual tips and the topics of the F1 guide. Building topics are
## generated from the catalog, the Controls topic from HelpOverlay.KEYS.
## Texts stay English here; the UI shows them through tr().

const PATH := "res://src/data/tutorial.json"
## Step kinds and check types the guided tutorial understands (tests check
## the json against these).
const STEP_KINDS: Array[String] = ["info", "do"]
const CHECK_TYPES: Array[String] = ["camera_moved", "camera_turned", "camera_zoomed", "camera_home", "select", "placed",
	"built", "roads", "category", "panel", "overlay", "command", "settlers_answered", "speed", "speed_locked", "morning",
	"saved", "menu_open", "tier"]
const SHOW_ACTIONS: Array[String] = ["category", "pick", "focus", "focus_town", "open", "select_town", "select_person",
	"select_structure", "prayers", "power", "speed", "lock", "skip", "camera_move", "camera_turn", "camera_zoom"]
const PRE_ACTIONS: Array[String] = ["camera_away", "category", "speed", "evening"]
const MARKER_TYPES: Array[String] = ["spot", "structure", "person", "town"]
const SETUPS: Array[String] = ["wagon", "village"]
const PREPARE: Array[String] = ["settlers", "petition", "faith", "trader"]
## Features a step may require (tutorial.md §1.6).
const FEATURES: Array[String] = ["game.auto_slow", "game.speed_locked", "game.skip_to_morning"]

static var _data: Dictionary = {}
static var _topics: Array = []
static var _topic_index: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_data = parsed
	return _data


## Forgets the cache (tests).
static func reset_cache() -> void:
	_data = {}
	_topics = []
	_topic_index = {}


static func world_cfg() -> Dictionary:
	return data().get("world", {})


static func panel_cfg() -> Dictionary:
	return data().get("panel", {})


static func chapters() -> Array:
	return data().get("chapters", [])


static func chapter_ids() -> Array[String]:
	var out: Array[String] = []
	for c in chapters():
		out.append(str((c as Dictionary).get("id", "")))
	return out


static func chapter(id: String) -> Dictionary:
	for c in chapters():
		if str((c as Dictionary).get("id", "")) == id:
			return c
	return {}


static func chapter_index(id: String) -> int:
	return chapter_ids().find(id)


## The chapter after `id` ("" after the last one).
static func next_chapter(id: String) -> String:
	var ids := chapter_ids()
	var i := ids.find(id)
	return ids[i + 1] if i >= 0 and i + 1 < ids.size() else ""


## Steps of a chapter, without those whose `requires` are missing from
## `features` (feature name -> bool).
static func steps(chapter_id: String, features: Dictionary = {}) -> Array:
	var out: Array = []
	for s in chapter(chapter_id).get("steps", []):
		var ok := true
		for r in (s as Dictionary).get("requires", []):
			if not bool(features.get(str(r), false)):
				ok = false
		if ok:
			out.append(s)
	return out


static func goal_cards() -> Array:
	return data().get("goal_cards", [])


static func tips() -> Array:
	return data().get("tips", [])


static func tip(id: String) -> Dictionary:
	for t in tips():
		if str((t as Dictionary).get("id", "")) == id:
			return t
	return {}


static func tips_rules() -> Dictionary:
	return data().get("tips_rules", {})


# --- guide -------------------------------------------------------------------------

## Sections as [id, title] pairs, in display order.
static func guide_sections() -> Array:
	return data().get("guide_sections", [])


## Every topic: {id, section, title, text, keywords, keys?}. Written topics
## first, then Controls (the key list) and one per catalog building.
static func guide_topics() -> Array:
	if not _topics.is_empty():
		return _topics
	var out: Array = []
	for t in data().get("guide", []):
		out.append((t as Dictionary).duplicate())
	var keys: Array = []
	for k in HelpOverlay.KEYS:
		keys.append([str(k[0]), str(k[1])])
	out.append({"id": "controls", "section": "controls", "title": "Keys and mouse",
		"keywords": "keys keyboard mouse hotkeys shortcuts controls",
		"text": "Every key of the game. Esc closes the topmost thing; with nothing open it opens the menu.", "keys": keys})
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		if str(b.get("category", "")) == "" or id == "stockpile" or id == "cemetery" or SimCatalog.is_coming_later(b):
			continue
		var tier := GameUiData.tier_name(int(b.get("tier_index", 1)))
		var cat := str(BuildBar.CATEGORY_NAMES.get(str(b.get("category", "")), str(b.get("category", ""))))
		out.append({"id": "building:" + id, "section": "buildings", "title": str(b.get("name", id)),
			"keywords": "%s %s %s" % [id.replace("_", " "), cat, tier], "building": id, "category": cat, "tier": tier,
			"text": BuildBar.describe(id)})
	_topics = out
	_topic_index = {}
	for i in out.size():
		_topic_index[str((out[i] as Dictionary)["id"])] = i
	return _topics


static func topic(id: String) -> Dictionary:
	guide_topics()
	return _topics[int(_topic_index[id])] if _topic_index.has(id) else {}


static func has_topic(id: String) -> bool:
	guide_topics()
	return _topic_index.has(id)


## Topic ids matching `query` (case-insensitive, every word must match the
## title, keywords or text). Title matches come first; an empty query lists
## everything in section order.
static func search(query: String) -> Array[String]:
	var words := query.strip_edges().to_lower().split(" ", false)
	var title_hits: Array[String] = []
	var other_hits: Array[String] = []
	for t in guide_topics():
		var d: Dictionary = t
		var title := TranslationServer.translate(str(d.get("title", ""))).to_lower()
		var hay := "%s %s %s %s" % [title, str(d.get("title", "")).to_lower(), str(d.get("keywords", "")).to_lower(),
			TranslationServer.translate(str(d.get("text", ""))).to_lower()]
		var ok := true
		var in_title := not words.is_empty()
		for wd in words:
			if not hay.contains(wd):
				ok = false
				break
			if not title.contains(wd):
				in_title = false
		if not ok:
			continue
		if in_title:
			title_hits.append(str(d["id"]))
		else:
			other_hits.append(str(d["id"]))
	title_hits.append_array(other_hits)
	return title_hits


## Chapters whose steps link to a topic (the guide names them).
static func chapters_for_topic(topic_id: String) -> Array[String]:
	var out: Array[String] = []
	for c in chapters():
		for s in (c as Dictionary).get("steps", []):
			if str((s as Dictionary).get("guide", "")) == topic_id:
				out.append(str((c as Dictionary)["id"]))
				break
	return out
