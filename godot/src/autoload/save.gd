extends Node
## Save: world saves under user://worlds/<name>.genesis, versioned with
## migrations. Owner: stream SIM.
## `persist` is false in tests so nothing touches the user folder (saves then
## live in memory for the session).
##
## File layout: "GNSW" magic, u32 save version, u32 length + var_to_bytes of
## the Session state (players, roles; NET), then SimCodec.encode bytes.
## Loading restores the Session state through Session.import_state, so a host
## can continue with Net.host(name, {reset_session: false}).

const DIR := "user://worlds"
const EXT := ".genesis"
const MAGIC := "GNSW"
const VERSION := 1

var persist := true
## Session state read with the last loaded world ({} when none was stored).
var last_session: Dictionary = {}
var _memory: Dictionary = {}   ## name -> PackedByteArray when persist is false


## Turns a display name into a safe file name.
static func slug(name: String) -> String:
	var out := ""
	for ch in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " ":
			out += "_"
	return out if not out.is_empty() else "world"


static func to_bytes(w: World, session: Dictionary = {}) -> PackedByteArray:
	var out := MAGIC.to_ascii_buffer()
	var sb := var_to_bytes(session)
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, VERSION)
	head.encode_u32(4, sb.size())
	out.append_array(head)
	out.append_array(sb)
	out.append_array(SimCodec.encode(w))
	return out


## Offset of the world bytes, or -1 when the data is not a readable save.
static func _world_offset(bytes: PackedByteArray) -> int:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return -1
	var version := bytes.decode_u32(4)
	if version > VERSION:
		push_warning("Save: version %d is newer than this game (%d)" % [version, VERSION])
		return -1
	var off := 12 + int(bytes.decode_u32(8))
	return off if off <= bytes.size() else -1


## Decodes a save; null when the data is not a save or too new.
static func from_bytes(bytes: PackedByteArray) -> World:
	var off := _world_offset(bytes)
	if off < 0:
		return null
	var w := SimCodec.decode(bytes.slice(off))
	if w != null:
		_migrate(w, bytes.decode_u32(4))
	return w


## The Session state stored in a save ({} when none or unreadable).
static func session_from_bytes(bytes: PackedByteArray) -> Dictionary:
	if _world_offset(bytes) < 0:
		return {}
	var d: Variant = bytes_to_var(bytes.slice(12, 12 + int(bytes.decode_u32(8))))
	return d if d is Dictionary else {}


## Upgrades data from older save versions (none yet).
static func _migrate(_w: World, _from_version: int) -> void:
	pass


func _session_node() -> Node:
	return get_node_or_null("/root/Session") if is_inside_tree() else null


func save_world(name: String, w: World) -> Error:
	var session: Dictionary = {}
	var s := _session_node()
	if s != null and s.has_method("export_state"):
		session = s.call("export_state")
	var bytes := to_bytes(w, session)
	var key := slug(name)
	if not persist:
		_memory[key] = bytes
		return OK
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp := DIR.path_join(key + EXT + ".tmp")
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(bytes)
	f.close()
	# Replace atomically so a crash never leaves half a save.
	var final_path := DIR.path_join(key + EXT)
	if FileAccess.file_exists(final_path):
		DirAccess.remove_absolute(final_path)
	return DirAccess.rename_absolute(tmp, final_path)


## Loads a world; restores the stored Session state (Session.import_state).
func load_world(name: String) -> World:
	var key := slug(name)
	var bytes := PackedByteArray()
	if not persist:
		bytes = _memory.get(key, PackedByteArray())
	else:
		var path := DIR.path_join(key + EXT)
		if not FileAccess.file_exists(path):
			return null
		bytes = FileAccess.get_file_as_bytes(path)
	var w := from_bytes(bytes)
	if w == null:
		return null
	last_session = session_from_bytes(bytes)
	var s := _session_node()
	if not last_session.is_empty() and s != null and s.has_method("import_state"):
		s.call("import_state", last_session)
	return w


func has_world(name: String) -> bool:
	var key := slug(name)
	if not persist:
		return _memory.has(key)
	return FileAccess.file_exists(DIR.path_join(key + EXT))


func delete_world(name: String) -> Error:
	var key := slug(name)
	if not persist:
		_memory.erase(key)
		return OK
	return DirAccess.remove_absolute(DIR.path_join(key + EXT))


## Saved world names (file names without extension), sorted.
func list_worlds() -> PackedStringArray:
	var out := PackedStringArray()
	if not persist:
		var keys: Array = _memory.keys()
		keys.sort()
		for k in keys:
			out.append(str(k))
		return out
	if not DirAccess.dir_exists_absolute(DIR):
		return out
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(EXT):
			out.append(f.trim_suffix(EXT))
	out.sort()
	return out
