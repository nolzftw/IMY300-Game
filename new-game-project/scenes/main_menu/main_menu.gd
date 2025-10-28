extends Control

@onready var settings_menu_scene = preload("res://scenes/pause_menu/settings_menu.tscn")
@onready var options_button = $OptionsButton

func _ready() -> void:
	# Apply font settings and listen for changes
	_apply_current_font()
	GameState.font_changed.connect(_apply_current_font)

	$MainMenuAnimation/MainMenuAnimation.play("MainMenu_idle")

	# Make ambience loop by connecting to finished signal
	$Ambience.finished.connect(_on_ambience_finished)
	# Fade in the ambience music
	$Ambience.volume_db = -80.0
	$Ambience.play()
	var fade_in = create_tween()
	fade_in.tween_property($Ambience, "volume_db", 0.0, 1.5)

	# Start preloading the board scene in background
	ResourceLoader.load_threaded_request("res://scenes/board/board.tscn")

	# Connect options button
	if options_button:
		options_button.pressed.connect(_on_options_pressed)

func _on_ambience_finished():
	$Ambience.play()  # Restart when finished

func _on_new_run_button_pressed() -> void:
	$NewRunButton/Button.play()
	GameState.start_main_game()
	# Go to intro screen which will load the board scene in background
	GameState.start_intro_with_loading("res://scenes/intro_screen/intro_screen.tscn", "res://scenes/board/board.tscn")

func _on_options_pressed() -> void:
	# Open the settings menu
	var settings_menu = settings_menu_scene.instantiate()
	add_child(settings_menu)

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
