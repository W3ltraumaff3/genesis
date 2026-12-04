class_name AppCleanup
extends RefCounted
## Clean shutdown (docs/specs/ui.md §9). Static vars of scripts outlive the
## scene tree: Godot's exit leak check runs before scripts are unloaded, so
## every cached Theme, Font, Texture, StyleBox, Material or Mesh held in a
## static would be reported as leaked. main.gd calls release_static_caches()
## when the app quits.
##
## Each entry: script path -> static var names. Dictionaries and Arrays are
## emptied in place (typed arrays keep their type), Objects are set to null.
## Scripts that were never loaded are skipped (nothing to free, and loading
## them at exit would only cost time).

const STATICS := {
	# SHELL
	"res://src/ui/theme/genesis_theme.gd": ["_cached", "_fonts"],
	"res://src/ui/shell/shell_saves.gd": ["_cache"],
	"res://src/ui/shell/shell_links.gd": ["_links"],
	# HUD / UI-GAME
	"res://src/ui/hud/ui_style.gd": ["_theme", "_fonts"],
	"res://src/ui/hud/ui_icons.gd": ["_cache"],
	"res://src/ui/hud/ui_data.gd": ["_scripts", "_data"],
	# VIEW
	"res://src/view/person_kit.gd": ["_meshes", "_material"],
	"res://src/view/terrain_layers.gd": ["_cached"],
	"res://src/view/tree_kit.gd": ["_leaf_tex", "_materials"],
	"res://src/view/valley_effects.gd": ["_glow_tex"],
	"res://src/view/view_catalog.gd": ["_entries"],
	"res://src/view/view_materials.gd": ["_noise", "_noise_normal", "_cache", "_building", "_night_materials",
			"_foliage_materials"],
	"res://src/view/view_models.gd": ["_cache"],
	# NET
	"res://src/net/codec.gd": ["_schemas", "_plans"],
	# SIM (plain data, emptied so the next run starts fresh)
	"res://src/sim/catalog.gd": ["_buildings", "_building_order", "_balance", "_names", "_bal_cache"],
	"res://src/sim/econ_data.gd": ["_data", "_cache"],
	"res://src/sim/history.gd": ["_data"],
}


## Empties the static caches listed in STATICS. Returns how many were reset.
static func release_static_caches() -> int:
	var n := 0
	for path in STATICS:
		if not ResourceLoader.has_cached(path):
			continue
		var script := load(path) as Script
		if script == null:
			continue
		for var_name in STATICS[path]:
			if reset_static(script, var_name):
				n += 1
	ShellPrefs.shutdown()
	return n


## Stops every audio player under `root` and drops its stream: a playback
## still running when the engine shuts down keeps its stream resources alive.
static func stop_audio(root: Node) -> int:
	if root == null:
		return 0
	# The Audio autoload outlives Main by a few frames during teardown; stop
	# it from starting the next track or loop before the players are emptied.
	var audio := root.get_node_or_null("Audio")
	if audio != null:
		audio.set_process(false)
		audio.set_physics_process(false)
		audio.process_mode = Node.PROCESS_MODE_DISABLED
	var n := 0
	var players: Array[Node] = []
	for cls in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		players.append_array(root.find_children("*", cls, true, false))
	for p in players:
		p.call("stop")
		p.set("stream", null)
		n += 1
	# The audio thread releases a stopped playback only after mixing its short
	# fade-out; without a mix pass before the engine shuts down, the playback
	# and its stream would be reported as leaked. Waiting a few mix periods at
	# exit is invisible to players.
	if n > 0 and DisplayServer.get_name() != "" and AudioServer.get_bus_count() > 0:
		OS.delay_msec(maxi(60, int(AudioServer.get_output_latency() * 2000.0)))
	return n


## Everything main.gd does when the app quits.
static func shutdown(root: Node) -> void:
	stop_audio(root)
	release_static_caches()


## Resets one static var of `script` (see STATICS). False if it does not exist.
static func reset_static(script: Script, var_name: String) -> bool:
	var v: Variant = script.get(var_name)
	if v == null:
		return false
	if v is Dictionary:
		(v as Dictionary).clear()
	elif v is Array:
		(v as Array).clear()
	elif v is Object:
		script.set(var_name, null)
	else:
		return false
	return true
