extends Node
## Net: ENet transport (UDP 24713), UPnP, LAN discovery (24714), handshake,
## join-any-time world sync, commands, reconnects, dedicated server.
## Spec: docs/specs/networking.md. Owner: stream NET.
##
## All RPCs live on this node, so its path (/root/Net) is the same on every
## peer. Solo uses OfflineMultiplayerPeer (peer 1, no socket): one code path.
## Player ids are Session ids (stable per world through the player key); Net
## maps them to the current ENet peer ids.

## 3: entity parts with cadences, World.events by id (snapshot v3, delta v3),
##    world name in LAN announcements; 2: water_surface as a terrain array.
## 5: the world clock (speed, waiting for players, paused by) in the session
##    state; clock commands (set_speed, pause, resume, start_game).
## 7: speeds 1/2/5/10; the clock carries locked, skipping, why, slow_n; clock
##    commands set_speed_lock, skip_to_morning, cancel_skip.
## 8: living villagers (person dream fields, petition kinds, remote AI kind
##    petition_text).
## 9: World.history (the valley's record for the book and the finale) in the
##    world meta.
## 10: co-op state (deposits, deals, contracts, merges, shared services,
##    contributions, caravan kinds, co-op commands; economy.md §6b).
## 11: stages 7-10 (tenants, tenant mood and the Great Work on structures,
##    offer_faith; simulation.md §16g).
const PROTOCOL_VERSION := 12
## Commands Net hands to Game.control_command (after the Session admin check):
## the clock is host state, not simulation state.
const CLOCK_COMMANDS: Array[String] = ["set_speed", "pause", "resume", "start_game", "set_speed_lock", "skip_to_morning",
	"cancel_skip"]
const PORT := 24713
const LAN_PORT := 24714
const MAX_PLAYERS := 8
const UPNP_DESC := "GENESIS"
const IDENTITY_PATH := "user://net_identity.cfg"

const CHANNELS := 4
const CH_LOBBY := 0       # handshake, session state, kicks (reliable)
const CH_WORLD := 1       # snapshot chunks, deltas, checksums (reliable)
const CH_COMMAND := 2     # commands and results (reliable)
const CH_LIVE := 3        # positions and camera (unreliable ordered)

const HANDSHAKE_TIMEOUT_S := 8.0
const REJECT_LINGER_S := 1.0
const GOODBYE_LINGER_S := 0.3
const MAX_PENDING := 16
const LAN_INTERVAL_S := 1.0
const LAN_EXPIRE_S := 4.0
const RECONNECT_S := 60.0
const RETRY_INTERVAL_S := 2.0
const PEER_TIMEOUT_LIMIT := 32
const PEER_TIMEOUT_MIN_MS := 5000
const PEER_TIMEOUT_MAX_MS := 15000

const DELTA_INTERVAL_S := 0.25
const SLICE_BUDGET_USEC := 2500
const CHECKSUM_INTERVAL_S := 5.0
const RESYNC_MIN_INTERVAL_S := 10.0
const SNAPSHOT_CHUNK := 65536
const CAMERA_INTERVAL_S := 0.25
const STATUS_INTERVAL_S := 2.0   # player status (ping, connection state) to clients
const STATUS_STATES: Array[String] = ["connected", "reconnecting", "away"]
const CMD_MAX_BYTES := 8192
const CMD_BURST := 40.0
const CMD_RATE := 20.0
## AI requests from clients (chat, settler stories; ai.md §2): per-peer token
## bucket on top of the AI scheduler's own fair share and per-player limits.
const AI_MAX_BYTES := 4096
const AI_BURST := 4.0
const AI_RATE := 0.25            # sustained: one request every 4 s
const AI_TEXT_MAX := 2000

enum Mode { NONE, SOLO, HOST, SERVER, CONNECTING, CLIENT, RECONNECTING }

## Player-facing texts for reason keys (UI shows reason_text(reason)).
const REASONS := {
	"NET_ERR_VERSION": "The host runs a different version of GENESIS.",
	"NET_ERR_PASSWORD": "Wrong password.",
	"NET_ERR_FULL": "The world is full.",
	"NET_ERR_BANNED": "You can't join this world.",
	"NET_ERR_NAME": "Please choose a player name.",
	"NET_ERR_KEY": "Your player identity is invalid.",
	"NET_ERR_TIMEOUT": "The host did not answer.",
	"NET_ERR_CONNECT": "Could not reach the host. Check the address and that the port is open.",
	"NET_ERR_LOST": "Lost the connection to the host.",
	"NET_ERR_HOST_CLOSED": "The host closed the world.",
	"NET_ERR_KICKED": "The host removed you from the world.",
	"NET_ERR_PORT": "Could not open the game port. Is another game already hosting on it?",
	"NET_ERR_OFFLINE": "Not connected.",
	"NET_ERR_NO_GAME": "No world is running.",
	"NET_ERR_NO_PLAYER": "You are not a player in this world.",
	"NET_ERR_BAD_COMMAND": "That action could not be sent.",
	"NET_ERR_RATE": "Too many actions at once. Slow down a little.",
	"PERM_BUILD": "You are not allowed to build in this world.",
	"PERM_DEMOLISH": "You are not allowed to demolish here.",
	"PERM_SPEND": "You are not allowed to spend the shared stock.",
	"PERM_POWERS": "You are not allowed to use powers on people.",
	"PERM_FOUND": "You are not allowed to found new towns in this world.",
	"PERM_PLAYER": "Visitors can't change that.",
	"PERM_TOWN": "This town belongs to another god.",
	"PERM_ADMIN": "Only the host can do that.",
}

signal players_changed                         # Session list or connection state changed
signal connected                               # client: welcomed by the host
signal connection_failed(reason: String)       # client: could not join (reason key)
signal disconnected(reason: String)            # client: left the world for good
signal connection_lost                         # client: lost the host, reconnecting in the background
signal reconnected                             # client: back after connection_lost
signal player_joined(player_id: int)           # host: a player (new or returning) is in
signal player_left(player_id: int, reason: String)   # host: "left", "lost", "kicked"
signal lan_games_changed
signal upnp_status_changed(status: String)
signal world_received(world: World)            # client: a full snapshot was applied
signal world_delta_applied(tick: int, changes: Dictionary)   # client
signal positions_applied(tick: int)            # client
signal snapshot_progress(done: int, total: int)   # client: chunks of the incoming world
signal checksum_checked(ok: bool, seq: int)    # client
signal command_result(request_id: int, result: Dictionary)
signal ai_result(request_id: int, result: Dictionary)   # client: answer to request_ai {ok, text, source, error}
signal session_ended(reason: String)           # any mode: hosting/joining stopped
signal server_empty_changed(empty: bool)       # dedicated server: nobody / somebody connected
signal player_status_changed                   # player_status (ping, connected/reconnecting/away) changed

var mode: int = Mode.NONE
var max_players: int = MAX_PLAYERS
var server_name: String = ""
## Announced on the LAN; "" = Game.world_name.
var world_name: String = ""
var dedicated: bool = false
var active_port: int = PORT
var upnp_status: String = ""
var external_ip: String = ""
var lan_games: Array = []
var lan_listening: bool = false
## Player id -> {ping (ms, -1 unknown), state: connected|reconnecting|away}
## (host: measured every STATUS_INTERVAL_S; client: as the host sent it).
var player_status: Dictionary = {}
var quiet: bool = false
## false in tests and the smoke tool: no identity file is read or written.
var persist: bool = true
var player_key: String = ""
## Tests: stand-ins for /root/Game and /root/Session.
var game_override: Node = null
var session_override: Node = null
## Tests: the Ai node that serves client AI requests on the host (else /root/Ai).
var ai_override: Node = null
## Tests: a fake clock (seconds) instead of the real one when >= 0.
var clock_override: float = -1.0
## Smoke/tests: pretend to speak another protocol.
var test_protocol: int = -1
## Client: the replica of the host's world.
var replica := NetReplica.new()

var _password: String = ""          # host
var _local_name: String = ""
var _local_player: int = 0          # Session id of this machine's player (0 on a dedicated server / before welcome)
var _session_serial: int = 0
var _closing: Array[MultiplayerPeer] = []
var _lingering: Array[MultiplayerPeer] = []
var _shut_down: bool = false
var _announce_lan: bool = true

# host
var _pending: Dictionary = {}       # peer -> {deadline, nonce, rejected}
var _peer_player: Dictionary = {}   # peer -> player id
var _player_peer: Dictionary = {}   # player id -> peer
var _tokens: Dictionary = {}        # token -> player id
var _token_of: Dictionary = {}      # player id -> token
var _clients: Dictionary = {}       # peer -> client sync state (see _new_client)
var _tracker := NetDeltaTracker.new()
var _world: World = null
var _delta_due: float = 0.0
var _delta_urgent: bool = false
var _checksum_due: float = 0.0
var _positions_due: float = 0.0
var _session_dirty: bool = false
var _status_due: float = 0.0
var _lost_at: Dictionary = {}       # host: player id -> when their connection was lost
var _snapshot_serial: int = 0
var _was_empty: bool = true
var _idle_since: float = 0.0
var _hooked_game: Node = null
var _hooked_session: Node = null

# client
var _server_ip: String = ""
var _server_port: int = 0
var _password_try: String = ""
var _token: String = ""
var _player_id: int = 0
var _snap: Dictionary = {}          # {id, count, chunks, got}
var _pending_checksums: Array = []  # [[seq, hash], ...]
var _last_resync_request: float = -1000.0
var _camera_tile := Vector2.ZERO
var _camera_dirty: bool = false
var _camera_set: bool = false
var _camera_sent_at: float = -1000.0
var _reconnect_deadline: float = 0.0
var _retry_at: float = 0.0
var _attempt_started: float = 0.0
var _attempt_connected: bool = false
var _handshake_deadline: float = 0.0
var _next_request: int = 1

# LAN / UPnP
var _lan_tx: PacketPeerUDP = null
var _lan_tx_left: float = 0.0
var _lan_rx: PacketPeerUDP = null
var _lan_seen: Dictionary = {}
var _upnp: UPNP = null
var _upnp_port: int = 0
var _upnp_jobs: Array[Dictionary] = []

# stats
var _stats: Dictionary = {}         # peer -> {"world": bytes this window, "live": ..., "world_bps", "live_bps"}
var _stats_window_start: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sm := multiplayer as SceneMultiplayer
	if sm != null:
		sm.server_relay = false
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	var args := _all_args()
	for a in args:
		if a.begins_with("--player-key=") and _valid_key(a.get_slice("=", 1)):
			player_key = a.get_slice("=", 1).to_lower()
	# Autostart only in a normal game boot (not under -s tool scripts, which drive Net themselves).
	# A dedicated-server export (feature tag) serves without needing the flag.
	var wants_server := args.has("--server") or OS.has_feature("dedicated_server")
	if wants_server and get_parent() == get_tree().root and get_tree().get_script() == null:
		_start_from_args.call_deferred(args)


func _start_from_args(args: PackedStringArray) -> void:
	if start_dedicated(parse_server_args(args)) != OK:
		get_tree().quit(1)


func _process(delta: float) -> void:
	poll(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		shutdown()


## One network frame (called from _process; tests call it directly).
func poll(delta: float) -> void:
	var now := _now()
	_poll_upnp_jobs(false)
	_tick_handshake(now)
	_tick_reconnect(now)
	_tick_lan(delta)
	if _is_hosting():
		_tick_host(now)
	elif mode == Mode.CLIENT:
		_tick_camera(now)


# --- Public API ------------------------------------------------------------------

## Solo play: a local host with one player, no socket.
func start_solo(player_name: String, session_mode: String = "solo", reset_session: bool = true) -> void:
	leave()
	_session_serial += 1
	mode = Mode.SOLO
	_local_name = _clean_name(player_name, "Player")
	_begin_session(session_mode, reset_session)
	_local_player = _session().register(_identity_key(), _local_name, "host", preferred_color())
	_hook_game()
	players_changed.emit()


## Listen server. opts: port (24713), upnp (true), lan (true), password (""),
## mode ("coop"), max_players (8), reset_session (true; false keeps a Session
## imported from a save).
func host(player_name: String, opts: Dictionary = {}) -> Error:
	leave()
	var port := int(opts.get("port", PORT))
	var err := _create_server(port, int(opts.get("max_players", MAX_PLAYERS)))
	if err != OK:
		return err
	mode = Mode.HOST
	_local_name = _clean_name(player_name, "Host")
	server_name = _local_name
	_password = str(opts.get("password", ""))
	_announce_lan = bool(opts.get("lan", true))
	_begin_session(str(opts.get("mode", "coop")), bool(opts.get("reset_session", true)))
	world_name = str(opts.get("world_name", ""))
	_local_player = _session().register(_identity_key(), _local_name, "host", preferred_color())
	_hook_game()
	# A world already running (tests, a loaded save): the host gets its start too.
	_game_player_joined(_local_player)
	if _announce_lan:
		_start_lan_broadcast()
	if bool(opts.get("upnp", true)):
		_start_upnp(port)
	_log("Hosting '%s' on UDP port %d (protocol %d, version %s)" % [server_name, port, PROTOCOL_VERSION, game_version()])
	players_changed.emit()
	return OK


## Dedicated server (no local player). opts as parse_server_args() returns.
func start_dedicated(opts: Dictionary = {}) -> Error:
	leave()
	var port := int(opts.get("port", PORT))
	var err := _create_server(port, int(opts.get("max_players", MAX_PLAYERS)))
	if err != OK:
		_log("Cannot listen on UDP port %d (error %d): %s" % [port, err, reason_text("NET_ERR_PORT")])
		return err
	mode = Mode.SERVER
	dedicated = true
	server_name = str(opts.get("name", "GENESIS server"))
	world_name = str(opts.get("world", ""))
	_password = str(opts.get("password", ""))
	_announce_lan = bool(opts.get("lan", true))
	_begin_session(str(opts.get("mode", "coop")), bool(opts.get("reset_session", true)))
	_hook_game()
	if _announce_lan:
		_start_lan_broadcast()
	if bool(opts.get("upnp", true)):
		_start_upnp(port)
	_log("Dedicated server '%s' listening on UDP port %d (protocol %d, version %s, mode %s, max %d players%s)"
			% [server_name, port, PROTOCOL_VERSION, game_version(), _session().mode, max_players,
			", password" if _password != "" else ""])
	var game := _game()
	if game != null and game.has_method("host_world"):
		game.call("host_world", opts)
	_was_empty = true
	server_empty_changed.emit(true)
	return OK


## Join a host. Results: connected / connection_failed(reason).
func join(ip: String, port: int, player_name: String, password: String = "") -> void:
	leave()
	_session_serial += 1
	_local_name = _clean_name(player_name, "")
	_server_ip = ip.strip_edges()
	_server_port = port
	_password_try = password
	if _local_name == "":
		_emit_failed_later.call_deferred(_session_serial, "NET_ERR_NAME")
		return
	_identity_key()
	mode = Mode.CONNECTING
	_handshake_deadline = _now() + HANDSHAKE_TIMEOUT_S
	if not _connect_client():
		mode = Mode.NONE
		_emit_failed_later.call_deferred(_session_serial, "NET_ERR_CONNECT")


## Leaves whatever we are doing. A deliberate leave tells the other side (bye /
## host closed). Safe to call from Net signal handlers.
func leave(reason: String = "") -> void:
	var was := mode
	var said_bye := _say_goodbye()
	mode = Mode.NONE
	_session_serial += 1
	_stop_lan_broadcast()
	_remove_upnp()
	_drop_peer(GOODBYE_LINGER_S if said_bye else 0.0)
	_unhook_game()
	if was == Mode.HOST or was == Mode.SERVER or was == Mode.SOLO:
		var s := _session()
		if s != null:
			for id in s.connected_ids():
				s.set_connected(id, false)
	elif was != Mode.NONE:
		var s2 := _session()
		if s2 != null:
			s2.reset("solo")
	dedicated = false
	upnp_status = ""
	external_ip = ""
	_password = ""
	world_name = ""
	_local_player = 0
	_pending.clear()
	_peer_player.clear()
	_player_peer.clear()
	_tokens.clear()
	_token_of.clear()
	_clients.clear()
	_stats.clear()
	_tracker.clear()
	_lost_at.clear()
	_status_due = 0.0
	if not player_status.is_empty():
		player_status = {}
		player_status_changed.emit()
	_world = null
	_delta_urgent = false
	_token = ""
	_player_id = 0
	_snap = {}
	_pending_checksums.clear()
	_attempt_connected = false
	replica = NetReplica.new()
	if was != Mode.NONE:
		session_ended.emit(reason if reason != "" else "left")


func is_host() -> bool:
	return mode == Mode.SOLO or mode == Mode.HOST or mode == Mode.SERVER


func is_client() -> bool:
	return mode == Mode.CLIENT or mode == Mode.RECONNECTING or mode == Mode.CONNECTING


## True with real peers involved (host, server or client).
func is_online() -> bool:
	return mode != Mode.NONE and mode != Mode.SOLO


func is_reconnecting() -> bool:
	return mode == Mode.RECONNECTING


func reconnect_time_left() -> float:
	return maxf(0.0, _reconnect_deadline - _now()) if mode == Mode.RECONNECTING else 0.0


## Ping and connection state of a player: {ping: ms (-1 unknown, 0 the host
## itself), state: "connected" | "reconnecting" | "away"}. Host and client.
func status_of(player_id: int) -> Dictionary:
	if is_client() and player_id == local_player_id() and is_reconnecting():
		return {"ping": -1, "state": "reconnecting"}
	if _is_hosting():
		var live := player_status_all()
		if live.has(player_id):
			return live[player_id]
	elif player_status.has(player_id):
		return (player_status[player_id] as Dictionary).duplicate()
	var s := _session()
	var on: bool = s != null and s.has_player(player_id) and bool(s.players[player_id].get("connected", false))
	if player_id != 0 and player_id == local_player_id():
		on = true
	return {"ping": 0 if is_host() and player_id == _local_player else -1, "state": "connected" if on else "away"}


## Host: the status of every Session player, measured now.
func player_status_all() -> Dictionary:
	var out := {}
	var s := _session()
	if s == null:
		return out
	var now := _now()
	var enet: ENetMultiplayerPeer = null
	if multiplayer != null and multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		enet = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var ids: Array = s.players.keys()
	ids.sort()
	for id in ids:
		var pid := int(id)
		var st := {"ping": -1, "state": "away"}
		if pid == _local_player and pid != 0:
			st = {"ping": 0, "state": "connected"}
		elif _player_peer.has(pid):
			st["state"] = "connected"
			var pp: ENetPacketPeer = enet.get_peer(int(_player_peer[pid])) if enet != null else null
			if pp != null:
				st["ping"] = int(round(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
		elif _lost_at.has(pid) and now - float(_lost_at[pid]) < RECONNECT_S:
			st["state"] = "reconnecting"
		out[pid] = st
	return out


## Host: measures the status and sends it to every client.
func _update_player_status() -> void:
	var st := player_status_all()
	if st != player_status:
		player_status = st
		player_status_changed.emit()
	for peer in _clients:
		_rpc_player_status.rpc_id(int(peer), st)


## A status dictionary from the host, cleaned: int ids, ping -1..60000, known states.
static func clean_status(raw: Variant) -> Dictionary:
	var out := {}
	if not (raw is Dictionary) or (raw as Dictionary).size() > 64:
		return out
	for k in raw:
		var v: Variant = raw[k]
		if typeof(k) != TYPE_INT or not (v is Dictionary):
			continue
		var state := str((v as Dictionary).get("state", "away"))
		out[int(k)] = {"ping": clampi(int((v as Dictionary).get("ping", -1)), -1, 60000),
			"state": state if STATUS_STATES.has(state) else "away"}
	return out


## Session id of this machine's player (0 on a dedicated server or before the welcome).
func local_player_id() -> int:
	return _player_id if is_client() else _local_player


## Host: the player id behind an ENet peer (0 = none).
func player_for_peer(peer: int) -> int:
	return int(_peer_player.get(peer, 0))


## Host: the current ENet peer of a player (0 = not connected; 1 = the host itself).
func peer_for_player(player_id: int) -> int:
	if player_id != 0 and player_id == _local_player and is_host():
		return 1
	return int(_player_peer.get(player_id, 0))


## Sends a command to the host (or runs it locally on the host). The result
## arrives as command_result(request_id, {ok, reason, ...}). Returns request_id.
func submit_command(cmd: Dictionary) -> int:
	var rid := _next_request
	_next_request += 1
	if is_host():
		var res := _execute_command(_local_player, cmd) if _local_player != 0 else _fail("NET_ERR_NO_PLAYER")
		_emit_result.call_deferred(rid, res)
	elif mode == Mode.CLIENT:
		_rpc_command.rpc_id(1, rid, cmd)
	else:
		_emit_result.call_deferred(rid, _fail("NET_ERR_OFFLINE"))
	return rid


## Client: asks the host's Ai (kind "dialogue", "group_backstory" or "petition_text", see
## ai.md §2). The answer arrives as ai_result(request_id, {ok, text, source,
## error}). Returns -1 when not connected to a host.
func request_ai(kind: String, args: Dictionary) -> int:
	if mode != Mode.CLIENT:
		return -1
	var rid := _next_request
	_next_request += 1
	_rpc_ai_request.rpc_id(1, rid, kind, args)
	return rid


## Client: where the camera looks (tile coords); people near it arrive at 10 Hz.
func set_camera_tile(tile: Vector2) -> void:
	if not tile.is_finite():
		return
	_camera_set = true
	if tile.distance_squared_to(_camera_tile) > 0.25 or _camera_sent_at < 0.0:
		_camera_tile = tile
		_camera_dirty = true


## Host: change a player's role / permission, kick (and optionally ban).
func set_player_role(player_id: int, role: String) -> bool:
	return is_host() and _session().set_role(player_id, role)


func set_permission(player_id: int, perm: String, on: bool) -> bool:
	return is_host() and _session().set_permission(player_id, perm, on)


func kick(player_id: int, ban: bool = false) -> bool:
	if not _is_hosting() or player_id == _local_player:
		return false
	var s := _session()
	if ban and s.has_player(player_id):
		s.ban(str(s.players[player_id]["key"]))
	var peer := peer_for_player(player_id)
	if peer == 0:
		return ban
	_rpc_kicked.rpc_id(peer, "NET_ERR_KICKED")
	_flush()
	_forget_peer(peer, "kicked")
	_disconnect_peer_later(peer, GOODBYE_LINGER_S)
	return true


## Client: the last server we were welcomed on ({} if none): {ip, port, name}.
func last_server() -> Dictionary:
	if not persist:
		return {}
	var cfg := ConfigFile.new()
	if cfg.load(IDENTITY_PATH) != OK:
		return {}
	var ip := str(cfg.get_value("last_server", "ip", ""))
	if ip == "":
		return {}
	return {"ip": ip, "port": int(cfg.get_value("last_server", "port", PORT)),
			"name": str(cfg.get_value("last_server", "name", ""))}


## Bandwidth per connected player: {player_id: {"world_bps", "live_bps", "total_world", "total_live"}}
## (bytes per second over the last second, and bytes since the join; 28 B UDP/IP overhead per message).
func stats() -> Dictionary:
	var out := {}
	for peer in _stats:
		out[player_for_peer(int(peer))] = {"world_bps": _stats[peer].get("world_bps", 0.0),
				"live_bps": _stats[peer].get("live_bps", 0.0), "total_world": _stats[peer].get("total_world", 0),
				"total_live": _stats[peer].get("total_live", 0)}
	return out


func shutdown() -> void:
	if _shut_down:
		return
	_shut_down = true
	leave("quit")
	_finish_close()
	for p in _lingering:
		p.close()
	_lingering.clear()
	_poll_upnp_jobs(true)
	stop_lan_discovery()


# --- Helpers (public, used by UI and tests) -------------------------------------------

static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


static func reason_text(reason: String) -> String:
	if REASONS.has(reason):
		return TranslationServer.translate(REASONS[reason])
	return TranslationServer.translate("Connection problem (%s).") % reason


## "host:port", "host" or "[v6]:port" -> {ip, port}; {} when invalid.
static func parse_address(text: String) -> Dictionary:
	var t := text.strip_edges()
	if t == "":
		return {}
	var host_part := t
	var port := PORT
	if t.begins_with("["):
		var close := t.find("]")
		if close < 0:
			return {}
		host_part = t.substr(1, close - 1)
		var rest := t.substr(close + 1)
		if rest.begins_with(":"):
			if not rest.substr(1).is_valid_int():
				return {}
			port = int(rest.substr(1))
		elif rest != "":
			return {}
	elif t.count(":") == 1:
		host_part = t.get_slice(":", 0)
		var p := t.get_slice(":", 1)
		if not p.is_valid_int():
			return {}
		port = int(p)
	if host_part == "" or port <= 0 or port > 65535 or host_part.contains(" "):
		return {}
	return {"ip": host_part, "port": port}


## Dedicated server flags (networking.md §2); invalid values fall back.
static func parse_server_args(args: PackedStringArray) -> Dictionary:
	var opts := {"port": PORT, "name": "GENESIS server", "password": "", "mode": "coop", "world": "server",
			"max_players": MAX_PLAYERS, "upnp": true, "lan": true}
	for a in args:
		var v := a.get_slice("=", 1) if a.contains("=") else ""
		if a.begins_with("--port=") and v.is_valid_int() and int(v) > 0 and int(v) < 65536:
			opts["port"] = int(v)
		elif a.begins_with("--name=") and NetLan.clean_name(v) != "":
			opts["name"] = NetLan.clean_name(v)
		elif a.begins_with("--password="):
			opts["password"] = v
		elif a.begins_with("--mode=") and (v == "coop" or v == "rivals"):
			opts["mode"] = v
		elif a.begins_with("--world=") and v.strip_edges() != "" and v.is_valid_filename():
			opts["world"] = v.strip_edges()
		elif a.begins_with("--max-players=") and v.is_valid_int():
			opts["max_players"] = clampi(int(v), 1, MAX_PLAYERS)
		elif (a.begins_with("--start-when=") or a.begins_with("--autostart=")) and v.is_valid_int() and int(v) > 0:
			opts["start_when"] = clampi(int(v), 1, MAX_PLAYERS)
		elif a.begins_with("--towns=") and (v == "own" or v == "shared"):
			opts["towns"] = v
		elif a.begins_with("--preset=") and (v == "wagon" or v == "big_valley"):
			opts["preset"] = v
		elif a == "--no-upnp":
			opts["upnp"] = false
		elif a == "--no-lan":
			opts["lan"] = false
	return opts


## Host: "" when a hello may join, else a reason key. `takeover` = the key's
## player is connected right now (its old connection will be replaced).
func check_hello(protocol: Variant, version: Variant, player_name: Variant, key: Variant, proof: Variant,
		nonce: String, takeover: bool = false) -> String:
	if typeof(protocol) != TYPE_INT or int(protocol) != PROTOCOL_VERSION or str(version) != game_version():
		return "NET_ERR_VERSION"
	if _clean_name(player_name, "") == "":
		return "NET_ERR_NAME"
	if not _valid_key(key):
		return "NET_ERR_KEY"
	var s := _session()
	if s.is_banned(str(key).to_lower()):
		return "NET_ERR_BANNED"
	if _password != "" and str(proof) != password_proof(nonce, _password):
		return "NET_ERR_PASSWORD"
	if not takeover and _connected_remote_count() + (1 if _local_player != 0 else 0) >= max_players:
		return "NET_ERR_FULL"
	return ""


static func password_proof(nonce: String, password: String) -> String:
	return (nonce + password).sha256_text()


## The text a host broadcasts on the LAN.
func lan_announcement() -> String:
	var players := _connected_remote_count() + (1 if _local_player != 0 else 0)
	return NetLan.announcement(PROTOCOL_VERSION, server_name, active_port, players, max_players,
			_session().mode, _password != "", announced_world_name())


## The world name for the LAN browser: set by host()/start_dedicated(), else Game.world_name.
func announced_world_name() -> String:
	if world_name != "":
		return world_name
	var game := _game()
	if game != null and "world_name" in game:
		return str(game.get("world_name"))
	return ""


## The player's colour choice from the shell settings (index into
## Session.COLORS), -1 when the shell isn't there.
static func preferred_color() -> int:
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == "ShellPrefs":
			var script: Script = load(str(c.get("path", "")))
			if script == null:
				return -1
			var v: Variant = script.call("get_value", "player", "color")
			return int(v) if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT else -1
	return -1


func start_lan_discovery() -> void:
	if _lan_rx != null:
		return
	var rx := PacketPeerUDP.new()
	var err := rx.bind(LAN_PORT, "*")
	if err != OK:
		lan_listening = false
		_log("LAN discovery unavailable, UDP port %d busy (error %d)" % [LAN_PORT, err])
		return
	_lan_rx = rx
	lan_listening = true


func stop_lan_discovery() -> void:
	if _lan_rx != null:
		_lan_rx.close()
		_lan_rx = null
	lan_listening = false
	_lan_seen.clear()
	if not lan_games.is_empty():
		lan_games = []
		lan_games_changed.emit()


## Parses one LAN announcement and updates lan_games (dedup by ip:port).
func handle_lan_packet(text: String, ip: String, now: float) -> void:
	var entry := NetLan.parse(text, ip, PROTOCOL_VERSION)
	if entry.is_empty():
		return
	var key := "%s:%d" % [ip, int(entry["port"])]
	var changed: bool = not _lan_seen.has(key) or _lan_seen[key]["entry"] != entry
	_lan_seen[key] = {"entry": entry, "seen": now}
	if changed:
		_rebuild_lan_games()


func expire_lan_games(now: float) -> void:
	var removed := false
	for key in _lan_seen.keys():
		if now - float(_lan_seen[key]["seen"]) > LAN_EXPIRE_S:
			_lan_seen.erase(key)
			removed = true
	if removed:
		_rebuild_lan_games()


# --- Session / Game access ---------------------------------------------------------

func _session() -> Node:
	if session_override != null:
		return session_override
	var tree := get_tree()
	var s: Node = tree.root.get_node_or_null("Session") if tree != null else null
	if s == null:
		# -s scripts and bare test trees: Net brings its own Session.
		s = get_node_or_null("_Session")
		if s == null:
			s = (load("res://src/autoload/session.gd") as GDScript).new()
			s.name = "_Session"
			add_child(s)
	return s


func _game() -> Node:
	if game_override != null:
		return game_override
	var tree := get_tree()
	return tree.root.get_node_or_null("Game") if tree != null else null


func _current_world() -> World:
	var game := _game()
	if game == null or not ("world" in game):
		return null
	var w: Variant = game.get("world")
	return w as World if w is World else null


func _begin_session(session_mode: String, reset_session: bool) -> void:
	var s := _session()
	if reset_session or s.players.is_empty():
		s.reset(session_mode)
	else:
		s.authoritative = true
	_hook_session(s)


func _hook_session(s: Node) -> void:
	if _hooked_session != null and is_instance_valid(_hooked_session) \
			and _hooked_session.players_changed.is_connected(_on_session_changed):
		_hooked_session.players_changed.disconnect(_on_session_changed)
	if _hooked_session != null and is_instance_valid(_hooked_session) and _hooked_session.has_signal("clock_changed") \
			and _hooked_session.is_connected("clock_changed", _on_session_clock):
		_hooked_session.disconnect("clock_changed", _on_session_clock)
	_hooked_session = s
	s.players_changed.connect(_on_session_changed)
	if s.has_signal("clock_changed"):
		s.connect("clock_changed", _on_session_clock)


func _on_session_changed() -> void:
	if _is_hosting():
		_session_dirty = true
	players_changed.emit()


func _on_session_clock() -> void:
	if _is_hosting():
		_session_dirty = true
	elif is_client():
		_push_clock_to_game()


## Client: Game mirrors the host's clock (paused, waiting, speed).
func _push_clock_to_game() -> void:
	var game := _game()
	var s := _session()
	if game != null and game.has_method("apply_remote_clock") and s != null and "clock" in s:
		game.call("apply_remote_clock", s.get("clock"))


## Host: Game's clock into the Session (saved with the world, sent to clients).
func _on_game_clock(_a: Variant = null) -> void:
	if not is_host():
		return
	var game := _game()
	var s := _session()
	if game != null and game.has_method("clock_state") and s != null and s.has_method("set_clock"):
		s.call("set_clock", game.call("clock_state"))


## Host: tells Game a player is in (own start in own-town worlds, autostart).
func _game_player_joined(pid: int) -> void:
	var game := _game()
	if pid == 0 or game == null or not game.has_method("player_joined"):
		return
	var s := _session()
	game.call("player_joined", pid, {"name": s.player_name(pid), "role": s.role_of(pid),
			"connected": _connected_remote_count() + (1 if _local_player != 0 else 0)})


func _hook_game() -> void:
	var game := _game()
	_hooked_game = game
	if game == null:
		return
	if game.has_signal("world_started") and not game.is_connected("world_started", _on_world_started):
		game.connect("world_started", _on_world_started)
	if game.has_signal("command_applied") and not game.is_connected("command_applied", _on_command_applied):
		game.connect("command_applied", _on_command_applied)
	if game.has_signal("clock_changed") and not game.is_connected("clock_changed", _on_game_clock):
		game.connect("clock_changed", _on_game_clock)
	_on_game_clock()


func _unhook_game() -> void:
	var game := _hooked_game
	_hooked_game = null
	if game == null or not is_instance_valid(game):
		return
	if game.has_signal("world_started") and game.is_connected("world_started", _on_world_started):
		game.disconnect("world_started", _on_world_started)
	if game.has_signal("command_applied") and game.is_connected("command_applied", _on_command_applied):
		game.disconnect("command_applied", _on_command_applied)
	if game.has_signal("clock_changed") and game.is_connected("clock_changed", _on_game_clock):
		game.disconnect("clock_changed", _on_game_clock)


func _on_world_started(_a: Variant = null, _b: Variant = null) -> void:
	_world = null   # next host tick takes the new world and resends snapshots


func _on_command_applied(_cmd: Variant = null, _result: Variant = null) -> void:
	_delta_urgent = true


# --- Host side -------------------------------------------------------------------------

func _is_hosting() -> bool:
	return mode == Mode.HOST or mode == Mode.SERVER


func _create_server(port: int, players: int) -> Error:
	max_players = clampi(players, 1, MAX_PLAYERS)
	# A peer we just left may still hold the port (its goodbye was flushed already).
	_finish_close()
	for p in _lingering:
		p.close()
	_lingering.clear()
	var peer := ENetMultiplayerPeer.new()
	# Slack above max_players so a client of a full world still gets a reason.
	var err := peer.create_server(port, max_players + 4, CHANNELS)
	if err != OK:
		return err
	peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	active_port = port
	_session_serial += 1
	_stats_window_start = _now()
	return OK


func _on_peer_connected(peer: int) -> void:
	if not _is_hosting():
		return
	if _pending.size() >= MAX_PENDING:
		_disconnect_peer_later(peer, 0.0)
		return
	var nonce := Crypto.new().generate_random_bytes(16).hex_encode()
	_pending[peer] = {"deadline": _now() + HANDSHAKE_TIMEOUT_S, "nonce": nonce, "rejected": false}
	_set_peer_timeout(peer)
	_rpc_00_challenge.rpc_id(peer, nonce, _password != "")


func _on_peer_disconnected(peer: int) -> void:
	if not _is_hosting():
		return
	_pending.erase(peer)
	_forget_peer(peer, "lost")


## Host: drops a peer's mapping; the player stays in the Session (persistent).
func _forget_peer(peer: int, reason: String) -> void:
	_clients.erase(peer)
	_stats.erase(peer)
	var pid := player_for_peer(peer)
	if pid == 0:
		return
	_peer_player.erase(peer)
	if int(_player_peer.get(pid, 0)) == peer:
		_player_peer.erase(pid)
		if reason == "lost":
			_lost_at[pid] = _now()
		else:
			_lost_at.erase(pid)
		_status_due = 0.0
		_session().set_connected(pid, false)
		_log("%s %s" % [_session().player_name(pid), {"lost": "lost the connection", "left": "left",
				"kicked": "was removed"}.get(reason, "left")])
		player_left.emit(pid, reason)
	if _clients.is_empty():
		# Keep the baseline a while: a quick reconnect then gets the missed
		# deltas instead of the whole world. Dropped in _tick_host after RECONNECT_S.
		_idle_since = _now()
	_update_empty()


func _update_empty() -> void:
	if mode != Mode.SERVER:
		return
	var empty := _peer_player.is_empty()
	if empty != _was_empty:
		_was_empty = empty
		_log("Server is %s" % ("empty" if empty else "in use"))
		server_empty_changed.emit(empty)


func _connected_remote_count() -> int:
	return _player_peer.size()


func _tick_handshake(now: float) -> void:
	if mode == Mode.CONNECTING and now > _handshake_deadline:
		_fail_connect("NET_ERR_TIMEOUT")
		return
	for peer in _pending.keys():
		if now > float(_pending[peer]["deadline"]):
			_pending.erase(peer)
			_disconnect_peer_later(int(peer), 0.0)


## Host: admits a hello (after check_hello) and starts the client's sync.
func _admit(peer: int, player_name: String, key: String, token: String, last_seq: int) -> void:
	var s := _session()
	var pid := 0
	var resumed := false
	if token != "" and _tokens.has(token):
		var tp := int(_tokens[token])
		if s.has_player(tp) and str(s.players[tp]["key"]) == _effective_key(key):
			pid = tp
			resumed = true
	if pid == 0:
		pid = s.register(_effective_key(key), player_name)
	else:
		s.register(_effective_key(key), player_name)
	var old := int(_player_peer.get(pid, 0))
	if old != 0 and old != peer:
		# The old connection is dead or stale: this one takes over.
		_peer_player.erase(old)
		_clients.erase(old)
		_disconnect_peer_later(old, 0.0)
	_peer_player[peer] = pid
	_player_peer[pid] = peer
	_lost_at.erase(pid)
	_status_due = 0.0
	s.set_connected(pid, true)
	var tok := str(_token_of.get(pid, ""))
	if tok == "":
		tok = Crypto.new().generate_random_bytes(16).hex_encode()
		_token_of[pid] = tok
		_tokens[tok] = pid
	_clients[peer] = _new_client()
	_stats[peer] = {"world": 0, "live": 0, "world_bps": 0.0, "live_bps": 0.0}
	var sync := "snapshot"
	var world := _current_world()
	var backlog: Variant = null
	if resumed and world != null and world == _world and not _tracker.needs_reset(world):
		_flush_round(world)
		backlog = _tracker.deltas_since(last_seq)
		if backlog != null:
			sync = "backlog"
	_rpc_00_welcome.rpc_id(peer, pid, tok, s.public_state(),
			{"server_name": server_name, "sync": sync, "dedicated": dedicated})
	_session_dirty = true
	_log("%s %s (player %d, peer %d, %s)" % [s.player_name(pid), "is back" if resumed else "joined",
			pid, peer, sync])
	# Before the world goes out: while the world waits or is paused the
	# player's start is placed at once and is part of their snapshot.
	_game_player_joined(pid)
	if backlog != null:
		for d in backlog:
			_send_world(peer, "delta", d)
		_clients[peer]["synced"] = true
	elif world != null:
		_send_snapshot(peer)
	player_joined.emit(pid)
	_update_empty()


func _effective_key(key: String) -> String:
	var k := key.to_lower()
	if _local_player != 0 and k == _identity_key():
		return ("%s:2" % k).sha256_text().left(32)
	return k


func _new_client() -> Dictionary:
	return {"synced": false, "camera": Vector2.ZERO, "has_camera": false, "last_sent": {}, "slot": 0,
			"last_resync": -1000.0, "bucket": CMD_BURST, "bucket_t": _now()}


func _tick_host(now: float) -> void:
	if _session_dirty:
		_session_dirty = false
		_status_due = 0.0
		var st: Dictionary = _session().public_state()
		for peer in _clients:
			_rpc_session_state.rpc_id(int(peer), st)
	if now >= _status_due:
		_status_due = now + STATUS_INTERVAL_S
		_update_player_status()
	if now - _stats_window_start >= 1.0:
		var span := now - _stats_window_start
		for peer in _stats:
			var st2: Dictionary = _stats[peer]
			st2["world_bps"] = st2["world"] / span
			st2["live_bps"] = st2["live"] / span
			st2["world"] = 0
			st2["live"] = 0
		_stats_window_start = now
	if _clients.is_empty():
		if _tracker.active and now - _idle_since > RECONNECT_S:
			_tracker.clear()   # nobody came back; the next joiner gets a fresh baseline
			_world = null
		return
	var world := _current_world()
	if world == null:
		return
	if world != _world or _tracker.needs_reset(world):
		_world = world
		_tracker.reset(world)
		_delta_due = now + DELTA_INTERVAL_S
		_checksum_due = now + CHECKSUM_INTERVAL_S
		for peer in _clients.keys():
			_send_snapshot(int(peer), false)
		return
	if _tracker.round_active() or _delta_urgent or now >= _delta_due:
		var r: Variant = _tracker.advance(world, SLICE_BUDGET_USEC)
		if r != null:
			_delta_due = now + DELTA_INTERVAL_S
			_delta_urgent = false
			_broadcast_delta(r)
			if now >= _checksum_due:
				_checksum_due = now + CHECKSUM_INTERVAL_S
				var h := _tracker.state_hash()
				for peer in _clients:
					if _clients[peer]["synced"]:
						_rpc_checksum.rpc_id(int(peer), _tracker.seq, h)
	if now >= _positions_due:
		_positions_due = maxf(_positions_due + NetPositions.SEND_INTERVAL_S, now - NetPositions.SEND_INTERVAL_S)
		for peer in _clients:
			var c: Dictionary = _clients[peer]
			if not c["synced"]:
				continue
			var pkts := NetPositions.build_packets(world, c["camera"], c["has_camera"], c["slot"], c["last_sent"])
			c["slot"] = (int(c["slot"]) + 1) % NetPositions.SLOTS
			for pkt in pkts:
				_count(int(peer), "live", pkt.size())
				_rpc_positions.rpc_id(int(peer), pkt)


func _broadcast_delta(bytes: Variant) -> void:
	HitchLog.mark(HitchLog.NET_SNAPSHOT)
	if not (bytes is PackedByteArray) or (bytes as PackedByteArray).is_empty():
		return
	for peer in _clients:
		if _clients[peer]["synced"]:
			_send_world(int(peer), "delta", bytes)


## Finishes a running diff round now (and broadcasts it), so the baseline
## equals what synced clients have.
func _flush_round(world: World) -> void:
	if _tracker.active and _tracker.round_active():
		_broadcast_delta(_tracker.step(world))


## Sends the full world to one client. `flush`: bring the baseline up to date
## first (broadcast pending changes to the others).
func _send_snapshot(peer: int, flush: bool = true) -> void:
	HitchLog.mark(HitchLog.NET_SNAPSHOT)
	var world := _current_world()
	if world == null or not _clients.has(peer):
		return
	if world != _world or _tracker.needs_reset(world):
		_world = world
		_tracker.reset(world)
		_delta_due = _now() + DELTA_INTERVAL_S
		_checksum_due = _now() + CHECKSUM_INTERVAL_S
		# Everyone else needs the new baseline too.
		for other in _clients.keys():
			if int(other) != peer:
				_clients[other]["synced"] = false
				_send_snapshot(int(other), false)
		flush = false
	if flush:
		_flush_round(world)
		_broadcast_delta(_tracker.step(world))
	var bytes := _tracker.snapshot(world)
	_snapshot_serial += 1
	var count := maxi(1, ceili(float(bytes.size()) / SNAPSHOT_CHUNK))
	for i in count:
		var chunk := bytes.slice(i * SNAPSHOT_CHUNK, mini((i + 1) * SNAPSHOT_CHUNK, bytes.size()))
		_count(peer, "world", chunk.size())
		_rpc_snapshot_chunk.rpc_id(peer, _snapshot_serial, i, count, chunk)
	_clients[peer]["synced"] = true
	_clients[peer]["last_sent"] = {}


func _send_world(peer: int, what: String, bytes: PackedByteArray) -> void:
	_count(peer, "world", bytes.size())
	if what == "delta":
		_rpc_delta.rpc_id(peer, bytes)


func _count(peer: int, channel: String, n: int) -> void:
	if _stats.has(peer):
		_stats[peer][channel] = int(_stats[peer][channel]) + n + 28
		_stats[peer]["total_" + channel] = int(_stats[peer].get("total_" + channel, 0)) + n + 28


func _execute_command(pid: int, cmd: Variant) -> Dictionary:
	if not (cmd is Dictionary) or typeof((cmd as Dictionary).get("type")) != TYPE_STRING:
		return _fail("NET_ERR_BAD_COMMAND")
	if var_to_bytes(cmd).size() > CMD_MAX_BYTES:
		return _fail("NET_ERR_BAD_COMMAND")
	var reason: String = _session().check_command(pid, cmd, _current_world())
	if reason != "":
		return _fail(reason)
	var game := _game()
	if CLOCK_COMMANDS.has(str(cmd["type"])):
		if game == null or not game.has_method("control_command"):
			return _fail("NET_ERR_NO_GAME")
		return game.call("control_command", pid, cmd)
	if game == null or not game.has_method("submit_command"):
		return _fail("NET_ERR_NO_GAME")
	var res: Variant = game.call("submit_command", pid, cmd)
	if res is Dictionary:
		return res
	return {"ok": bool(res), "reason": ""}


## A copy without Objects (they can't cross the wire), for command results.
static func plain(v: Variant) -> Variant:
	match typeof(v):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return null
		TYPE_DICTIONARY:
			var out := {}
			var d: Dictionary = v
			for k in d:
				if typeof(k) != TYPE_OBJECT:
					out[k] = plain(d[k])
			return out
		TYPE_ARRAY:
			var out2: Array = []
			for x in v:
				out2.append(plain(x))
			return out2
	return v


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func _emit_result(rid: int, res: Dictionary) -> void:
	command_result.emit(rid, res)


func _ai() -> Node:
	if ai_override != null:
		return ai_override
	var tree := get_tree()
	return tree.root.get_node_or_null("Ai") if tree != null else null


func _ai_rate_ok(peer: int) -> bool:
	var c: Dictionary = _clients.get(peer, {})
	if c.is_empty():
		return false
	var now := _now()
	var b := minf(AI_BURST, float(c.get("ai_bucket", AI_BURST)) + (now - float(c.get("ai_bucket_t", now))) * AI_RATE)
	c["ai_bucket_t"] = now
	if b < 1.0:
		c["ai_bucket"] = b
		return false
	c["ai_bucket"] = b - 1.0
	return true


func _rate_ok(peer: int) -> bool:
	var c: Dictionary = _clients.get(peer, {})
	if c.is_empty():
		return false
	var now := _now()
	var b := minf(CMD_BURST, float(c["bucket"]) + (now - float(c["bucket_t"])) * CMD_RATE)
	c["bucket_t"] = now
	if b < 1.0:
		c["bucket"] = b
		return false
	c["bucket"] = b - 1.0
	return true


# --- Client side ------------------------------------------------------------------------

func _connect_client() -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(_server_ip, _server_port, CHANNELS) != OK:
		return false
	peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	return true


func _on_connected_to_server() -> void:
	if mode == Mode.CONNECTING or mode == Mode.RECONNECTING:
		_set_peer_timeout(1)
		_attempt_connected = true
		# The host's challenge is on its way; the hello answers it.


func _on_connection_failed() -> void:
	if mode == Mode.CONNECTING:
		_fail_connect("NET_ERR_CONNECT")
	elif mode == Mode.RECONNECTING:
		_abort_attempt()


func _on_server_disconnected() -> void:
	if mode == Mode.CLIENT:
		if _token != "" and _server_ip != "":
			_begin_reconnect()
		else:
			_lose("NET_ERR_LOST")
	elif mode == Mode.CONNECTING:
		_fail_connect("NET_ERR_CONNECT")
	elif mode == Mode.RECONNECTING:
		_abort_attempt()


func _begin_reconnect() -> void:
	_drop_peer()
	mode = Mode.RECONNECTING
	var now := _now()
	_reconnect_deadline = now + RECONNECT_S
	_retry_at = now
	_attempt_connected = false
	_log("Lost the host, reconnecting to %s:%d" % [_server_ip, _server_port])
	connection_lost.emit()


func _tick_reconnect(now: float) -> void:
	if mode != Mode.RECONNECTING:
		return
	if now > _reconnect_deadline:
		_log("Reconnect failed")
		_lose("NET_ERR_LOST")
		return
	if now < _retry_at:
		return
	if _attempt_connected and now < _attempt_started + HANDSHAKE_TIMEOUT_S:
		return
	_drop_peer()
	_attempt_connected = false
	_attempt_started = now
	_retry_at = now + RETRY_INTERVAL_S
	_connect_client()


func _abort_attempt() -> void:
	_attempt_connected = false
	_drop_peer()


## Tests/smoke: lose the connection without telling the host.
func debug_drop_connection() -> void:
	if mode != Mode.CLIENT:
		return
	if _token != "":
		_begin_reconnect()
	else:
		_lose("NET_ERR_LOST")


func _lose(reason: String) -> void:
	leave(reason)
	disconnected.emit(reason)


func _fail_connect(reason: String) -> void:
	leave(reason)
	connection_failed.emit(reason)


func _emit_failed_later(serial: int, reason: String) -> void:
	if serial == _session_serial:
		connection_failed.emit(reason)


func _tick_camera(now: float) -> void:
	if _camera_dirty and now - _camera_sent_at >= CAMERA_INTERVAL_S:
		_camera_dirty = false
		_camera_sent_at = now
		_rpc_camera.rpc_id(1, _camera_tile)


func _accepts_world() -> bool:
	return mode == Mode.CLIENT or mode == Mode.CONNECTING or mode == Mode.RECONNECTING


func _request_resync(why: String) -> void:
	var now := _now()
	if now - _last_resync_request < RESYNC_MIN_INTERVAL_S:
		return
	_last_resync_request = now
	_log("World out of sync (%s), asking for a fresh copy" % why)
	_rpc_want_snapshot.rpc_id(1)


func _check_pending_checksums() -> void:
	while not _pending_checksums.is_empty():
		var c: Array = _pending_checksums[0]
		var seq := int(c[0])
		if seq > replica.seq:
			return
		_pending_checksums.pop_front()
		if seq < replica.seq or replica.world == null:
			continue
		var ok := replica.state_hash() == str(c[1])
		checksum_checked.emit(ok, seq)
		if not ok:
			_request_resync("checksum %d" % seq)


func _adopt_world(world: World) -> void:
	var game := _game()
	if game != null:
		if game.has_method("adopt_remote_world"):
			game.call("adopt_remote_world", world)
		elif "world" in game:
			game.set("world", world)
	_push_clock_to_game()
	world_received.emit(world)


func _save_last_server() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.load(IDENTITY_PATH)
	cfg.set_value("last_server", "ip", _server_ip)
	cfg.set_value("last_server", "port", _server_port)
	cfg.set_value("last_server", "name", server_name)
	cfg.save(IDENTITY_PATH)


## Deliberate leave: tell the other side and flush. True if something was sent.
func _say_goodbye() -> bool:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or not is_inside_tree() or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	if mode == Mode.CLIENT:
		_rpc_bye.rpc_id(1)
	elif _is_hosting():
		if _clients.is_empty() and _pending.is_empty():
			return false
		for p in _clients:
			_rpc_host_closed.rpc_id(int(p))
	else:
		return false
	_flush()
	return true


func _flush() -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer != null and peer.host != null:
		peer.host.flush()


func _set_peer_timeout(id: int) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null:
		return
	var pp := peer.get_peer(id)
	if pp != null:
		pp.set_timeout(PEER_TIMEOUT_LIMIT, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


func _disconnect_peer_later(peer: int, delay: float) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	if delay <= 0.0 or not is_inside_tree():
		if multiplayer.get_peers().has(peer):
			enet.disconnect_peer(peer)
		return
	var serial := _session_serial
	get_tree().create_timer(delay, true, false, true).timeout.connect(func() -> void:
		if serial == _session_serial and multiplayer.multiplayer_peer == enet and multiplayer.get_peers().has(peer):
			enet.disconnect_peer(peer))


## Detaches the current peer now and closes it on the next idle frame (or after
## `linger` seconds, when a goodbye is in flight).
func _drop_peer(linger: float = 0.0) -> void:
	var old := multiplayer.multiplayer_peer
	if old is OfflineMultiplayerPeer:
		return
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old == null:
		return
	if linger > 0.0 and is_inside_tree():
		_lingering.append(old)
		get_tree().create_timer(linger, true, false, true).timeout.connect(_close_lingering.bind(old))
	else:
		_closing.append(old)
		_finish_close.call_deferred()


func _close_lingering(p: MultiplayerPeer) -> void:
	if _lingering.has(p):
		_lingering.erase(p)
		p.close()


func _finish_close() -> void:
	for p in _closing:
		p.close()
	_closing.clear()


# --- RPCs --------------------------------------------------------------------------------
# The handshake RPCs (_rpc_00_*) sort first by name, so their ids stay stable
# across versions (Godot numbers RPCs by sorted name) and an old client always
# gets a readable rejection. Never rename them or change their arguments, and
# never add RPCs whose names sort before them.

## Host -> client on connect: answer with a hello.
@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_00_challenge(nonce: Variant, needs_password: Variant) -> void:
	if mode != Mode.CONNECTING and mode != Mode.RECONNECTING:
		return
	var proof := password_proof(str(nonce), _password_try) if bool(needs_password) else ""
	var protocol := PROTOCOL_VERSION if test_protocol < 0 else test_protocol
	var last_seq := replica.seq if mode == Mode.RECONNECTING and replica.world != null else -1
	var token := _token if mode == Mode.RECONNECTING else ""
	_rpc_00_hello.rpc_id(1, protocol, game_version(), _local_name, _identity_key(), proof, token, last_seq)


## Client -> host.
@rpc("any_peer", "call_remote", "reliable", CH_LOBBY)
func _rpc_00_hello(protocol: Variant, version: Variant, player_name: Variant, key: Variant, proof: Variant,
		token: Variant, last_seq: Variant) -> void:
	if not _is_hosting():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _pending.has(peer) or _pending[peer]["rejected"]:
		return
	var nonce: String = _pending[peer]["nonce"]
	var resume := typeof(token) == TYPE_STRING and _tokens.has(token)
	var k := str(key).to_lower() if typeof(key) == TYPE_STRING else ""
	var takeover := resume or (k != "" and _player_peer.has(_session().id_for_key(_effective_key(k))))
	var reason := check_hello(protocol, version, player_name, key, proof, nonce, takeover)
	if reason == "NET_ERR_PASSWORD" and resume:
		reason = ""   # a valid reconnect token was issued after the password check
	if reason != "":
		_pending[peer] = {"deadline": _now() + REJECT_LINGER_S, "nonce": "", "rejected": true}
		var detail := game_version() if reason == "NET_ERR_VERSION" else ""
		_rpc_00_reject.rpc_id(peer, reason, detail)
		_log("Rejected peer %d (%s): %s" % [peer, _clean_name(player_name, "?"), reason])
		return
	_pending.erase(peer)
	_admit(peer, _clean_name(player_name, ""), k, str(token) if resume else "",
			int(last_seq) if typeof(last_seq) == TYPE_INT else -1)


## Host -> client: not admitted.
@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_00_reject(reason: Variant, detail: Variant) -> void:
	var r := str(reason)
	if mode == Mode.CONNECTING:
		_log("Rejected: %s %s" % [r, str(detail)])
		_fail_connect(r)
	elif mode == Mode.RECONNECTING:
		_log("Reconnect rejected: %s" % r)
		_lose(r)


## Host -> client: admitted as `player_id`.
@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_00_welcome(player_id: Variant, token: Variant, session_state: Variant, info: Variant) -> void:
	if mode != Mode.CONNECTING and mode != Mode.RECONNECTING:
		return
	var was := mode
	_player_id = int(player_id)
	_token = str(token)
	mode = Mode.CLIENT
	_attempt_connected = false
	var inf: Dictionary = info if info is Dictionary else {}
	server_name = str(inf.get("server_name", ""))
	if session_state is Dictionary:
		var s := _session()
		_hook_session(s)
		s.apply_public_state(session_state)
		_push_clock_to_game()
	_save_last_server()
	var pc := preferred_color()
	if pc >= 0:
		_rpc_set_color.rpc_id(1, pc)
	_camera_sent_at = -1000.0
	_camera_dirty = _camera_set   # the host forgot it with the old connection
	if was == Mode.RECONNECTING:
		_log("Reconnected as player %d (%s)" % [_player_id, str(inf.get("sync", ""))])
		reconnected.emit()
	else:
		_log("Joined '%s' as player %d" % [server_name, _player_id])
		connected.emit()


@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_session_state(state: Variant) -> void:
	if mode == Mode.CLIENT and state is Dictionary:
		_session().apply_public_state(state)


## Client -> host: my colour wish (index into Session.COLORS); kept if free.
@rpc("any_peer", "call_remote", "reliable", CH_LOBBY)
func _rpc_set_color(index: Variant) -> void:
	if not _is_hosting() or typeof(index) != TYPE_INT:
		return
	var pid := player_for_peer(multiplayer.get_remote_sender_id())
	if pid != 0:
		_session().set_color(pid, int(index))


## Client -> host: leaving deliberately.
@rpc("any_peer", "call_remote", "reliable", CH_LOBBY)
func _rpc_bye() -> void:
	if _is_hosting():
		_forget_peer(multiplayer.get_remote_sender_id(), "left")


## Host -> clients: the host shuts the world down; don't reconnect.
@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_host_closed() -> void:
	if is_client():
		_lose("NET_ERR_HOST_CLOSED")


## Host -> client: every player's ping and connection state (STATUS_INTERVAL_S).
@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_player_status(status: Variant) -> void:
	if not is_client():
		return
	var st := clean_status(status)
	if st != player_status:
		player_status = st
		player_status_changed.emit()


@rpc("authority", "call_remote", "reliable", CH_LOBBY)
func _rpc_kicked(reason: Variant) -> void:
	if is_client():
		_lose(str(reason))


@rpc("authority", "call_remote", "reliable", CH_WORLD)
func _rpc_snapshot_chunk(snap_id: Variant, index: Variant, count: Variant, data: Variant) -> void:
	if not _accepts_world() or not (data is PackedByteArray):
		return
	var id := int(snap_id)
	var n := int(count)
	var i := int(index)
	if n <= 0 or n > 65536 or i < 0 or i >= n:
		return
	if _snap.is_empty() or int(_snap["id"]) != id:
		var chunks: Array = []
		chunks.resize(n)
		_snap = {"id": id, "count": n, "chunks": chunks, "got": 0}
	if _snap["chunks"][i] == null:
		_snap["chunks"][i] = data
		_snap["got"] = int(_snap["got"]) + 1
	snapshot_progress.emit(int(_snap["got"]), n)
	if int(_snap["got"]) < n:
		return
	var bytes := PackedByteArray()
	for c in _snap["chunks"]:
		bytes.append_array(c)
	_snap = {}
	if not replica.load_snapshot(bytes):
		_log("Bad snapshot: %s" % replica.error)
		_request_resync("bad snapshot")
		return
	_pending_checksums = _pending_checksums.filter(func(c: Array) -> bool: return int(c[0]) >= replica.seq)
	_adopt_world(replica.world)
	_check_pending_checksums()


@rpc("authority", "call_remote", "reliable", CH_WORLD)
func _rpc_delta(bytes: Variant) -> void:
	if not _accepts_world() or not (bytes is PackedByteArray) or replica.world == null:
		return
	if not _snap.is_empty():
		return   # a newer snapshot is arriving; it includes this
	var res := replica.apply_delta(bytes)
	if res.has("error"):
		_request_resync(str(res["error"]))
		return
	if res.has("skipped"):
		return
	world_delta_applied.emit(int(res["tick"]), res)
	_check_pending_checksums()


@rpc("authority", "call_remote", "reliable", CH_WORLD)
func _rpc_checksum(seq: Variant, hash: Variant) -> void:
	if not _accepts_world() or typeof(seq) != TYPE_INT:
		return
	_pending_checksums.append([int(seq), str(hash)])
	if _pending_checksums.size() > 8:
		_pending_checksums.pop_front()
	_check_pending_checksums()


## Client -> host: my replica diverged, send the whole world again.
@rpc("any_peer", "call_remote", "reliable", CH_WORLD)
func _rpc_want_snapshot() -> void:
	if not _is_hosting():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _clients.has(peer):
		return
	var now := _now()
	if now - float(_clients[peer]["last_resync"]) < RESYNC_MIN_INTERVAL_S * 0.5:
		return
	_clients[peer]["last_resync"] = now
	_log("Resending the world to %s" % _session().player_name(player_for_peer(peer)))
	_send_snapshot(peer)


@rpc("any_peer", "call_remote", "reliable", CH_COMMAND)
func _rpc_command(request_id: Variant, cmd: Variant) -> void:
	if not _is_hosting():
		return
	var peer := multiplayer.get_remote_sender_id()
	var pid := player_for_peer(peer)
	if pid == 0 or typeof(request_id) != TYPE_INT:
		return
	var res: Dictionary
	if not _rate_ok(peer):
		res = _fail("NET_ERR_RATE")
	else:
		res = _execute_command(pid, cmd)
	# Results must stay plain, small data.
	res = plain(res)
	if var_to_bytes(res).size() > CMD_MAX_BYTES * 4:
		res = {"ok": bool(res.get("ok", false)), "reason": str(res.get("reason", ""))}
	_rpc_command_result.rpc_id(peer, request_id, res)


@rpc("authority", "call_remote", "reliable", CH_COMMAND)
func _rpc_command_result(request_id: Variant, result: Variant) -> void:
	if mode == Mode.CLIENT or mode == Mode.RECONNECTING:
		command_result.emit(int(request_id), result if result is Dictionary else _fail("NET_ERR_BAD_COMMAND"))


## Host: a client's AI request. The requester is the Session player behind the
## peer (never a client-supplied id); Ai.serve_remote re-validates the
## arguments against the host's world and answers through the same scheduler.
@rpc("any_peer", "call_remote", "reliable", CH_COMMAND)
func _rpc_ai_request(request_id: Variant, kind: Variant, args: Variant) -> void:
	if not _is_hosting():
		return
	var peer := multiplayer.get_remote_sender_id()
	var pid := player_for_peer(peer)
	if pid == 0 or typeof(request_id) != TYPE_INT:
		return
	var rid := int(request_id)
	var reply := func(res: Dictionary) -> void:
		if not _clients.has(peer):
			return # gone meanwhile
		var out := {"ok": bool(res.get("ok", false)), "text": str(res.get("text", "")).left(AI_TEXT_MAX),
			"source": str(res.get("source", "")).left(16), "error": str(res.get("error", "")).left(200)}
		_rpc_ai_result.rpc_id(peer, rid, out)
	if typeof(kind) != TYPE_STRING or not (args is Dictionary) or var_to_bytes(args).size() > AI_MAX_BYTES:
		reply.call({"ok": false, "error": "NET_ERR_BAD_COMMAND"})
		return
	if not _ai_rate_ok(peer):
		reply.call({"ok": false, "error": "NET_ERR_RATE"})
		return
	var ai := _ai()
	var game := _game()
	if ai == null or not ai.has_method("serve_remote") or game == null or game.get("world") == null:
		reply.call({"ok": false, "error": "AI_UNAVAILABLE"})
		return
	ai.call("serve_remote", game.get("world"), pid, str(kind), plain(args), reply)


@rpc("authority", "call_remote", "reliable", CH_COMMAND)
func _rpc_ai_result(request_id: Variant, result: Variant) -> void:
	if (mode == Mode.CLIENT or mode == Mode.RECONNECTING) and typeof(request_id) == TYPE_INT:
		ai_result.emit(int(request_id), result if result is Dictionary else {"ok": false, "error": "NET_ERR_BAD_COMMAND"})


@rpc("authority", "call_remote", "unreliable_ordered", CH_LIVE)
func _rpc_positions(bytes: Variant) -> void:
	if mode != Mode.CLIENT or not (bytes is PackedByteArray) or replica.world == null:
		return
	var t := replica.apply_positions(bytes)
	if t >= 0:
		positions_applied.emit(t)


@rpc("any_peer", "call_remote", "unreliable_ordered", CH_LIVE)
func _rpc_camera(tile: Variant) -> void:
	if not _is_hosting():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _clients.has(peer) or not (tile is Vector2) or not (tile as Vector2).is_finite():
		return
	_clients[peer]["camera"] = tile
	_clients[peer]["has_camera"] = true


# --- LAN discovery ------------------------------------------------------------------------

func _start_lan_broadcast() -> void:
	var tx := PacketPeerUDP.new()
	tx.set_broadcast_enabled(true)
	if tx.set_dest_address("255.255.255.255", LAN_PORT) != OK:
		_log("LAN announce unavailable")
		return
	_lan_tx = tx
	_lan_tx_left = 0.0


func _stop_lan_broadcast() -> void:
	if _lan_tx != null:
		_lan_tx.close()
		_lan_tx = null


func _tick_lan(delta: float) -> void:
	if _lan_tx != null:
		_lan_tx_left -= delta
		if _lan_tx_left <= 0.0:
			_lan_tx_left = LAN_INTERVAL_S
			_lan_tx.put_packet(lan_announcement().to_utf8_buffer())
	if _lan_rx != null:
		var now := _now()
		while _lan_rx.get_available_packet_count() > 0:
			var pkt := _lan_rx.get_packet()
			if pkt.size() <= 512:
				handle_lan_packet(pkt.get_string_from_utf8(), _lan_rx.get_packet_ip(), now)
		expire_lan_games(now)


func _rebuild_lan_games() -> void:
	var entries: Array = []
	for key in _lan_seen:
		entries.append(_lan_seen[key]["entry"])
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [str(a["name"]).to_lower(), a["ip"], a["port"]] < [str(b["name"]).to_lower(), b["ip"], b["port"]])
	lan_games = entries
	lan_games_changed.emit()


# --- UPnP (worker thread) -------------------------------------------------------------------

func _start_upnp(port: int) -> void:
	var t := Thread.new()
	if t.start(_upnp_worker.bind(port)) != OK:
		_set_upnp_status("failed: thread")
		return
	_upnp_jobs.append({"thread": t, "serial": _session_serial, "port": port})
	_set_upnp_status("pending")


## Worker thread. Returns [UPNP or null, status, external ip].
func _upnp_worker(port: int) -> Array:
	var upnp := UPNP.new()
	var err := upnp.discover(2000, 2, "InternetGatewayDevice")
	if err != UPNP.UPNP_RESULT_SUCCESS:
		return [null, "failed: discover (%d)" % err, ""]
	var gw := upnp.get_gateway()
	if gw == null or not gw.is_valid_gateway():
		return [null, "failed: no gateway", ""]
	err = upnp.add_port_mapping(port, port, UPNP_DESC, "UDP")
	if err != UPNP.UPNP_RESULT_SUCCESS:
		return [null, "failed: mapping (%d)" % err, ""]
	return [upnp, "ok", upnp.query_external_address()]


func _poll_upnp_jobs(wait: bool) -> void:
	if _upnp_jobs.is_empty():
		return
	for job in _upnp_jobs.duplicate():
		var t: Thread = job["thread"]
		if not wait and t.is_alive():
			continue
		var res: Array = t.wait_to_finish()
		_upnp_jobs.erase(job)
		var u: UPNP = res[0]
		var port: int = job["port"]
		if not wait and int(job["serial"]) == _session_serial and _is_hosting():
			_upnp = u
			_upnp_port = port
			external_ip = str(res[2])
			_log("UPnP: %s%s" % [res[1], (" (public address %s:%d)" % [external_ip, port]) if external_ip != "" else ""])
			_set_upnp_status(str(res[1]))
		elif u != null and not (_upnp != null and _upnp_port == port):
			u.delete_port_mapping(port, "UDP")


func _remove_upnp() -> void:
	if _upnp != null:
		_upnp.delete_port_mapping(_upnp_port, "UDP")
		_upnp = null


func _set_upnp_status(s: String) -> void:
	upnp_status = s
	upnp_status_changed.emit(s)


# --- Identity and misc ----------------------------------------------------------------------

## This install's player key (created on first use).
func _identity_key() -> String:
	if player_key != "":
		return player_key
	if persist:
		var cfg := ConfigFile.new()
		if cfg.load(IDENTITY_PATH) == OK:
			var k := str(cfg.get_value("identity", "key", ""))
			if _valid_key(k):
				player_key = k.to_lower()
				return player_key
	player_key = Crypto.new().generate_random_bytes(16).hex_encode()
	if persist:
		var cfg2 := ConfigFile.new()
		cfg2.load(IDENTITY_PATH)
		cfg2.set_value("identity", "key", player_key)
		cfg2.save(IDENTITY_PATH)
	return player_key


static func _valid_key(key: Variant) -> bool:
	if typeof(key) != TYPE_STRING:
		return false
	var k: String = key
	return k.length() >= 16 and k.length() <= 64 and k.is_valid_hex_number(false)


static func _clean_name(raw: Variant, fallback: String) -> String:
	var s := NetLan.clean_name(raw if typeof(raw) == TYPE_STRING else "")
	return s if s != "" else fallback


func _all_args() -> PackedStringArray:
	return OS.get_cmdline_user_args() + OS.get_cmdline_args()


func _now() -> float:
	if clock_override >= 0.0:
		return clock_override
	return Time.get_ticks_msec() / 1000.0


func _log(msg: String) -> void:
	if not quiet and (dedicated or DisplayServer.get_name() == "headless"):
		print("[Net] ", msg)
