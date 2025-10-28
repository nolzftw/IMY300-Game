class_name RerollButton
extends TextureButton

@export var player_stats: PlayerStats

@onready var h_box_container: HBoxContainer = $".."

func _ready() -> void:
	$DiceIcon.play("dice")
	player_stats.changed.connect(_on_player_stats_changed)
	_on_player_stats_changed()

func _on_player_stats_changed() -> void:
	var has_enough_tokens := player_stats.tokens >= 1
	disabled = not has_enough_tokens
	
	if has_enough_tokens:
		h_box_container.modulate.a = 1.0
	else:
		h_box_container.modulate.a = 0.5


func _on_mouse_entered() -> void:
	$DiceIcon.play("reroll")


func _on_mouse_exited() -> void:
	$DiceIcon.play("dice")
