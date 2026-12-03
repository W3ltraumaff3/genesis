extends TestCase
## The guided tutorial's state machine (tutorial.md §1.4, §1.5): advancing,
## Back into review, Skip step, Skip chapter, the end of a chapter, steps
## that need SIM's speed features, continuing in the same world, and the
## remembered progress (memory and a temporary file, never the real profile).

const AREAS := ["ui"]

const ALL_FEATURES := {"game.auto_slow": true, "game.speed_locked": true, "game.skip_to_morning": true}


func before_each() -> void:
	TutorialStore.configure(false)


func after_each() -> void:
	TutorialStore.configure(false)


func test_advance_back_and_review() -> void:
	var d := TutorialDirector.new()
	assert_true(d.start("camera"), "chapter starts")
	assert_eq(d.state, "step")
	assert_eq(d.step_id(), "welcome")
	assert_true(d.needs_continue(), "an info step waits for Continue")
	assert_eq(TutorialStore.last_chapter(), "camera", "last chapter remembered")
	d.complete_step()
	assert_eq(d.step_id(), "move")
	assert_false(d.needs_continue(), "a do step waits for its check")
	assert_false(d.in_review())
	d.back()
	assert_eq(d.step_id(), "welcome")
	assert_true(d.in_review(), "a step gone back to is in review")
	d.complete_step()
	assert_eq(d.step_id(), "move")
	assert_false(d.in_review(), "the furthest step is live again")
	d.skip_step()
	assert_eq(d.step_id(), "turn", "skip step")
	d.back()
	assert_true(d.in_review() and d.needs_continue(), "a reviewed do step offers Continue instead of its check")
	assert_eq(d.step_number(), 2)
	assert_eq(d.step_count(), 6)
	assert_eq(d.chapter_number(), 1)


func test_chapter_end_marks_done_unless_skipped() -> void:
	var d := TutorialDirector.new()
	var changes := [0]
	d.changed.connect(func() -> void: changes[0] += 1)
	d.start("building")
	for i in d.step_count():
		d.complete_step()
	assert_eq(d.state, "end", "after the last step comes the end card")
	assert_true(TutorialStore.is_done("building"), "finished chapter marked done")
	assert_true(changes[0] >= d.step_count() + 1, "changed emitted per step")
	d.back()
	assert_eq(d.state, "step", "Back from the end card returns to the last step")
	assert_eq(d.index, d.step_count() - 1)
	var e := TutorialDirector.new()
	e.start("food")
	e.skip_chapter()
	assert_eq(e.state, "end")
	assert_true(e.skipped)
	assert_false(TutorialStore.is_done("food"), "a skipped chapter is not done")
	e.stop()
	assert_false(e.is_running())


func test_next_chapter_and_same_world() -> void:
	var d := TutorialDirector.new()
	d.start("camera")
	assert_eq(d.next_chapter_id(), "building")
	assert_true(d.next_continues_here(), "camera -> building share the wagon valley")
	d.start("food")
	assert_false(d.next_continues_here(), "food -> people needs the village")
	d.start("people")
	assert_true(d.next_continues_here(), "people -> newcomers continue in the village")
	d.start("time")
	assert_true(d.next_continues_here(), "the information-only chapter plays anywhere")
	d.start("together")
	assert_eq(d.next_chapter_id(), "", "the last chapter")
	assert_false(d.next_continues_here())


func test_steps_needing_sim_speed_features() -> void:
	var without := TutorialData.steps("time", {})
	var with_all := TutorialData.steps("time", ALL_FEATURES)
	var ids: Array[String] = []
	for s in without:
		ids.append(str((s as Dictionary)["id"]))
	assert_eq(ids, ["pause", "faster", "fastest", "save"] as Array[String], "speed features missing: their steps are dropped")
	assert_eq(with_all.size(), 7, "every step with lock, skip and auto slow-down")
	var d := TutorialDirector.new()
	d.start("time", {"game.speed_locked": true})
	assert_eq(d.step_count(), 5, "only the lock step added")


func test_unknown_chapter_does_not_start() -> void:
	var d := TutorialDirector.new()
	assert_false(d.start("nope"))
	assert_eq(d.state, "off")
	assert_true(d.current().is_empty())


func test_progress_in_memory() -> void:
	var ids := TutorialData.chapter_ids()
	assert_eq(TutorialStore.next_open(ids), "camera")
	TutorialStore.mark_done("camera")
	TutorialStore.mark_done("camera")
	assert_eq(TutorialStore.done_chapters(), ["camera"] as Array[String], "marked once")
	assert_eq(TutorialStore.next_open(ids), "building")
	TutorialStore.reset_progress()
	assert_true(TutorialStore.done_chapters().is_empty(), "reset")
	assert_false(TutorialStore.persists(), "tests keep progress in memory")


func test_progress_on_disk_in_a_temp_file() -> void:
	var path := OS.get_temp_dir().path_join("genesis_tutorial_test_%d.cfg" % Time.get_ticks_usec())
	TutorialStore.configure(true, path)
	TutorialStore.mark_done("camera")
	TutorialStore.mark_done("faith")
	TutorialStore.set_last("faith")
	TutorialStore.mark_tip("first_prayer")
	TutorialStore.configure(true, path)   # forget the cache, read the file again
	assert_eq(TutorialStore.done_chapters(), ["camera", "faith"] as Array[String], "chapters read back")
	assert_eq(TutorialStore.last_chapter(), "faith")
	assert_true(TutorialStore.tip_seen("first_prayer"), "tips read back")
	assert_false(TutorialStore.tip_seen("first_night"))
	TutorialStore.reset_progress()
	TutorialStore.configure(true, path)
	assert_true(TutorialStore.done_chapters().is_empty(), "reset written")
	assert_true(TutorialStore.tip_seen("first_prayer"), "resetting chapters keeps the tips")
	DirAccess.remove_absolute(path)
	assert_false(FileAccess.file_exists(path), "temp file removed")
