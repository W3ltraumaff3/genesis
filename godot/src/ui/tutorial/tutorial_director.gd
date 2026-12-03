class_name TutorialDirector
extends RefCounted
## Chapter and step state machine of the guided tutorial (tutorial.md §1.4,
## §1.5). No nodes: TutorialGuided drives it and draws it; tests drive it
## directly.
##
## state: "off" | "step" | "end". A step before the furthest one reached is
## shown in *review* (Back): Continue instead of a check, so a satisfied
## check does not bounce the player straight forward again.

signal changed

var chapter_id := ""
var steps: Array = []
var index := 0
var furthest := 0
var state := "off"
## True when the chapter ended by Skip chapter (it is then not marked done).
var skipped := false
var features: Dictionary = {}


func start(id: String, feature_flags: Dictionary = {}) -> bool:
	features = feature_flags
	var list := TutorialData.steps(id, features)
	if list.is_empty():
		state = "off"
		return false
	chapter_id = id
	steps = list
	index = 0
	furthest = 0
	skipped = false
	state = "step"
	TutorialStore.set_last(id)
	changed.emit()
	return true


func stop() -> void:
	state = "off"
	chapter_id = ""
	steps = []
	changed.emit()


func is_running() -> bool:
	return state != "off"


func current() -> Dictionary:
	if state != "step" or index < 0 or index >= steps.size():
		return {}
	return steps[index]


func step_id() -> String:
	return str(current().get("id", ""))


func in_review() -> bool:
	return state == "step" and index < furthest


## Info steps and reviewed steps advance with Continue; do steps by their check.
func needs_continue() -> bool:
	var s := current()
	return not s.is_empty() and (str(s.get("kind", "info")) == "info" or in_review())


func step_number() -> int:
	return index + 1


func step_count() -> int:
	return steps.size()


func chapter() -> Dictionary:
	return TutorialData.chapter(chapter_id)


func chapter_number() -> int:
	return TutorialData.chapter_index(chapter_id) + 1


## The step's check passed (or Continue on an info step).
func complete_step() -> void:
	_forward()


func skip_step() -> void:
	_forward()


func back() -> void:
	if state == "end":
		state = "step"
		index = steps.size() - 1
		changed.emit()
		return
	if state != "step" or index == 0:
		return
	index -= 1
	changed.emit()


func skip_chapter() -> void:
	if state == "off":
		return
	skipped = true
	state = "end"
	changed.emit()


func _forward() -> void:
	if state != "step":
		return
	index += 1
	furthest = maxi(furthest, index)
	if index >= steps.size():
		state = "end"
		if not skipped:
			TutorialStore.mark_done(chapter_id)
	changed.emit()


func next_chapter_id() -> String:
	return TutorialData.next_chapter(chapter_id)


## True when the next chapter can continue in this world (same setup).
func next_continues_here() -> bool:
	var nxt := next_chapter_id()
	if nxt == "":
		return false
	var a := str(chapter().get("setup", "wagon"))
	var next_chapter := TutorialData.chapter(nxt)
	return bool(next_chapter.get("info_only", false)) or str(next_chapter.get("setup", "wagon")) == a
