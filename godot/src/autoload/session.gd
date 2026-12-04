extends Node
## Session: players in the world, roles and permissions, game mode (solo,
## coop, rivals) and persistent identities (docs/specs/networking.md §6).
## Owner: stream NET.
##
## Player ids are Session ids (1, 2, ...), stable per world through the
## player's per-install key; they are never ENet peer ids. The host's Session
## is authoritative; clients hold the public copy (no keys) sent by Net.

signal players_changed
signal mode_changed(mode: String)
## The world clock changed: `clock` = {speed, waiting, by} (host: from Game
## through Net; clients: from the host's public state).
signal clock_changed

const STATE_VERSION := 1
const MODES: Array[String] = ["solo", "coop", "rivals"]
const ROLES: Array[String] = ["host", "builder", "visitor"]
## Toggleable permissions. "admin" (speed, pause, permissions, kicks) belongs to the host role only.
## "found": found new towns (found_town); needs "build" too.
const PERMS: Array[String] = ["build", "demolish", "spend", "powers", "found"]
const RIVALS_MAX_GODS := 4
const NAME_MAX_LEN := 24

## Eight distinct, colour-blind friendly god colours.
const COLORS: Array[Color] = [
	Color("#e69f00"), Color("#56b4e9"), Color("#009e73"), Color("#f0e442"),
	Color("#0072b2"), Color("#d55e00"), Color("#cc79a7"), Color("#999999"),
]

## Command type -> permission(s). Unknown types need none (SIM validates them).
## SIM's command types (src/sim/commands.gd) come first; speed is Game.set_speed,
## a host-only call that never travels as a command.
const COMMAND_PERMS := {
	"found_town": ["build", "found"],
	"place_blueprint": "build", "cancel_blueprint": "build", "prioritize_blueprint": "build",
	"assign_job": "build",
	"demolish": "demolish",
	# Settlers: builders decide (in rivals SIM and check_command also require the town's founder).
	"accept_settlers": "build", "decline_settlers": "build",
	# A player's own setting: any player, never a visitor.
	"set_auto_accept": "player",
	# Festivals spend the town's food and coins.
	"hold_festival": "spend",
	# Suggesting a new home to a family.
	"move_household": "build",
	# Progression: research, a landmark's bonus, joining homes (builders decide).
	"research": "build", "choose_landmark_bonus": "build", "join_homes": "build",
	# The Great Work: offering a god's faith (simulation.md §16f).
	"offer_faith": "powers",
	"place": "build", "place_structure": "build", "build": "build", "plan": "build",
	"build_road": "build", "road": "build", "upgrade": "build", "move_structure": "build",
	"cancel": "build", "cancel_structure": "build", "set_priority": "build",
	"remove": "demolish", "remove_structure": "demolish",
	"spend": "spend", "trade": "spend", "transfer": "spend", "set_policy": "spend", "set_wage": "spend",
	"power": "powers", "miracle": "powers", "cast": "powers",
	"set_speed": "admin", "pause": "admin", "save": "admin", "set_permission": "admin",
	# Clock control (Net hands them to Game.control_command) and joins (host/world only).
	"resume": "admin", "start_game": "admin", "join_player": "admin",
	"set_speed_lock": "admin", "skip_to_morning": "admin", "cancel_skip": "admin",
	# ECON (economy.md §7, faith_and_goals.md §3).
	"configure_world": "admin", "send_founders": ["found", "spend"], "answer_petition": "powers",
	# Co-op (economy.md §6b.7); SIM also checks that the player is a god of the town.
	"offer_trade": "spend", "accept_trade": "spend", "decline_trade": "spend", "cancel_trade": "spend",
	"propose_contract": "spend", "accept_contract": "spend", "cancel_contract": "spend", "contribute": "spend",
	"set_sharing": "build", "propose_merge": ["build", "spend"], "accept_merge": ["build", "spend"],
	"cancel_merge": ["build", "spend"],
	# The host's AI choosing a villager's life goal (ai.md §12.2): never a client.
	"choose_life_goal": "admin",
}
## Prefix rules for types not listed above (checked in order).
const PREFIX_PERMS: Array = [
	["found", "found"], ["place", "build"], ["build", "build"], ["plan", "build"], ["road", "build"], ["upgrade", "build"],
	["move_building", "build"], ["move_structure", "build"],
	["demolish", "demolish"], ["remove", "demolish"],
	["spend", "spend"], ["trade", "spend"], ["transfer", "spend"], ["set_policy", "spend"],
	["power", "powers"], ["miracle", "powers"],
	["admin", "admin"],
]

var mode: String = "solo"
## id -> {id, name, key, color, role, connected, perms: {perm: bool}, data: {}}
var players: Dictionary = {}
var next_id: int = 1
var bans: Dictionary = {}        # key -> name at ban time
var authoritative: bool = true   # false on clients (public copy, no keys)
## The world clock everyone sees: speed (0 = paused), waiting (for players,
## before the host starts), by (player id who paused; 0 = nobody / server),
## locked (speed lock), skipping (to morning), why / slow_n (the last auto
## slow-down's reason and a counter; simulation.md §2a).
var clock: Dictionary = {"speed": 1, "waiting": false, "by": 0, "locked": false, "skipping": false, "why": "", "slow_n": 0}


## Clears everything and starts a session in `new_mode`.
func reset(new_mode: String = "solo") -> void:
	mode = new_mode if MODES.has(new_mode) else "solo"
	players = {}
	next_id = 1
	bans = {}
	authoritative = true
	clock = {"speed": 1, "waiting": false, "by": 0, "locked": false, "skipping": false, "why": "", "slow_n": 0}
	mode_changed.emit(mode)
	players_changed.emit()


## Host: the clock from Game (Net calls this when Game's clock changes).
func set_clock(state: Dictionary) -> void:
	var c := {"speed": int(state.get("speed", 1)), "waiting": bool(state.get("waiting", false)),
			"by": int(state.get("by", 0)), "locked": bool(state.get("locked", false)),
			"skipping": bool(state.get("skipping", false)), "why": str(state.get("why", "")).left(120),
			"slow_n": int(state.get("slow_n", 0))}
	if c == clock:
		return
	clock = c
	clock_changed.emit()


func is_waiting() -> bool:
	return bool(clock.get("waiting", false))


func is_paused() -> bool:
	return int(clock.get("speed", 1)) == 0 and not is_waiting()


func set_mode(new_mode: String) -> void:
	if not MODES.has(new_mode) or new_mode == mode:
		return
	mode = new_mode
	for id in players:
		var p: Dictionary = players[id]
		p["perms"] = default_perms(mode, p["role"])
	mode_changed.emit(mode)
	players_changed.emit()


static func default_perms(for_mode: String, role: String) -> Dictionary:
	if role == "visitor":
		return {"build": false, "demolish": false, "spend": false, "powers": false, "found": false}
	if role == "host" or for_mode == "solo" or for_mode == "rivals":
		# Rival gods each found and run their own town.
		return {"build": true, "demolish": true, "spend": true, "powers": true, "found": true}
	# coop builder: builds in the shared town; demolishing and founding further
	# towns only when the host allows it.
	return {"build": true, "demolish": false, "spend": true, "powers": true, "found": false}


static func clean_name(raw: Variant) -> String:
	return str(raw).replace("|", "/").replace("\n", " ").replace("\r", " ").replace("\t", " ") \
			.strip_edges().left(NAME_MAX_LEN)


static func valid_key(key: Variant) -> bool:
	if typeof(key) != TYPE_STRING:
		return false
	var k: String = key
	return k.length() >= 16 and k.length() <= 64 and k.is_valid_hex_number(false)


## Host: the player for `key` (returning gods keep id, colour, role,
## permissions and data); a new player otherwise. `role` "" = default for the mode.
## `color_index`: preferred entry of COLORS (-1 = none); used when free.
func register(key: String, player_name: String, wanted_role: String = "", color_index: int = -1) -> int:
	var id := id_for_key(key)
	if id != 0:
		var p: Dictionary = players[id]
		p["name"] = clean_name(player_name) if clean_name(player_name) != "" else p["name"]
		p["connected"] = true
		if wanted_role == "host" and p["role"] != "host":
			p["role"] = "host"
			p["perms"] = default_perms(mode, "host")
		players_changed.emit()
		return id
	id = next_id
	next_id += 1
	var r := wanted_role if ROLES.has(wanted_role) else _default_role()
	var col := COLORS[color_index] if _color_free(color_index, id) else _free_color()
	players[id] = {"id": id, "name": clean_name(player_name), "key": key, "color": col,
			"role": r, "connected": true, "perms": default_perms(mode, r), "data": {}}
	players_changed.emit()
	return id


func _default_role() -> String:
	if mode == "rivals":
		var gods := 0
		for id in players:
			if players[id]["role"] != "visitor":
				gods += 1
		return "builder" if gods < RIVALS_MAX_GODS else "visitor"
	return "builder"


func _color_free(index: int, for_id: int) -> bool:
	if index < 0 or index >= COLORS.size():
		return false
	for id in players:
		if int(id) != for_id and (players[id]["color"] as Color).is_equal_approx(COLORS[index]):
			return false
	return true


## A player picks one of the COLORS (from their settings); refused when another
## player already has it. Returns true when the colour is now theirs.
func set_color(id: int, index: int) -> bool:
	if not players.has(id) or not _color_free(index, id):
		return false
	if not (players[id]["color"] as Color).is_equal_approx(COLORS[index]):
		players[id]["color"] = COLORS[index]
		players_changed.emit()
	return true


func _free_color() -> Color:
	var used := {}
	for id in players:
		used[(players[id]["color"] as Color).to_html()] = true
	for c in COLORS:
		if not used.has(c.to_html()):
			return c
	return COLORS[players.size() % COLORS.size()]


func id_for_key(key: String) -> int:
	if key == "":
		return 0
	for id in players:
		if players[id].get("key", "") == key:
			return int(id)
	return 0


func has_player(id: int) -> bool:
	return players.has(id)


func player_name(id: int) -> String:
	return str(players[id]["name"]) if players.has(id) else ""


func player_color(id: int) -> Color:
	return players[id]["color"] if players.has(id) else Color.WHITE


func role_of(id: int) -> String:
	return str(players[id]["role"]) if players.has(id) else ""


## Mode data of a player (faith pool choice, starting town ...). Mutable.
func data(id: int) -> Dictionary:
	return players[id]["data"] if players.has(id) else {}


func set_connected(id: int, on: bool) -> void:
	if players.has(id) and players[id]["connected"] != on:
		players[id]["connected"] = on
		players_changed.emit()


func connected_ids() -> Array[int]:
	var out: Array[int] = []
	for id in players:
		if players[id]["connected"]:
			out.append(int(id))
	out.sort()
	return out


func set_role(id: int, new_role: String) -> bool:
	if not players.has(id) or not ROLES.has(new_role):
		return false
	players[id]["role"] = new_role
	players[id]["perms"] = default_perms(mode, new_role)
	players_changed.emit()
	return true


func set_permission(id: int, perm: String, on: bool) -> bool:
	if not players.has(id) or not PERMS.has(perm):
		return false
	if players[id]["role"] == "host":
		return false   # the host always may
	players[id]["perms"][perm] = on
	players_changed.emit()
	return true


func can(id: int, perm: String) -> bool:
	if not players.has(id):
		return false
	var p: Dictionary = players[id]
	if p["role"] == "host" or mode == "solo":
		return true
	if perm == "admin" or perm == "":
		return perm == ""
	if perm == "player":
		return p["role"] != "visitor"
	return bool((p["perms"] as Dictionary).get(perm, false))


## The permission a command needs ("" = none).
static func permission_for(cmd: Dictionary) -> String:
	var all := permissions_for(cmd)
	return all[0] if not all.is_empty() else ""


## Every permission a command needs (all must be granted).
static func permissions_for(cmd: Dictionary) -> Array[String]:
	var t := str(cmd.get("type", ""))
	var out: Array[String] = []
	var v: Variant = COMMAND_PERMS.get(t)
	if v == null:
		for rule in PREFIX_PERMS:
			if t.begins_with(rule[0]):
				v = rule[1]
				break
	if v is String:
		out.append(v)
	elif v is Array:
		for x in v:
			out.append(str(x))
	return out


## Commands that decide for one town; in rivals only its founding god may.
const FOUNDER_ONLY_IN_RIVALS: Array[String] = ["accept_settlers", "decline_settlers"]


## "" when `id` may issue `cmd`, else a reason key. With `world` (host), town
## ownership rules that are about players rather than the simulation are
## checked too (SIM validates the rest).
func check_command(id: int, cmd: Dictionary, world: Object = null) -> String:
	if not players.has(id):
		return "NET_ERR_NO_PLAYER"
	for perm in permissions_for(cmd):
		if not can(id, perm):
			return "PERM_" + perm.to_upper()
	if mode == "rivals" and world != null and FOUNDER_ONLY_IN_RIVALS.has(str(cmd.get("type", ""))):
		var towns: Variant = world.get("towns")
		var t: Variant = towns.get(int(cmd.get("town", -1))) if towns is Dictionary and typeof(cmd.get("town")) in [TYPE_INT, TYPE_FLOAT] else null
		if t is Object and int(t.get("founder_player")) != id:
			return "PERM_TOWN"
	return ""


func ban(key: String) -> void:
	var id := id_for_key(key)
	bans[key] = player_name(id) if id != 0 else ""


func unban(key: String) -> void:
	bans.erase(key)


func is_banned(key: String) -> bool:
	return bans.has(key)


# --- Persistence and replication ---------------------------------------------------

## Host: everything to store with the world save (SIM's Save keeps it).
func export_state() -> Dictionary:
	var ps := {}
	for id in players:
		var p: Dictionary = (players[id] as Dictionary).duplicate(true)
		p["color"] = (p["color"] as Color).to_html()
		p.erase("connected")
		ps[str(id)] = p
	return {"version": STATE_VERSION, "mode": mode, "next_id": next_id, "players": ps, "bans": bans.duplicate(),
			"clock": clock.duplicate()}


## Host: restores a saved session; every player starts disconnected.
func import_state(d: Dictionary) -> bool:
	if int(d.get("version", 0)) != STATE_VERSION or not (d.get("players") is Dictionary):
		return false
	mode = str(d.get("mode", "coop")) if MODES.has(str(d.get("mode", ""))) else "coop"
	players = {}
	var max_id := 0
	var src: Dictionary = d["players"]
	for k in src:
		var p: Variant = src[k]
		if not (p is Dictionary) or not str(k).is_valid_int():
			continue
		var id := int(k)
		var r := str(p.get("role", "builder"))
		if not ROLES.has(r):
			r = "builder"
		var perms := default_perms(mode, r)
		if p.get("perms") is Dictionary:
			for perm in PERMS:
				if (p["perms"] as Dictionary).has(perm):
					perms[perm] = bool(p["perms"][perm])
		players[id] = {"id": id, "name": clean_name(p.get("name", "")), "key": str(p.get("key", "")),
				"color": Color.from_string(str(p.get("color", "")), COLORS[(id - 1) % COLORS.size()]),
				"role": r, "connected": false, "perms": perms,
				"data": (p.get("data", {}) as Dictionary).duplicate(true) if p.get("data") is Dictionary else {}}
		max_id = maxi(max_id, id)
	next_id = maxi(int(d.get("next_id", 1)), max_id + 1)
	bans = (d.get("bans", {}) as Dictionary).duplicate() if d.get("bans") is Dictionary else {}
	# The saved clock (paused or waiting when saved); Game decides how the
	# loaded world resumes (multiplayer saves wait for players first).
	if d.get("clock") is Dictionary:
		set_clock(d["clock"])
	authoritative = true
	mode_changed.emit(mode)
	players_changed.emit()
	return true


## What clients may see: no keys, no bans.
func public_state() -> Dictionary:
	var ps := {}
	for id in players:
		var p: Dictionary = players[id]
		ps[int(id)] = {"id": int(id), "name": p["name"], "color": (p["color"] as Color).to_html(),
				"role": p["role"], "connected": p["connected"], "perms": (p["perms"] as Dictionary).duplicate(),
				"data": (p["data"] as Dictionary).duplicate(true)}
	return {"mode": mode, "players": ps, "clock": clock.duplicate()}


## Client: replaces the local copy with the host's public state.
func apply_public_state(d: Dictionary) -> void:
	var old_mode := mode
	mode = str(d.get("mode", mode)) if MODES.has(str(d.get("mode", ""))) else mode
	players = {}
	var src: Variant = d.get("players", {})
	if src is Dictionary:
		for k in src:
			var p: Variant = src[k]
			if not (p is Dictionary):
				continue
			var id := int(k)
			players[id] = {"id": id, "name": clean_name(p.get("name", "")), "key": "",
					"color": Color.from_string(str(p.get("color", "")), Color.WHITE),
					"role": str(p.get("role", "visitor")), "connected": bool(p.get("connected", false)),
					"perms": p.get("perms", {}) if p.get("perms") is Dictionary else {},
					"data": p.get("data", {}) if p.get("data") is Dictionary else {}}
	authoritative = false
	if d.get("clock") is Dictionary:
		set_clock(d["clock"])
	if old_mode != mode:
		mode_changed.emit(mode)
	players_changed.emit()
