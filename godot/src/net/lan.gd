class_name NetLan
extends RefCounted
## LAN announcement format (docs/specs/networking.md §3):
##   GENESIS|<protocol>|<name>|<port>|<players>|<max>|<mode>|<password 0/1>|<world>
## <name> is the host player (or the server name), <world> the world's name.

const MAGIC := "GENESIS"
const NAME_MAX_LEN := 24
const MODES: Array[String] = ["solo", "coop", "rivals"]


static func clean_name(raw: Variant) -> String:
	return str(raw).replace("|", "/").replace("\n", " ").replace("\r", " ").replace("\t", " ") \
			.strip_edges().left(NAME_MAX_LEN)


static func announcement(protocol: int, name: String, port: int, players: int, max_players: int,
		mode: String, password: bool, world: String = "") -> String:
	return "%s|%d|%s|%d|%d|%d|%s|%d|%s" % [MAGIC, protocol, clean_name(name), port, players, max_players,
			mode, 1 if password else 0, clean_name(world)]


## Parsed entry {name, ip, port, players, max_players, mode, password}, or {}
## when the packet is not a valid announcement for `protocol`.
static func parse(text: String, ip: String, protocol: int) -> Dictionary:
	var parts := text.split("|")
	if parts.size() != 9 or parts[0] != MAGIC or ip == "":
		return {}
	if not parts[1].is_valid_int() or int(parts[1]) != protocol:
		return {}
	for i in [3, 4, 5, 7]:
		if not parts[i].is_valid_int():
			return {}
	var port := int(parts[3])
	var players := int(parts[4])
	var max_players := int(parts[5])
	if port <= 0 or port > 65535 or players < 0 or players > 64 or max_players < 1 or max_players > 64:
		return {}
	if not MODES.has(parts[6]):
		return {}
	return {"name": clean_name(parts[2]), "ip": ip, "port": port, "players": players,
			"max_players": max_players, "mode": parts[6], "password": parts[7] == "1", "world": clean_name(parts[8])}
