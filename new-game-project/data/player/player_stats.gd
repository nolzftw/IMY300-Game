class_name PlayerStats
extends Resource


@export_range(0, 10) var tokens: int : set = _set_tokens
@export_range(1, 5) var level: int : set = _set_level
@export_range(0, 3) var hearts: int : set = _set_hearts

func _set_tokens(value: int) -> void:
	tokens = value
	emit_changed()

func _set_hearts(value: int) -> void:
	hearts = value
	emit_changed()

func _set_level(value: int) -> void:
	level = value
	emit_changed()

func reset_stats():
	tokens = 4 # Start with 4 tokens each shop
	level = 1
	hearts = 3 # Start with 3 hearts
	emit_changed()
