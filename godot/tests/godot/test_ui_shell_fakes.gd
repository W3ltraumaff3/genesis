extends RefCounted
## Fake autoloads for the shell tests (not a test file: no test_ methods).
## ShellApi.root_override points at `root`, whose children are named like the
## real autoloads, so the shell code runs the same paths as in the game.


class FakeSettings extends Node:
	signal graphics_changed
	var graphics_preset := "high"
	var graphics_overrides: Dictionary = {}
	var ai: Dictionary = {"provider": "ollama", "endpoint": "http://127.0.0.1:11434", "model": "qwen3.5:9b-q4_K_M",
			"profile": "sameMachinePlayerFirst"}
	var player_name := "Mara"
	var saves := 0

	func graphics_params() -> Dictionary:
		var p := {"sdfgi": graphics_preset in ["high", "ultra"], "ssao": graphics_preset != "low", "glow": true,
				"render_scale": 0.77 if graphics_preset == "low" else 1.0, "foliage_density": 1.0, "name": graphics_preset}
		for k in graphics_overrides:
			p[k] = graphics_overrides[k]
		return p

	func set_graphics_preset(p: String) -> void:
		graphics_preset = p
		save_settings()
		graphics_changed.emit()

	func save_settings() -> void:
		saves += 1


class FakeSave extends Node:
	var persist := false
	var worlds: Dictionary = {}   ## name -> info
	var deleted: Array[String] = []

	func list_worlds() -> PackedStringArray:
		var k: Array = worlds.keys()
		k.sort()
		return PackedStringArray(k)

	func world_info(name: String) -> Dictionary:
		return worlds.get(name, {})

	func has_world(name: String) -> bool:
		return worlds.has(name)

	func delete_world(name: String) -> Error:
		deleted.append(name)
		worlds.erase(name)
		return OK


class FakeNet extends Node:
	signal lan_games_changed
	signal connected
	signal connection_failed(reason: String)
	signal snapshot_progress(done: int, total: int)
	signal world_received(world: Variant)
	signal connection_lost
	signal reconnected
	signal disconnected(reason: String)
	signal player_joined(id: int)
	signal player_left(id: int, reason: String)
	signal upnp_status_changed(status: String)
	signal players_changed
	var calls: Array = []
	var host_result: int = OK
	var online := false
	var hosting := false
	var client := false
	var lan_games: Array = []
	var lan_listening := true
	var active_port := 24713
	var upnp_status := ""
	var external_ip := ""
	var max_players := 8
	var server_name := ""

	func start_solo(n: String, mode: String = "solo", reset: bool = true) -> void:
		calls.append(["start_solo", n, mode, reset])

	func host(n: String, opts: Dictionary = {}) -> Error:
		calls.append(["host", n, opts])
		if host_result == OK:
			online = true
			hosting = true
		return host_result as Error

	func join(ip: String, port: int, n: String, password: String = "") -> void:
		calls.append(["join", ip, port, n, password])

	func leave(reason: String = "") -> void:
		calls.append(["leave", reason])
		online = false
		hosting = false

	func start_lan_discovery() -> void:
		calls.append(["start_lan_discovery"])

	func stop_lan_discovery() -> void:
		calls.append(["stop_lan_discovery"])

	func is_online() -> bool:
		return online

	func is_host() -> bool:
		return hosting

	func is_client() -> bool:
		return client

	func is_reconnecting() -> bool:
		return false

	func local_player_id() -> int:
		return 1

	func last_server() -> Dictionary:
		return {}

	func submit_command(cmd: Dictionary) -> int:
		calls.append(["submit_command", cmd])
		return calls.size()

	func kick(id: int, ban: bool = false) -> bool:
		calls.append(["kick", id, ban])
		return true

	func set_player_role(id: int, role: String) -> bool:
		calls.append(["set_player_role", id, role])
		return true

	func set_permission(id: int, perm: String, on: bool) -> bool:
		calls.append(["set_permission", id, perm, on])
		return true

	func reason_text(r: String) -> String:
		return "text:" + r

	func called(method: String) -> Array:
		for c in calls:
			if c[0] == method:
				return c
		return []


class FakeGame extends Node:
	var world: Object = null
	var world_name := ""
	var speed := 1
	var saves := 0
	var authority := true

	func set_speed(v: int) -> void:
		speed = v

	func save_current(n: String = "") -> Error:
		saves += 1
		return OK

	func is_authority() -> bool:
		return authority

	func close_world() -> void:
		world = null


class FakeSession extends Node:
	signal players_changed
	var mode := "coop"
	var players: Dictionary = {
		1: {"id": 1, "name": "Mara", "color": Color("#e69f00"), "role": "host", "connected": true,
				"perms": {"build": true, "demolish": true, "spend": true, "powers": true}},
		2: {"id": 2, "name": "Tobias", "color": Color("#56b4e9"), "role": "builder", "connected": true,
				"perms": {"build": true, "demolish": false, "spend": true, "powers": false}},
		3: {"id": 3, "name": "Elin", "color": Color("#009e73"), "role": "visitor", "connected": false, "perms": {}},
	}

	func player_name(id: int) -> String:
		return str(players.get(id, {}).get("name", "?"))


class FakeAudio extends Node:
	var music_style := "original"
	var licensed := false
	var played: Array[String] = []

	func music_styles() -> Array:
		return [{"id": "medieval", "name": "Medieval pack", "available": licensed},
				{"id": "original", "name": "Original score", "available": true}]

	func set_music_style(style: String, _save: bool = true) -> void:
		music_style = style

	func play_ui(n: String) -> Node:
		played.append(n)
		return null


var root := Node.new()
var settings := FakeSettings.new()
var save := FakeSave.new()
var net := FakeNet.new()
var game := FakeGame.new()
var session := FakeSession.new()
var audio := FakeAudio.new()


func _init() -> void:
	for pair in [["Settings", settings], ["Save", save], ["Net", net], ["Game", game], ["Session", session], ["Audio", audio]]:
		(pair[1] as Node).name = pair[0]
		root.add_child(pair[1])


## Installs the fakes for ShellApi and resets prefs to defaults in memory.
func install() -> void:
	ShellApi.use_root(root)
	ShellPrefs.configure(false)
	ShellPrefs.reset_to_defaults()


func uninstall() -> void:
	ShellApi.use_root(null)
	ShellPrefs.configure(false)
	ShellPrefs.reset_to_defaults()
	root.free()


## Adds a control to the running tree (so _ready builds it).
static func mount(c: Node) -> Node:
	(Engine.get_main_loop() as SceneTree).root.add_child(c)
	return c


static func unmount(c: Node) -> void:
	if c != null and is_instance_valid(c):
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
		c.free()
