extends TestCase
## The overlay bar (ui.md §3 "Overlay bar"): every coverage kind has an
## overlay, offered once the town can build it; a flat row early, folded
## into Needs / City / Land later with the last used pinned; placing a
## service shows its coverage and gives the player's overlay back; the
## inspector offers a Show button per coverage kind.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 41, "solo", [1], "wagon")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func after_each() -> void:
	ui.free()
	game.free()


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


## The town at the last stage with every tech known.
func _unlock_all() -> void:
	var t := _town()
	t.tier = SimProgress.stage_count() - 1
	var r := SimProgress.research_rw(t)
	for id in SimProgress.tech_ids():
		(r["done"] as Array).append(id)
	ui.overlay_bar.refresh()


func test_every_coverage_kind_has_an_overlay() -> void:
	for k in SimCoverage.KINDS:
		assert_true(OverlayGrids.KINDS.has(k), "an overlay for %s" % k)
		assert_true(OverlayGrids.NAMES.has(k) and OverlayGrids.HINTS.has(k) and OverlayGrids.COLORS.has(k), "texts for %s" % k)
	assert_eq(OverlayGrids.kinds_of(SimCatalog.building("aqueduct")), ["water", "running_water"] as Array[String])
	assert_eq(OverlayGrids.primary_kind(SimCatalog.building("aqueduct")), "running_water", "the aqueduct is for running water")
	assert_eq(OverlayGrids.primary_kind(SimCatalog.building("police_station")), "safety")
	assert_eq(OverlayGrids.primary_kind(SimCatalog.building("substation")), "power", "substations pass power on")
	assert_eq(OverlayGrids.reach_of(SimCatalog.building("substation"), "power"), 14.0)
	assert_eq(OverlayGrids.primary_kind(SimCatalog.building("cottage")), "", "homes cover nothing")


func test_early_town_gets_a_short_flat_row() -> void:
	ui.overlay_bar.refresh()
	var shown := ui.overlay_bar.shown
	assert_false(ui.overlay_bar.folded, "flat at the start: %s" % [shown])
	assert_true(shown.size() <= OverlayBar.FLAT_MAX)
	assert_false(shown.has("power") or shown.has("safety") or shown.has("transport"), "no city services yet: %s" % [shown])
	assert_eq(ui.overlay_bar.strip_kinds(), shown, "every offered overlay is a button")


func test_late_town_folds_into_categories() -> void:
	_unlock_all()
	var bar := ui.overlay_bar
	assert_true(bar.folded, "%d overlays fold" % bar.shown.size())
	for k in OverlayGrids.KINDS:
		assert_true(bar.shown.has(k), "%s offered at the last stage" % k)
	assert_true(bar.strip_kinds().is_empty(), "nothing pinned yet")
	bar.open_category("city")
	assert_eq(bar.category_kinds(), ["power", "transport", "safety"] as Array[String])
	bar.set_overlay("safety")
	assert_eq(bar.current, "safety")
	assert_eq(bar.open_group, "", "a pick closes the grid")
	assert_true(bar._legend.visible and bar._legend_title.text == "Safety")
	bar.set_overlay("water")
	assert_eq(bar.strip_kinds(), ["water", "safety"] as Array[String], "the last two stay pinned")
	bar.set_overlay("market")
	assert_false(bar.strip_kinds().has("safety"), "only two pins")
	bar.set_overlay("")
	bar.cycle()
	assert_eq(bar.current, bar.shown[0], "O starts at the first offered overlay")


func test_placing_a_service_shows_its_coverage() -> void:
	_unlock_all()
	var bar := ui.overlay_bar
	bar.set_overlay("beauty")
	ui.build_tool.start_place("fire_station")
	assert_eq(bar.current, "safety", "the fire station's coverage")
	assert_true(ui.build_tool.reach_at("fire_station", ui.town_id) >= 22.0, "its reach for the ring")
	ui.build_tool.start_place("aqueduct")
	assert_eq(bar.current, "running_water", "switching buildings switches the overlay")
	ui.build_tool.start_place("cottage")
	assert_eq(bar.current, "beauty", "a home gives the player's overlay back")
	ui.build_tool.start_place("well")
	ui.build_tool.cancel()
	assert_eq(bar.current, "beauty", "and so does cancelling")
	ui.build_tool.start_place("well")
	bar.set_overlay("jobs")
	ui.build_tool.cancel()
	assert_eq(bar.current, "jobs", "a pick while placing stays")


func test_inspector_offers_a_button_per_coverage_kind() -> void:
	_unlock_all()
	var w := _w()
	var t := _town()
	t.radius = maxi(t.radius, 30)
	var aq := SimSetup.place_done(w, t, "aqueduct", t.center + Vector2i(8, 8), t.radius)
	assert_true(aq != null, "an aqueduct")
	ui.select_structure(aq.id, false)
	ui.inspector.refresh()
	var labels: Array[String] = []
	for b in ui.inspector.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree():
			labels.append((b as Button).text)
	assert_true(labels.has("Show water") and labels.has("Show running water"), "both: %s" % [labels])
