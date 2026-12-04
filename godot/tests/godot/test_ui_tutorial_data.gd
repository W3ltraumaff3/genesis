extends TestCase
## tutorial.json against tutorial.md: ten chapters of 3-8 steps, every
## step kind, check, highlight target, marker, gate, "Show me" action,
## guide link and tip reference resolves; texts stay short.

const AREAS := ["ui"]


func before_each() -> void:
	TutorialData.reset_cache()


func test_chapters_and_steps() -> void:
	var chapters := TutorialData.chapters()
	assert_eq(chapters.size(), 10, "ten chapters")
	var ids: Array[String] = []
	for c in chapters:
		var d: Dictionary = c
		var id := str(d.get("id", ""))
		assert_false(ids.has(id), "unique chapter id %s" % id)
		ids.append(id)
		assert_true(str(d.get("title", "")) != "" and str(d.get("summary", "")) != "", "%s has a title and summary" % id)
		assert_true(TutorialData.SETUPS.has(str(d.get("setup", ""))), "%s setup known" % id)
		var minutes := int(d.get("minutes", 0))
		assert_true(minutes >= 2 and minutes <= 5, "%s takes 2-5 minutes" % id)
		for p in d.get("prepare", []):
			assert_true(TutorialData.PREPARE.has(str(p)), "%s prepare %s known" % [id, p])
		var steps: Array = d.get("steps", [])
		assert_true(steps.size() >= 3 and steps.size() <= 8, "%s has 3-8 steps (%d)" % [id, steps.size()])
		var base := TutorialData.steps(id, {})
		assert_true(base.size() >= 3, "%s keeps at least 3 steps without SIM's speed features" % id)
		var step_ids: Array[String] = []
		for s in steps:
			_check_step(id, s as Dictionary)
			var sid := str((s as Dictionary).get("id", ""))
			assert_false(step_ids.has(sid), "unique step id %s.%s" % [id, sid])
			step_ids.append(sid)
		if bool(d.get("info_only", false)):
			for s in steps:
				assert_eq(str((s as Dictionary).get("kind", "")), "info", "%s is information only" % id)
	assert_eq(ids, ["camera", "building", "food", "people", "newcomers", "faith", "economy", "goals", "time", "together"] as Array[String])


func _check_step(ch: String, s: Dictionary) -> void:
	var where := "%s.%s" % [ch, str(s.get("id", ""))]
	var kind := str(s.get("kind", ""))
	assert_true(TutorialData.STEP_KINDS.has(kind), "%s kind %s" % [where, kind])
	assert_true(str(s.get("title", "")) != "", "%s title" % where)
	var text := str(s.get("text", ""))
	assert_true(text != "" and text.length() <= 260, "%s text is short (%d)" % [where, text.length()])
	if kind == "do":
		var check: Dictionary = s.get("check", {})
		assert_true(TutorialData.CHECK_TYPES.has(str(check.get("type", ""))), "%s check %s" % [where, check])
		for key in ["building"]:
			if check.has(key):
				assert_true(SimCatalog.has_building(str(check[key])), "%s check building %s" % [where, check[key]])
		if str(check.get("type", "")) == "category":
			assert_true(BuildBar.CATEGORIES.has(str(check["category"])), "%s category" % where)
	else:
		assert_false(s.has("check"), "%s: info steps have no check" % where)
	if s.has("target"):
		assert_true(TutorialTargets.known(str(s["target"])), "%s target %s" % [where, s["target"]])
	if s.has("marker"):
		var mk: Dictionary = s["marker"]
		assert_true(TutorialData.MARKER_TYPES.has(str(mk.get("type", ""))), "%s marker" % where)
		if mk.has("building"):
			assert_true(SimCatalog.has_building(str(mk["building"])), "%s marker building" % where)
	for cat in s.get("allow", []):
		assert_true(BuildBar.CATEGORIES.has(str(cat)), "%s allows %s" % [where, cat])
	if s.has("show"):
		assert_true(TutorialData.SHOW_ACTIONS.has(str((s["show"] as Dictionary).get("do", ""))), "%s show action" % where)
	if s.has("pre"):
		assert_true(TutorialData.PRE_ACTIONS.has(str((s["pre"] as Dictionary).get("do", ""))), "%s pre action" % where)
	for r in s.get("requires", []):
		assert_true(TutorialData.FEATURES.has(str(r)), "%s requires %s" % [where, r])
	if s.has("guide"):
		assert_true(TutorialData.has_topic(str(s["guide"])), "%s guide topic %s" % [where, s["guide"]])


func test_goal_cards_match_their_progress_checks() -> void:
	var ids: Array[String] = []
	for c in TutorialData.goal_cards():
		var d: Dictionary = c
		ids.append(str(d["id"]))
		if d.has("target"):
			assert_true(TutorialTargets.known(str(d["target"])), "card target %s" % d["target"])
		if d.has("guide"):
			assert_true(TutorialData.has_topic(str(d["guide"])), "card guide %s" % d["guide"])
	assert_eq(ids, ["welcome", "roof", "build", "food", "settlers", "faith", "hamlet", "done"] as Array[String])
	assert_eq(TutorialCards.steps().size(), 8, "TutorialCards reads the cards from the json")


func test_tips_and_guide_links() -> void:
	var seen: Array[String] = []
	for t in TutorialData.tips():
		var d: Dictionary = t
		var id := str(d["id"])
		assert_false(seen.has(id), "unique tip %s" % id)
		seen.append(id)
		assert_true(str(d.get("title", "")) != "" and str(d.get("text", "")).length() <= 200, "tip %s is short" % id)
		assert_true(TutorialData.has_topic(str(d.get("guide", ""))), "tip %s links a guide topic" % id)
	for id in ["first_prayer", "first_settlers", "first_unhappy", "first_shortage", "first_trader", "first_tierup", "first_night"]:
		assert_true(seen.has(id), "tip %s exists" % id)
	var r := TutorialData.tips_rules()
	assert_true(float(r.get("min_gap", 0)) >= 30.0, "tips are rate limited")
	var sections: Array[String] = []
	for s in TutorialData.guide_sections():
		sections.append(str((s as Array)[0]))
	for t in TutorialData.guide_topics():
		assert_true(sections.has(str((t as Dictionary).get("section", ""))), "topic %s in a known section" % (t as Dictionary)["id"])


func test_world_settings() -> void:
	var cfg := TutorialData.world_cfg()
	assert_eq(int(cfg.get("size", 0)), 192, "a small valley")
	assert_true(int(cfg.get("seed", 0)) > 0, "a fixed seed")
	assert_eq(str(cfg.get("difficulty", "")), "gentle", "calm difficulty")
	assert_true(SimDifficulty.is_valid(str(cfg["difficulty"])), "a real difficulty")


## Every building a chapter asks the player to place (a "placed" check or a
## "Show me" pick) is unlocked at the stage its setup starts at: the wagon
## chapters run at the Camp, the village chapters at the market town.
func test_lesson_buildings_are_unlocked_in_their_setup() -> void:
	var towns := {}
	for setup in ["wagon", "village"]:
		var w := TutorialWorld.build(setup)
		towns[setup] = TutorialWorld.town_of(w, 1)
	for c in TutorialData.chapters():
		var d: Dictionary = c
		var t: Town = towns.get(str(d.get("setup", "")))
		if t == null:
			continue
		for s in d.get("steps", []):
			var st: Dictionary = s
			var wanted: Array[String] = []
			var check: Dictionary = st.get("check", {})
			if str(check.get("type", "")) == "placed":
				wanted.append(str(check.get("building", "")))
			var show: Dictionary = st.get("show", {})
			if str(show.get("do", "")) == "pick":
				wanted.append(str(show.get("arg", "")))
			for b in wanted:
				if b.begins_with("road"):
					continue
				assert_true(SimProgress.is_unlocked(t, SimCatalog.building(b)),
					"%s.%s: %s is unlocked at stage %d" % [d["id"], st.get("id", ""), b, t.tier])
