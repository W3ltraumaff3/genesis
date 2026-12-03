class_name NetStubGame
extends Node
## A minimal stand-in for the Game autoload (SIM) with the same interface Net
## uses: `world`, `submit_command(player_id, cmd)`, signals `world_started`,
## `tick_advanced`, `command_applied`, `state_hash()`. Used by NET tests and
## the smoke tool so they don't depend on the simulation being present.

signal world_started
signal tick_advanced(tick: int)
signal command_applied(cmd: Dictionary, result: Dictionary)

var world: World = null
var world_name: String = ""
var rng := RandomNumberGenerator.new()
var commands: Array = []        # [[player_id, cmd], ...] applied
var adopted: int = 0            # client: adopt_remote_world calls


func start_world(w: World) -> void:
	world = w
	rng.seed = w.seed
	world_started.emit()


## One simulation tick (host only).
func step(churn: bool = true) -> void:
	if world == null:
		return
	NetDemoWorld.step(world, rng, churn)
	tick_advanced.emit(world.tick)


func adopt_remote_world(w: World) -> void:
	world = w
	adopted += 1


func submit_command(player_id: int, cmd: Dictionary) -> Dictionary:
	var res := _apply(player_id, cmd)
	if res["ok"]:
		commands.append([player_id, cmd])
		command_applied.emit(cmd, res)
	return res


func state_hash() -> String:
	return NetCodec.world_hash(world) if world != null else ""


func _apply(player_id: int, cmd: Dictionary) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "no world"}
	match str(cmd.get("type", "")):
		"place":
			var tile: Variant = cmd.get("tile")
			if not (tile is Vector2i) or not world.in_bounds(tile.x, tile.y):
				return {"ok": false, "reason": "bad tile"}
			var s := Structure.new()
			s.id = world.new_id()
			s.type = str(cmd.get("structure", "cottage"))
			s.tile = tile
			s.owner_player = player_id
			s.state = Structure.State.PLANNED
			world.structures[s.id] = s
			world.structures_revision += 1
			return {"ok": true, "reason": "", "id": s.id}
		"demolish":
			var id := int(cmd.get("id", 0))
			if not world.structures.has(id):
				return {"ok": false, "reason": "no such structure"}
			world.structures.erase(id)
			world.structures_revision += 1
			return {"ok": true, "reason": ""}
		"rename_town":
			var t: Town = world.towns.get(int(cmd.get("id", 0)))
			if t == null:
				return {"ok": false, "reason": "no such town"}
			t.name = str(cmd.get("name", t.name)).left(32)
			return {"ok": true, "reason": ""}
		"set_speed":
			return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "unknown command"}
