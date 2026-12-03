extends Node
## Save: world saves under user://worlds/<name>.genesis, versioned with
## migrations. Owner: stream SIM.
## `persist` is false in tests so nothing touches the user folder (saves then
## live in memory for the session).
##
## File layout: "GNSW" magic, u32 save version, then SimCodec.encode bytes.

const DIR := "user://worlds"
const EXT := ".genesis"
const MAGIC := "GNSW"
const VERSION := 1

var persist := true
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


static func to_bytes(w: World) -> PackedByteArray:
	var out := MAGIC.to_ascii_buffer()
	var v := PackedByteArray()
	v.resize(4)
	v.encode_u32(0, VERSION)
	out.append_array(v)
	out.append_array(SimCodec.encode(w))
	return out


## Decodes a save; null when the data is not a save or too new.
static func from_bytes(bytes: PackedByteArray) -> World:
	if bytes.size() < 8 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return null
	var version := bytes.decode_u32(4)
	if version > VERSION:
		push_warning("Save: version %d is newer than this game (%d)" % [version, VERSION])
		return null
	var w := SimCodec.decode(bytes.slice(8))
	if w != null:
		_migrate(w, version)
	return w


## Upgrades data from older save versions (none yet).
static func _migrate(_w: World, _from_version: int) -> void:
	pass


func save_world(name: String, w: World) -> Error:
	var bytes := to_bytes(w)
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


func load_world(name: String) -> World:
	var key := slug(name)
	if not persist:
		return from_bytes(_memory.get(key, PackedByteArray()))
	var path := DIR.path_join(key + EXT)
	if not FileAccess.file_exists(path):
		return null
	return from_bytes(FileAccess.get_file_as_bytes(path))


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
