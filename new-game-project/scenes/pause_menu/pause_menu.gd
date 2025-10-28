extends Control

var player_stats = load("res://data/player/player_stats.tres")
var settings_menu_scene = preload("res://scenes/pause_menu/settings_menu.tscn")

func _ready() -> void:
	# Apply the current font setting to pause menu
	_apply_current_font()
	
	# Listen for font changes
	GameState.font_changed.connect(_apply_current_font)

func _apply_current_font() -> void:
	var font = GameState.get_current_font()
	# Apply to pause menu
	_apply_font_recursive(self, font)
	
	# Also apply to the main game scene (root's current scene)
	var root = get_tree().root
	if root and root.get_child_count() > 0:
		var current_scene = get_tree().current_scene
		if current_scene:
			_apply_font_recursive(current_scene, font)

func _apply_font_recursive(node: Node, font: Font) -> void:
	# Apply font to this node if it's a Label or Button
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

	# Recursively apply to children
	for child in node.get_children():
		_apply_font_recursive(child, font)

func _on_resume_pressed() -> void:
	# Unpause and remove this menu
	Engine.time_scale = 1
	queue_free()

func _on_settings_pressed() -> void:
	# Open settings menu
	var settings_menu = settings_menu_scene.instantiate()
	add_child(settings_menu)

func _on_quit_pressed() -> void:
	# Clean up pause menu first
	queue_free()

	# Reset everything
	player_stats.reset_stats()
	player_stats.changed.emit()
	GameState.reset_state()
	GameState.reset_step()

	# Reset game mode and main game state
	GameState.game_mode = GameState.GameMode.TUTORIAL
	GameState.main_step = GameState.MainStep.SHOP
	GameState.main_round = 1
	GameState.main_complete = false
	GameState.should_retry_enemy = false
	GameState.combined_used_this_round = false
	GameState.slot_multipliers.clear()

	Engine.time_scale = 1

	# Change scene
	GameState.change_scene_with_fade("res://scenes/main_menu/main_menu.tscn")
