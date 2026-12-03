class_name ShellSaves
extends RefCounted
## Save-game listing for the Load and Continue entries (docs/specs/ui.md §2.5).
## Uses Save.world_info(name) when SIM provides it; otherwise reads what it
## can itself: file date and size, and (when Save can decode) mode, size,
## towns, people and the in-game date.

const MODE_NAMES := {"solo": "Solo", "coop": "Co-op valley", "rivals": "Rival gods"}
const SIZE_NAMES := {192: "Valley", 384: "Region", 512: "Highlands"}

static var _cache: Dictionary = {}   ## name -> {mtime, info}


static func names() -> PackedStringArray:
	var out: Variant = ShellApi.call_on("Save", "list_worlds", [], PackedStringArray())
	if out is PackedStringArray:
		return out
	if out is Array:
		return PackedStringArray(out)
	return PackedStringArray()


static func path_of(name: String) -> String:
	var save := ShellApi.save()
	var dir := "user://worlds"
	var ext := ".genesis"
	if save != null and save.get_script() != null:
		var consts: Dictionary = (save.get_script() as Script).get_script_constant_map()
		dir = str(consts.get("DIR", dir))
		ext = str(consts.get("EXT", ext))
	return dir.path_join(name + ext)


## Info for one save: {name, title, modified (unix), bytes, mode, size, towns,
## people, tick, details_known}.
static func info(name: String, decode: bool = true) -> Dictionary:
	var save := ShellApi.save()
	if ShellApi.has(save, "world_info"):
		var d: Variant = save.call("world_info", name)
		if d is Dictionary and not (d as Dictionary).is_empty():
			var out: Dictionary = (d as Dictionary).duplicate()
			out["name"] = name
			if not out.has("title"):
				out["title"] = pretty(name)
			out["details_known"] = true
			return out
	var path := path_of(name)
	var out := {"name": name, "title": pretty(name), "modified": 0, "bytes": 0, "details_known": false}
	var persist := bool(save.get("persist")) if save != null and "persist" in save else true
	if not persist or not FileAccess.file_exists(path):
		return out
	var mtime := int(FileAccess.get_modified_time(path))
	out["modified"] = mtime
	if _cache.has(name) and int(_cache[name]["mtime"]) == mtime:
		return _cache[name]["info"]
	if not decode:
		return out
	var bytes := FileAccess.get_file_as_bytes(path)
	out["bytes"] = bytes.size()
	if save != null and save.get_script() != null:
		var script := save.get_script() as Script
		var w: Object = null
		if script_has(script, "from_bytes"):
			w = script.call("from_bytes", bytes)
		if w != null:
			out["details_known"] = true
			out["mode"] = str(w.get("mode")) if "mode" in w else ""
			out["size"] = int(w.get("size")) if "size" in w else 0
			out["tick"] = int(w.get("tick")) if "tick" in w else 0
			out["towns"] = (w.get("towns") as Dictionary).size() if w.get("towns") is Dictionary else 0
			out["people"] = (w.get("people") as Dictionary).size() if w.get("people") is Dictionary else 0
			var n_title: Variant = w.get("name") if "name" in w else null
			if n_title is String and str(n_title) != "":
				out["title"] = str(n_title)
		if script_has(script, "session_from_bytes"):
			var s: Variant = script.call("session_from_bytes", bytes)
			if s is Dictionary:
				var m := str((s as Dictionary).get("mode", ""))
				if m != "" and str(out.get("mode", "")) == "":
					out["mode"] = m
				var pl: Variant = (s as Dictionary).get("players", {})
				if pl is Dictionary:
					out["players"] = (pl as Dictionary).size()
	_cache[name] = {"mtime": mtime, "info": out}
	return out


## All saves, newest first.
static func list(decode: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in names():
		out.append(info(n, decode))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("modified", 0)) != int(b.get("modified", 0)):
			return int(a.get("modified", 0)) > int(b.get("modified", 0))
		return str(a["name"]) < str(b["name"]))
	return out


static func newest() -> Dictionary:
	var all := list(false)
	return all[0] if not all.is_empty() else {}


## "willow_brook" -> "Willow Brook"
static func pretty(slug: String) -> String:
	var words := slug.replace("_", " ").split(" ", false)
	var out := PackedStringArray()
	for w in words:
		out.append(w.substr(0, 1).to_upper() + w.substr(1))
	return " ".join(out) if not out.is_empty() else slug


## A one-line summary: "Co-op valley · Region · 3 towns · 42 people · Year 2, day 4".
static func summary(i: Dictionary) -> String:
	var parts := PackedStringArray()
	if str(i.get("mode", "")) != "":
		parts.append(TranslationServer.translate(MODE_NAMES.get(str(i["mode"]), str(i["mode"]))))
	if int(i.get("size", 0)) > 0:
		parts.append(TranslationServer.translate(SIZE_NAMES.get(int(i["size"]), "%d tiles" % int(i["size"]))))
	if i.has("towns"):
		parts.append(TranslationServer.translate("1 town") if int(i["towns"]) == 1
				else TranslationServer.translate("%d towns") % int(i["towns"]))
	if i.has("people"):
		parts.append(TranslationServer.translate("%d people") % int(i["people"]))
	if i.has("tick"):
		parts.append(UiKit.game_date(int(i["tick"])))
	return "  ·  ".join(parts)


static func exists(name: String) -> bool:
	return bool(ShellApi.call_on("Save", "has_world", [name], false))


static func slug(name: String) -> String:
	var save := ShellApi.save()
	if save != null and save.get_script() != null and script_has(save.get_script() as Script, "slug"):
		return str((save.get_script() as Script).call("slug", name))
	var out := ""
	for ch in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " ":
			out += "_"
	return out if out != "" else "world"


## `name`, or "name 2", "name 3" ... when a save with that name exists.
static func unique_name(name: String) -> String:
	var base := name.strip_edges()
	if base == "":
		base = "New valley"
	if not exists(base):
		return base
	for i in range(2, 100):
		var candidate := "%s %d" % [base, i]
		if not exists(candidate):
			return candidate
	return "%s %d" % [base, Time.get_ticks_msec() % 10000]


## True when a script declares the (static) method `method`.
static func script_has(script: Script, method: String) -> bool:
	if script == null:
		return false
	for m in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


static func delete(name: String) -> bool:
	_cache.erase(name)
	return int(ShellApi.call_on("Save", "delete_world", [name], ERR_UNAVAILABLE)) == OK
