extends TestCase
## Smoke test for the foundation: the project boots its core scripts.

const AREAS := ["foundation"]


func test_autoload_scripts_load() -> void:
	for name in ["settings", "save", "net", "session", "ai", "game"]:
		var s := load("res://src/autoload/%s.gd" % name) as GDScript
		assert_true(s != null and s.can_instantiate(), "%s.gd compiles" % name)
