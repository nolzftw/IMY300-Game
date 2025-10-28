extends TextureButton

signal next_pressed

@onready var sprite = $FightSprite
@onready var anim_player = $FightSprite/FightAnimation

func _ready() -> void:
	# Start with idle animation
	if anim_player and anim_player.has_animation("next_idle"):
		anim_player.play("next_idle")

func _on_mouse_entered() -> void:
	if anim_player and anim_player.has_animation("next_hover"):
		anim_player.play("next_hover")

func _on_mouse_exited() -> void:
	if anim_player and anim_player.has_animation("next_idle"):
		anim_player.play("next_idle")

func _on_pressed() -> void:
	# Play button sound
	if has_node("Button"):
		$Button.play()

	# Emit signal for parent to handle
	emit_signal("next_pressed")
