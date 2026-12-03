class_name AiTicket
extends RefCounted
## Handle for one AI request (docs/specs/ai.md §6). Finishes exactly once:
## `completed(ok, text, error)` fires and `done` becomes true. A rejected
## request comes back already finished, so check `done` (or use `wait()`)
## before connecting to the signal.

signal completed(ok: bool, text: String, error: String)

var id: String = ""
var purpose: String = ""
var priority: int = 0
var player_id: int = 0
var subject_key: String = ""
## false when the scheduler refused the request at submit time.
var accepted: bool = true
## "queued", "coalesced" or the rejection reason.
var reason: String = "queued"
var done: bool = false
var ok: bool = false
var text: String = ""
var error: String = ""
## "ai" when the text came from the model, "fallback" for a deterministic
## template (feature helpers in the Ai autoload), "" for raw requests.
var source: String = ""
var latency_ms: int = 0


static func rejected(why: String, purpose_id := "", prio := 0, player := 0) -> AiTicket:
	var t := AiTicket.new()
	t.purpose = purpose_id
	t.priority = prio
	t.player_id = player
	t.accepted = false
	t.reason = why
	t.finish(false, "", why)
	return t


## Completes the ticket. Later calls are ignored.
func finish(success: bool, result_text: String, err: String, latency := 0) -> void:
	if done:
		return
	done = true
	ok = success
	text = result_text
	error = err
	latency_ms = latency
	completed.emit(ok, text, error)


## Await-able result: `var r: Dictionary = await ticket.wait()`.
func wait() -> Dictionary:
	if not done:
		await completed
	return result()


func result() -> Dictionary:
	return {"ok": ok, "text": text, "error": error, "source": source, "latency_ms": latency_ms}
