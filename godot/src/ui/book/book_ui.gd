class_name BookUi
extends Node
## In-game side of the finale (docs/specs/ui.md §12), owned by GameUi:
## watches World.history.done and opens the victory screen once when the
## valley is completed while the player is in the game (host, solo and every
## client); opens the book reader ("the story so far" from the register);
## exports the book; and the dev/QA hook (Ctrl+Shift+F9 or --qa-finale in
## debug builds, host or solo only) that completes the valley as the world.

const POLL := 0.5
const QA_DELAY := 3.0

var ui: GameUi
## Folder for exports (tests use their own).
var export_dir := BookExport.DEFAULT_DIR
## Debug builds only (tests switch it on).
var dev_hook := OS.is_debug_build()

var victory: VictoryScreen = null
var reader: BookReader = null
var shown := 0              ## victory screens opened (tests)
var last_export := ""       ## absolute path of the last export

var _world: World = null
var _seen_done := -1        ## history.done.t already known for this world
var _poll := 0.0
var _qa_at := -1.0
var _resume_speed := -1
var _victory_for := -1      ## completion tick the victory screen was opened for
var _initial_done := -1     ## completion tick the world already had when we got it


func _ready() -> void:
	name = "BookUi"
	if dev_hook and OS.get_cmdline_user_args().has("--qa-finale"):
		_qa_at = QA_DELAY


func _process(delta: float) -> void:
	_poll += delta
	if _qa_at > 0.0:
		_qa_at -= delta
		if _qa_at <= 0.0 and ui != null and ui.world() != null:
			complete_valley_now()
		elif _qa_at <= 0.0:
			_qa_at = 0.5
	if _poll < POLL:
		return
	_poll = 0.0
	poll()


## One look at the world (also called by tests).
func poll() -> void:
	var w := ui.world() if ui != null else null
	if w != _world:
		_world = w
		# A world that was already complete when we got it: no screen again.
		_seen_done = int((SimHistory.record(w).get("done", {}) as Dictionary).get("t", -1)) if w != null else -1
		_initial_done = _seen_done
		return
	if w == null:
		return
	var done: Dictionary = SimHistory.record(w).get("done", {})
	if done.is_empty():
		return
	var t := int(done.get("t", -1))
	if t != _seen_done:
		_seen_done = t
		# Through the card queue (highest priority); the card opens the screen.
		if ui.cards != null:
			ui.cards.push(EventFeed.valley_card(w, t, int(done.get("town", 0))))
		else:
			open_victory()


## EventCards shows the finale's card: the victory screen opens once per
## completion this session (a world complete before we got it shows none).
func victory_card_shown(card: Dictionary) -> void:
	var t := int(card.get("tick", -1))
	if t == _victory_for or t == _initial_done:
		return   # shown already, or complete before we got the world
	var w := ui.world() if ui != null else null
	if w == null or int((SimHistory.record(w).get("done", {}) as Dictionary).get("t", -2)) != t:
		return
	_victory_for = t
	_seen_done = t
	open_victory()


func _push(s: ShellScreen) -> void:
	var app := get_tree().get_first_node_in_group("app_shell") if is_inside_tree() else null
	if app != null and app.has_method("push_screen"):
		app.call("push_screen", s)
	elif ui != null:
		ui.add_child(s)


func _online() -> bool:
	return ui != null and ui.net != null and ui.net.has_method("is_online") and bool(ui.net.call("is_online"))


func open_victory() -> VictoryScreen:
	if ui == null or ui.world() == null:
		return null
	if victory != null and is_instance_valid(victory) and not victory.is_closing():
		return victory
	victory = VictoryScreen.new().setup(ui.world(), ui.player_id())
	victory.read_requested.connect(func() -> void: open_book())
	victory.export_requested.connect(func() -> void: export_book())
	victory.closed.connect(_on_victory_closed)
	shown += 1
	# Solo pauses while the screen is open; online worlds keep running.
	var game := ui.game
	if not _online() and game != null and game.has_method("set_speed") and int(game.get("speed")) > 0:
		_resume_speed = int(game.get("speed"))
		game.call("set_speed", 0)
	_push(victory)
	GameUiStyle.sound("ui_open")
	return victory


func _on_victory_closed() -> void:
	if _resume_speed > 0 and ui != null and ui.game != null and int(ui.game.get("speed")) == 0:
		ui.game.call("set_speed", _resume_speed)
	_resume_speed = -1


## The book reader; `key` opens a chapter ("" = the contents).
func open_book(key: String = "") -> BookReader:
	if ui == null:
		return null
	if reader != null and is_instance_valid(reader) and not reader.is_closing():
		return reader
	reader = BookReader.new()
	reader.setup(ui.world(), key)
	reader.world_source = func() -> World: return ui.world() if ui != null else null
	reader.exporter = func(_b: Dictionary) -> void: export_book()
	_push(reader)
	return reader


## Writes the book as Markdown next to the saves and tells the player where.
func export_book() -> String:
	var w := ui.world() if ui != null else null
	if w == null:
		return ""
	var name := str(ui.game.get("world_name")) if ui.game != null and "world_name" in ui.game else ""
	if name.strip_edges().is_empty():
		var first: Town = w.towns.get(World.sorted_ids(w.towns)[0]) if not w.towns.is_empty() else null
		name = first.name if first != null else "valley"
	last_export = BookExport.write(SimBook.assemble(w), name, export_dir)
	if last_export.is_empty():
		ui.toast(tr("The book could not be saved."), "error")
	else:
		ui.toast(tr("The book was saved to %s") % last_export, "success")
	return last_export


## Dev/QA: completes the valley for the selected town as the world itself
## (host or solo, debug builds). Returns the validation result.
func complete_valley_now() -> Dictionary:
	if ui == null or ui.game == null or ui.world() == null:
		return SimCommands.fail("no_world")
	if not dev_hook:
		return {"ok": false, "code": "dev_only", "reason": "Only in development builds"}
	if ui.game.has_method("is_authority") and not bool(ui.game.call("is_authority")):
		return {"ok": false, "code": "host_only", "reason": "Only the host can do that"}
	var town := ui.town_id
	if not ui.world().towns.has(town):
		town = int(World.sorted_ids(ui.world().towns)[0])
	var res: Dictionary = ui.game.call("submit_command", 0, {"type": "complete_valley", "town": town})
	if not bool(res.get("ok", false)):
		ui.toast(str(res.get("reason", "")), "warning")
	return res


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or not dev_hook or (ui != null and not ui.input_enabled):
		return
	if k.keycode == KEY_F9 and k.ctrl_pressed and k.shift_pressed:
		complete_valley_now()
		get_viewport().set_input_as_handled()
