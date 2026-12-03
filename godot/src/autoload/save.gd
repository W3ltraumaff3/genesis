extends Node
## Save: world saves under user://worlds/<name>.genesis, versioned with
## migrations. Owner: stream SIM.
## `persist` is false in tests so nothing touches the user folder (saves then
## live in memory for the session).
##
## File layout (version 2): "GNSW" magic, u32 save version, u32 length +
## var_to_bytes of a small header (world_info: title, modified, mode, size,
## towns, people, tick, difficulty), u32 length + var_to_bytes of the Session
## state (players, roles; NET), then SimCodec.encode bytes. Version 1 files
## (no header) still load.
## Loading restores the Session state through Session.import_state, so a host
## can continue with Net.host(name, {reset_session: false}).

const DIR := "user://worlds"
const EXT := ".genesis"
const MAGIC := "GNSW"
const VERSION := 2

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


## The small header listed by world_info (no world decoding needed).
static func header_of(w: World, title: String = "") -> Dictionary:
	var people := 0
	for pid in w.people:
		if (w.people[pid] as Person).alive:
			people += 1
	return {"title": title, "modified": int(Time.get_unix_time_from_system()), "mode": w.mode, "size": w.size,
		"towns": w.towns.size(), "people": people, "tick": w.tick, "difficulty": w.difficulty}


static func to_bytes(w: World, session: Dictionary = {}, title: String = "") -> PackedByteArray:
	var out := MAGIC.to_ascii_buffer()
	var hb := var_to_bytes(header_of(w, title))
	var sb := var_to_bytes(session)
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, VERSION)
	head.encode_u32(4, hb.size())
	out.append_array(head)
	out.append_array(hb)
	var sl := PackedByteArray()
	sl.resize(4)
	sl.encode_u32(0, sb.size())
	out.append_array(sl)
	out.append_array(sb)
	out.append_array(SimCodec.encode(w))
	return out


## Where the parts of a save are: { version, header: [off, len] (v2+),
## session: [off, len], world: off }; {} when not a readable save.
static func _layout(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return {}
	var version := bytes.decode_u32(4)
	if version > VERSION:
		push_warning("Save: version %d is newer than this game (%d)" % [version, VERSION])
		return {}
	var first := int(bytes.decode_u32(8))
	if version < 2:
		var off1 := 12 + first
		return {"version": version, "session": [12, first], "world": off1} if off1 <= bytes.size() else {}
	var s_at := 12 + first
	if s_at + 4 > bytes.size():
		return {}
	var s_len := int(bytes.decode_u32(s_at))
	var off := s_at + 4 + s_len
	if off > bytes.size():
		return {}
	return {"version": version, "header": [12, first], "session": [s_at + 4, s_len], "world": off}


## Offset of the world bytes, or -1 when the data is not a readable save.
static func _world_offset(bytes: PackedByteArray) -> int:
	var l := _layout(bytes)
	return int(l["world"]) if not l.is_empty() else -1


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
	var l := _layout(bytes)
	if l.is_empty():
		return {}
	var at: Array = l["session"]
	var d: Variant = bytes_to_var(bytes.slice(int(at[0]), int(at[0]) + int(at[1])))
	return d if d is Dictionary else {}


## The header of a save ({} for version 1 saves or unreadable data).
## Needs only the first bytes of the file (magic, version, header).
static func header_from_bytes(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return {}
	var version := bytes.decode_u32(4)
	if version < 2 or version > VERSION:
		return {}
	var n := int(bytes.decode_u32(8))
	if 12 + n > bytes.size():
		return {}
	var d: Variant = bytes_to_var(bytes.slice(12, 12 + n))
	return d if d is Dictionary else {}


## Upgrades data from older save versions (none yet).
static func _migrate(_w: World, _from_version: int) -> void:
	pass


func _session_node() -> Node:
	return get_node_or_null("/root/Session") if is_inside_tree() else null


func save_world(name: String, w: World) -> Error:
	HitchLog.mark(HitchLog.SAVE)
	var session: Dictionary = {}
	var s := _session_node()
	if s != null and s.has_method("export_state"):
		session = s.call("export_state")
	var bytes := to_bytes(w, session, name)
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


## Save list info without decoding the world: { title, modified (unix), mode,
## size, towns, people, tick, difficulty, bytes }. Reads only the header of
## version 2 files; older saves are decoded once. {} when missing.
func world_info(name: String) -> Dictionary:
	var key := slug(name)
	var head := PackedByteArray()
	var total := 0
	var mtime := 0
	if not persist:
		if not _memory.has(key):
			return {}
		head = _memory[key]
		total = head.size()
	else:
		var path := DIR.path_join(key + EXT)
		if not FileAccess.file_exists(path):
			return {}
		mtime = int(FileAccess.get_modified_time(path))
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return {}
		total = int(f.get_length())
		head = f.get_buffer(12)
		if head.size() == 12 and head.slice(0, 4).get_string_from_ascii() == MAGIC and head.decode_u32(4) >= 2:
			var n := int(head.decode_u32(8))
			if n > 0 and n < 1 << 20:
				head.append_array(f.get_buffer(n + 4))
		else:
			head = FileAccess.get_file_as_bytes(path)
		f.close()
	var info := header_from_bytes(head)
	if info.is_empty():
		var w := from_bytes(head if not persist else FileAccess.get_file_as_bytes(DIR.path_join(key + EXT)))
		if w == null:
			return {}
		info = header_of(w, "")
		info["modified"] = mtime
	if str(info.get("title", "")).is_empty():
		info["title"] = key.replace("_", " ").capitalize()
	if mtime > 0:
		info["modified"] = mtime
	info["bytes"] = total
	return info
