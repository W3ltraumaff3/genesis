extends Node
## Entry point. Shows the valley view when it exists (stream VIEW), else a placeholder.

const VALLEY := "res://src/view/valley.tscn"


func _ready() -> void:
	if ResourceLoader.exists(VALLEY):
		add_child((load(VALLEY) as PackedScene).instantiate())
	else:
		var label := Label.new()
		label.text = "GENESIS - foundation build"
		add_child(label)
