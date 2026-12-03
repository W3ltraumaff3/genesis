class_name HitchLog
extends RefCounted
## Beta diagnostics: a frame longer than THRESHOLD_MS appends one line to
## user://logs/hitches.log with what was going on (docs/specs/graphics.md §4).
## Cheap when nothing hitches: work items set bits in a static int, one time
## stamp per frame. No names, prompts or chat text are ever written.

const THRESHOLD_MS := 250.0
const PATH := "user://logs/hitches.log"
const MAX_LINES := 200
const MAX_BYTES := 256 * 1024

## Named work items (bit index); anyone may HitchLog.mark() one.
enum { WORLD_SYNC, TERRAIN_SLICE, FOREST_SLICE, BUILDING_REBUILD, BUILDING_MERGE, VILLAGER_SPAWN,
	NATURE_REBUILD, WORLD_REBUILD, GAME_TICKS, SAVE, AI_REQUEST, NET_SNAPSHOT, QUALITY_CHANGE }
const NAMES := ["world_sync", "terrain_slice", "forest_slice", "building_rebuild", "building_merge",
	"villager_spawn", "nature_rebuild", "world_rebuild", "game_ticks", "save", "ai_request", "net_snapshot",
	"quality_change"]

static var _marks := 0
var path := PATH
var threshold_ms := THRESHOLD_MS
var enabled := true
var lines_written := 0
var _last_us := 0
var _frame_marks := 0


## Marks a work item as having run in the current frame.
static func mark(item: int) -> void:
	_marks |= 1 << item


## Call once per frame. Logs the previous frame if it was too long and
## `context` (a Callable returning a Dictionary) describes the state then.
## Returns true when a line was written.
func frame(now_us: int, context: Callable) -> bool:
	var marks := _marks
	_marks = 0
	var last := _last_us
	_last_us = now_us
	if not enabled or last == 0:
		return false
	var ms := float(now_us - last) / 1000.0
	if ms < threshold_ms:
		return false
	var ctx: Dictionary = context.call() if context.is_valid() else {}
	_write(_line(ms, marks, ctx))
	return true


## The next frame is expected to be long (world load, settings change): skip it.
func skip_next() -> void:
	_last_us = 0
	_marks = 0


func _line(ms: float, marks: int, ctx: Dictionary) -> String:
	var work: Array[String] = []
	for i in NAMES.size():
		if marks & (1 << i):
			work.append(NAMES[i])
	var parts: Array[String] = [Time.get_datetime_string_from_system(true), "frame_ms=%.1f" % ms]
	for k in ctx:
		var v: Variant = ctx[k]
		parts.append("%s=%s" % [k, ("%.1f" % v) if v is float else str(v)])
	parts.append("work=" + (",".join(work) if not work.is_empty() else "-"))
	return " ".join(parts)


func _write(line: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var keep: PackedStringArray = []
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var size := f.get_length()
			var text := f.get_as_text()
			f.close()
			keep = text.split("\n", false)
			if keep.size() >= MAX_LINES or size >= MAX_BYTES:
				keep = keep.slice(keep.size() - MAX_LINES * 3 / 4)
				var w := FileAccess.open(path, FileAccess.WRITE)
				if w != null:
					w.store_string("\n".join(keep) + "\n")
					w.close()
	var a := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if a == null:
		return
	a.seek_end()
	a.store_line(line)
	a.close()
	lines_written += 1
