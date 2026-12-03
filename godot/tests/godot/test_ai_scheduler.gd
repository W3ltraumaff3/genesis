extends TestCase
## AiScheduler: port of packages/ai/tests/scheduler.test.ts plus fair share,
## timeouts, cancel and per-player limits (docs/specs/ai.md §4).

const AREAS := ["ai"]


class FakeClock extends RefCounted:
	var ms: int = 1_000_000

	func now() -> int:
		return ms

	func advance(delta: int) -> void:
		ms += delta


## Answers synchronously and advances the fake clock by its duration.
class InstantProvider extends AiProvider:
	var clock: FakeClock
	var duration: int = 1000
	var fail: bool = false
	var calls: int = 0
	var concurrent: int = 0
	var max_concurrent: int = 0
	var subjects: Array[String] = []

	func _init(c: FakeClock, d := 1000, f := false) -> void:
		kind = "mock"
		model = "instant"
		endpoint = "mock://instant"
		clock = c
		duration = d
		fail = f

	func begin(request: Dictionary, done: Callable) -> void:
		calls += 1
		subjects.append(str(request["subject_key"]))
		concurrent += 1
		max_concurrent = maxi(max_concurrent, concurrent)
		clock.advance(duration)
		concurrent -= 1
		if fail:
			done.call(failure("backend exploded", duration))
		else:
			done.call(success("{\"goalId\":\"work\",\"durationDays\":2,\"rationale\":\"test\"}", 20, 10, duration))


## Holds every call until the test resolves it.
class ManualProvider extends AiProvider:
	var active: int = 0
	var max_active: int = 0
	var started: int = 0
	var aborts: int = 0
	var pending: Array[Callable] = []
	var subjects: Array[String] = []

	func _init() -> void:
		kind = "mock"
		model = "manual"
		endpoint = "mock://manual"

	func begin(request: Dictionary, done: Callable) -> void:
		started += 1
		active += 1
		max_active = maxi(max_active, active)
		subjects.append(str(request["subject_key"]))
		pending.append(done)

	func abort() -> void:
		aborts += 1

	func fail_next(error := "backend exploded") -> void:
		if pending.is_empty():
			return
		var done: Callable = pending.pop_front()
		active -= 1
		done.call(failure(error, 10))

	func resolve_next(text := "{\"goalId\":\"work\",\"durationDays\":1,\"rationale\":\"ok\"}") -> void:
		if pending.is_empty():
			return
		var done: Callable = pending.pop_front()
		active -= 1
		done.call(success(text, 10, 5, 10))


var clock: FakeClock


func before_each() -> void:
	clock = FakeClock.new()


func _profile(overrides: Dictionary = {}) -> Dictionary:
	var p := AiScheduler.profile_named("sameMachineEco")
	p["min_start_interval_seconds"] = 0
	p["max_starts_rolling_hour"] = 100
	p["target_duty_fraction"] = 0.9
	p["max_total_tokens_rolling_hour"] = 1_000_000
	p.merge(overrides, true)
	return p


func _make(provider: AiProvider, overrides: Dictionary = {}) -> AiScheduler:
	return AiScheduler.new(provider, _profile(overrides), "test", "world-test", clock.now)


func _job(overrides: Dictionary = {}) -> Dictionary:
	var j := {"purpose": "strategy", "priority": 2, "subject_key": "char_0001", "system": "system", "prompt": "prompt"}
	j.merge(overrides, true)
	return j


func _player(subject: String, player_id := 1, extra: Dictionary = {}) -> Dictionary:
	var j := _job({"priority": 0, "purpose": "dialogue", "subject_key": subject, "player_id": player_id})
	j.merge(extra, true)
	return j


# --- TS port -------------------------------------------------------------------

func test_never_runs_more_than_one_request_at_a_time() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	var a := s.submit(_job({"subject_key": "a"}))
	var b := s.submit(_job({"subject_key": "b"}))
	var c := s.submit(_job({"subject_key": "c"}))
	assert_eq(provider.max_active, 1)
	provider.resolve_next()
	assert_eq(provider.max_active, 1)
	provider.resolve_next()
	provider.resolve_next()
	assert_true(a.done and b.done and c.done, "all three finished")
	assert_true(a.ok and b.ok and c.ok, "all three ok")
	assert_eq(provider.max_active, 1)
	assert_eq(provider.started, 3)


func test_enforces_the_rolling_hour_start_cap() -> void:
	var provider := InstantProvider.new(clock, 1000)
	var s := _make(provider, {"max_starts_rolling_hour": 2, "target_duty_fraction": 0.95, "player_reserve_fraction": 0.0})
	for i in 5:
		s.submit(_job({"subject_key": "char_%d" % i}))
	clock.advance(100)
	s.pump()
	assert_eq(provider.calls, 2)
	assert_eq(s.status()["starts_last_hour"], 2)
	assert_eq(s.status()["queue_depth"], 3)
	clock.advance(30_000)
	s.pump()
	assert_eq(provider.calls, 2, "cap holds")
	assert_eq(s.blocked_reason(), "hourly-start-cap")


func test_applies_duty_rest_after_a_request() -> void:
	var provider := InstantProvider.new(clock, 15_000)
	var s := _make(provider, {"target_duty_fraction": 0.2, "max_starts_rolling_hour": 100})
	var t := s.submit(_job())
	assert_true(t.done and t.ok, "finished ok")
	var next: int = s.status()["next_eligible_in_ms"]
	assert_true(next >= 59_000 and next <= 61_000, "rest ~60 s, got %d" % next)


func test_respects_the_minimum_start_interval() -> void:
	var provider := InstantProvider.new(clock, 1000)
	var s := _make(provider, {"min_start_interval_seconds": 60, "target_duty_fraction": 0.95})
	s.submit(_job({"subject_key": "a"}))
	var second := s.submit(_job({"subject_key": "b"}))
	assert_eq(provider.calls, 1)
	clock.advance(100) # past the short duty rest
	s.pump()
	assert_eq(provider.calls, 1)
	assert_eq(s.blocked_reason(), "min-interval")
	clock.advance(59_900)
	s.pump()
	assert_true(second.done and second.ok, "second ran after the interval")
	assert_eq(provider.calls, 2)


func test_player_requests_skip_interval_and_duty_rest() -> void:
	var provider := InstantProvider.new(clock, 10_000)
	var s := _make(provider, {"min_start_interval_seconds": 60, "target_duty_fraction": 0.2})
	s.submit(_job({"subject_key": "bg"}))
	var background := s.submit(_job({"subject_key": "bg2"}))
	assert_eq(provider.calls, 1)
	var player := s.submit(_player("p"))
	assert_true(player.done and player.ok, "player answered at once")
	assert_eq(provider.calls, 2)
	s.pump()
	assert_eq(provider.calls, 2, "background still honours its pacing")
	assert_false(background.done)


func test_never_interrupts_an_in_flight_request_for_a_player() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	var background := s.submit(_job({"subject_key": "bg"}))
	var player := s.submit(_player("p"))
	assert_eq(provider.started, 1)
	assert_eq(s.status()["in_flight_purpose"], "strategy")
	assert_eq(provider.aborts, 0)
	provider.resolve_next()
	assert_true(background.done and background.ok, "background finished normally")
	assert_eq(provider.started, 2, "player starts as soon as the endpoint is free")
	provider.resolve_next()
	assert_true(player.done and player.ok)


func test_keeps_a_share_of_the_hourly_caps_for_the_player() -> void:
	var provider := InstantProvider.new(clock, 100)
	var s := _make(provider, {"max_starts_rolling_hour": 10, "player_reserve_fraction": 0.2, "max_queue": 20, "target_duty_fraction": 1.0})
	for i in 10:
		s.submit(_job({"subject_key": "bg_%d" % i}))
	assert_eq(provider.calls, 8)
	var player := s.submit(_player("p"))
	assert_true(player.done and player.ok)
	assert_eq(provider.calls, 9)


func test_bounds_the_queue_and_reserves_player_slots() -> void:
	var s := _make(ManualProvider.new(), {"max_queue": 3, "reserved_player_queue_slots": 1, "max_concurrent": 1})
	s.pause()
	var results: Array[AiTicket] = []
	for i in 8:
		results.append(s.submit(_job({"subject_key": "bg_%d" % i})))
	var accepted := results.filter(func(t: AiTicket) -> bool: return t.accepted)
	assert_eq(accepted.size(), 2)
	assert_eq(results[7].error, "Background queue is full.")
	var player := s.submit(_player("player"))
	assert_true(player.accepted)
	assert_eq(s.status()["queue_depth"], 3)
	var second := s.submit(_player("player2"))
	assert_true(second.accepted, "second player request drops a background job")
	assert_eq(s.status()["queue_depth"], 3)
	assert_true(results[1].done and not results[1].ok, "newest background job dropped")
	assert_true(results[1].error.contains("make room"))
	assert_false(results[0].done, "older background job kept")


func test_coalesces_duplicate_queued_requests() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.pause()
	var first := s.submit(_job({"subject_key": "same", "prompt": "old"}))
	var second := s.submit(_job({"subject_key": "same", "prompt": "new"}))
	assert_true(first.accepted and second.accepted)
	assert_eq(second.reason, "coalesced")
	assert_eq(second.id, first.id)
	assert_eq(s.status()["queue_depth"], 1)
	s.resume()
	assert_eq(provider.started, 1)
	provider.resolve_next("{\"x\":1}")
	assert_true(first.ok and second.ok, "both waiters answered")
	assert_eq(first.text, second.text)


func test_rejects_a_duplicate_of_the_request_in_flight() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.submit(_job({"subject_key": "x"}))
	var dup := s.submit(_job({"subject_key": "x"}))
	assert_false(dup.accepted)
	assert_true(dup.done and not dup.ok)
	assert_true(dup.error.contains("already in flight"))
	assert_eq(s.status()["rejected_last_hour"], 1)


func test_expires_background_requests_in_real_time() -> void:
	var s := _make(ManualProvider.new(), {"background_expiry_seconds": 90})
	s.pause()
	var pending := s.submit(_job())
	clock.advance(91_000)
	s.pump()
	assert_true(pending.done and not pending.ok)
	assert_true(pending.error.to_lower().contains("expired"))
	assert_eq(s.status()["expired_last_hour"], 1)


func test_does_not_start_while_paused() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.pause()
	s.submit(_job())
	s.submit(_player("p"))
	s.pump()
	assert_eq(provider.active, 0)
	assert_eq(s.status()["queue_depth"], 2)
	assert_eq(s.status()["blocked_reason"], "paused")
	s.resume()
	assert_eq(provider.started, 1, "resume starts at once")
	assert_eq(provider.subjects[0], "p", "player first")


func test_opens_a_circuit_after_a_provider_failure() -> void:
	var provider := InstantProvider.new(clock, 1000, true)
	var s := _make(provider)
	var t := s.submit(_job())
	assert_true(t.done and not t.ok)
	assert_true(t.error.contains("exploded"))
	var st := s.status()
	assert_true(st["circuit_open_until"] != null, "circuit open")
	assert_true(str(st["last_error"]).contains("exploded"))
	assert_false(st["healthy"])
	var player := s.submit(_player("p"))
	assert_false(player.accepted, "player fails fast while the circuit is open")
	assert_eq(player.error, "circuit-open")
	clock.advance(60_001)
	assert_true(s.status()["circuit_open_until"] == null, "circuit closes after 60 s")
	assert_true(s.status()["healthy"])


func test_rejects_requests_when_the_provider_is_disabled() -> void:
	var s := _make(AiDisabledProvider.new())
	var t := s.submit(_job())
	assert_false(t.accepted)
	assert_true(t.done and not t.ok)
	assert_false(s.status()["enabled"])


func test_enforces_the_rolling_token_budget() -> void:
	var provider := InstantProvider.new(clock, 1000)
	var s := _make(provider, {"max_total_tokens_rolling_hour": 30})
	s.submit(_job({"prompt": "x".repeat(400), "max_output_tokens": 256}))
	assert_eq(s.status()["queue_depth"], 1)
	assert_eq(provider.calls, 0)
	assert_eq(s.blocked_reason(), "token-budget")


# --- additions -------------------------------------------------------------------

func test_fair_share_round_robin_between_players() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider, {"max_queued_per_player": 5})
	s.pause()
	for subject in ["a1", "b1", "c1"]:
		s.submit(_player(subject, 1))
	for subject in ["a2", "b2"]:
		s.submit(_player(subject, 2))
	s.submit(_player("a3", 3))
	s.resume()
	for i in 6:
		provider.resolve_next()
	assert_eq(provider.subjects, ["a1", "a2", "a3", "b1", "b2", "c1"] as Array[String])


func test_fair_share_new_player_jumps_ahead_of_a_chatty_one() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.submit(_player("a", 1))
	s.submit(_player("b", 1))
	s.submit(_player("c", 1))
	s.submit(_player("d", 2))
	assert_eq(provider.started, 1)
	provider.resolve_next()
	assert_eq(provider.subjects[1], "d", "player 2 served before player 1's backlog")
	provider.resolve_next()
	provider.resolve_next()
	assert_eq(provider.subjects, ["a", "d", "b", "c"] as Array[String])


func test_player_requests_still_go_before_background() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.pause()
	s.submit(_job({"subject_key": "bg", "priority": 1}))
	s.submit(_job({"subject_key": "chronicle", "priority": 4}))
	s.submit(_player("p", 7))
	s.resume()
	provider.resolve_next()
	provider.resolve_next()
	assert_eq(provider.subjects, ["p", "bg", "chronicle"] as Array[String])


func test_limits_queued_requests_per_player() -> void:
	var s := _make(ManualProvider.new(), {"max_queued_per_player": 3})
	s.pause()
	for i in 3:
		assert_true(s.submit(_player("q%d" % i, 1)).accepted)
	var fourth := s.submit(_player("q3", 1))
	assert_false(fourth.accepted)
	assert_true(fourth.error.contains("too many"))
	assert_true(s.submit(_player("other", 2)).accepted, "other players unaffected")
	assert_eq(s.status()["queued_players"], {1: 3, 2: 1})


func test_times_out_a_hanging_call_and_ignores_the_late_answer() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	var t := s.submit(_player("p", 1, {"timeout_ms": 5000}))
	assert_eq(provider.started, 1)
	clock.advance(4999)
	s.pump()
	assert_false(t.done)
	clock.advance(2)
	s.pump()
	assert_true(t.done and not t.ok)
	assert_eq(t.error, "timeout")
	assert_eq(provider.aborts, 1)
	var until: int = s.status()["circuit_open_until"]
	assert_eq(until - clock.ms, 120_000, "conservative quarantine after a timeout")
	provider.resolve_next("late")
	assert_eq(t.text, "", "late answer ignored")
	assert_true(s.status()["in_flight_purpose"] == null)


func test_background_in_flight_gets_the_full_request_timeout() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider, {"background_expiry_seconds": 10, "request_timeout_seconds": 60})
	s.pause()
	var t := s.submit(_job())
	clock.advance(9_000)
	s.resume()
	assert_eq(provider.started, 1)
	clock.advance(30_000)
	s.pump()
	assert_false(t.done, "no timeout just because it waited in the queue")
	provider.resolve_next()
	assert_true(t.ok)


func test_cancel_queued_per_player_and_all() -> void:
	var s := _make(ManualProvider.new())
	s.pause()
	var a := s.submit(_player("a", 1))
	var b := s.submit(_player("b", 2))
	var c := s.submit(_job({"subject_key": "bg"}))
	assert_eq(s.cancel_queued(1), 1)
	assert_true(a.done and a.error == "Canceled by the player.")
	assert_false(b.done)
	assert_eq(s.cancel_queued(), 2)
	assert_true(b.done and c.done)
	assert_eq(s.queue_depth(), 0)


func test_player_calls_count_toward_duty_rest() -> void:
	var provider := InstantProvider.new(clock, 10_000)
	var s := _make(provider, {"target_duty_fraction": 0.2})
	s.submit(_player("p"))
	s.submit(_job({"subject_key": "bg"}))
	assert_eq(provider.calls, 1)
	assert_eq(s.blocked_reason(), "duty-rest")
	assert_eq(s.status()["next_eligible_in_ms"], 40_000)


func test_hourly_start_cap_also_binds_players_and_rolls_off() -> void:
	var provider := InstantProvider.new(clock, 100)
	var s := _make(provider, {"max_starts_rolling_hour": 2, "player_reserve_fraction": 0.0})
	s.submit(_player("a"))
	s.submit(_player("b"))
	var third := s.submit(_player("c", 1, {"timeout_ms": 7_200_000}))
	assert_eq(provider.calls, 2)
	assert_false(third.done)
	assert_eq(s.blocked_reason(), "hourly-start-cap")
	clock.advance(3_600_000)
	s.pump()
	assert_true(third.done and third.ok, "runs once the hour rolls")


func test_async_mock_completes_from_poll() -> void:
	var mock := AiMockProvider.new({"latency_ms": 2000, "now": clock.now, "response": "{\"reply\":\"hi\"}"})
	var s := _make(mock)
	var t := s.submit(_player("p"))
	assert_false(t.done)
	assert_eq(s.status()["in_flight_purpose"], "dialogue")
	clock.advance(1999)
	s.pump()
	assert_false(t.done)
	clock.advance(1)
	s.pump()
	assert_true(t.done and t.ok)
	assert_eq(t.text, "{\"reply\":\"hi\"}")
	assert_eq(t.latency_ms, 2000)
	assert_eq(s.status()["last_latency_ms"], 2000)


func test_empty_answer_counts_as_failure() -> void:
	var mock := AiMockProvider.new({"responder": func(_r: Dictionary) -> String: return "   "})
	var s := _make(mock)
	var t := s.submit(_player("p"))
	assert_true(t.done and not t.ok)
	assert_eq(t.error, "Empty response from model.")


func test_token_accounting_uses_actual_usage() -> void:
	var provider := InstantProvider.new(clock, 100)
	var s := _make(provider)
	s.submit(_player("p"))
	assert_eq(s.status()["tokens_last_hour"], 30, "20 input + 10 output")


func test_request_caps_output_and_context_to_the_profile() -> void:
	var mock := AiMockProvider.new()
	var s := _make(mock, {"max_generated_tokens": 100, "context_tokens": 2048})
	s.submit(_player("p", 1, {"max_output_tokens": 5000, "context_tokens": 100000}))
	assert_eq(mock.last_request["max_output_tokens"], 100)
	assert_eq(mock.last_request["context_tokens"], 2048)
	assert_eq(mock.last_request["world_id"], "world-test")


func test_status_has_every_ts_field() -> void:
	var s := _make(ManualProvider.new())
	var st := s.status()
	for key in ["enabled", "provider", "model", "endpoint", "healthy", "paused", "queue_depth", "in_flight_purpose",
			"starts_last_hour", "max_starts_per_hour", "tokens_last_hour", "max_tokens_per_hour", "duty_fraction",
			"target_duty_fraction", "next_eligible_in_ms", "last_latency_ms", "last_error", "circuit_open_until",
			"rejected_last_hour", "expired_last_hour", "profile", "blocked_reason", "queued_players"]:
		assert_true(st.has(key), "status has %s" % key)


func test_profiles_file_has_all_five_and_player_first_default() -> void:
	var data := AiScheduler.load_profiles()
	assert_eq(data.get("default"), "sameMachinePlayerFirst")
	var names: Array = (data.get("profiles", {}) as Dictionary).keys()
	for n in ["sameMachineEco", "sameMachineBalanced", "sameMachinePlayerFirst", "remoteBalanced", "dedicatedIntensive"]:
		assert_has(names, n)
	var pf := AiScheduler.profile_named("sameMachinePlayerFirst")
	assert_eq(pf["max_queue"], 40)
	assert_eq(pf["reserved_player_queue_slots"], 5)
	assert_eq(pf["max_starts_rolling_hour"], 240)
	assert_eq(pf["max_total_tokens_rolling_hour"], 600_000)
	assert_near(pf["target_duty_fraction"], 0.35)
	assert_eq(pf["min_start_interval_seconds"], 5)
	assert_eq(pf["context_tokens"], 8192)
	assert_eq(pf["keep_alive"], "30m")
	assert_eq(AiScheduler.profile_named("nope")["max_queue"], 40, "unknown name -> default profile")


func test_normalize_profile_clamps_and_locks_cloud_fallback() -> void:
	var p := AiScheduler.normalize_profile({"max_queue": 5000, "player_reserve_fraction": 3.0, "cloud_fallback": true, "context_tokens": 10})
	assert_eq(p["max_queue"], 100)
	assert_near(p["player_reserve_fraction"], 0.9)
	assert_eq(p["context_tokens"], 512)
	assert_eq(p["cloud_fallback"], false)
	assert_eq(typeof(p["max_queue"]), TYPE_INT)


func test_completion_handler_sees_the_new_rest_before_it_submits() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider, {"target_duty_fraction": 0.2})
	var first := s.submit(_job({"subject_key": "a"}))
	var box := {}
	first.completed.connect(func(_ok: bool, _t: String, _e: String) -> void:
		box["next"] = s.submit(_job({"subject_key": "b"})))
	clock.advance(10_000)
	provider.resolve_next()
	assert_true(box.has("next"), "handler ran")
	assert_eq(provider.started, 1, "follow-up background job waits for the duty rest")
	assert_eq(s.blocked_reason(), "duty-rest")


func test_dropped_ticket_is_notified_after_the_queue_is_consistent() -> void:
	var s := _make(ManualProvider.new(), {"max_queue": 2, "reserved_player_queue_slots": 0})
	s.pause()
	s.submit(_job({"subject_key": "bg0"}))
	var victim := s.submit(_job({"subject_key": "bg1"}))
	var seen := {}
	victim.completed.connect(func(_ok: bool, _t: String, _e: String) -> void:
		seen["depth"] = s.queue_depth())
	var player := s.submit(_player("p"))
	assert_true(player.accepted)
	assert_eq(seen.get("depth"), 2, "player job already queued when the victim hears about it")


# --- review regressions --------------------------------------------------------

func test_queued_player_jobs_fail_at_once_when_the_circuit_opens() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.submit(_job({"subject_key": "bg"}))
	var waiting := s.submit(_player("p"))
	var bg_waiting := s.submit(_job({"subject_key": "bg2"}))
	provider.fail_next()
	assert_true(waiting.done and not waiting.ok, "player gets its fallback now, not after the quarantine")
	assert_eq(waiting.error, "circuit-open")
	assert_false(bg_waiting.done, "background keeps waiting")


func test_cancel_for_a_player_leaves_background_alone() -> void:
	var s := _make(ManualProvider.new())
	s.pause()
	var mine := s.submit(_player("p", 0))
	var bg := s.submit(_job({"subject_key": "bg"}))
	assert_eq(s.cancel_queued(0), 1)
	assert_true(mine.done)
	assert_false(bg.done)


func test_coalescing_never_demotes_a_player_job() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.pause()
	s.submit(_job({"subject_key": "other", "priority": 1}))
	var bg := s.submit(_job({"purpose": "dialogue", "subject_key": "x", "priority": 2}))
	var player := s.submit(_job({"purpose": "dialogue", "subject_key": "x", "priority": 0, "player_id": 4}))
	assert_eq(player.reason, "coalesced")
	s.resume()
	assert_eq(provider.subjects[0], "x", "upgraded job moved ahead of background work")
	var again := s.submit(_job({"purpose": "dialogue", "subject_key": "y", "priority": 0, "player_id": 4}))
	var late_bg := s.submit(_job({"purpose": "dialogue", "subject_key": "y", "priority": 3}))
	assert_eq(late_bg.reason, "coalesced")
	assert_eq(s.status()["queued_players"], {4: 1}, "still a player job")
	provider.resolve_next()
	assert_true(bg.ok and player.ok)
	assert_false(again.done and not again.ok)


func test_set_provider_mid_flight_does_not_open_the_circuit() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	var t := s.submit(_player("p"))
	var box := {}
	t.completed.connect(func(_ok: bool, _x: String, _e: String) -> void:
		box["retry"] = s.submit(_player("p2")))
	var fresh := ManualProvider.new()
	s.set_provider(fresh)
	assert_true(t.done and t.error == "Provider changed.")
	assert_true((box["retry"] as AiTicket).accepted, "handler's retry is not refused as circuit-open")
	assert_eq(fresh.started, 1, "retry runs on the new provider")
	assert_eq(provider.aborts, 1)


func test_probe_hold_is_released_by_any_successful_probe() -> void:
	var s := _make(ManualProvider.new())
	s.mark_unavailable("Model server HTTP 503.", clock.ms + 100_000)
	assert_false(s.status()["healthy"])
	s.mark_available()
	assert_true(s.status()["healthy"])


func test_player_job_that_can_never_fit_is_refused_at_once() -> void:
	var s := _make(InstantProvider.new(clock, 100), {"max_total_tokens_rolling_hour": 100})
	var huge := s.submit(_player("p", 1, {"prompt": "x".repeat(2000)}))
	assert_false(huge.accepted)
	assert_eq(huge.error, "token-budget")
	var s2 := _make(InstantProvider.new(clock, 100), {"max_starts_rolling_hour": 1})
	s2.submit(_player("a"))
	var blocked := s2.submit(_player("b", 1, {"timeout_ms": 60_000}))
	assert_false(blocked.accepted, "cap frees only in an hour, the player would wait 60 s for nothing")
	assert_eq(blocked.error, "hourly-start-cap")


func test_hold_blocks_starts_but_not_admission() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	s.hold("probing")
	var t := s.submit(_player("p"))
	assert_true(t.accepted)
	assert_eq(provider.started, 0)
	assert_eq(s.status()["blocked_reason"], "probing")
	s.hold("")
	assert_eq(provider.started, 1)


func test_shutdown_fails_every_open_ticket() -> void:
	var provider := ManualProvider.new()
	var s := _make(provider)
	var running := s.submit(_player("p"))
	var waiting := s.submit(_job({"subject_key": "bg"}))
	s.shutdown()
	assert_true(running.done and running.error == "Shutting down.")
	assert_true(waiting.done and waiting.error == "Shutting down.")
	assert_eq(provider.aborts, 1)
	assert_eq(s.queue_depth(), 0)
	provider.resolve_next()
	assert_false(running.ok, "late answer ignored")
