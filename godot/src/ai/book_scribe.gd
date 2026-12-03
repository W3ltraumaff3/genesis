class_name AiBookScribe
extends RefCounted
## Writes the Book of the Valley's chapters in the background on the host
## (docs/specs/ai.md §12): asks SimBook.pending_prose for the next chapter,
## keeps one `book` request in flight, and stores a model-written chapter with
## the system command `book_chapter` (validated, saved, replayed and synced
## like any state). A fallback answer stores nothing; the chapter is retried
## later with backoff. Never runs on clients.

const RETRY_MS := 60_000
const RETRY_MAX_MS := 600_000

## Ai autoload (or a stand-in with `book_chapter(world, chapter) -> AiTicket`).
var ai: Object = null
## Stores a chapter: Callable(cmd: Dictionary) -> Dictionary (Game.submit_command(0, cmd)).
var submit: Callable = Callable()
## Monotonic milliseconds (tests inject a fake).
var clock: Callable = Callable(Time, "get_ticks_msec")

var busy_key: String = ""
var written: int = 0
var _retry_at: Dictionary = {}   ## key -> ms
var _fails: Dictionary = {}      ## key -> consecutive fallbacks
var _rev: int = -1
var _tick: int = -1
var _pending: Array[String] = []


## One look at the world: starts the next chapter when nothing is in flight.
func poll(w: World) -> void:
	if w == null or ai == null or not busy_key.is_empty():
		return
	var rev := int(w.history.get("rev", 0))
	# The plan changes with the history's rev (stages, landmarks, prose,
	# finale); families also follow the people, refreshed once a game day.
	if rev != _rev or w.tick / World.TICKS_PER_DAY != _tick:
		_rev = rev
		_tick = w.tick / World.TICKS_PER_DAY
		_pending = SimBook.pending_prose(w)
	var now: int = clock.call()
	for key in _pending:
		if int(_retry_at.get(key, 0)) > now:
			continue
		_start(w, key)
		return


func _start(w: World, key: String) -> void:
	var ch := SimBook.chapter(w, key)
	if ch.is_empty():
		_pending.erase(key)
		return
	busy_key = key
	var ticket: AiTicket = ai.call("book_chapter", w, ch)
	if ticket.done:
		_finished(key, ticket.source, ticket.text)
		return
	# A weak reference: the ticket holds this callback, so a strong one would
	# be a reference cycle until it finishes.
	var ref: WeakRef = weakref(ticket)
	var done := func(_ok: bool, text: String, _error: String) -> void:
		var tk: AiTicket = ref.get_ref()
		_finished(key, tk.source if tk != null else "", text)
	ticket.completed.connect(done, CONNECT_ONE_SHOT)


func _finished(key: String, source: String, text: String) -> void:
	busy_key = ""
	var now: int = clock.call()
	if source == "ai" and not text.strip_edges().is_empty() and submit.is_valid():
		var res: Variant = submit.call({"type": "book_chapter", "key": key, "text": text})
		if res is Dictionary and bool((res as Dictionary).get("ok", false)):
			written += 1
			_fails.erase(key)
			_retry_at.erase(key)
			_pending.erase(key)
			return
	var n := int(_fails.get(key, 0)) + 1
	_fails[key] = n
	_retry_at[key] = now + mini(RETRY_MAX_MS, RETRY_MS * (1 << mini(n - 1, 4)))
