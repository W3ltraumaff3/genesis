class_name AiScheduler
extends RefCounted
## Central real-time admission scheduler (docs/specs/ai.md §4, ADR 0003 + 0006).
## The only path to a reasoning provider: one in-flight call, bounded queue
## with reserved player slots, dedupe/coalescing, background expiry,
## rolling-hour start and token caps with a player reserve, background-only
## minimum interval and duty rest, circuit breaker, pause, and fair share
## between players for priority-0 requests. Pure: no nodes, injectable
## monotonic clock (Callable -> int ms). Pumped by the Ai autoload.

const HOUR_MS := 3_600_000
const ASSUMED_DURATION_MS := 15_000
const CIRCUIT_FAILURE_MS := 60_000
const CIRCUIT_TIMEOUT_MS := 120_000

const PROFILES_PATH := "res://src/data/ai_profiles.json"
## Background purposes that may reach the model when the profiles file does
## not list them (ai.md §12.1, owner after the 0.3.0 playtest: prayers only,
## plus the Book of the Valley). Bubbles, backstories, chronicle lines and
## life goal choices use their templates unless the file switches them on.
const BACKGROUND_PURPOSES: Array[String] = ["petition", "book"]

## Schema ranges from packages/contracts/src/config.ts (aiProfileSchema).
## key -> [min, max, is_int, default]
const PROFILE_RANGES := {
	"max_concurrent": [1, 4, true, 1],
	"max_queue": [1, 100, true, 10],
	"reserved_player_queue_slots": [0, 10, true, 2],
	"max_queued_per_player": [1, 100, true, 3],
	"request_timeout_seconds": [5, 600, true, 120],
	"background_expiry_seconds": [5, 600, true, 90],
	"retries": [0, 3, true, 0],
	"max_strategic_requests_per_citizen_per_game_day": [0, 10, true, 1],
	"disable_background_above_speed": [0, 100, false, 5],
	"max_starts_rolling_hour": [0, 1000, true, 12],
	"target_duty_fraction": [0.0, 1.0, false, 0.1],
	"min_start_interval_seconds": [0, 600, false, 60],
	"context_tokens": [512, 131072, true, 4096],
	"max_generated_tokens": [32, 8192, true, 256],
	"max_total_tokens_rolling_hour": [0, 10000000, true, 24000],
	"suggested_fps_cap": [15, 144, true, 30],
	"player_reserve_fraction": [0.0, 0.9, false, 0.2],
}

var provider: AiProvider
var profile: Dictionary = {}
var profile_name: String = ""
var world_id: String = "world"
var now: Callable

var _queue: Array[Dictionary] = []
var _in_flight: Dictionary = {}       ## the running job, {} when idle
var _records: Array[Dictionary] = []  ## {started, ended (-1 = running), tokens, purpose, outcome}
var _paused: bool = false
var _last_start_ms: int = -1
var _rest_until_ms: int = 0
var _circuit_open_until_ms: int = 0
var _last_error: String = ""
var _last_latency_ms: int = -1
var _rejected: Array[int] = []
var _expired: Array[int] = []
var _id_counter: int = 0
var _seq: int = 0
var _attempt: int = 0
var _pumping: bool = false
var _serve_counter: int = 0
var _last_served: Dictionary = {}     ## player id -> serve counter value
var _probe_hold: bool = false         ## circuit held open by a failed reachability probe
var _hold_reason: String = ""         ## blocks starts (not admission), e.g. "probing"


func _init(p_provider: AiProvider = null, p_profile: Dictionary = {}, p_profile_name := "",
		p_world_id := "world", p_now: Callable = Callable()) -> void:
	provider = p_provider if p_provider != null else AiDisabledProvider.new()
	profile = normalize_profile(p_profile)
	profile_name = p_profile_name
	world_id = p_world_id
	now = p_now if p_now.is_valid() else Callable(Time, "get_ticks_msec")


# --- profiles ---------------------------------------------------------------

## Clamps a profile to the TS schema ranges, fills defaults, forces
## cloud_fallback off.
static func normalize_profile(raw: Dictionary) -> Dictionary:
	var out := {}
	for key in PROFILE_RANGES:
		var r: Array = PROFILE_RANGES[key]
		var v: float = float(raw.get(key, r[3]))
		v = clampf(v, float(r[0]), float(r[1]))
		out[key] = int(v) if bool(r[2]) else v
	out["disable_background_in_headless"] = bool(raw.get("disable_background_in_headless", true))
	out["keep_alive"] = str(raw.get("keep_alive", "2m")).left(16)
	out["cloud_fallback"] = false
	return out


## Reads src/data/ai_profiles.json: {"default": name, "profiles": {name: {...}}}.
static func load_profiles(path := PROFILES_PATH) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = AiProvider.parse_json(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## Background purposes allowed to start model requests (ai.md §12.1): the
## file's "background_purposes" list, else BACKGROUND_PURPOSES.
static func background_purposes(path := PROFILES_PATH) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = load_profiles(path).get("background_purposes")
	if not (raw is Array):
		out.assign(BACKGROUND_PURPOSES)
		return out
	for p in raw:
		if p is String and str(p) != "":
			out.append(str(p).left(80))
	return out


## Profile by name from the JSON file (falls back to its default, then to
## the built-in defaults).
static func profile_named(name: String, path := PROFILES_PATH) -> Dictionary:
	var data := load_profiles(path)
	var profiles: Dictionary = data.get("profiles", {})
	if profiles.has(name):
		return normalize_profile(profiles[name])
	var fallback := str(data.get("default", ""))
	if profiles.has(fallback):
		return normalize_profile(profiles[fallback])
	return normalize_profile({})


func set_profile(p: Dictionary, name: String) -> void:
	profile = normalize_profile(p)
	profile_name = name


## Swaps the provider. A call in flight on the old one is aborted and its
## tickets fail with "Provider changed." (without opening the circuit),
## after the new provider is in place.
func set_provider(p: AiProvider) -> void:
	var old_job := _in_flight
	_in_flight = {}
	if not old_job.is_empty() and provider != null:
		provider.abort()
	provider = p if p != null else AiDisabledProvider.new()
	_circuit_open_until_ms = 0
	_last_error = ""
	_probe_hold = false
	if not old_job.is_empty():
		var record: Dictionary = old_job["record"]
		record["ended"] = now.call()
		record["outcome"] = "canceled"
		_fail_job(old_job, "Provider changed.")


## Ends all work: aborts the call in flight and fails every ticket with
## "Shutting down." (also breaks the ticket/handler reference cycles).
func shutdown() -> void:
	var job := _in_flight
	_in_flight = {}
	if not job.is_empty():
		provider.abort()
		_fail_job(job, "Shutting down.")
	var queued := _queue
	_queue = []
	for q in queued:
		_fail_job(q, "Shutting down.")


## Holds the circuit open while the endpoint is known to be unreachable
## (reachability probe failed), so players fall back at once.
func mark_unavailable(error: String, until_ms: int) -> void:
	_probe_hold = true
	_open_circuit(until_ms, error)


## A probe reached the endpoint again: close a circuit that was open only
## because the server could not be reached.
func mark_available() -> void:
	if _probe_hold or _last_error == AiProvider.UNREACHABLE:
		_circuit_open_until_ms = 0
		_last_error = ""
	_probe_hold = false


## Blocks starts (admission stays open) while `reason` is not "", e.g. while
## the first reachability probe of a new endpoint is running.
func hold(reason: String) -> void:
	_hold_reason = reason
	if reason == "":
		pump()


## Opens (or extends) the circuit and fails queued player jobs at once: they
## would otherwise wait out the quarantine for a fallback meant to be immediate.
func _open_circuit(until_ms: int, error: String) -> void:
	_circuit_open_until_ms = maxi(_circuit_open_until_ms, until_ms)
	_last_error = error.left(200)
	var kept: Array[Dictionary] = []
	var failed: Array[Dictionary] = []
	for job in _queue:
		if int(job["request"]["priority"]) == 0:
			failed.append(job)
		else:
			kept.append(job)
	_queue = kept
	for job in failed:
		_fail_job(job, "circuit-open")


func last_error() -> String:
	return _last_error


# --- control ----------------------------------------------------------------

func pause() -> void:
	_paused = true


func resume() -> void:
	_paused = false
	pump()


func is_paused() -> bool:
	return _paused


func queue_depth() -> int:
	return _queue.size()


func active_purpose() -> String:
	return "" if _in_flight.is_empty() else str(_in_flight["request"]["purpose"])


## Fails queued tickets with "Canceled by the player.": everything when
## player_id < 0, else only that player's priority-0 jobs. Returns the count.
func cancel_queued(player_id := -1) -> int:
	var kept: Array[Dictionary] = []
	var canceled: Array[Dictionary] = []
	for job in _queue:
		if player_id < 0 or (int(job["request"]["priority"]) == 0 and int(job["player_id"]) == player_id):
			canceled.append(job)
		else:
			kept.append(job)
	_queue = kept
	for job in canceled:
		_fail_job(job, "Canceled by the player.")
	return canceled.size()


# --- submit -----------------------------------------------------------------

## options: purpose, priority (0..4), player_id, subject_key, system, prompt,
## max_output_tokens, context_tokens, timeout_ms, temperature (default 0.4),
## json_format (default true),
## json_schema (Dictionary).
func submit(options: Dictionary) -> AiTicket:
	var t: int = now.call()
	_prune(t)
	var purpose := str(options.get("purpose", "")).left(80)
	var priority := clampi(int(options.get("priority", 2)), 0, 4)
	var player_id := int(options.get("player_id", 0)) if priority == 0 else 0
	if provider.kind == "disabled":
		return _reject(t, "AI is disabled.", purpose, priority, player_id)
	var timeout_ms := int(options.get("timeout_ms", int(profile["request_timeout_seconds"]) * 1000))
	timeout_ms = maxi(1000, timeout_ms)
	var expires := t + (timeout_ms if priority == 0 else int(profile["background_expiry_seconds"]) * 1000)
	_id_counter += 1
	var request := {
		"id": "job_%d" % _id_counter,
		"world_id": world_id,
		"purpose": purpose,
		"priority": priority,
		"player_id": player_id,
		"subject_key": str(options.get("subject_key", "")).left(120),
		"system": str(options.get("system", "")),
		"prompt": str(options.get("prompt", "")),
		"max_output_tokens": mini(int(options.get("max_output_tokens", profile["max_generated_tokens"])), int(profile["max_generated_tokens"])),
		"context_tokens": mini(int(options.get("context_tokens", profile["context_tokens"])), int(profile["context_tokens"])),
		"timeout_ms": timeout_ms if priority == 0 else int(profile["request_timeout_seconds"]) * 1000,
		"created_at_ms": t,
		"expires_at_ms": expires,
		"temperature": clampf(float(options.get("temperature", 0.4)), 0.0, 1.5),
		"json_format": bool(options.get("json_format", true)),
		"json_schema": options.get("json_schema", {}) if options.get("json_schema", {}) is Dictionary else {},
	}
	var dedupe := "%s:%s:%s" % [world_id, purpose, request["subject_key"]]

	if not _in_flight.is_empty() and _in_flight["dedupe"] == dedupe:
		return _reject(t, "An equivalent request is already in flight.", purpose, priority, player_id)

	for job in _queue:
		if job["dedupe"] == dedupe:
			# Coalesce: keep the slot and id, take the newer prompt and later
			# expiry, and never demote: the more urgent priority (with its
			# player and timeout) wins.
			var old: Dictionary = job["request"]
			request["id"] = old["id"]
			request["expires_at_ms"] = maxi(int(old["expires_at_ms"]), expires)
			if int(old["priority"]) < priority:
				request["priority"] = old["priority"]
				request["player_id"] = old["player_id"]
				request["timeout_ms"] = old["timeout_ms"]
			job["request"] = request
			job["player_id"] = request["player_id"]
			var ticket := _new_ticket(request, "coalesced")
			(job["tickets"] as Array).append(ticket)
			_queue.sort_custom(_job_before)
			pump()
			return ticket

	if priority == 0 and t < _circuit_open_until_ms:
		return _reject(t, "circuit-open", purpose, priority, player_id)

	if priority == 0:
		var why := _never_fits(request, t)
		if why != "":
			return _reject(t, why, purpose, priority, player_id)
		var mine := 0
		for job in _queue:
			if int(job["request"]["priority"]) == 0 and int(job["player_id"]) == player_id:
				mine += 1
		if mine >= int(profile["max_queued_per_player"]):
			return _reject(t, "You have too many questions waiting.", purpose, priority, player_id)

	var reserved := maxi(0, int(profile["reserved_player_queue_slots"]))
	var background_capacity := maxi(0, int(profile["max_queue"]) - reserved)
	var at_capacity := _queue.size() >= (int(profile["max_queue"]) if priority == 0 else background_capacity)
	var dropped := {}
	if at_capacity:
		if priority == 0:
			dropped = _drop_lowest_background(t)
			if dropped.is_empty():
				return _reject(t, "The queue is full.", purpose, priority, player_id)
		else:
			return _reject(t, "Background queue is full.", purpose, priority, player_id)

	_seq += 1
	var ticket := _new_ticket(request, "queued")
	_queue.append({
		"request": request,
		"tickets": [ticket],
		"dedupe": dedupe,
		"enqueued_ms": t,
		"seq": _seq,
		"player_id": player_id,
	})
	_queue.sort_custom(_job_before)
	if not dropped.is_empty():
		_fail_job(dropped, "Dropped from the queue to make room for a player request.")
	pump()
	return ticket


## A player job that cannot start before it expires is refused at once
## (explicit busy feedback, ADR 0006), so it never blocks the queue head.
func _never_fits(request: Dictionary, t: int) -> String:
	var max_tokens: int = profile["max_total_tokens_rolling_hour"]
	if max_tokens > 0 and _estimated_tokens(request) > max_tokens:
		return "token-budget"
	var cap: int = profile["max_starts_rolling_hour"]
	var starts: Array[int] = []
	for r in _records:
		if int(r["started"]) > t - HOUR_MS:
			starts.append(int(r["started"]))
	if starts.size() >= cap:
		if cap <= 0:
			return "hourly-start-cap"
		starts.sort()
		var frees_at: int = starts[starts.size() - cap] + HOUR_MS + 1
		if frees_at > int(request["expires_at_ms"]):
			return "hourly-start-cap"
	return ""


func _new_ticket(request: Dictionary, why: String) -> AiTicket:
	var ticket := AiTicket.new()
	ticket.id = request["id"]
	ticket.purpose = request["purpose"]
	ticket.priority = request["priority"]
	ticket.player_id = request["player_id"]
	ticket.subject_key = request["subject_key"]
	ticket.reason = why
	return ticket


func _reject(t: int, why: String, purpose: String, priority: int, player_id: int) -> AiTicket:
	_rejected.append(t)
	var ticket := AiTicket.rejected(why, purpose, priority, player_id)
	return ticket


static func _job_before(a: Dictionary, b: Dictionary) -> bool:
	var pa: int = a["request"]["priority"]
	var pb: int = b["request"]["priority"]
	if pa != pb:
		return pa < pb
	if int(a["enqueued_ms"]) != int(b["enqueued_ms"]):
		return int(a["enqueued_ms"]) < int(b["enqueued_ms"])
	return int(a["seq"]) < int(b["seq"])


## Removes the lowest-priority, newest background job; the caller fails its
## tickets once the queue is consistent again. {} when there is none.
func _drop_lowest_background(t: int) -> Dictionary:
	for i in range(_queue.size() - 1, -1, -1):
		if int(_queue[i]["request"]["priority"]) > 0:
			var dropped: Dictionary = _queue[i]
			_queue.remove_at(i)
			_rejected.append(t)
			return dropped
	return {}


func _fail_job(job: Dictionary, why: String) -> void:
	for ticket in job["tickets"]:
		(ticket as AiTicket).finish(false, "", why)


# --- accounting ---------------------------------------------------------------

func _prune(t: int) -> void:
	if not _queue.is_empty():
		var kept: Array[Dictionary] = []
		var gone: Array[Dictionary] = []
		for job in _queue:
			if int(job["request"]["expires_at_ms"]) <= t:
				gone.append(job)
			else:
				kept.append(job)
		_queue = kept
		for job in gone:
			_expired.append(t)
			_fail_job(job, "Request expired before it could start.")
	var recs: Array[Dictionary] = []
	for r in _records:
		var end: int = r["ended"] if int(r["ended"]) >= 0 else t
		if int(r["ended"]) < 0 or end > t - HOUR_MS * 2:
			recs.append(r)
	_records = recs
	_rejected = _recent(_rejected, t)
	_expired = _recent(_expired, t)


static func _recent(stamps: Array[int], t: int) -> Array[int]:
	var out: Array[int] = []
	for s in stamps:
		if s > t - HOUR_MS:
			out.append(s)
	return out


func _busy_ms_last_hour(t: int) -> int:
	var window_start := t - HOUR_MS
	var busy := 0
	for r in _records:
		var start := maxi(int(r["started"]), window_start)
		var end := mini(int(r["ended"]) if int(r["ended"]) >= 0 else t, t)
		if end > start:
			busy += end - start
	return busy


func _tokens_last_hour(t: int) -> int:
	var sum := 0
	for r in _records:
		if int(r["started"]) > t - HOUR_MS:
			sum += int(r["tokens"])
	return sum


func _starts_last_hour(t: int) -> int:
	var n := 0
	for r in _records:
		if int(r["started"]) > t - HOUR_MS:
			n += 1
	return n


static func _estimated_tokens(request: Dictionary) -> int:
	return AiProvider.estimate_tokens(str(request["system"]) + str(request["prompt"])) + int(request["max_output_tokens"])


# --- eligibility and fair share ----------------------------------------------

## Index of the job that would start next: the queue head, or for a P0 head
## the oldest job of the least recently served player (fair share, §4.2).
## Never-served players count as oldest; ties go to the earliest queued job.
func _next_index() -> int:
	if _queue.is_empty():
		return -1
	if int(_queue[0]["request"]["priority"]) != 0:
		return 0
	var best := 0
	var best_served := int(_last_served.get(int(_queue[0]["player_id"]), -1))
	for i in range(1, _queue.size()):
		var job: Dictionary = _queue[i]
		if int(job["request"]["priority"]) != 0:
			break # sorted: all P0 jobs come first
		var served := int(_last_served.get(int(job["player_id"]), -1))
		if served < best_served:
			best = i
			best_served = served
	return best


## Why nothing can start now, or "" when the next job may start.
func blocked_reason(t: int = -1) -> String:
	if t < 0:
		t = now.call()
	if _paused:
		return "paused"
	if _hold_reason != "":
		return _hold_reason
	if provider.kind == "disabled":
		return "disabled"
	if not _in_flight.is_empty():
		return "in-flight"
	if _queue.is_empty():
		return "queue-empty"
	if t < _circuit_open_until_ms:
		return "circuit-open"
	var head: Dictionary = _queue[_next_index()]
	var is_player := int(head["request"]["priority"]) == 0
	var cap_share := 1.0 if is_player else 1.0 - clampf(float(profile["player_reserve_fraction"]), 0.0, 0.9)
	if not is_player:
		if t < _rest_until_ms:
			return "duty-rest"
		if _last_start_ms >= 0 and t - _last_start_ms < int(float(profile["min_start_interval_seconds"]) * 1000.0):
			return "min-interval"
	if _starts_last_hour(t) >= floori(int(profile["max_starts_rolling_hour"]) * cap_share + 0.000001):
		return "hourly-start-cap"
	var max_tokens: int = profile["max_total_tokens_rolling_hour"]
	if max_tokens > 0 and _tokens_last_hour(t) + _estimated_tokens(head["request"]) > max_tokens * cap_share:
		return "token-budget"
	var duty: float = profile["target_duty_fraction"]
	if duty <= 0.0:
		return "duty-disabled"
	if not is_player and duty < 1.0 and _busy_ms_last_hour(t) + ASSUMED_DURATION_MS > duty * HOUR_MS:
		return "duty-window"
	return ""


# --- pump and execution -------------------------------------------------------

## Starts every job that may start now; enforces the in-flight timeout. Call
## every frame. Re-entrant calls (from synchronous provider callbacks) are
## absorbed by the running loop.
func pump() -> void:
	if _pumping:
		return
	_pumping = true
	provider.poll()
	while true:
		var t: int = now.call()
		_check_timeout(t)
		_prune(t)
		if blocked_reason(t) != "":
			break
		var index := _next_index()
		var job: Dictionary = _queue[index]
		_queue.remove_at(index)
		_start(job, t)
		if not _in_flight.is_empty():
			break # asynchronous provider: wait for its callback
	_pumping = false


func _start(job: Dictionary, t: int) -> void:
	_attempt += 1
	var request: Dictionary = job["request"]
	var record := {"started": t, "ended": -1, "tokens": _estimated_tokens(request), "purpose": request["purpose"], "outcome": "running"}
	_records.append(record)
	job["record"] = record
	job["attempt"] = _attempt
	job["started_ms"] = t
	job["deadline_ms"] = t + maxi(1000, int(request["timeout_ms"]))
	_in_flight = job
	_last_start_ms = t
	if int(request["priority"]) == 0:
		_serve_counter += 1
		_last_served[int(job["player_id"])] = _serve_counter
	provider.begin(request, _on_provider_done.bind(_attempt))


func _on_provider_done(result: Dictionary, attempt: int) -> void:
	if _in_flight.is_empty() or int(_in_flight["attempt"]) != attempt:
		return # late answer of an aborted or replaced attempt
	_finish_in_flight(result, false)
	if not _pumping:
		pump()


func _check_timeout(t: int) -> void:
	if _in_flight.is_empty() or t < int(_in_flight["deadline_ms"]):
		return
	provider.abort()
	_finish_in_flight(AiProvider.failure("timeout", t - int(_in_flight["started_ms"])), true)


func _finish_in_flight(result: Dictionary, timed_out: bool) -> void:
	var job := _in_flight
	_in_flight = {}
	var ended: int = now.call()
	var duration := maxi(0, ended - int(job["started_ms"]))
	var record: Dictionary = job["record"]
	var text := str(result.get("text", ""))
	var ok := bool(result.get("ok", false))
	var err := str(result.get("error", ""))
	if ok and text.strip_edges() == "":
		ok = false
		err = "Empty response from model."
	record["ended"] = ended
	record["tokens"] = maxi(int(result.get("input_tokens", 0)) + int(result.get("output_tokens", 0)), AiProvider.estimate_tokens(text))
	var latency := int(result.get("latency_ms", 0))
	_last_latency_ms = latency if latency > 0 else duration
	if not ok:
		var is_timeout := timed_out or err.to_lower().contains("timeout") or err.to_lower().contains("abort")
		record["outcome"] = "timeout" if is_timeout else "failed"
		_last_error = (err if err != "" else "Unknown provider error").left(200)
		_circuit_open_until_ms = maxi(_circuit_open_until_ms, ended + (CIRCUIT_TIMEOUT_MS if is_timeout else CIRCUIT_FAILURE_MS))
	else:
		record["outcome"] = "completed"
		_last_error = ""
		_circuit_open_until_ms = 0
	var duty: float = profile["target_duty_fraction"]
	if duty > 0.0 and duty < 1.0 and ok:
		var rest := int(duration * (1.0 / duty - 1.0))
		_rest_until_ms = maxi(_rest_until_ms, ended + rest)
	elif duty <= 0.0:
		_rest_until_ms = maxi(_rest_until_ms, ended + HOUR_MS)
	# Notify last: a handler may submit at once and must see the new rest
	# and circuit state.
	for ticket in job["tickets"]:
		if ok:
			(ticket as AiTicket).finish(true, text, "", _last_latency_ms)
		else:
			(ticket as AiTicket).finish(false, "", _last_error, _last_latency_ms)
	if not ok:
		_open_circuit(_circuit_open_until_ms, _last_error)


# --- status -------------------------------------------------------------------

func status() -> Dictionary:
	var t: int = now.call()
	_prune(t)
	var min_interval_end := (_last_start_ms + int(float(profile["min_start_interval_seconds"]) * 1000.0)) if _last_start_ms >= 0 else 0
	var next_eligible := maxi(maxi(_rest_until_ms, min_interval_end), _circuit_open_until_ms)
	var players := {}
	for job in _queue:
		if int(job["request"]["priority"]) == 0:
			var pid: int = job["player_id"]
			players[pid] = int(players.get(pid, 0)) + 1
	var blocked := blocked_reason(t)
	return {
		"enabled": provider.kind != "disabled",
		"provider": provider.kind,
		"model": provider.model,
		"endpoint": provider.endpoint,
		"healthy": provider.kind != "disabled" and t >= _circuit_open_until_ms,
		"paused": _paused,
		"queue_depth": _queue.size(),
		"in_flight_purpose": null if _in_flight.is_empty() else str(_in_flight["request"]["purpose"]),
		"starts_last_hour": _starts_last_hour(t),
		"max_starts_per_hour": profile["max_starts_rolling_hour"],
		"tokens_last_hour": _tokens_last_hour(t),
		"max_tokens_per_hour": profile["max_total_tokens_rolling_hour"],
		"duty_fraction": minf(1.0, float(_busy_ms_last_hour(t)) / HOUR_MS),
		"target_duty_fraction": profile["target_duty_fraction"],
		"next_eligible_in_ms": maxi(0, next_eligible - t),
		"last_latency_ms": null if _last_latency_ms < 0 else _last_latency_ms,
		"last_error": null if _last_error == "" else _last_error,
		"circuit_open_until": _circuit_open_until_ms if _circuit_open_until_ms > t else null,
		"rejected_last_hour": _rejected.size(),
		"expired_last_hour": _expired.size(),
		"profile": profile_name,
		"blocked_reason": null if blocked == "" or blocked == "queue-empty" else blocked,
		"queued_players": players,
	}
