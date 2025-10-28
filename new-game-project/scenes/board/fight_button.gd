extends TextureButton

signal fight_pressed

func _ready() -> void:
	# Start with Next_idle if in tutorial mode and not yet at STEP_1_3
	if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step != GameState.GameStep.STEP_1_3 and GameState.current_step != GameState.GameStep.SHOP_2:
		$FightSprite/FightAnimation.play("Next_idle")
	else:
		$FightSprite/FightAnimation.play("Next_hover")

	if get_node_or_null("../BlockInput"):
		$"../BlockInput".visible = false

func _on_pressed() -> void:
	# Only block input if not selecting a target (for Rat and similar abilities)
	if get_node_or_null("../BlockInput") and not UnitMover.is_selecting_target:
		$"../BlockInput".visible = true
	emit_signal("fight_pressed")
	$Button.play()


func _on_mouse_entered() -> void:
	$FightSprite/FightAnimation.play("Next_hover")


func _on_mouse_exited() -> void:
	$FightSprite/FightAnimation.play("Next_idle")
