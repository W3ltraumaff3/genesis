class_name AiProvider
extends RefCounted
## Base class for reasoning providers (docs/specs/ai.md §5). Only the
## AiScheduler calls `begin()`; there is no other path to a model.
##
## Request keys: id, world_id, purpose, priority, player_id, subject_key,
## system, prompt, max_output_tokens, context_tokens, timeout_ms,
## json_format, json_schema (Dictionary, empty = none).
## Result keys: ok, text, input_tokens, output_tokens, latency_ms, error.

var kind: String = "disabled"
var model: String = ""
var endpoint: String = ""
## Node that owns HTTPRequest children (set by the Ai autoload).
var host: Node = null


func attach(owner_node: Node) -> void:
	host = owner_node


## Starts one completion. Must call `done.call(result)` exactly once, either
## synchronously or later (from an HTTP callback or `poll()`).
func begin(_request: Dictionary, done: Callable) -> void:
	done.call(failure("Provider not implemented."))


## Called by AiScheduler.pump() every frame.
func poll() -> void:
	pass


## Calls `done.call(models: Array[String])` once.
func list_models(done: Callable) -> void:
	var none: Array[String] = []
	done.call(none)


## The HTTPRequest of the running completion (HTTP providers only).
var _active_http: HTTPRequest = null


## Non-blocking HTTP call through an HTTPRequest child of `host`.
## `on_done.call(result: int, code: int, body: String)` runs once. With
## `track` the request is the one `abort()` cancels. Returns false (and does
## not call on_done) when the request could not be started.
func http_call(url: String, method: int, headers: PackedStringArray, body: String,
		timeout_s: float, on_done: Callable, track := true) -> bool:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return false
	var http := HTTPRequest.new()
	http.timeout = maxf(1.0, timeout_s)
	http.accept_gzip = true
	host.add_child(http)
	http.request_completed.connect(_on_http_completed.bind(http, on_done, track))
	var err := http.request(url, headers, method, body)
	if err != OK:
		http.queue_free()
		return false
	if track:
		_active_http = http
	return true


func _on_http_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		http: HTTPRequest, on_done: Callable, track: bool) -> void:
	if track and _active_http == http:
		_active_http = null
	http.queue_free()
	on_done.call(result, code, body.get_string_from_utf8())


func abort() -> void:
	if _active_http != null and is_instance_valid(_active_http):
		_active_http.cancel_request()
		_active_http.queue_free()
	_active_http = null


## Short, player-safe text for an HTTPRequest.Result that is not SUCCESS.
static func http_error(result: int) -> String:
	match result:
		HTTPRequest.RESULT_TIMEOUT:
			return "timeout"
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Cannot reach the model server."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS handshake with the model server failed."
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "The model server answer was too large."
		_:
			return "HTTP request failed (%d)." % result


static func json_headers(api_key: String) -> PackedStringArray:
	var h := PackedStringArray(["Content-Type: application/json"])
	if api_key != "":
		h.append("Authorization: Bearer %s" % api_key)
	return h


static func failure(message: String, latency := 0) -> Dictionary:
	return {"ok": false, "text": "", "input_tokens": 0, "output_tokens": 0, "latency_ms": latency, "error": message}


static func success(text: String, input_tokens: int, output_tokens: int, latency: int) -> Dictionary:
	return {"ok": true, "text": text, "input_tokens": input_tokens, "output_tokens": output_tokens, "latency_ms": latency, "error": ""}


## JSON.parse_string logs an engine error on bad input; model output is
## often bad, so parse quietly and return null instead.
static func parse_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


static func trim_endpoint(url: String) -> String:
	var out := url.strip_edges()
	while out.ends_with("/"):
		out = out.left(out.length() - 1)
	return out


static func estimate_tokens(s: String) -> int:
	return ceili(s.length() / 4.0)
