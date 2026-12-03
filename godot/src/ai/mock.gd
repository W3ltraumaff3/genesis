class_name AiMockProvider
extends AiProvider
## Deterministic mock for tests and offline UI work (docs/specs/ai.md §5).
## Options: latency_ms (0 = answer synchronously), fail, malformed, hang,
## response (fixed text), responder (Callable(request) -> String),
## now (Callable -> int ms, defaults to Time.get_ticks_msec).

var latency_ms: int = 0
var fail: bool = false
var malformed: bool = false
var hang: bool = false
## Probe answers like a dead endpoint (for reachability tests).
var unreachable: bool = false
var response: String = ""
var responder: Callable = Callable()
var now: Callable = Callable(Time, "get_ticks_msec")

## Counters for tests.
var calls: int = 0
var active: int = 0
var max_active: int = 0
var last_request: Dictionary = {}

var _pending: Array[Dictionary] = []


func _init(options: Dictionary = {}) -> void:
	kind = "mock"
	model = "mock-model"
	endpoint = "mock://local"
	latency_ms = int(options.get("latency_ms", 0))
	fail = bool(options.get("fail", false))
	malformed = bool(options.get("malformed", false))
	hang = bool(options.get("hang", false))
	unreachable = bool(options.get("unreachable", false))
	response = str(options.get("response", ""))
	if options.get("responder") is Callable:
		responder = options["responder"]
	if options.get("now") is Callable:
		now = options["now"]


func begin(request: Dictionary, done: Callable) -> void:
	calls += 1
	active += 1
	max_active = maxi(max_active, active)
	last_request = request
	var started: int = now.call()
	if hang:
		_pending.append({"due": -1, "done": done, "request": request, "started": started})
		return
	if latency_ms <= 0:
		_complete({"done": done, "request": request, "started": started})
		return
	_pending.append({"due": started + latency_ms, "done": done, "request": request, "started": started})


func poll() -> void:
	if _pending.is_empty():
		return
	var t: int = now.call()
	var still: Array[Dictionary] = []
	var due: Array[Dictionary] = []
	for p in _pending:
		if int(p["due"]) >= 0 and t >= int(p["due"]):
			due.append(p)
		else:
			still.append(p)
	_pending = still
	for p in due:
		_complete(p)


func abort() -> void:
	active -= _pending.size()
	_pending.clear()


func list_models(done: Callable) -> void:
	done.call(_models())


func probe(done: Callable, _timeout_s := PROBE_TIMEOUT_S) -> void:
	var models := _models()
	done.call({"ok": not unreachable, "models": models, "error": UNREACHABLE if unreachable else "", "latency_ms": 0})


func _models() -> Array[String]:
	var models: Array[String] = []
	if not unreachable:
		models.append(model)
	return models


func _complete(p: Dictionary) -> void:
	active -= 1
	var request: Dictionary = p["request"]
	var latency: int = int(now.call()) - int(p["started"])
	var done: Callable = p["done"]
	if fail:
		done.call(failure("mock failure", latency))
		return
	var text := _text_for(request)
	var input_tokens := estimate_tokens(str(request.get("system", "")) + str(request.get("prompt", "")))
	done.call(success(text, input_tokens, estimate_tokens(text), latency))


func _text_for(request: Dictionary) -> String:
	if responder.is_valid():
		return str(responder.call(request))
	if response != "":
		return response
	if malformed:
		return "not json at all"
	var schema: Dictionary = request.get("json_schema", {})
	var props: Dictionary = schema.get("properties", {})
	if not props.is_empty():
		var out := {}
		var keys := props.keys()
		keys.sort()
		for k in keys:
			out[k] = "Mock %s for %s." % [k, str(request.get("subject_key", ""))]
		return JSON.stringify(out)
	if bool(request.get("json_format", false)):
		return JSON.stringify({"reply": "Mock reply."})
	return "Mock reply."
