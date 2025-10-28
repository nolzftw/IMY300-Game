extends TextureButton

func _ready() -> void:
	$TutorialSprite/TutorialAnimation.play("Tutorial_idle")

func _on_pressed() -> void:
	$Button.play()
	GameState.start_tutorial()  # Reset to tutorial mode
	GameState.change_scene_with_fade("res://scenes/board/board.tscn")


func _on_mouse_entered() -> void:
	$TutorialSprite/TutorialAnimation.play("Tutorial_hover")

func _on_mouse_exited() -> void:
	$TutorialSprite/TutorialAnimation.play("Tutorial_idle")
