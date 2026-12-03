class_name TutorialSession
extends RefCounted
## Which guided chapter the next tutorial world runs (tutorial.md §1.2).
## Set by TutorialLauncher before the world starts; TutorialCards reads it
## when the HUD sees the world and starts the guided panel. Plain values only.

static var chapter: String = ""
static var setup: String = ""
static var world_name: String = ""


static func request(chapter_id: String, chapter_setup: String, save_name: String) -> void:
	chapter = chapter_id
	setup = chapter_setup
	world_name = save_name


static func clear() -> void:
	chapter = ""
	setup = ""
	world_name = ""


static func pending() -> bool:
	return chapter != ""


## True when `name` is the running tutorial world of this session.
static func is_tutorial_world(name: String) -> bool:
	return chapter != "" and world_name != "" and name == world_name
