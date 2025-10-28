extends Node2D

func _ready() -> void:
	# Apply the current font setting and listen for changes
	_apply_current_font()
	GameState.font_changed.connect(_apply_current_font)

	# Play the win sound when reward screen appears
	var win_sound = AudioStreamPlayer2D.new()
	win_sound.stream = load("res://assets/sfx/win.mp3")
	win_sound.volume_db = -10.0  # Lower volume for sfx
	add_child(win_sound)
	win_sound.play()

	# Make the ColorRect transparent to input so the button remains clickable
	var color_rect = $ColorRect
	if color_rect:
		color_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var close_button = $NextButton
	if close_button and not close_button.pressed.is_connected(_on_close_button_pressed):
		close_button.pressed.connect(_on_close_button_pressed)

func _apply_current_font() -> void:
	var font = GameState.get_current_font()
	_apply_font_recursive(self, font)

func _apply_font_recursive(node: Node, font: Font) -> void:
	if node is Label:
		# If the label has label_settings, modify it directly
		if node.label_settings:
			node.label_settings.font = font
		else:
			# Otherwise use theme override
			node.add_theme_font_override("font", font)
	elif node is Button:
		node.add_theme_font_override("font", font)
	elif node is RichTextLabel:
		node.add_theme_font_override("normal_font", font)
		node.add_theme_font_override("bold_font", font)
		node.add_theme_font_override("italics_font", font)

	for child in node.get_children():
		_apply_font_recursive(child, font)

func _on_screen_clicked(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_close_button_pressed()

func _on_close_button_pressed() -> void:
	$NextButton/Button.play()
	queue_free()  # Remove the reward UI from the scene
	emit_signal("tree_exited")  # Notify the parent scene
