class_name AiDisabledProvider
extends AiProvider
## AI switched off. The scheduler rejects every request for this provider;
## callers use their deterministic fallbacks.


func _init() -> void:
	kind = "disabled"


func begin(_request: Dictionary, done: Callable) -> void:
	done.call(failure("AI is disabled."))
