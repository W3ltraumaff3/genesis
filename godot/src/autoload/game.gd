extends Node
## Game: owns the running World on the host, runs the fixed tick loop, takes
## commands and sets the speed. Owner: stream SIM.
##
## For VIEW/UI:
##   Game.world                      the World (read-only for everyone but SIM)
##   signal world_started            a new or loaded world is in place
##   signal tick_advanced(tick)      after every simulated tick
##   signal command_applied(cmd, result)
##   Game.tick_fraction()            0..1 between the last tick and the next
##                                   (lerp Person.prev_pos -> pos with it)
##   Game.set_speed(i) / Game.speed  0 = paused, else 1, 2, 5, 20
## For NET (host): submit_command(player_id, cmd) -> {ok, code, reason};
##   clients call set_world(world, false) with a decoded snapshot and never
##   simulate (simulating = false).

signal world_started
signal tick_advanced(tick: int)
signal command_applied(cmd: Dictionary, result: Dictionary)
signal speed_changed(speed: int)

const SPEEDS: Array[int] = [0, 1, 2, 5, 20]

var world: World = null
## True on the host/solo: this process runs the rules. False on clients.
var simulating: bool = true
var speed: int = 1
var ticks_per_second: float = 5.0
var max_steps_per_frame: int = 40
## Last measured simulation cost (ms per tick, smoothed).
var tick_ms: float = 0.0

var _accum: float = 0.0
var _queue: Array[Dictionary] = []   ## [{ "player": int, "cmd": Dictionary }]


func _ready() -> void:
	ticks_per_second = SimCatalog.balf("time.ticks_per_second", 5.0)
	max_steps_per_frame = SimCatalog.bali("time.max_steps_per_frame", 40)


## Creates a world and starts it. `mode`: "solo", "coop", "rivals" (or
## "big_valley" for the solo preset). `players`: ids or {id, name}.
func start_new_world(size: int, seed_value: int, mode: String = "solo", players: Array = [1], preset: String = "wagon") -> World:
	var t0 := Time.get_ticks_msec()
	var w := SimSetup.start_new_world(size, seed_value, mode, players, preset)
	w.gen_ms = Time.get_ticks_msec() - t0
	set_world(w, true)
	return w


## Installs a world (loaded save, or a client snapshot with simulate=false).
func set_world(w: World, simulate: bool = true) -> void:
	world = w
	simulating = simulate
	_accum = 0.0
	_queue.clear()
	world_started.emit()


func set_speed(index_or_value: int) -> void:
	var v := index_or_value
	if not SPEEDS.has(v) and index_or_value >= 0 and index_or_value < SPEEDS.size():
		v = SPEEDS[index_or_value]
	if not SPEEDS.has(v):
		return
	speed = v
	speed_changed.emit(speed)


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
	if world == null or not simulating or speed == 0:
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
static func replay(size: int, seed_value: int, mode: String, players: Array, preset: String, cmd_log: Array, until_tick: int) -> World:
	var w := SimSetup.start_new_world(size, seed_value, mode, players, preset)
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
