class_name TutorialStore
extends RefCounted
## Remembers tutorial progress and the tips already shown (tutorial.md §1.1):
## user://tutorial.cfg, section `chapters` (done: [ids], last: id) and
## section `tips` (seen: [ids]).
##
## Tests call configure(false) (memory only) or point it at a temp file.
## Scripts started with -s (the test runner, tools) never touch the disk
## unless they configure a path themselves, so a test can not write the
## owner's real profile by accident.

const PATH := "user://tutorial.cfg"

static var file_path: String = PATH
## -1: decide on first use (memory only under -s scripts), 0: memory, 1: disk.
static var _persist: int = -1
static var _done: Array[String] = []
static var _seen: Array[String] = []
static var _last: String = ""
static var _loaded: bool = false


static func configure(persist_on_disk: bool, path: String = PATH) -> void:
	_persist = 1 if persist_on_disk else 0
	file_path = path
	_loaded = false
	_done = []
	_seen = []
	_last = ""


static func persists() -> bool:
	if _persist < 0:
		var args := OS.get_cmdline_args()
		_persist = 0 if (args.has("-s") or args.has("--script")) else 1
	return _persist == 1


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_done = []
	_seen = []
	_last = ""
	if not persists():
		return
	var cfg := ConfigFile.new()
	if cfg.load(file_path) != OK:
		return
	for v in cfg.get_value("chapters", "done", []):
		if not _done.has(str(v)):
			_done.append(str(v))
	_last = str(cfg.get_value("chapters", "last", ""))
	for v in cfg.get_value("tips", "seen", []):
		if not _seen.has(str(v)):
			_seen.append(str(v))


static func _save() -> void:
	if not persists():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("chapters", "done", _done.duplicate())
	cfg.set_value("chapters", "last", _last)
	cfg.set_value("tips", "seen", _seen.duplicate())
	cfg.save(file_path)


# --- chapters -----------------------------------------------------------------------

static func done_chapters() -> Array[String]:
	_ensure()
	return _done.duplicate()


static func is_done(chapter_id: String) -> bool:
	_ensure()
	return _done.has(chapter_id)


static func mark_done(chapter_id: String) -> void:
	_ensure()
	if chapter_id == "" or _done.has(chapter_id):
		return
	_done.append(chapter_id)
	_save()


static func last_chapter() -> String:
	_ensure()
	return _last


static func set_last(chapter_id: String) -> void:
	_ensure()
	if _last == chapter_id:
		return
	_last = chapter_id
	_save()


## The first chapter (in order) not done yet; "" when all are done.
static func next_open(ids: Array[String]) -> String:
	_ensure()
	for id in ids:
		if not _done.has(id):
			return id
	return ""


static func reset_progress() -> void:
	_ensure()
	_done = []
	_last = ""
	_save()


# --- tips ----------------------------------------------------------------------------

static func tip_seen(tip_id: String) -> bool:
	_ensure()
	return _seen.has(tip_id)


static func mark_tip(tip_id: String) -> void:
	_ensure()
	if _seen.has(tip_id):
		return
	_seen.append(tip_id)
	_save()


static func reset_tips() -> void:
	_ensure()
	_seen = []
	_save()
