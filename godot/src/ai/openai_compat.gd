class_name AiOpenAiCompatProvider
extends AiProvider
## OpenAI-compatible local servers (llama.cpp server, LM Studio, vLLM):
## POST /v1/chat/completions, model discovery via GET /v1/models
## (docs/specs/ai.md §5). Same scheduler and caps as Ollama.

const DEFAULT_TEMPERATURE := 0.4

var api_key: String = ""


func _init(p_endpoint := "http://127.0.0.1:8080", p_model := "", options: Dictionary = {}) -> void:
	kind = "openai"
	var trimmed := trim_endpoint(p_endpoint)
	endpoint = trimmed if trimmed.ends_with("/v1") else trimmed + "/v1"
	model = p_model
	api_key = str(options.get("api_key", ""))


func chat_url() -> String:
	return endpoint + "/chat/completions"


func models_url() -> String:
	return endpoint + "/models"


func build_chat_body(request: Dictionary) -> Dictionary:
	var body := {
		"stream": false,
		"temperature": clampf(float(request.get("temperature", DEFAULT_TEMPERATURE)), 0.0, 1.5),
		"max_tokens": int(request.get("max_output_tokens", 256)),
		"messages": [
			{"role": "system", "content": str(request.get("system", ""))},
			{"role": "user", "content": str(request.get("prompt", ""))},
		],
	}
	if model != "":
		body["model"] = model
	var schema: Dictionary = request.get("json_schema", {})
	if bool(request.get("json_format", false)) or not schema.is_empty():
		body["response_format"] = {"type": "json_object"}
	return body


static func parse_chat_response(result: int, code: int, body: String, latency: int) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		return failure(http_error(result), latency)
	if code < 200 or code >= 300:
		return failure(("Model server HTTP %d: %s" % [code, body.left(120)]).strip_edges(), latency)
	var data: Variant = AiProvider.parse_json(body)
	if not (data is Dictionary):
		return failure("Model server returned no JSON.", latency)
	var text := ""
	var choices: Variant = data.get("choices")
	if choices is Array and not (choices as Array).is_empty() and choices[0] is Dictionary:
		var message: Variant = choices[0].get("message")
		if message is Dictionary:
			text = str(message.get("content", ""))
	var usage: Dictionary = data.get("usage", {}) if data.get("usage") is Dictionary else {}
	var input_tokens := int(usage.get("prompt_tokens", 0))
	var output_tokens := int(usage.get("completion_tokens", 0))
	if text.strip_edges() == "":
		var r := failure("Empty response from model.", latency)
		r["input_tokens"] = input_tokens
		r["output_tokens"] = output_tokens
		return r
	if output_tokens <= 0:
		output_tokens = estimate_tokens(text)
	return success(text, input_tokens, output_tokens, latency)


static func parse_models(body: String) -> Array[String]:
	var out: Array[String] = []
	var data: Variant = AiProvider.parse_json(body)
	if not (data is Dictionary) or not (data.get("data") is Array):
		return out
	for m in data["data"]:
		if m is Dictionary and m.get("id") is String:
			out.append(m["id"])
		if out.size() >= 200:
			break
	return out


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
			models = parse_models(body)
		done.call(models)
	if not http_call(models_url(), HTTPClient.METHOD_GET, json_headers(api_key), "", 8.0, on_http, false):
		var none: Array[String] = []
		done.call(none)
