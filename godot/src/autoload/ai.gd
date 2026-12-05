extends Node
## Ai: host-only local AI (Ollama over HTTP) behind one bounded, player-first
## scheduler. Owner: stream AI. Spec: docs/specs/ai.md.
##
##   Ai.configure({"provider": "ollama", "endpoint": "http://127.0.0.1:11434",
##                 "model": "qwen3.5:9b-q4_K_M", "profile": "sameMachinePlayerFirst"})
##   var t: AiTicket = Ai.dialogue(world, person_id, "How is the harvest?", player_id)
##   var r: Dictionary = await t.wait()   # {ok, text, error, source, latency_ms}

signal configured

const DEFAULTS := {
	"provider": "ollama",          ## ollama | openai | mock | disabled
	"endpoint": "http://127.0.0.1:11434",
	"model": "qwen3.5:9b-q4_K_M",
	"profile": "sameMachinePlayerFirst",
	"api_key": "",
	"world_id": "world",
	"allow_background_headless": false,
	"mock": {},                    ## AiMockProvider options when provider == "mock"
}
const CLIENT_MESSAGE := "AI runs on the host."

var settings: Dictionary = DEFAULTS.duplicate(true)
var scheduler: AiScheduler = null
var game_speed: float = 1.0
## Monotonic clock for the scheduler; tests inject a fake before configure().
var clock: Callable = Callable(Time, "get_ticks_msec")
## -1 = ask the MultiplayerAPI, 0 = force client, 1 = force host (tests, tools).
var host_override: int = -1
## Endpoint reachability from the last probe: -1 unknown, 0 no, 1 yes.
var reachable: int = -1

const PROBE_RETRY_MS := 15_000
const PROBE_RETRY_MAX_MS := 120_000

## Tests: the Net node used for client -> host requests (else /root/Net).
var net_override: Node = null
## Client: requests waiting for the host, request id -> {ticket, fallback, deadline}.
var _remote: Dictionary = {}
var _net_hooked: Node = null
## A client gives up on the host after this long and shows the fallback.
const REMOTE_TIMEOUT_MS := 100_000
const REMOTE_KINDS: Array[String] = ["dialogue", "group_backstory", "petition_text"]

## Background purposes (priority > 0) that may start model requests (ai.md
## §12.1): `ai_profiles.json` "background_purposes", default prayers and the
## Book of the Valley. Everything else falls back to its template. Tests and
## tools may replace the list.
var background_purposes: Array[String] = []
const PURPOSE_OFF := "Background AI is for prayers only."

## Living villagers (ai.md §12): prayers, life goals and bubbles. The host
## polls it every DIRECTOR_MS while a Game world runs; clients only use its
## caches (prayer texts the host sent).
var director: AiLifeDirector = null
const DIRECTOR_MS := 500
var _director_next_ms: int = 0
## Tests: the Game node the director drives (else /root/Game).
var game_override: Node = null

## Book of the Valley chapters written in the background (ai.md §13). Host
## only; polled every BOOK_POLL_MS while Game runs a world here.
var book_scribe := AiBookScribe.new()
const BOOK_POLL_MS := 2_000
var _book_next_ms: int = 0

var _probing: bool = false
var _probe_gen: int = 0
var _next_probe_ms: int = 0
var _probe_failures: int = 0


class _Waiter extends RefCounted:
	signal finished
	var done: bool = false
	var value: Variant = null

	func resolve(v: Variant) -> void:
		if done:
			return
		value = v
		done = true
		finished.emit()


func _init() -> void:
	director = AiLifeDirector.new(self)
	background_purposes = AiScheduler.background_purposes()


## True when background work of `purpose` may reach the model (player chat,
## priority 0, is never gated by purpose).
func background_allowed(purpose: String) -> bool:
	return background_purposes.has(purpose)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if scheduler != null:
		return
	var s := get_node_or_null("/root/Settings")
	if s != null and "ai" in s and s.get("ai") is Dictionary:
		configure(s.get("ai"))
	else:
		configure({})


## Leaving the tree (game exit, tests) ends every open ticket.
func _exit_tree() -> void:
	if scheduler != null:
		scheduler.shutdown()
	for rid in _remote.keys():
		var entry: Dictionary = _remote[rid]
		(entry["ticket"] as AiTicket).finish(true, str(entry["fallback"]), "Shutting down.")
	_remote.clear()


func _process(_delta: float) -> void:
	if scheduler != null:
		_maybe_probe()
		scheduler.pump()
	if not _remote.is_empty():
		_check_remote()
	_drive_life()
	_book_poll()


## True while the scheduler has room for more background work (the
## director waits otherwise instead of filling the queue).
func background_room() -> bool:
	return scheduler != null and scheduler.queue_depth() < 2


## Polls the living-villager director on the host (never on clients).
func _drive_life() -> void:
	var now: int = clock.call()
	if now < _director_next_ms or scheduler == null or scheduler.provider.kind == "disabled":
		return
	_director_next_ms = now + DIRECTOR_MS
	var game := game_override if game_override != null else (get_node_or_null("/root/Game") if is_inside_tree() else null)
	if game == null or not is_host():
		return
	var w: Variant = game.get("world")
	if not (w is World):
		return
	if game.has_method("is_authority") and not bool(game.call("is_authority")):
		return
	director.update(w, now, func(cmd: Dictionary) -> void: game.call("submit_command", 0, cmd))



## Host: lets the scribe pick the next chapter of the Book of the Valley.
func _book_poll() -> void:
	var t: int = clock.call()
	if t < _book_next_ms:
		return
	_book_next_ms = t + BOOK_POLL_MS
	if not is_host() or scheduler == null or scheduler.provider.kind == "disabled" or not is_inside_tree():
		return
	var game := get_node_or_null("/root/Game")
	if game == null or not game.has_method("is_authority") or not bool(game.call("is_authority")):
		return
	var w: World = game.get("world")
	if w == null:
		return
	if book_scribe.ai == null:
		book_scribe.ai = self
		book_scribe.clock = clock
	if not book_scribe.submit.is_valid():
		book_scribe.submit = func(cmd: Dictionary) -> Dictionary: return game.call("submit_command", 0, cmd)
	book_scribe.poll(w)


# --- reachability -------------------------------------------------------------
# A dead endpoint must not stall players: Godot reports a refused TCP
# connection only after its 30 s connect timeout. A cheap discovery call
# (never inference) with a 3 s timeout checks the endpoint first; while it
# is unreachable the scheduler holds its circuit open, so chats fall back at
# once. Probes repeat with backoff (15 s doubling to 2 min) until it answers.

func _maybe_probe() -> void:
	if _probing or not is_host() or scheduler.provider.kind == "disabled":
		return
	var t: int = clock.call()
	if reachable == 1:
		if scheduler.last_error() != AiProvider.UNREACHABLE:
			return
		reachable = 0 # a real request just failed to connect
		_next_probe_ms = t
	if t < _next_probe_ms:
		return
	_start_probe(Callable())


func _start_probe(extra: Callable) -> void:
	_probing = true
	var gen := _probe_gen
	var on_result := func(r: Dictionary) -> void:
		if gen != _probe_gen:
			if extra.is_valid():
				extra.call(r) # superseded, but a waiting caller still gets its answer
			return
		_probing = false
		var t: int = clock.call()
		# Only "no server answers" holds the circuit. Any HTTP answer (even a
		# 404 from a server without a model list) means inference may work.
		if bool(r.get("ok", false)) or str(r.get("error", "")) != AiProvider.UNREACHABLE:
			reachable = 1
			_probe_failures = 0
			scheduler.mark_available()
		else:
			reachable = 0
			_probe_failures += 1
			var wait := mini(PROBE_RETRY_MAX_MS, PROBE_RETRY_MS * (1 << mini(_probe_failures - 1, 4)))
			_next_probe_ms = t + wait
			scheduler.mark_unavailable(str(r.get("error", AiProvider.UNREACHABLE)), _next_probe_ms + 5_000)
		scheduler.hold("") # after the circuit state is settled: releasing pumps
		if extra.is_valid():
			extra.call(r)
	scheduler.provider.probe(on_result)


func _reset_probe() -> void:
	_probe_gen += 1
	_probing = false
	reachable = -1
	_probe_failures = 0
	_next_probe_ms = 0
	# Until the first probe of an HTTP endpoint answers (<= 3 s), requests
	# queue but do not start: a dead endpoint would cost 30 s otherwise.
	if scheduler != null:
		scheduler.hold("probing" if scheduler.provider.discovery_url() != "" else "")


## Explicit connection test for Settings: `var r: Dictionary = await Ai.check_connection()`
## -> {ok, models, error, latency_ms}. Resets the probe backoff.
func check_connection() -> Dictionary:
	if not is_host():
		var none: Array[String] = []
		return {"ok": false, "models": none, "error": CLIENT_MESSAGE, "latency_ms": 0}
	if scheduler == null:
		configure({})
	_reset_probe()
	var w := _Waiter.new()
	_start_probe(w.resolve)
	if not w.done:
		await w.finished
	return w.value


func is_host() -> bool:
	if host_override >= 0:
		return host_override == 1
	var net := _net()
	if net != null and net.has_method("is_client"):
		return not bool(net.call("is_client"))
	if not is_inside_tree():
		return true
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()


func _net() -> Node:
	if net_override != null:
		return net_override
	return get_node_or_null("/root/Net") if is_inside_tree() else null


# --- network clients (ai.md §2) ---------------------------------------------------
# A client never talks to a model. Chat and settler stories go to the host
# through Net.request_ai; the host answers through its own scheduler (fair
# share by the requester's Session id). The client computes the same
# deterministic fallback from its replica, so a timeout, rate limit or lost
# connection still ends the ticket with usable text.

func _ask_host(kind: String, args: Dictionary, fallback: String) -> AiTicket:
	var net := _net()
	var rid := -1
	if net != null and net.has_method("request_ai"):
		if _net_hooked != net and net.has_signal("ai_result"):
			net.connect("ai_result", _on_ai_result)
			_net_hooked = net
		rid = int(net.call("request_ai", kind, args))
	if rid < 0:
		return _finished(fallback, CLIENT_MESSAGE)
	var t := AiTicket.new()
	t.purpose = kind
	t.reason = "remote"
	_remote[rid] = {"ticket": t, "fallback": fallback, "deadline": int(clock.call()) + REMOTE_TIMEOUT_MS}
	return t


func _on_ai_result(request_id: int, result: Dictionary) -> void:
	HitchLog.mark(HitchLog.AI_REQUEST)
	var entry: Dictionary = _remote.get(request_id, {})
	if entry.is_empty():
		return
	_remote.erase(request_id)
	var t: AiTicket = entry["ticket"]
	# The host is trusted for content, but its text still passes the same
	# sanitizing before any UI shows it.
	var text := AiPrompts.sanitize(str(result.get("text", "")), AiPrompts.CHRONICLE_MAX_CHARS)
	if bool(result.get("ok", false)) and text != "":
		t.source = "ai" if str(result.get("source", "")) == "ai" else "fallback"
		t.finish(true, text, str(result.get("error", "")))
	else:
		t.source = "fallback"
		t.finish(true, str(entry["fallback"]), str(result.get("error", "The host did not answer.")))


func _check_remote() -> void:
	var now: int = clock.call()
	var net := _net()
	var connected := net != null and net.has_method("is_client") and bool(net.call("is_client"))
	for rid in _remote.keys():
		var entry: Dictionary = _remote[rid]
		if not connected or now >= int(entry["deadline"]):
			_remote.erase(rid)
			var t: AiTicket = entry["ticket"]
			t.source = "fallback"
			t.finish(true, str(entry["fallback"]), "timeout" if connected else "Disconnected from the host.")


## Host: answers a client's request (called by Net._rpc_ai_request with the
## requester's Session id). Arguments are untrusted: re-validated against the
## host's own world. `reply.call({ok, text, source, error})` runs once.
func serve_remote(world: World, player_id: int, kind: String, args: Dictionary, reply: Callable) -> void:
	if not is_host() or world == null or not REMOTE_KINDS.has(kind):
		reply.call({"ok": false, "error": "AI_BAD_REQUEST"})
		return
	var t: AiTicket = null
	match kind:
		"dialogue":
			var pid := int(args.get("person", 0)) if typeof(args.get("person")) == TYPE_INT else 0
			var p := world.people.get(pid) as Person
			if p == null:
				reply.call({"ok": false, "error": "Unknown person."})
				return
			var history: Array = []
			var raw: Variant = args.get("history", [])
			if raw is Array:
				for h in (raw as Array).slice(maxi(0, (raw as Array).size() - 3)):
					if h is Dictionary:
						history.append({"god": str(h.get("god", "")).left(200), "reply": str(h.get("reply", "")).left(200)})
			t = dialogue(world, pid, str(args.get("question", "")).left(AiPrompts.QUESTION_MAX_CHARS), player_id, history)
		"petition_text":
			var pet_id := int(args.get("petition", 0)) if typeof(args.get("petition")) == TYPE_INT else 0
			var state := str(args.get("state", "open"))
			if SimFaith.find_petition(world, pet_id).is_empty() or not AiLifeDirector.STATES.has(state):
				reply.call({"ok": false, "error": "Unknown prayer."})
				return
			t = petition_text(world, pet_id, state)
		"group_backstory":
			var town_id := int(args.get("town", 0)) if typeof(args.get("town")) == TYPE_INT else 0
			var group_id := int(args.get("group", 0)) if typeof(args.get("group")) == TYPE_INT else 0
			var g := SimMigration.find_group(world, town_id, group_id)
			if g.is_empty():
				reply.call({"ok": false, "error": "Unknown settler group."})
				return
			t = group_backstory(world, town_id, g)
	var send := func(_ok: bool, _text: String, _err: String) -> void:
		reply.call({"ok": t.ok, "text": t.text, "source": t.source, "error": t.error})
	if t.done:
		send.call(t.ok, t.text, t.error)
	else:
		t.completed.connect(send, CONNECT_ONE_SHOT)


## Applies AI settings; missing keys keep their current value. Never starts
## inference by itself.
func configure(new_settings: Dictionary) -> void:
	var provider_changed := scheduler == null
	for k in new_settings:
		if not DEFAULTS.has(k):
			continue
		if k in ["provider", "endpoint", "model", "api_key", "mock"] and str(settings.get(k)) != str(new_settings[k]):
			provider_changed = true
		settings[k] = new_settings[k]
	var profile := AiScheduler.profile_named(str(settings["profile"]))
	if scheduler == null:
		scheduler = AiScheduler.new(null, profile, str(settings["profile"]), str(settings["world_id"]), clock)
	else:
		scheduler.set_profile(profile, str(settings["profile"]))
		scheduler.world_id = str(settings["world_id"])
	if provider_changed:
		scheduler.set_provider(make_provider(settings, profile))
		_reset_probe()
	elif scheduler.provider is AiOllamaProvider:
		(scheduler.provider as AiOllamaProvider).keep_alive = str(profile["keep_alive"])
	scheduler.provider.attach(self)
	configured.emit()


## Replaces the provider directly (tests and tools).
func use_provider(provider: AiProvider) -> void:
	if scheduler == null:
		configure({})
	provider.attach(self)
	scheduler.set_provider(provider)
	_reset_probe()


func make_provider(s: Dictionary, profile: Dictionary) -> AiProvider:
	var options := {"api_key": str(s.get("api_key", "")), "keep_alive": str(profile.get("keep_alive", "5m")), "num_ctx": int(profile.get("context_tokens", 4096))}
	match str(s.get("provider", "ollama")):
		"ollama":
			return AiOllamaProvider.new(str(s.get("endpoint", "")), str(s.get("model", "")), options)
		"openai", "llamacpp":
			return AiOpenAiCompatProvider.new(str(s.get("endpoint", "")), str(s.get("model", "")), options)
		"mock":
			var mock_options: Dictionary = (s.get("mock", {}) as Dictionary).duplicate() if s.get("mock") is Dictionary else {}
			if not mock_options.has("now"):
				mock_options["now"] = clock
			return AiMockProvider.new(mock_options)
	return AiDisabledProvider.new()


func profile() -> Dictionary:
	return scheduler.profile if scheduler != null else AiScheduler.normalize_profile({})


# --- requests ---------------------------------------------------------------

## Raw request through the scheduler. options: max_output_tokens,
## context_tokens, timeout_ms, temperature, json_format.
func request(purpose: String, priority: int, player_id: int, subject_key: String, system: String,
		prompt: String, schema: Dictionary = {}, options: Dictionary = {}) -> AiTicket:
	if not is_host():
		return AiTicket.rejected(CLIENT_MESSAGE, purpose, priority, player_id)
	if scheduler == null:
		configure({})
	if priority > 0:
		var why := background_block_reason()
		if why == "" and not background_allowed(purpose):
			why = PURPOSE_OFF
		if why != "":
			return AiTicket.rejected(why, purpose, priority, player_id)
	var opts := options.duplicate()
	opts["purpose"] = purpose
	opts["priority"] = priority
	opts["player_id"] = player_id
	opts["subject_key"] = subject_key
	opts["system"] = system
	opts["prompt"] = prompt
	opts["json_schema"] = schema
	if not opts.has("json_format"):
		opts["json_format"] = not schema.is_empty()
	return scheduler.submit(opts)


## Why background work (priority > 0) is refused right now, "" if allowed.
func background_block_reason() -> String:
	var p := profile()
	if game_speed > float(p["disable_background_above_speed"]):
		return "Background AI rests at this game speed."
	if bool(p["disable_background_in_headless"]) and DisplayServer.get_name() == "headless" \
			and not bool(settings.get("allow_background_headless", false)):
		return "Background AI is off in headless mode."
	return ""


func set_game_speed(speed: float) -> void:
	game_speed = speed


func pause() -> void:
	if scheduler != null:
		scheduler.pause()


func resume() -> void:
	if scheduler != null:
		scheduler.resume()


func cancel_queued(player_id := -1) -> int:
	return scheduler.cancel_queued(player_id) if scheduler != null else 0


func status() -> Dictionary:
	if not is_host():
		return {"role": "client", "enabled": false, "message": CLIENT_MESSAGE}
	if scheduler == null:
		configure({})
	var s := scheduler.status()
	s["role"] = "host"
	s["reachable"] = null if reachable < 0 else reachable == 1
	var why := background_block_reason()
	s["background_blocked"] = null if why == "" else why
	return s


## Model discovery: `var models: Array[String] = await Ai.list_models()`.
## Pass settings (provider, endpoint, api_key) to probe an endpoint before
## applying it.
func list_models(probe: Dictionary = {}) -> Array[String]:
	var none: Array[String] = []
	if not is_host():
		return none
	var provider: AiProvider = null
	if probe.is_empty():
		if scheduler == null:
			configure({})
		provider = scheduler.provider
	else:
		var merged := settings.duplicate()
		merged.merge(probe, true)
		provider = make_provider(merged, profile())
		provider.attach(self)
	var w := _Waiter.new()
	provider.list_models(w.resolve)
	if not w.done:
		await w.finished
	var models: Array[String] = []
	models.assign(w.value)
	return models


# --- feature helpers (always end with usable text) --------------------------

## Villager chat (P0). The ticket ends ok with the villager's reply;
## source "ai" or "fallback". history: [{"god": str, "reply": str}].
func dialogue(world: World, person_id: int, question: String, player_id: int, history: Array = []) -> AiTicket:
	var fallback := AiPrompts.dialogue_fallback(world, person_id, question)
	if not is_host():
		var hist: Array = []
		for h in history.slice(maxi(0, history.size() - 3)):
			if h is Dictionary:
				hist.append({"god": str(h.get("god", "")).left(200), "reply": str(h.get("reply", "")).left(200)})
		return _ask_host("dialogue", {"person": person_id, "question": question.left(AiPrompts.QUESTION_MAX_CHARS), "history": hist}, fallback)
	var spec := AiPrompts.dialogue(world, person_id, question, history)
	if spec.is_empty():
		return _finished(fallback, "Unknown person.")
	# Per player and question: two players (or two questions) never collapse
	# into one answer; the same question repeated is coalesced.
	spec["subject_key"] = "%s:p%d:%s" % [spec["subject_key"], player_id, question.strip_edges().to_lower().md5_text().left(8)]
	var first: String = spec["first_name"]
	return _run(spec, player_id, fallback, func(raw: String) -> String: return AiPrompts.parse_dialogue(raw, first))


## Settler group card (P1): one short paragraph about a group waiting in
## `World.pending_settlers` ({id, kind, family_name, backstory_seed, members:
## [{first_name, sex, age, traits, skills}]}). Fallback keyed by backstory_seed.
## On a client the host writes it from its own copy of the group.
func group_backstory(world: World, town_id: int, group: Dictionary) -> AiTicket:
	var fallback := AiPrompts.group_backstory_fallback(world, town_id, group)
	if not background_allowed("group_backstory"):
		return _finished(fallback, PURPOSE_OFF)
	if not is_host():
		return _ask_host("group_backstory", {"town": town_id, "group": int(group.get("id", 0))}, fallback)
	var spec := AiPrompts.group_backstory(world, town_id, group)
	if spec.is_empty():
		return _finished(fallback, "Empty settler group.")
	return _run(spec, 0, fallback, _field_parser(spec))


## Settler card backstory (P1).
func backstory(world: World, person_id: int) -> AiTicket:
	var fallback := AiPrompts.backstory_fallback(world, person_id)
	if not background_allowed("backstory"):
		return _finished(fallback, PURPOSE_OFF)
	var spec := AiPrompts.backstory(world, person_id)
	if spec.is_empty():
		return _finished(fallback, "Unknown person.")
	return _run(spec, 0, fallback, _field_parser(spec))


## Petition wording (P1). need: hunger, health, energy, comfort, social,
## fun, faith, home, work, rain.
func petition(world: World, person_id: int, need: String) -> AiTicket:
	var fallback := AiPrompts.petition_fallback(world, person_id, need)
	var spec := AiPrompts.petition(world, person_id, need)
	if spec.is_empty():
		return _finished(fallback, "Unknown person.")
	return _run(spec, 0, fallback, _field_parser(spec))


## A prayer's wording (state "open") or the villager's reaction ("answered",
## "fulfilled", "expired"), P1 background (ai.md §12.1). Fallback: the SIM's
## own line. AI answers are cached (petition_cached); a client asks the host.
func petition_text(world: World, petition_id: int, state: String) -> AiTicket:
	var pe := SimFaith.find_petition(world, petition_id) if world != null else {}
	var fallback := AiLifePrompts.petition_fallback(pe, state)
	var key := AiLifeDirector.petition_key(petition_id, state)
	if director.petition_texts.has(key):
		var cached := AiTicket.new()
		cached.source = "ai"
		cached.finish(true, str(director.petition_texts[key]), "")
		return cached
	if not is_host():
		var remote := _ask_host("petition_text", {"petition": petition_id, "state": state}, fallback)
		remote.completed.connect(func(_ok: bool, text: String, _e: String) -> void:
			if remote.source == "ai":
				director.cache_petition(key, AiPrompts.sanitize(text, AiLifePrompts.PETITION_MAX_CHARS)), CONNECT_ONE_SHOT)
		return remote
	var spec := AiLifePrompts.petition(world, pe, state, director.prayers_to_avoid(world, pe))
	if spec.is_empty():
		return _finished(fallback, "Unknown prayer.")
	var t := _run(spec, 0, fallback, func(raw: String) -> String: return AiLifePrompts.parse_petition(raw))
	var town_id := AiLifePrompts.town_of(world, pe)
	var settle := func(_ok: bool, text: String, _e: String) -> void:
		if t.source == "ai":
			director.cache_petition(key, text)
			if state == "open":
				director.remember_prayer(town_id, text)
	if t.done:
		settle.call(t.ok, t.text, t.error)
	else:
		t.completed.connect(settle, CONNECT_ONE_SHOT)
	return t


## The cached AI wording of a prayer or reaction, "" when there is none yet.
func petition_cached(petition_id: int, state: String) -> String:
	return str(director.petition_texts.get(AiLifeDirector.petition_key(petition_id, state), ""))


## Asks the model to pick one of the life goals the SIM offered `person_id`
## (P2, ai.md §12.2). Ends with the id (source "ai") or "" (fallback: the
## SIM's utility pick happens at the offer's deadline).
func life_goal_choice(world: World, person_id: int) -> AiTicket:
	if not is_host():
		return _finished("", CLIENT_MESSAGE)
	if not background_allowed("strategy"):
		return _finished("", PURPOSE_OFF)
	var spec := AiLifePrompts.strategy(world, person_id)
	if spec.is_empty():
		return _finished("", "No offer.")
	var ids: Array = spec["ids"]
	return _run(spec, 0, "", func(raw: String) -> String: return AiLifePrompts.parse_goal(raw, ids))


## A speech bubble line (ai.md §12.3): the cached AI line for `key`, else
## `fallback` (and the key is queued for a batch on the host). Never waits.
func bubble_line(key: String, kind: String, speaker: int, other: int, fallback: String, about: String = "") -> String:
	if not is_host() or not background_allowed("bubble"):
		return fallback
	var line := director.bubble_line({"key": key, "kind": kind, "speaker": speaker, "other": other, "about": about})
	return line if line != "" else fallback


## Weekly chronicle (P4) from public event lines.
func chronicle(world: World, town_id: int, events: Array) -> AiTicket:
	var fallback := AiPrompts.chronicle_fallback(world, town_id, events)
	if not background_allowed("chronicle"):
		return _finished(fallback, PURPOSE_OFF)
	var spec := AiPrompts.chronicle(world, town_id, events)
	return _run(spec, 0, fallback, _field_parser(spec, true))


## A chapter of the Book of the Valley (P5, ai.md §13): `chapter` is a
## SimBook chapter ({key, kind, title, subtitle, facts, fallback}). Ends ok
## with prose; source "ai" or "fallback" (the chapter's templated prose).
func book_chapter(_world: World, chapter: Dictionary) -> AiTicket:
	var fallback := str(chapter.get("fallback", ""))
	if not is_host():
		return _finished(fallback, CLIENT_MESSAGE)
	var spec := AiBookPrompts.chapter(chapter)
	return _run(spec, 0, fallback, func(raw: String) -> String: return AiBookPrompts.parse(raw))


func _field_parser(spec: Dictionary, newlines := false) -> Callable:
	var field: String = spec["field"]
	var max_chars: int = spec["max_chars"]
	return func(raw: String) -> String: return AiPrompts.extract_text(raw, field, max_chars, newlines)


func _finished(text: String, error: String) -> AiTicket:
	var t := AiTicket.new()
	t.source = "fallback"
	t.finish(true, text, error)
	return t


func _run(spec: Dictionary, player_id: int, fallback: String, parse: Callable) -> AiTicket:
	HitchLog.mark(HitchLog.AI_REQUEST)
	var raw := request(spec["purpose"], spec["priority"], player_id, spec["subject_key"], spec["system"],
			spec["prompt"], spec["schema"], {"max_output_tokens": spec["max_output_tokens"], "temperature": spec["temperature"]})
	var out := AiTicket.new()
	out.id = raw.id
	out.purpose = raw.purpose
	out.priority = raw.priority
	out.player_id = player_id
	out.subject_key = raw.subject_key
	out.accepted = raw.accepted
	out.reason = raw.reason
	var settle := func(ok: bool, text: String, error: String) -> void:
		var parsed := ""
		if ok:
			parsed = parse.call(text)
		if parsed != "":
			out.source = "ai"
			out.finish(true, parsed, "", raw.latency_ms)
		else:
			out.source = "fallback"
			out.finish(true, fallback, error if not ok else "The answer was not usable.", raw.latency_ms)
	if raw.done:
		settle.call(raw.ok, raw.text, raw.error)
	else:
		raw.completed.connect(settle, CONNECT_ONE_SHOT)
	return out
