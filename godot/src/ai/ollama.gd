class_name AiOllamaProvider
extends AiProvider
## Ollama chat provider (docs/specs/ai.md §5): POST /api/chat with
## think:false, stream:false, a JSON-schema `format`, num_ctx/num_predict and
## keep_alive; model discovery via GET /api/tags. Works the same for
## localhost and an explicitly configured LAN endpoint.

const DEFAULT_TEMPERATURE := 0.4

var api_key: String = ""
var keep_alive: String = "5m"
var num_ctx: int = 4096


func _init(p_endpoint := "http://127.0.0.1:11434", p_model := "", options: Dictionary = {}) -> void:
	kind = "ollama"
	endpoint = trim_endpoint(p_endpoint)
	model = p_model
	api_key = str(options.get("api_key", ""))
	keep_alive = str(options.get("keep_alive", keep_alive))
	num_ctx = int(options.get("num_ctx", num_ctx))


func chat_url() -> String:
	return endpoint + "/api/chat"


func tags_url() -> String:
	return endpoint + "/api/tags"


func build_chat_body(request: Dictionary) -> Dictionary:
	var body := {
		"stream": false,
		"keep_alive": keep_alive,
		"think": false,
		"options": {
			"num_ctx": int(request.get("context_tokens", 0)) if int(request.get("context_tokens", 0)) > 0 else num_ctx,
			"num_predict": int(request.get("max_output_tokens", 256)),
			"temperature": clampf(float(request.get("temperature", DEFAULT_TEMPERATURE)), 0.0, 1.5),
		},
		"messages": [
			{"role": "system", "content": str(request.get("system", ""))},
			{"role": "user", "content": str(request.get("prompt", ""))},
		],
	}
	if model != "":
		body["model"] = model
	var schema: Dictionary = request.get("json_schema", {})
	if not schema.is_empty():
		body["format"] = schema
	elif bool(request.get("json_format", false)):
		body["format"] = "json"
	return body


## Turns an HTTP answer of /api/chat into a provider result.
static func parse_chat_response(result: int, code: int, body: String, latency: int) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		return failure(http_error(result), latency)
	if code < 200 or code >= 300:
		return failure(("Ollama HTTP %d: %s" % [code, _short(body)]).strip_edges(), latency)
	var data: Variant = AiProvider.parse_json(body)
	if not (data is Dictionary):
		return failure("Ollama returned no JSON.", latency)
	var message: Dictionary = data.get("message", {}) if data.get("message", {}) is Dictionary else {}
	var text := str(message.get("content", ""))
	var input_tokens := int(data.get("prompt_eval_count", 0))
	var output_tokens := int(data.get("eval_count", 0))
	if text.strip_edges() == "":
		var r := failure("The model spent its output budget on reasoning. Use a non-thinking model or raise the output cap."
				if str(message.get("thinking", "")) != "" else "Empty response from model.", latency)
		r["input_tokens"] = input_tokens
		r["output_tokens"] = output_tokens
		return r
	if input_tokens <= 0:
		input_tokens = estimate_tokens(body)
	if output_tokens <= 0:
		output_tokens = estimate_tokens(text)
	return success(text, input_tokens, output_tokens, latency)


static func parse_tags(body: String) -> Array[String]:
	var out: Array[String] = []
	var data: Variant = AiProvider.parse_json(body)
	if not (data is Dictionary) or not (data.get("models") is Array):
		return out
	for m in data["models"]:
		if m is Dictionary and m.get("name") is String:
			out.append(m["name"])
		if out.size() >= 200:
			break
	return out


static func _short(body: String) -> String:
	var data: Variant = AiProvider.parse_json(body)
	if data is Dictionary and data.get("error") is String:
		return str(data["error"]).left(120)
	return body.left(120)


func begin(request: Dictionary, done: Callable) -> void:
	var started := Time.get_ticks_msec()
	var timeout_s := float(request.get("timeout_ms", 120000)) / 1000.0 + 2.0
	var on_http := func(result: int, code: int, body: String) -> void:
		done.call(parse_chat_response(result, code, body, Time.get_ticks_msec() - started))
	if not http_call(chat_url(), HTTPClient.METHOD_POST, json_headers(api_key), JSON.stringify(build_chat_body(request)), timeout_s, on_http):
		done.call(failure("Cannot start the HTTP request."))


func list_models(done: Callable) -> void:
	var on_http := func(result: int, code: int, body: String) -> void:
		var models: Array[String] = []
		if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
			models = parse_tags(body)
		done.call(models)
	if not http_call(tags_url(), HTTPClient.METHOD_GET, json_headers(api_key), "", 8.0, on_http, false):
		var none: Array[String] = []
		done.call(none)
