extends Control

@onready var audio_slider: HSlider = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AudioSection/AudioSlider
@onready var audio_value_label: Label = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AudioSection/AudioValue
@onready var speed_1x_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/SpeedSection/SpeedButtons/Speed1x
@onready var speed_2x_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/SpeedSection/SpeedButtons/Speed2x
@onready var speed_4x_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/SpeedSection/SpeedButtons/Speed4x
@onready var font_pixel_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/FontSection/FontButtons/FontPixel
@onready var font_normal_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/FontSection/FontButtons/FontNormal
@onready var spawn_test_units_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AdminSection/SpawnTestUnitsButton
@onready var skip_to_boss_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AdminSection/SkipToBossButton
@onready var back_button: Button = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/BackButton

func _ready() -> void:
	# Initialize audio slider from saved settings
	audio_slider.value = GameState.master_volume
	_update_audio_label(GameState.master_volume)

	# Initialize speed buttons
	_update_speed_button_states()

	# Initialize font buttons
	_update_font_button_states()

	# Apply current font and listen for changes
	_apply_current_font_to_ui()
	GameState.font_changed.connect(_on_font_changed)

	# Connect signals
	audio_slider.value_changed.connect(_on_audio_slider_changed)
	speed_1x_button.pressed.connect(func(): _on_speed_button_pressed(1.0))
	speed_2x_button.pressed.connect(func(): _on_speed_button_pressed(2.0))
	speed_4x_button.pressed.connect(func(): _on_speed_button_pressed(4.0))
	font_pixel_button.pressed.connect(func(): _on_font_button_pressed(true))
	font_normal_button.pressed.connect(func(): _on_font_button_pressed(false))
	spawn_test_units_button.pressed.connect(_on_spawn_test_units_pressed)
	skip_to_boss_button.pressed.connect(_on_skip_to_boss_pressed)
	# back_button connection is already in tscn, no need to duplicate

func _on_audio_slider_changed(value: float) -> void:
	GameState.master_volume = value
	_update_audio_label(value)

	# Apply to all audio buses
	var db_value = linear_to_db(value / 100.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), db_value)

	# Save settings
	GameState.save_settings()

func _update_audio_label(value: float) -> void:
	audio_value_label.text = str(int(value)) + "%"

func _on_speed_button_pressed(speed: float) -> void:
	$SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/SpeedSection/SpeedButtons/Button.play()
	GameState.combat_setup_speed = speed
	_update_speed_button_states()
	GameState.save_settings()

func _update_speed_button_states() -> void:
	# Update button appearances based on current speed
	var current_speed = GameState.combat_setup_speed

	# Reset all buttons to normal state
	speed_1x_button.modulate = Color(1, 1, 1, 1) if current_speed == 1.0 else Color(0.7, 0.7, 0.7, 1)
	speed_2x_button.modulate = Color(1, 1, 1, 1) if current_speed == 2.0 else Color(0.7, 0.7, 0.7, 1)
	speed_4x_button.modulate = Color(1, 1, 1, 1) if current_speed == 4.0 else Color(0.7, 0.7, 0.7, 1)

func _on_font_button_pressed(use_pixel: bool) -> void:
	$SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/FontSection/FontButtons/Button.play()
	# Only update if the value actually changed
	if GameState.use_pixel_font != use_pixel:
		GameState.use_pixel_font = use_pixel
		_update_font_button_states()
		
		# Apply font to entire scene tree immediately
		var font = GameState.get_current_font()
		var root = get_tree().root
		if root:
			_apply_font_recursive(root, font)
		
		# Emit the signal to trigger font updates in other systems
		GameState.font_changed.emit()
		
		# Save settings
		GameState.save_settings()
	else:
		# Just update button states if no change
		_update_font_button_states()

func _update_font_button_states() -> void:
	# Update button appearances based on current font setting
	var use_pixel = GameState.use_pixel_font

	font_pixel_button.modulate = Color(1, 1, 1, 1) if use_pixel else Color(0.7, 0.7, 0.7, 1)
	font_normal_button.modulate = Color(1, 1, 1, 1) if not use_pixel else Color(0.7, 0.7, 0.7, 1)

func _apply_current_font_to_ui() -> void:
	# Apply the selected font to all UI elements in the settings menu
	var font = GameState.get_current_font()
	var container = $SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer

	# Recursively update all labels and buttons
	_apply_font_recursive(container, font)

func _on_font_changed() -> void:
	# Called when font setting changes via signal
	# Update settings menu UI
	_apply_current_font_to_ui()
	
	# Also update the entire game scene tree (including the main game scene behind the pause menu)
	var root = get_tree().root
	if root:
		var font = GameState.get_current_font()
		_apply_font_recursive(root, font)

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

func _on_spawn_test_units_pressed() -> void:
	$SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AdminSection/Button.play()
	"""Admin function: Spawns 6 units with 50/50 stats for playtesting"""
	# Create a test unit stats resource
	var test_unit_stats = UnitStats.new()
	test_unit_stats.name = "TestUnit"
	test_unit_stats.attack = 50
	test_unit_stats.health = 50
	test_unit_stats.base_attack = 50
	test_unit_stats.base_health = 50
	test_unit_stats.combined = true
	test_unit_stats.gold_cost = 1
	test_unit_stats.tier = 1
	test_unit_stats.description = "Admin test unit"

	# Use a simple unit scene (Rat unit as template)
	test_unit_stats.unit_scene = load("res://scenes/unit/RatUnit.tscn")
	test_unit_stats.skin = load("res://assets/units/Rat.png")

	# Create 6 test units for the board
	var board_state = []
	for i in range(6):
		var unit_data = {
			"stats": test_unit_stats,
			"tile": Vector2i(i, 0)
		}
		board_state.append(unit_data)

	# Keep existing hand state (don't clear it)
	var current_state = GameState.load_state()
	var hand_state = current_state["hand_units"]

	# Save the state with test units
	GameState.save_state(board_state, hand_state)

	print("Spawned 6 test units with 50/50 stats for playtesting")

	# Close settings menu
	queue_free()

	# Reload the current scene to show the new units
	get_tree().reload_current_scene()

func _on_skip_to_boss_pressed() -> void:
	$SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/AdminSection/Button.play()
	"""Admin function: Skip to the next boss fight (rounds 4, 8, or 12)"""
	var current_round = GameState.main_round
	var next_boss_round = 4  # Default to first boss

	# Determine next boss round
	if current_round < 4:
		next_boss_round = 4  # Boss 1
	elif current_round < 8:
		next_boss_round = 8  # Boss 2
	elif current_round < 12:
		next_boss_round = 12  # Boss 3
	else:
		next_boss_round = 4  # Loop back to first boss if past round 12

	# Set the round
	GameState.main_round = next_boss_round

	# Assign slot multipliers based on which boss we're skipping to
	# This simulates defeating the previous bosses
	if next_boss_round >= 8:
		# Skipping to boss 2 or 3 means we need the 2x slot from boss 1
		if GameState.slot_multipliers.size() == 0:
			GameState.assign_random_slot_multiplier(2)
			print("⚡ ADMIN: Assigned 2x slot multiplier (simulating Boss 1 defeat)")
	
	if next_boss_round >= 12:
		# Skipping to boss 3 means we also need the 3x slot from boss 2
		# Check if we only have one multiplier (the 2x from above)
		if GameState.slot_multipliers.size() == 1:
			GameState.assign_random_slot_multiplier(3)
			print("⚡ ADMIN: Assigned 3x slot multiplier (simulating Boss 2 defeat)")

	print("⚡ ADMIN: Skipping to Boss Round %d" % next_boss_round)

	# Close settings menu
	queue_free()

	# Go to shop scene (pre-boss phase)
	GameState.change_scene_with_fade("res://scenes/board/board.tscn")

func _on_back_pressed() -> void:
	$SettingsPanel/NinePatchRect/MarginContainer/VBoxContainer/BackButton/Button.play()
	queue_free()
