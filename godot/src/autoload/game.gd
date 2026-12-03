extends Node
## Game: owns the running World on the host, runs the fixed tick loop, takes
## commands and sets the speed. Owner: stream SIM.
##
## For VIEW/UI:
##   Game.world                      the World (read-only for everyone but SIM)
##   signal world_started            a new, loaded or adopted world is in place
##   signal world_closed             the world went away (client left, quit)
##   signal tick_advanced(tick)      after every simulated tick (host only)
##   signal command_applied(cmd, result)
##   Game.tick_fraction()            0..1 between the last tick and the next
##                                   (lerp Person.prev_pos -> pos with it)
##   Game.set_speed(v, by=0) / Game.speed  0 = paused, else 1, 2, 5, 20
##   Game.waiting                    a new multiplayer world waits for players:
##                                   joins are placed, nothing ticks (start_play)
##   Game.paused_by                  player id who paused (0 = nobody / the server)
##   signal clock_changed            speed, waiting or paused_by changed (also on
##                                   clients, mirrored from the host through Net)
## For NET also: player_joined(id, info) (own start for a joining player),
##   control_command(id, cmd) (set_speed/pause/resume/start_game after the
##   Session admin check), clock_state() / apply_remote_clock(state).
##   Game.start_new_world(...), save_current(), load_saved(name)
## For NET: submit_command(player_id, cmd) -> {ok, code, reason, ...} (plain
##   data), adopt_remote_world(world) on clients, host_world(opts) for the
##   dedicated server. Ticks only run where this process is the host (no Net
##   autoload, or Net is not a client).

signal world_started
signal world_closed
signal tick_advanced(tick: int)
signal command_applied(cmd: Dictionary, result: Dictionary)
signal speed_changed(speed: int)
signal clock_changed

const SPEEDS: Array[int] = [0, 1, 2, 5, 20]
const DEDICATED_SIZE := World.SIZE_REGION

var world: World = null
## Save name of the running world ("" = not saved yet).
var world_name: String = ""
## True on the host/solo: this process runs the rules. False on clients.
var simulating: bool = true
var speed: int = 1
## Waiting for players (new or loaded multiplayer world): no ticks; queued
## commands and joins still apply. Cleared by start_play() / set_speed(> 0).
var waiting: bool = false
## Player id who paused the world (0 = nobody, the server or solo).
var paused_by: int = 0
## Speed start_play() resumes at (the last speed above 0; a new or loaded
## world always starts at 1x).
var resume_speed: int = 1
## Start by itself once this many players are connected while waiting
## (--start-when=N on a dedicated server or a host); -1 = only by hand.
var autostart_players: int = -1
var ticks_per_second: float = 5.0
var max_steps_per_frame: int = 40
## Last measured simulation cost (ms per tick, smoothed).
var tick_ms: float = 0.0

var _accum: float = 0.0
var _queue: Array[Dictionary] = []   ## [{ "player": int, "cmd": Dictionary }]


func _ready() -> void:
	ticks_per_second = SimCatalog.balf("time.ticks_per_second", 5.0)
	max_steps_per_frame = SimCatalog.bali("time.max_steps_per_frame", 40)
	var net := _net()
	if net != null and net.has_signal("session_ended") and not net.is_connected("session_ended", _on_session_ended):
		net.connect("session_ended", _on_session_ended)


func _net() -> Node:
	return get_node_or_null("/root/Net") if is_inside_tree() else null


func _session() -> Node:
	return get_node_or_null("/root/Session") if is_inside_tree() else null


func _save() -> Node:
	return get_node_or_null("/root/Save") if is_inside_tree() else null


## True when this process may advance the simulation: never on a network
## client; solo, listen host, dedicated server and tests all run the rules.
func is_authority() -> bool:
	if not simulating:
		return false
	var net := _net()
	if net != null and net.has_method("is_client") and bool(net.call("is_client")):
		return false
	return true


## Creates a world and starts it. `mode`: "solo", "coop", "rivals" (or
## "big_valley" for the solo preset). `players`: Session ids or {id, name}.
## `own_towns`: co-op gives every player their own start (rival gods always).
## `max_players` > 0: own-town sites are reserved for every player slot.
func start_new_world(size: int, seed_value: int, mode: String = "solo", players: Array = [1], preset: String = "wagon",
		name: String = "", difficulty: String = "normal", own_towns: bool = false, max_players: int = 0) -> World:
	var t0 := Time.get_ticks_msec()
	var w := SimSetup.start_new_world(size, seed_value, mode, players, preset, difficulty, own_towns, max_players)
	w.gen_ms = Time.get_ticks_msec() - t0
	world_name = name
	set_world(w, true)
	return w


## Installs a world (loaded save, or a client snapshot with simulate=false).
func set_world(w: World, simulate: bool = true) -> void:
	world = w
	simulating = simulate
	_accum = 0.0
	_queue.clear()
	# A new or loaded world starts at 1x, never at an old speed.
	resume_speed = 1
	if simulate and (waiting or paused_by != 0):
		waiting = false
		paused_by = 0
		clock_changed.emit()
	world_started.emit()


## NET (client): the replica world received from the host. Never ticked here.
func adopt_remote_world(w: World) -> void:
	world_name = ""
	set_world(w, false)


## NET (dedicated server): load `opts.world` if saved, else create a Region
## world (seed `opts.seed` or derived from the name). Session state stored
## with the save is restored. `opts.towns` "own" (default: every player gets
## their own start when they join) or "shared" (co-op: one town founded by
## the world); `opts.preset` "wagon" (default) or "big_valley".
## `opts.start_when` N > 0: wait for players until N are connected; else the
## world runs at once. `opts.max_players`: own-town worlds reserve a site per
## player slot and grow to a size that fits them (SimSetup.size_for_players).
func host_world(opts: Dictionary) -> void:
	var name := str(opts.get("world", "server"))
	var start_when := int(opts.get("start_when", -1))
	if not load_saved(name):
		var seed_value := int(opts.get("seed", absi(name.hash())))
		var session := _session()
		var mode := str(opts.get("mode", "coop"))
		if session != null and "mode" in session:
			mode = str(session.get("mode"))
		# Nobody plays yet: towns come as players join (own starts), or co-op
		# shares one town founded by the world (player 0).
		var players: Array = []
		var own := mode == "rivals" or (mode == "coop" and str(opts.get("towns", "own")) != "shared")
		var size := int(opts.get("size", DEDICATED_SIZE))
		var cap := int(opts.get("max_players", 0))
		if own and cap > 0:
			size = SimSetup.size_for_players(cap, size)
		start_new_world(size, seed_value, mode, players, str(opts.get("preset", "wagon")), name, "normal", own,
				cap if own else 0)
		save_current()
	if start_when > 0:
		autostart_players = start_when
		begin_waiting()
	else:
		start_play(0)


## Saves the running world under `world_name` (or `name`). Host only.
func save_current(name: String = "") -> Error:
	if world == null or not simulating:
		return ERR_UNAVAILABLE
	if not name.is_empty():
		world_name = name
	if world_name.is_empty():
		world_name = "world_%d" % world.seed
	var save := _save()
	if save == null:
		return ERR_UNAVAILABLE
	return save.call("save_world", world_name, world)


## Loads a saved world (and its Session state) and starts it. False if missing.
func load_saved(name: String) -> bool:
	var save := _save()
	if save == null or not bool(save.call("has_world", name)):
		return false
	var w: World = save.call("load_world", name)
	if w == null:
		return false
	world_name = name
	# Always 1x after Start (set_world), never the saved speed: players raise it.
	set_world(w, true)
	return true


func close_world() -> void:
	world = null
	world_name = ""
	_queue.clear()
	_accum = 0.0
	waiting = false
	paused_by = 0
	autostart_players = -1
	world_closed.emit()


func _on_session_ended(_reason: String = "") -> void:
	if world == null:
		return
	if simulating:
		# Host (or solo) stopped: pause and keep the world safe on disk.
		set_speed(0)
		save_current()
	else:
		close_world()


## Sets the speed (host/solo; clients mirror the host). `by`: the player who
## paused (shown to everyone as "Paused by ..."). A speed above 0 while
## waiting for players starts the world.
func set_speed(index_or_value: int, by: int = 0) -> void:
	var v := index_or_value
	if not SPEEDS.has(v) and index_or_value >= 0 and index_or_value < SPEEDS.size():
		v = SPEEDS[index_or_value]
	if not SPEEDS.has(v):
		return
	speed = v
	if v > 0:
		resume_speed = v
		waiting = false
		paused_by = 0
	else:
		paused_by = by
	speed_changed.emit(speed)
	clock_changed.emit()
	var ai := get_node_or_null("/root/Ai") if is_inside_tree() else null
	if ai != null and ai.has_method("set_game_speed"):
		ai.call("set_game_speed", speed)


## Waits for players: joins and commands apply, the world does not tick.
func begin_waiting() -> void:
	waiting = true
	paused_by = 0
	clock_changed.emit()


## Ends waiting (the host pressed Start, or enough players joined) and runs
## at the resume speed. Works with any number of players.
func start_play(by: int = 0) -> void:
	set_speed(maxi(resume_speed, 1), by)


## True while the world advances (a world, not waiting, not paused).
func is_running() -> bool:
	return world != null and not waiting and speed > 0


## What clients see: {speed, waiting, by}.
func clock_state() -> Dictionary:
	return {"speed": speed, "waiting": waiting, "by": paused_by}


## Client: mirror the host's clock (from the Session state). Ignored where
## this process simulates.
func apply_remote_clock(state: Dictionary) -> void:
	if simulating and world != null and is_authority():
		return
	var v := int(state.get("speed", speed))
	if not SPEEDS.has(v):
		v = speed
	var w := bool(state.get("waiting", false))
	var by := int(state.get("by", 0))
	if v == speed and w == waiting and by == paused_by:
		return
	speed = v
	waiting = w
	paused_by = by
	speed_changed.emit(speed)
	clock_changed.emit()


## NET (host): a player is in (new or returning). In own-town worlds they get
## their start (command join_player, applied at once while the world waits or
## is paused, else at the next tick); visitors get none. `info`: {name, role,
## connected (players connected now)}. While waiting, autostart_players
## starts the world. Returns the join result ({} when nothing was done).
func player_joined(player_id: int, info: Dictionary = {}) -> Dictionary:
	if world == null or not simulating or player_id <= 0:
		return {}
	var res := {}
	if str(info.get("role", "builder")) != "visitor" and SimSetup.uses_own_towns(world):
		var cmd := {"type": "join_player", "player": player_id, "name": str(info.get("name", ""))}
		if is_running():
			res = submit_command(0, cmd)
		else:
			apply_pending()
			res = SimCommands.execute(world, 0, cmd)
			command_applied.emit(SimCommands.normalize(cmd), res)
	if waiting and autostart_players > 0 and int(info.get("connected", 0)) >= autostart_players:
		start_play(0)
	return res


## NET (host): clock commands after the Session admin check: set_speed
## {speed}, pause, resume, start_game. Not simulation commands (never logged).
func control_command(player_id: int, cmd: Dictionary) -> Dictionary:
	if world == null or not simulating:
		return SimCommands.fail("no_world")
	match str(cmd.get("type", "")):
		"set_speed":
			var v := SimCommands.as_int(cmd.get("speed", -1))
			if not SPEEDS.has(v):
				return SimCommands.fail("bad_command")
			set_speed(v, player_id)
		"pause":
			set_speed(0, player_id)
		"resume", "start_game":
			start_play(player_id)
		_:
			return SimCommands.fail("unknown_type")
	return {"ok": true, "code": "", "reason": "", "speed": speed, "waiting": waiting}


func tick_fraction() -> float:
	return clampf(_accum, 0.0, 1.0)


## Validates now, queues for the next tick boundary. NET calls exactly this.
func submit_command(player_id: int, cmd: Dictionary) -> Dictionary:
	if world == null:
		return SimCommands.fail("no_world")
	var check := SimCommands.validate(world, player_id, cmd)
	if bool(check["ok"]):
		_queue.append({"player": player_id, "cmd": SimCommands.normalize(cmd)})
	return check


## Applies queued commands (re-validated: the world may have changed).
func apply_pending() -> void:
	if world == null:
		return
	var pending := _queue.duplicate()
	_queue.clear()
	for item in pending:
		var res := SimCommands.execute(world, int(item["player"]), item["cmd"])
		command_applied.emit(item["cmd"], res)


## One tick: commands at the boundary, then the rules.
func step_tick() -> void:
	if world == null:
		return
	apply_pending()
	var t0 := Time.get_ticks_usec()
	Sim.step(world)
	tick_ms = lerpf(tick_ms, float(Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	tick_advanced.emit(world.tick)


## Runs `n` ticks immediately (tests, tools, fast-forward).
func advance(n: int) -> void:
	for i in n:
		step_tick()


func _process(delta: float) -> void:
	if world == null or not is_authority():
		return
	if waiting or speed == 0:
		# Between ticks anyway: commands (blueprints, joins) apply right away,
		# exactly as they would at the next tick boundary.
		if not _queue.is_empty():
			apply_pending()
		return
	_accum += delta * ticks_per_second * float(speed)
	var steps := mini(int(_accum), max_steps_per_frame)
	for i in steps:
		step_tick()
	_accum -= float(steps)
	# Drop backlog we can't catch up with (slow machine), keep the fraction.
	if _accum > float(max_steps_per_frame):
		_accum = fmod(_accum, 1.0)


## Replays a command log on a fresh world of the same size/seed/mode/preset.
## Returns the replayed world (compare SimCodec.state_hash with the original).
static func replay(size: int, seed_value: int, mode: String, players: Array, preset: String, cmd_log: Array, until_tick: int,
		own_towns: bool = false, max_players: int = 0) -> World:
	var w := SimSetup.start_new_world(size, seed_value, mode, players, preset, "normal", own_towns, max_players)
	var k := 0
	while w.tick < until_tick:
		while k < cmd_log.size() and int(cmd_log[k]["tick"]) == w.tick:
			SimCommands.execute(w, int(cmd_log[k]["player"]), cmd_log[k]["cmd"])
			k += 1
		Sim.step(w)
	return w


## State hash of the current world (0 without a world).
func state_hash() -> int:
	return SimCodec.state_hash(world) if world != null else 0
