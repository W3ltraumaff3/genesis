class_name ShellApi
extends RefCounted
## Defensive access to the autoloads other streams own (Game, Save, Net,
## Session, Ai, Settings). Every call checks that the node and method exist,
## so the shell works with stubs, in tests and while streams are unmerged.

## Tests point this at a fake root (a Node with children named like the
## autoloads) through use_root().
static var root_override: Node = null


static func use_root(r: Node) -> void:
	root_override = r


static func node(name: String) -> Node:
	if root_override != null:
		return root_override.get_node_or_null(name)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(name)


static func game() -> Node:
	return node("Game")


static func save() -> Node:
	return node("Save")


static func net() -> Node:
	return node("Net")


static func session() -> Node:
	return node("Session")


static func ai() -> Node:
	return node("Ai")


static func settings() -> Node:
	return node("Settings")


static func has(n: Node, method: String) -> bool:
	return n != null and n.has_method(method)


## Calls `method` on the autoload `name` if it exists, else returns `fallback`.
static func call_on(name: String, method: String, args: Array = [], fallback: Variant = null) -> Variant:
	var n := node(name)
	if not has(n, method):
		return fallback
	return n.callv(method, args)


static func prop(name: String, property: String, fallback: Variant = null) -> Variant:
	var n := node(name)
	if n == null or not (property in n):
		return fallback
	return n.get(property)


# --- convenience ------------------------------------------------------------------

static func player_name() -> String:
	return str(prop("Settings", "player_name", "")).strip_edges()


static func set_player_name(value: String) -> void:
	var s := settings()
	if s != null and "player_name" in s:
		s.set("player_name", value.strip_edges().left(24))
		if s.has_method("save_settings"):
			s.call("save_settings")


static func has_world() -> bool:
	var g := game()
	return g != null and "world" in g and g.get("world") != null


static func world() -> Object:
	return prop("Game", "world", null)


static func is_client() -> bool:
	return bool(call_on("Net", "is_client", [], false))


static func is_host_online() -> bool:
	return bool(call_on("Net", "is_host", [], false)) and bool(call_on("Net", "is_online", [], false))


## True when this process runs the rules (solo or host): may save, pause.
static func is_authority() -> bool:
	var g := game()
	if has(g, "is_authority"):
		return bool(g.call("is_authority"))
	return not is_client()


static func reason_text(reason: String) -> String:
	var n := net()
	if has(n, "reason_text"):
		return str(n.call("reason_text", reason))
	return TranslationServer.translate("Connection problem (%s).") % reason


static func local_player_id() -> int:
	return int(call_on("Net", "local_player_id", [], 1))


## Session colours (8), or a built-in copy when Session is missing.
static func colors() -> Array:
	var s := session()
	if s != null and s.get_script() != null:
		var c: Variant = (s.get_script() as Script).get_script_constant_map().get("COLORS")
		if c is Array and not (c as Array).is_empty():
			return c
	return [Color("#e69f00"), Color("#56b4e9"), Color("#009e73"), Color("#f0e442"),
			Color("#0072b2"), Color("#d55e00"), Color("#cc79a7"), Color("#999999")]
