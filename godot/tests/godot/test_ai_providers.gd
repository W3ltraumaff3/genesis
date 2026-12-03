extends TestCase
## Providers: request bodies and response parsing of Ollama and the
## OpenAI-compatible adapter, mock behaviour (docs/specs/ai.md §5).

const AREAS := ["ai"]


func _request(overrides: Dictionary = {}) -> Dictionary:
	var r := {
		"id": "job_1", "world_id": "w", "purpose": "dialogue", "priority": 0, "player_id": 1,
		"subject_key": "person:1", "system": "sys", "prompt": "hello", "max_output_tokens": 64,
		"context_tokens": 2048, "timeout_ms": 30000, "temperature": 0.8, "json_format": true,
		"json_schema": AiPrompts.text_schema("reply"),
	}
	r.merge(overrides, true)
	return r


func test_ollama_chat_body() -> void:
	var p := AiOllamaProvider.new("http://127.0.0.1:11434/", "qwen3.5:9b-q4_K_M", {"keep_alive": "30m"})
	assert_eq(p.chat_url(), "http://127.0.0.1:11434/api/chat")
	assert_eq(p.tags_url(), "http://127.0.0.1:11434/api/tags")
	var body := p.build_chat_body(_request())
	assert_eq(body["model"], "qwen3.5:9b-q4_K_M")
	assert_eq(body["stream"], false)
	assert_eq(body["think"], false)
	assert_eq(body["keep_alive"], "30m")
	assert_eq(body["format"], AiPrompts.text_schema("reply"))
	assert_eq(body["options"]["num_ctx"], 2048)
	assert_eq(body["options"]["num_predict"], 64)
	assert_near(body["options"]["temperature"], 0.8)
	assert_eq(body["messages"][0], {"role": "system", "content": "sys"})
	assert_eq(body["messages"][1], {"role": "user", "content": "hello"})


func test_ollama_body_json_without_schema_and_plain() -> void:
	var p := AiOllamaProvider.new("http://h:1", "")
	var json_only := p.build_chat_body(_request({"json_schema": {}}))
	assert_eq(json_only["format"], "json")
	assert_false(json_only.has("model"), "no model key when unset")
	var plain := p.build_chat_body(_request({"json_schema": {}, "json_format": false, "temperature": 9.0}))
	assert_false(plain.has("format"))
	assert_near(plain["options"]["temperature"], 1.5, 0.001, "temperature clamped")


func test_ollama_parses_success_and_usage() -> void:
	var body := JSON.stringify({"message": {"content": "{\"reply\":\"Hi\"}"}, "prompt_eval_count": 42, "eval_count": 7})
	var r := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, body, 12)
	assert_true(r["ok"])
	assert_eq(r["text"], "{\"reply\":\"Hi\"}")
	assert_eq(r["input_tokens"], 42)
	assert_eq(r["output_tokens"], 7)
	assert_eq(r["latency_ms"], 12)


func test_ollama_parses_errors() -> void:
	var http := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 404, "{\"error\":\"model 'x' not found\"}", 5)
	assert_false(http["ok"])
	assert_eq(http["error"], "Ollama HTTP 404: model 'x' not found")
	var thinking := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, JSON.stringify({"message": {"content": "", "thinking": "hmm"}, "eval_count": 64}), 5)
	assert_false(thinking["ok"])
	assert_true(str(thinking["error"]).contains("reasoning"))
	assert_eq(thinking["output_tokens"], 64, "usage still counted")
	var empty := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, JSON.stringify({"message": {"content": " "}}), 5)
	assert_eq(empty["error"], "Empty response from model.")
	var garbage := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, "<html>", 5)
	assert_eq(garbage["error"], "Ollama returned no JSON.")
	var timeout := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_TIMEOUT, 0, "", 5)
	assert_eq(timeout["error"], "timeout")
	var refused := AiOllamaProvider.parse_chat_response(HTTPRequest.RESULT_CANT_CONNECT, 0, "", 5)
	assert_eq(refused["error"], "Cannot reach the model server.")


func test_ollama_parses_tags() -> void:
	var models := AiOllamaProvider.parse_tags(JSON.stringify({"models": [{"name": "qwen3.5:9b-q4_K_M"}, {"name": "bge-m3:latest"}, {"size": 1}]}))
	assert_eq(models, ["qwen3.5:9b-q4_K_M", "bge-m3:latest"] as Array[String])
	assert_eq(AiOllamaProvider.parse_tags("nope").size(), 0)


func test_openai_compat_endpoint_and_body() -> void:
	var p := AiOpenAiCompatProvider.new("http://192.168.1.50:1234/", "local-model", {"api_key": "k"})
	assert_eq(p.endpoint, "http://192.168.1.50:1234/v1")
	assert_eq(p.chat_url(), "http://192.168.1.50:1234/v1/chat/completions")
	assert_eq(AiOpenAiCompatProvider.new("http://h:8080/v1").models_url(), "http://h:8080/v1/models")
	var body := p.build_chat_body(_request())
	assert_eq(body["model"], "local-model")
	assert_eq(body["response_format"], {"type": "json_object"})
	assert_eq(body["max_tokens"], 64)
	assert_eq(body["stream"], false)
	assert_eq(body["messages"].size(), 2)
	var plain := AiOpenAiCompatProvider.new("http://h").build_chat_body(_request({"json_schema": {}, "json_format": false}))
	assert_false(plain.has("response_format"))
	assert_false(plain.has("model"))
	var headers := AiProvider.json_headers("k")
	assert_has(headers, "Authorization: Bearer k")
	assert_eq(AiProvider.json_headers("").size(), 1)


func test_openai_compat_parses_answers() -> void:
	var body := JSON.stringify({"choices": [{"message": {"content": "{\"intents\":[]}"}}], "usage": {"prompt_tokens": 12, "completion_tokens": 4}})
	var r := AiOpenAiCompatProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, body, 3)
	assert_true(r["ok"])
	assert_eq(r["input_tokens"], 12)
	assert_eq(r["output_tokens"], 4)
	var empty := AiOpenAiCompatProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 200, JSON.stringify({"choices": []}), 3)
	assert_false(empty["ok"])
	var err := AiOpenAiCompatProvider.parse_chat_response(HTTPRequest.RESULT_SUCCESS, 500, "boom", 3)
	assert_eq(err["error"], "Model server HTTP 500: boom")
	assert_eq(AiOpenAiCompatProvider.parse_models(JSON.stringify({"data": [{"id": "local-model"}]})), ["local-model"] as Array[String])


func test_http_provider_without_host_fails_cleanly() -> void:
	var p := AiOllamaProvider.new("http://127.0.0.1:11434", "m")
	var box := {}
	p.begin(_request(), func(r: Dictionary) -> void: box.merge(r))
	assert_false(box.get("ok", true))
	assert_eq(box.get("error"), "Cannot start the HTTP request.")
	var models := {"called": false}
	p.list_models(func(m: Array[String]) -> void:
		models["called"] = true
		models["n"] = m.size())
	assert_true(models["called"])
	assert_eq(models["n"], 0)


func test_mock_default_answer_follows_the_schema() -> void:
	var m := AiMockProvider.new()
	var box := {}
	m.begin(_request(), func(r: Dictionary) -> void: box.merge(r))
	assert_true(box["ok"])
	assert_eq(AiPrompts.extract_text(box["text"], "reply", 100), "Mock reply for person:1.")
	assert_eq(m.calls, 1)
	assert_eq(m.active, 0)


func test_mock_malformed_fail_and_hang() -> void:
	var box := {}
	AiMockProvider.new({"malformed": true}).begin(_request(), func(r: Dictionary) -> void: box.merge(r))
	assert_true(box["ok"])
	assert_eq(AiPrompts.parse_json_object(box["text"]), null)
	var failed := {}
	AiMockProvider.new({"fail": true}).begin(_request(), func(r: Dictionary) -> void: failed.merge(r))
	assert_false(failed["ok"])
	var hung := {}
	var h := AiMockProvider.new({"hang": true})
	h.begin(_request(), func(r: Dictionary) -> void: hung.merge(r))
	h.poll()
	assert_true(hung.is_empty(), "hang never answers")
	h.abort()
	assert_eq(h.active, 0)


func test_disabled_provider() -> void:
	var d := AiDisabledProvider.new()
	assert_eq(d.kind, "disabled")
	var box := {}
	d.begin(_request(), func(r: Dictionary) -> void: box.merge(r))
	assert_false(box["ok"])


func test_probe_result_mapping() -> void:
	var none: Array[String] = []
	assert_eq(AiProvider.probe_result(HTTPRequest.RESULT_TIMEOUT, 0, none, 3000)["error"], AiProvider.UNREACHABLE)
	assert_eq(AiProvider.probe_result(HTTPRequest.RESULT_CANT_CONNECT, 0, none, 5)["error"], AiProvider.UNREACHABLE)
	assert_eq(AiProvider.probe_result(HTTPRequest.RESULT_SUCCESS, 401, none, 5)["error"], "The model server refused access (HTTP 401).")
	assert_eq(AiProvider.probe_result(HTTPRequest.RESULT_SUCCESS, 500, none, 5)["error"], "Model server HTTP 500.")
	var ok := AiProvider.probe_result(HTTPRequest.RESULT_SUCCESS, 200, ["m"] as Array[String], 5)
	assert_true(ok["ok"])
	assert_eq(ok["models"], ["m"] as Array[String])
	assert_eq(AiOllamaProvider.new().discovery_url(), "http://127.0.0.1:11434/api/tags")
	assert_eq(AiOpenAiCompatProvider.new("http://h:1").discovery_url(), "http://h:1/v1/models")
