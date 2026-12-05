extends TestCase
## UI logic without pixels: register sorting and filtering, the family tree
## layout of a synthetic 3-generation family, build bar locks, placement
## ghost reasons, the event card queue, settler cards answered through the
## real commands, alert cause chains and overlay grids.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 23, "solo", [1], "big_valley")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func after_each() -> void:
	SimEconData._cache.erase("economy.found.daughter_towns")
	silence_audio((Engine.get_main_loop() as SceneTree).root)
	ui.free()
	game.free()


## Miracles play sounds through the Audio autoload; a playback still running
## when the test process quits keeps its stream alive ("resources still in use").
static func silence_audio(root: Node) -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


# --- register ---------------------------------------------------------------------

func test_register_sorting() -> void:
	var w := _w()
	var tab := ui.register.people
	tab.sort_col = PeopleTab.Col.AGE
	tab.sort_asc = true
	var ids := tab.filtered_ids(w)
	assert_true(ids.size() >= 20, "big valley has people: %d" % ids.size())
	for i in range(1, ids.size()):
		var a: Person = w.people[ids[i - 1]]
		var b: Person = w.people[ids[i]]
		assert_true(w.tick - a.birth_tick <= w.tick - b.birth_tick, "ascending age at %d" % i)
	tab.sort_col = PeopleTab.Col.HAPPY
	tab.sort_asc = false
	ids = tab.filtered_ids(w)
	for i in range(1, ids.size()):
		assert_true((w.people[ids[i - 1]] as Person).happiness >= (w.people[ids[i]] as Person).happiness, "descending happiness")
	tab.sort_col = PeopleTab.Col.NAME
	tab.sort_asc = true
	ids = tab.filtered_ids(w)
	var first: Person = w.people[ids[0]]
	var last: Person = w.people[ids[ids.size() - 1]]
	assert_true((first.family_name + first.first_name).to_lower() <= (last.family_name + last.first_name).to_lower(), "names A..Z")


func test_register_filters() -> void:
	var w := _w()
	var tab := ui.register.people
	tab.filter = "children"
	for pid in tab.filtered_ids(w):
		assert_true((w.people[pid] as Person).stage <= Person.Stage.TEEN, "children filter")
	tab.filter = "elders"
	for pid in tab.filtered_ids(w):
		assert_eq((w.people[pid] as Person).stage, Person.Stage.ELDER, "elders filter")
	tab.filter = "unemployed"
	for pid in tab.filtered_ids(w):
		assert_true(GameUiData.is_unemployed(w.people[pid]), "unemployed filter")
	# Needs attention: a starving villager shows up.
	var pid0 := int(w.person_ids()[0])
	(w.people[pid0] as Person).needs["hunger"] = 5.0
	tab.filter = "attention"
	assert_has(tab.filtered_ids(w), pid0, "hungry person needs attention")
	assert_has(GameUiData.status_flags(w, w.people[pid0]), "hungry")
	# Search.
	tab.filter = "all"
	tab.search = (w.people[pid0] as Person).first_name.to_lower()
	assert_has(tab.filtered_ids(w), pid0, "search by first name")
	tab.search = "zzzz-nobody"
	assert_eq(tab.filtered_ids(w).size(), 0, "search with no match")
	tab.search = ""
	ui.toggle_register(0)
	tab.rebuild()
	assert_eq(tab.tree.get_root().get_child_count(), tab.filtered_ids(w).size(), "table rows match the filter")
	ui.toggle_register(1)
	ui.register.households.rebuild()
	assert_true(ui.register.households.tree.get_root().get_child_count() > 3, "households rows")


# --- family tree --------------------------------------------------------------------

func _person(w: World, first: String, family: String, sex: int, born: int, parents: Array = [], alive: bool = true) -> Person:
	var p := Person.new()
	p.id = w.new_id()
	p.first_name = first
	p.family_name = family
	p.sex = sex
	p.birth_tick = born
	p.alive = alive
	p.parent_ids = PackedInt32Array(parents)
	w.people[p.id] = p
	return p


static func _marry(a: Person, b: Person) -> void:
	a.partner_id = b.id
	b.partner_id = a.id


func test_family_tree_three_generations() -> void:
	var w := World.new()
	var y := World.TICKS_PER_DAY * World.DAYS_PER_YEAR
	var gpa := _person(w, "Aldric", "Fenn", Person.Sex.MALE, 0, [], false)
	var gma := _person(w, "Mathilde", "Fenn", Person.Sex.FEMALE, y, [], false)
	_marry(gpa, gma)
	var son := _person(w, "Bram", "Fenn", Person.Sex.MALE, 25 * y, [gpa.id, gma.id])
	var daughter := _person(w, "Ilse", "Fenn", Person.Sex.FEMALE, 27 * y, [gpa.id, gma.id])
	var wife := _person(w, "Edda", "Thorn", Person.Sex.FEMALE, 26 * y)
	_marry(son, wife)
	var kid1 := _person(w, "Lise", "Fenn", Person.Sex.FEMALE, 50 * y, [son.id, wife.id])
	var kid2 := _person(w, "Otto", "Fenn", Person.Sex.MALE, 52 * y, [son.id, wife.id])
	var husband := _person(w, "Kai", "Moor", Person.Sex.MALE, 26 * y)
	_marry(daughter, husband)
	_person(w, "Ina", "Moor", Person.Sex.FEMALE, 51 * y, [husband.id, daughter.id])
	w.tick = 60 * y
	var lay := FamilyTreeLayout.compute(w, "Fenn")
	var nodes: Dictionary = lay["nodes"]
	assert_eq(int(lay["gens"]), 3, "three generations")
	for pid in [gpa.id, gma.id, son.id, daughter.id, wife.id, husband.id, kid1.id, kid2.id]:
		assert_true(nodes.has(pid), "node for %d" % pid)
	assert_false(nodes.has(w.people.size()), "the Moor grandchild belongs to the Moor tree")
	assert_eq(int(nodes[gpa.id]["gen"]), 0)
	assert_eq(int(nodes[son.id]["gen"]), 1)
	assert_eq(int(nodes[kid1.id]["gen"]), 2)
	assert_eq(int(nodes[wife.id]["gen"]), 1, "married-in partner shares the row")
	assert_true(bool(nodes[wife.id]["external"]), "married in")
	assert_eq(str(nodes[wife.id]["from"]), "Thorn", "links to her family")
	assert_true(bool(nodes[gpa.id]["dead"]), "deceased flagged")
	assert_near(absf(float(nodes[son.id]["x"]) - float(nodes[wife.id]["x"])), 1.0, 0.001, "partners side by side")
	# Children centred under their parents and never overlapping.
	var mid_parents := (float(nodes[son.id]["x"]) + float(nodes[wife.id]["x"])) * 0.5
	var mid_kids := (float(nodes[kid1.id]["x"]) + float(nodes[kid2.id]["x"])) * 0.5
	assert_near(mid_kids, mid_parents, 0.51, "children under their parents")
	var seen: Dictionary = {}
	for pid in nodes:
		var key := "%d:%.2f" % [int(nodes[pid]["gen"]), float(nodes[pid]["x"])]
		assert_false(seen.has(key), "no overlap at %s" % key)
		seen[key] = true
	var rows: Dictionary = {}
	for pid in nodes:
		var g := int(nodes[pid]["gen"])
		var xs: Array = rows.get(g, [])
		xs.append(float(nodes[pid]["x"]))
		rows[g] = xs
	for g in rows:
		var xs: Array = rows[g]
		xs.sort()
		for i in range(1, xs.size()):
			assert_true(float(xs[i]) - float(xs[i - 1]) >= 0.999, "cards keep a slot apart in row %d" % g)
	assert_eq((lay["couples"] as Array).size(), 3, "three couples")
	assert_eq((lay["links"] as Array).size(), 4, "four parent-child links")
	assert_true(FamilyTreeLayout.years_text(w, gpa).contains("–"), "years of the deceased")


func test_family_tree_view_find_and_switch() -> void:
	var w := _w()
	ui.toggle_register(2)
	var p: Person = w.people[int(w.person_ids()[3])]
	assert_true(ui.register.family.find_person(p.first_name + " " + p.family_name), "search finds a person")
	assert_eq(ui.register.family.family, p.family_name, "switched to their family")
	assert_eq(ui.register.family.highlight, p.id, "highlighted")


# --- build ------------------------------------------------------------------------

func test_build_bar_locks() -> void:
	var t := _town()
	t.tier = Town.Tier.CAMP
	assert_false(BuildBar.is_locked("cottage", t), "hamlet buildings are open at camp")
	assert_true(BuildBar.is_locked("market", t), "village buildings locked at camp")
	assert_true(BuildBar.is_locked("chapel", t), "village buildings locked at camp")
	t.tier = Town.Tier.MARKET_TOWN
	assert_false(BuildBar.is_locked("market", t), "unlocked at the market town")
	# School is a market-town building (the town stage asks for it, simulation.md §14).
	assert_false(BuildBar.is_locked("school", t), "school opens at the market town")
	assert_true(BuildBar.is_locked("town_hall", t), "the town hall waits for town")
	t.tier = Town.Tier.CAMP
	ui.build_bar.set_category("services")
	ui.build_bar.refresh()
	var d: Dictionary = ui.build_bar._item_btns["market"]
	assert_true((d["lock"] as Control).visible, "lock icon on market")
	assert_true((d["button"] as Button).tooltip_text.contains("Locked"), "unlock hint in the tooltip")
	var desc := BuildBar.describe("cottage")
	var wood := int((SimCatalog.building("cottage")["cost"] as Dictionary).get("wood", 0))
	assert_true(desc.contains("%d wood" % wood) and desc.contains("beds"), "cost and function in the tooltip: %s" % desc)
	ui.build_bar._pick("market")
	assert_eq(ui.tool, "", "locked item does not start placing")


## QA: the tutorial switched the category while another tab was pressed and
## both tabs stayed highlighted.
func test_build_bar_one_tab_pressed() -> void:
	(ui.build_bar._tabs["industry"] as Button).pressed.emit()
	(ui.build_bar._tabs["industry"] as Button).button_pressed = true
	ui.build_bar.set_category("food")
	var on: Array[String] = []
	for k in ui.build_bar._tabs:
		if (ui.build_bar._tabs[k] as Button).button_pressed:
			on.append(str(k))
	assert_eq(on, ["food"] as Array[String], "only the shown category is pressed")


func test_ghost_reasons() -> void:
	var w := _w()
	var t := _town()
	ui.build_tool.start_place("cottage")
	assert_eq(ui.tool, "place")
	# Valid spot.
	var spot := SimSetup.find_spot(w, t, "cottage", t.center, 20, 0)
	assert_false(spot.is_empty(), "a free spot exists")
	var centre: Vector2i = spot["tile"] + Vector2i(0, 0)
	ui.build_tool.rotation = 0
	var res := ui.build_tool._check_at(centre)
	assert_true(bool(res["ok"]), "valid at a free spot: %s" % res)
	# Occupied by a building.
	var home: Structure = w.structures[int(SimTowns.index(w, t.id)["homes"][0])]
	res = ui.build_tool._check_at(home.tile)
	assert_false(bool(res["ok"]))
	assert_true(str(res["code"]) in ["occupied", "blocks_door", "door_blocked"], "occupied: %s" % res["code"])
	assert_true(str(res["reason"]) != "", "readable reason")
	# Water.
	var water := Vector2i(-1, -1)
	for i in w.size * w.size:
		if w.ground[i] == World.Ground.WATER:
			water = Vector2i(i % w.size, i / w.size)
			if Vector2(water - t.center).length() < float(t.radius) - 3.0:
				break
	if water.x >= 0 and Vector2(water - t.center).length() < float(t.radius) - 3.0:
		res = ui.build_tool._check_at(water)
		assert_false(bool(res["ok"]), "no cottage on water")
	# Outside the land.
	res = ui.build_tool._check_at(t.center + Vector2i(t.radius + 10, 0))
	assert_false(bool(res["ok"]), "outside the territory")
	# Short of materials: still placeable, with a note.
	t.stock["wood"] = 0
	res = ui.build_tool._check_at(centre)
	assert_true(bool(res["ok"]) and not (res["short"] as Array).is_empty(), "shortage is a warning, not a block")
	# Road path is an L.
	ui.build_tool.start_place("road_dirt")
	assert_eq(ui.tool, "road")
	var path := ui.build_tool._road_path(Vector2i(10, 10), Vector2i(14, 12))
	assert_eq(path.size(), 7, "L-shaped road: 5 + 2 tiles")
	assert_eq(path[0], Vector2i(10, 10))
	assert_eq(path[path.size() - 1], Vector2i(14, 12))
	ui.build_tool.cancel()
	assert_eq(ui.tool, "")


func test_place_through_ui_command() -> void:
	var w := _w()
	var t := _town()
	var spot := SimSetup.find_spot(w, t, "well", t.center, 20, 0)
	var before := w.structures.size()
	ui.submit(ui.build_tool._place_cmd("well", spot["tile"], 0, t.id))
	game.call("step_tick")
	assert_eq(w.structures.size(), before + 1, "blueprint placed via GameUi.submit")


## Answers commands later, like Net does for solo, host and clients.
class AsyncNet extends Node:
	var sent: Array[Dictionary] = []

	func submit_command(cmd: Dictionary) -> int:
		sent.append(cmd)
		return sent.size()

	func is_host() -> bool:
		return true

	func is_client() -> bool:
		return false

	func local_player_id() -> int:
		return 1


static func _toast_texts(n: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for c in n.get_children():
		if c is Label:
			out.append((c as Label).text)
		out.append_array(_toast_texts(c))
	return out


## QA: the placement answer arrives after the tool was cancelled, and the toast
## lost the building name ("planned. Villagers will haul and build it.").
func test_place_toast_names_the_building_with_async_net() -> void:
	var fake := AsyncNet.new()
	ui.add_child(fake)
	ui.net = fake
	var w := _w()
	var t := _town()
	var spot := SimSetup.find_spot(w, t, "cottage", t.center, 20, 0)
	ui.build_tool.start_place("cottage")
	var fp := SimCatalog.footprint(SimCatalog.building("cottage"), 0)
	ui.build_tool.hover = (spot["tile"] as Vector2i) + Vector2i((fp.x - 1) / 2, (fp.y - 1) / 2)
	ui.build_tool._click(false)
	assert_eq(fake.sent.size(), 1, "placement sent through Net")
	assert_eq(ui.tool, "", "tool cancelled after a single placement")
	ui._on_command_result(1, {"ok": true})
	var texts := _toast_texts(ui.toasts)
	assert_true(texts.has("%s planned. Villagers will haul and build it." % GameUiData.building_name("cottage")), str(texts))


# --- cards -------------------------------------------------------------------------

func test_cards_queue_and_history() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 100000
	# Kinds that never merge, so each waits on its own.
	for k in ["festival", "harvest", "market_open"]:
		cards.push(EventFeed.make(k, 1, ui.town_id, "News: %s" % k, "", []))
	assert_eq(cards.shown.size(), 1, "one news card at a time")
	assert_eq(cards.queue.size(), 2, "two waiting")
	cards.push(EventFeed.make("festival", 1, ui.town_id, "News: festival", "", []))
	assert_eq(cards.queue.size(), 2, "duplicates ignored")
	var decision := EventFeed.make("feud_started", 9, ui.town_id, "A feud", "", [])
	decision["actionable"] = true
	cards.push(decision)
	assert_eq(str(cards.queue[0]["key"]), str(decision["key"]), "decisions jump the queue")
	assert_eq(cards.shown.size(), 1, "but wait for the gap")
	cards.now_ms += int(EventCards.MIN_GAP * 1000.0)
	cards._pump()
	assert_eq(cards.shown.size(), 2, "the decision shows beside the news card")
	assert_eq(str(cards.shown[1]["key"]), str(decision["key"]))
	cards.now_ms += int(EventCards.MIN_GAP * 1000.0)
	cards._pump()
	assert_eq(cards.shown.size(), 2, "still one news card at a time")
	cards.dismiss(str(cards.shown[0]["key"]))
	assert_eq(cards.history.size(), 1, "dismissed card in the chronicle")
	assert_eq(cards.shown.size(), 2, "the next news card moves up")
	assert_eq(str(cards.shown[1]["title"]), "News: harvest", "in order")
	var quiet := EventFeed.make("insult", 3, ui.town_id, "Words were said", "", [])
	quiet["quiet"] = true
	cards.push(quiet)
	assert_eq(str(cards.history[cards.history.size() - 1]["key"]), str(quiet["key"]), "quiet news go to the chronicle")
	# "n more" shows the next one at once.
	cards._show_next()
	assert_eq(str(cards.shown[cards.shown.size() - 1]["title"]), "News: market_open", "n more skips the gap")


## Owner: "a lot of stuff plopped up". Cards come out one by one, at least
## MIN_GAP apart; a news card retires sooner while others wait.
func test_cards_are_spaced_out() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 50000
	for k in ["festival", "harvest", "market_open", "trader"]:
		cards.push(EventFeed.make(k, 1, ui.town_id, "News: %s" % k, "", []))
	var appeared: Array[int] = []
	assert_eq(cards.shown.size(), 1, "the first shows at once")
	var seen := {str(cards.shown[0]["key"]): true}
	for step in 400:
		cards.now_ms += 100
		cards.refresh()
		for c in cards.shown:
			if not seen.has(str(c["key"])):
				seen[str(c["key"])] = true
				appeared.append(cards.now_ms)
	assert_eq(appeared.size(), 3, "the other three followed (the first was there at once)")
	var last := 50000
	for t in appeared:
		assert_true(t - last >= int(EventCards.MIN_GAP * 1000.0), "at least the gap apart: %d" % (t - last))
		assert_true(t - last <= int((EventCards.BUSY_LIFETIME + EventCards.MIN_GAP) * 1000.0) + 200, "and not much later: %d" % (t - last))
		last = t
	assert_true(cards.queue.is_empty(), "all shown")


## Several of a kind waiting together merge: "3 children were born".
func test_cards_batch_same_kind() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 10000
	cards.push(EventFeed.make("festival", 1, ui.town_id, "A festival", "", []))
	for i in 3:
		cards.push(EventFeed.make("birth", 10 + i, ui.town_id, "Child %d was born" % i, "", [100 + i]))
	assert_eq(cards.queue.size(), 1, "one card for the three births")
	var c: Dictionary = cards.queue[0]
	assert_eq(str(c["title"]), "3 children were born")
	for i in 3:
		assert_has(str(c["text"]), "Child %d was born" % i, "each birth listed")
	assert_eq(c["people"], [100, 101, 102], "everyone on the card")
	# Other towns' births and decisions never merge into it.
	var other := EventFeed.make("birth", 20, ui.town_id + 999, "Far away", "", [])
	other["news"] = true
	cards.push(other)
	assert_eq(str(cards.queue[0]["title"]), "3 children were born", "other town kept apart")
	# Long batches name the first few and count the rest.
	for i in 6:
		cards.push(EventFeed.make("birth", 30 + i, ui.town_id, "Baby %d" % i, "", []))
	assert_eq(str(cards.queue[0]["title"]), "9 children were born")
	assert_has(str(cards.queue[0]["text"]), "… and 4 more")


## Danger and prayers come before good news; decisions before everything.
func test_cards_priority_order() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 10000
	cards.push(EventFeed.make("festival", 1, ui.town_id, "First", "", []))
	cards.push(EventFeed.make("trader", 2, ui.town_id, "A trader", "", []))
	cards.push(EventFeed.make("birth", 3, ui.town_id, "A birth", "", []))
	cards.push(EventFeed.make("petition", 4, ui.town_id, "A prayer", "", []))
	cards.push(EventFeed.make("death", 5, ui.town_id, "A death", "", []))
	var decision := EventFeed.make("settlers", 6, ui.town_id, "Settlers", "", [])
	decision["actionable"] = true
	cards.push(decision)
	var order: Array[String] = []
	for c in cards.queue:
		order.append(str(c["title"]))
	assert_eq(order, ["Settlers", "A death", "A prayer", "A birth", "A trader"] as Array[String])


## QA: a busy town queued hundreds of news cards behind the visible ones.
func test_card_queue_stays_short() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 10000
	var decision := EventFeed.make("feud_started", 1, ui.town_id, "A feud", "", [])
	decision["actionable"] = true
	for i in 40:
		cards.push(EventFeed.make("birth", 100 + i, ui.town_id, "Child %d" % i, "", []))
		if i == 20:
			cards.push(decision)
	assert_true(cards.queue.size() <= 2, "births merged: %d waiting" % cards.queue.size())
	var batched := 0
	for c in cards.shown + cards.queue:
		batched += (c.get("batch", [c["title"]]) as Array).size() if str(c["kind"]) == "birth" else 0
	assert_eq(batched, 40, "no birth lost")
	# Kinds that never merge: the oldest least important news go to the chronicle.
	cards.clear_all()
	for i in 40:
		cards.push(EventFeed.make("harvest", 100 + i, ui.town_id, "Harvest %d" % i, "", []))
		if i == 20:
			cards.push(decision)
	assert_true(cards.queue.size() <= EventCards.MAX_QUEUE, "queue capped: %d" % cards.queue.size())
	var keys: Array[String] = []
	for c in cards.shown + cards.queue:
		keys.append(str(c["key"]))
	assert_true(keys.has(str(decision["key"])), "the decision still waits")
	assert_eq(cards.history.size() + cards.queue.size() + cards.shown.size(), 41, "the rest is in the chronicle")


func test_events_from_the_log() -> void:
	var w := _w()
	ui.feed.reset(w)
	ui.cards.clear_all()
	var pid := int(w.person_ids()[0])
	SimEvents.add(w, "birth", ui.town_id, "Ada was born to Bram and Edda", [pid], [], {})
	SimEvents.add(w, "insult", ui.town_id, "Bram insulted Kai", [pid], [], {})
	ui.feed.poll(w)
	assert_eq(ui.cards.shown.size(), 1, "birth shows as a card")
	assert_eq(str(ui.cards.shown[0]["title"]), "Ada was born to Bram and Edda", "event text is the title")
	assert_eq(str(ui.cards.history[ui.cards.history.size() - 1]["kind"]), "insult", "insult only in the chronicle")
	ui.feed.poll(w)
	assert_eq(ui.cards.shown.size(), 1, "no repeats")


func test_settler_card_accept() -> void:
	var w := _w()
	var t := _town()
	ui.feed.reset(w)
	ui.cards.clear_all()
	var g := SimMigration.make_group(w, t, w.rng.stream("migration"))
	if (w.pending_settlers.get(t.id, []) as Array).is_empty():
		return   # auto-accepted (not by default)
	ui.feed.poll(w)
	var card: Dictionary = {}
	for c in ui.cards.shown + ui.cards.queue:
		if str(c["kind"]) == "settlers":
			card = c
	assert_false(card.is_empty(), "settler card from pending_settlers")
	assert_eq(int(card["offer"]), int(g["id"]), "card carries the group id")
	assert_eq(int(card["town"]), t.id)
	assert_true(str(card["text"]).contains(str((g["members"] as Array)[0]["first_name"])), "names on the card")
	var pop := SimTowns.residents(w, t.id).size()
	ui.cards._answer(card, "accept_settlers", true)
	game.call("step_tick")
	w.mark_people_changed()
	assert_true(SimTowns.residents(w, t.id).size() > pop, "accepting brings them in")
	assert_true((w.pending_settlers.get(t.id, []) as Array).is_empty(), "offer answered")
	ui.cards.refresh()
	for c in ui.cards.shown:
		assert_true(str(c["kind"]) != "settlers" or str(c["key"]) != str(card["key"]), "card retired after the answer")
	assert_true(EventCards.procedural_backstory(card) != "", "backstory without AI")


# --- alerts and overlays --------------------------------------------------------------

func test_alert_cause_chain() -> void:
	var w := _w()
	var t := _town()
	t.stock["food"] = 0
	for hid in w.households:
		(w.households[hid] as Household).pantry["food"] = 0
	SimTowns.update_stats(w, t)
	if "alerts" in t:
		# ECON computes alerts hourly.
		for i in 61:
			t.stock["food"] = 0
			game.call("step_tick")
	var list := GameUiData.alerts(w, t, GameUiData.summary(w, t))
	var food: Dictionary = {}
	for a in list:
		if str(a["id"]) == "food":
			food = a
	assert_false(food.is_empty(), "food alert when the stores are empty")
	assert_true(str(food["severity"]) in ["alert", "warn"], "severity: %s" % food["severity"])
	assert_true((food["chain"] as Array).size() >= 1, "with a cause chain: %s" % food)
	ui.refresh_all()
	assert_true(ui.alerts.get_child_count() >= 1, "tray shows it")


func test_overlay_grids() -> void:
	var w := _w()
	for k in OverlayGrids.KINDS:
		var res := OverlayGrids.build(w, k, ui.player_color)
		var r: Rect2i = res["rect"]
		var img: Image = res["image"]
		var stride := int(res["stride"])
		assert_eq(img.get_width(), int(ceil(float(r.size.x) / stride)), "%s width" % k)
		assert_true(r.size.x > 0 and r.size.y > 0, "%s area" % k)
	# The well serves the homes next to it.
	var t := _town()
	var provs := OverlayGrids.providers(w, "water")
	assert_true(not provs.is_empty(), "big valley has a well")
	var s: Structure = w.structures[int(provs[0]["id"])]
	assert_true(OverlayGrids.coverage_at(w, "water", s.tile, provs) > 0.0, "covered at the well")
	assert_eq(OverlayGrids.coverage_at(w, "water", t.center + Vector2i(t.radius + 30, 0), provs), 0.0, "not far away")


# --- faith (ECON; skipped before the ECON merge) -------------------------------------

## QA: has_command() only knew SimCommands.TYPES, so every miracle, prayer
## answer, policy, trade and new town was disabled in the real game (and this
## test returned early instead of failing).
func test_ui_knows_econ_commands() -> void:
	for t in SimPowers.TYPES:
		assert_true(GameUi.has_command(t), "UI knows %s" % t)
	for t in SimEconCommands.OWN_TYPES:
		assert_true(GameUi.has_command(t), "UI knows %s" % t)
	assert_eq(PowersPanel.command_for(PowersPanel.def("heal")), "power_heal")
	assert_false(GameUi.has_command("no_such_command"))


func test_powers_through_econ_commands() -> void:
	assert_true(GameUi.has_command("power_heal"), "ECON powers are commands")
	var w := _w()
	var t := _town()
	var pools: Dictionary = w.get("faith_pools")
	pools[ui.player_id()] = 200.0
	var p: Person = w.people[int(SimTowns.residents(w, t.id)[0])]
	p.needs["health"] = 30.0
	ui.powers._cast(PowersPanel.def("heal"), {"kind": "person", "id": p.id, "tile": Vector2i(p.pos.round())})
	game.call("step_tick")
	assert_true(float(p.needs["health"]) >= 99.0, "heal through the palette: %s" % p.needs["health"])
	assert_true(float(pools[ui.player_id()]) < 200.0, "faith spent")
	var goals := GameUiData.goals(w, t)
	assert_true(goals.size() >= 1, "ECON goals shown")
	var checks := GameUiData.tier_checklist(w, t)
	assert_true(checks.size() >= 2, "tier checklist from SimGoals")
	ui.powers.toggle()
	ui.powers.refresh()
	ui.overlay_bar.set_overlay("water")
	ui.overlay_bar.set_overlay("beauty")
	ui.overlay_bar.set_overlay("")


## QA: a rival god without a town (joined a rivals game, or an empty rivals
## server) had no way to found one: found_town had no UI.
func test_rival_god_founds_first_town_from_the_map() -> void:
	var other := SimSetup.start_new_world(192, 31, "rivals", [{"id": 7, "name": "Other god"}], "wagon")
	game.call("set_world", other, true)
	ui._on_world_started()
	assert_false(ui.tutorial.active, "no tutorial on another god's camp")
	var w := SimSetup.start_new_world(192, 31, "rivals", [], "wagon")
	game.call("set_world", w, true)
	ui._on_world_started()
	assert_eq(w.towns.size(), 0, "an empty rivals world")
	assert_eq(ui.world_map.own_town(w), 0, "no town of our own yet")
	var dialogs_before := 0
	for c in ui.get_children():
		if c is ConfirmationDialog:
			dialogs_before += 1
	assert_true(ui.world_map.site_clicked(w, 0), "a free site offers founding")
	var dlg: ConfirmationDialog = null
	for c in ui.get_children():
		if c is ConfirmationDialog:
			dlg = c
	assert_true(dlg != null and ui.get_children().filter(func(n: Node) -> bool: return n is ConfirmationDialog).size() > dialogs_before, "founding dialog")
	# QA: the dialog grew taller than the screen (autowrap text measured at zero width).
	assert_true(dlg.size.y < 400, "founding dialog fits on screen: %s" % dlg.size)
	dlg.confirmed.emit()
	game.call("step_tick")
	assert_true(ui.world_map.own_town(w) != 0, "found_town made our town")
	ui._process(0.3)
	assert_eq(ui.town_id, ui.world_map.own_town(w), "the HUD switches to the new town")


## QA: the send-founders dialog showed a stock shortfall only as an error
## toast after clicking. It now lists the cart against the stock and keeps
## "Send them" disabled with the reason until the stores have enough.
func test_send_founders_shows_the_shortfall_before_sending() -> void:
	SimEconData._cache["economy.found.daughter_towns"] = true   # the switched-off mechanics stay tested
	var w := _w()
	var t := _town()
	if t.tier < Town.Tier.HAMLET:
		t.tier = Town.Tier.HAMLET
	for g in ["food", "wood", "stone", "tools"]:
		t.stock[g] = 200
	var hid := 0
	for id in World.sorted_ids(w.households):
		var hh: Household = w.households[id]
		if hh.town_id == t.id and not SimTowns.members(w, hh).is_empty():
			hid = int(id)
			break
	var site := -1
	for ts in w.town_sites:
		if WorldMapWindow.founders_check(w, ui.player_id(), t, int(ts["id"]), hid)["ok"]:
			site = int(ts["id"])
			break
	assert_true(site >= 0, "a free site to found on")
	var need: Dictionary = SimEconData.d("economy.found.min_cart")
	var cart := WorldMapWindow.founders_cart(t)
	assert_eq(int(cart["wood"]), int(need["wood"]), "the required wood")
	assert_eq(int(cart.get("tools", 0)), 2, "spare tools ride along")
	t.stock["tools"] = 0
	assert_false(WorldMapWindow.founders_cart(t).has("tools"), "missing extras never block a founding")
	assert_true(WorldMapWindow.founders_check(w, ui.player_id(), t, site, hid)["ok"], "no tools is fine")
	t.stock["wood"] = 12
	var chk := WorldMapWindow.founders_check(w, ui.player_id(), t, site, hid)
	assert_false(bool(chk["ok"]), "short of wood")
	assert_has(str(chk["reason"]), "wood (%d needed, %s has 12)" % [int(need["wood"]), t.name])
	var wood_row: Dictionary = (chk["rows"] as Array).filter(func(r: Dictionary) -> bool: return r["good"] == "wood")[0]
	assert_true(bool(wood_row["short"]) and int(wood_row["have"]) == 12, "the wood row is marked short")
	# The dialog: disabled with the reason before any click.
	assert_true(ui.world_map.site_clicked(w, site), "a dialog opens")
	var dlg := ui.find_child("FoundersDialog", true, false) as ConfirmationDialog
	assert_true(dlg != null, "send-founders dialog")
	assert_true(dlg.get_ok_button().disabled, "Send them is disabled while short")
	var reason := dlg.find_child("Reason", true, false) as Label
	assert_true(reason.visible and reason.text.contains("wood (%d needed" % int(need["wood"])), "reason shown: %s" % reason.text)
	assert_true(dlg.size.y < 600, "the dialog fits on screen: %s" % dlg.size)
	var grid := dlg.find_child("Cart", true, false) as GridContainer
	var cells: Array[String] = []
	for c in grid.get_children():
		cells.append((c as Label).text)
	assert_true(cells.has("12"), "the stock is listed: %s" % [cells])
	# Enough again: the button comes back (the dialog re-checks every second
	# and on a household change).
	t.stock["wood"] = 200
	(dlg.find_child("Households", true, false) as OptionButton).item_selected.emit(0)
	assert_false(dlg.get_ok_button().disabled, "enabled once the stores have enough")
	assert_false(reason.visible, "no reason when it works")
	var towns_before := w.towns.size()
	dlg.confirmed.emit()
	game.call("step_tick")
	assert_eq(w.towns.size(), towns_before + 1, "the founders founded a town")


## Playtest 0.3.0: every pantry showed red "0.0 days" and "Pantry almost
## empty" while the town had 15 days of food. Villagers eat from the stock
## when the pantry is empty, so only both together are a shortage.
func test_empty_pantry_is_no_shortage_while_the_stock_feeds_everyone() -> void:
	var w: World = game.get("world")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var hh: Household = null
	for hid in World.sorted_ids(w.households):
		if (w.households[hid] as Household).town_id == town.id and not SimTowns.members(w, w.households[hid]).is_empty():
			hh = w.households[hid]
			break
	assert_true(hh != null, "a household")
	hh.pantry["food"] = 0
	town.food_days = 15.0
	assert_false(GameUiData.pantry_short(w, hh), "15 days in stock: not short")
	assert_false("Pantry almost empty" in GameUiData.household_mood_reasons(w, hh), "no false reason")
	town.food_days = 1.0
	assert_true(GameUiData.pantry_short(w, hh), "empty pantry and 1 day in stock: short")
	hh.pantry["food"] = 200
	assert_false(GameUiData.pantry_short(w, hh), "a full pantry is never short")


## Playtest 0.3.0: the "Choose a bonus" card lingered although the bonus
## window opens by itself; a finished landmark is a chronicle line only.
func test_finished_landmark_makes_no_event_card() -> void:
	assert_true("landmark_done" in EventFeed.QUIET, "landmark_done is quiet (no card)")


## 0.3.0 playtest: "where is my steel?" The top bar had no steel or
## concrete chip; they appear with their stage or any stock.
func test_steel_and_concrete_chips_appear_with_their_stage() -> void:
	var t: Town = ui.town()
	t.tier = Town.Tier.CITY
	t.stock["steel"] = 0
	t.stock["concrete"] = 0
	ui.hud_top.refresh()
	assert_false((ui.hud_top._chips["steel"]["panel"] as Control).visible, "no steel chip in a city without steel")
	t.tier = Town.Tier.INDUSTRIAL_CITY
	ui.hud_top.refresh()
	assert_true((ui.hud_top._chips["steel"]["panel"] as Control).visible, "steel chip in the industrial city")
	assert_false((ui.hud_top._chips["concrete"]["panel"] as Control).visible, "no concrete chip yet")
	t.stock["concrete"] = 5
	ui._summary = {}
	ui.hud_top.refresh()
	assert_true((ui.hud_top._chips["concrete"]["panel"] as Control).visible, "concrete chip once there is concrete")


## 0.3.0 playtest: "if I click on 2 more it always vanishes again and I
## can't read it". A card brought up with "n more" stays until closed.
func test_card_from_n_more_stays_until_closed() -> void:
	var cards := ui.cards
	cards.clear_all()
	cards.now_ms = 90000
	for k in ["festival", "harvest", "market_open"]:
		cards.push(EventFeed.make(k, 1, ui.town_id, "News: %s" % k, "", []))
	cards._show_next()
	var key := str(cards.shown[cards.shown.size() - 1]["key"])
	assert_true(bool(cards.shown[cards.shown.size() - 1].get("pinned", false)), "the asked-for card is pinned")
	cards.now_ms += int((EventCards.INFO_LIFETIME + 5.0) * 1000.0)
	cards.refresh()
	var still := false
	for c in cards.shown:
		if str(c["key"]) == key:
			still = true
	assert_true(still, "it does not retire on its own")
	cards.dismiss(key)
	for c in cards.shown:
		assert_true(str(c["key"]) != key, "closed by its X")


## 0.3.0 playtest: a "<null>" legend. Overlay kinds without a map (power,
## transport, safety) are ignored instead of opening an empty legend.
func test_unknown_overlay_kind_opens_no_empty_legend() -> void:
	ui.overlay_bar.set_overlay("no_such_kind")
	assert_eq(ui.overlay_bar.current, "", "no overlay for an unknown kind")
	assert_false(ui.overlay_bar._legend.visible, "no empty legend")
	ui.overlay_bar.set_overlay("water")
	assert_eq(ui.overlay_bar.current, "water")
	assert_eq(ui.overlay_bar._legend_title.text, "Water")
	ui.overlay_bar.set_overlay("")


func test_people_chip_is_one_number_with_tenants() -> void:
	var w := _w()
	var t := _town()
	t.radius = maxi(t.radius, 30)
	var home := SimSetup.place_done(w, t, "cottage", t.center + Vector2i(10, -10), t.radius)
	assert_true(home != null, "a home for tenants (any home with tenants counts)")
	home.tenants = 12
	w.structures_revision += 1
	ui.hud_top.refresh()
	var people := int(ui.summary()["people"])
	var c := ui.hud_top.chip("people")
	assert_eq(str(c["text"]), str(people + 12), "villagers and tenants in one number (0.3.1 playtest)")
	assert_has(str(c["tip"]), "%d residents" % (people + 12))
	assert_has(str(c["tip"]), "12 tenants")


func test_every_building_says_what_it_is_for() -> void:
	for id in SimCatalog.building_ids():
		assert_true(str(SimCatalog.building(id).get("about", "")).length() > 20, "%s has an about sentence" % id)
	# 0.3.1 playtest: the office tower's text said only "8 merchant jobs".
	var office := BuildBar.describe("office")
	assert_has(office, "earns 3 coins a day per worker")
	assert_has(office, "needs power")
	assert_has(office, "tenants can work here")
	assert_has(BuildBar.describe("smithy"), "makes tools from 2 iron ore + 1 wood")
	assert_has(BuildBar.describe("aqueduct"), "running water within 20 tiles")
