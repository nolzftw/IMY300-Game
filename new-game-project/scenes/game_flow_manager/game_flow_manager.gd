extends Node2D

@onready var unit_mover: UnitMover = $UnitMover
@onready var unit_spawner: UnitSpawner = $UnitSpawner
@onready var board_area: PlayArea = $PlayArea
@onready var hand_area: PlayArea = $HandArea
@onready var tutorial_popup = $TutorialPopup
@onready var tutorial_text = $TutorialPopup/TutorialLabel
@onready var confirmation_popup: Panel = null
@onready var confirmation_label: RichTextLabel = null
@onready var yes_button: Button = null
@onready var no_button: Button = null
@onready var tutorial_panel = $TutorialPopup/Panel

# Slot multiplier visual indicators
var multiplier_labels: Dictionary = {}  # Vector2i -> Label

func _ready() -> void:
	$BlockInput.visible = false
	_create_confirmation_popup()
	
	# Listen for font changes
	GameState.font_changed.connect(_apply_fonts_to_scene)
	_apply_fonts_to_scene()
	
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		# Main game flow
		_update_ui_for_main_game()
		var states = GameState.load_state()
		var board_units = states["board_units"]
		var hand_units = states["hand_units"]
		_spawn_units(board_units, $PlayArea)
		_spawn_units(hand_units, $HandArea)

		# Update multiplier indicators after spawning units
		_update_multiplier_indicators()

		# Make ambience loop for main game
		$Ambience.finished.connect(_on_ambience_finished)
		# Fade in the ambience music
		$Ambience.volume_db = -80.0
		$Ambience.play()
		var fade_in = create_tween()
		fade_in.tween_property($Ambience, "volume_db", 0.0, 1.0)
		return

	# Tutorial flow
	$FlowMenuAnimation/FlowMenuAnimation.play("Flowmenu_idle")
	_update_ui()
	var tut_states = GameState.load_state()
	var tut_board_units = tut_states["board_units"]
	var tut_hand_units = tut_states["hand_units"]
	_spawn_units(tut_board_units, $PlayArea)
	_spawn_units(tut_hand_units, $HandArea)

	# Update multiplier indicators after spawning units
	_update_multiplier_indicators()

	_show_tutorial_popup()
	
	# Connect to bag button for FIGHT_2 tutorial step
	_connect_bag_button()
	
	# Connect to unit grid changes to update fight button state in tutorial
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		board_area.unit_grid.unit_grid_changed.connect(_on_unit_grid_changed)
	
	# Make ambience loop by connecting to finished signal
	$Ambience.finished.connect(_on_ambience_finished)
	# Fade in the ambience music
	$Ambience.volume_db = -80.0
	$Ambience.play()
	var tut_fade_in = create_tween()
	tut_fade_in.tween_property($Ambience, "volume_db", 0.0, 1.0)

func _on_ambience_finished():
	$Ambience.play()  # Restart when finished

func _connect_bag_button() -> void:
	"""Connect to the bag button to show fight button when bag is opened in FIGHT_2"""
	# Find the button menu (which has the bag button signal)
	var button_menu = get_node_or_null("inGameUI/buttonMenu")
	if button_menu and button_menu.has_signal("bag_opened"):
		button_menu.bag_opened.connect(_on_bag_opened_in_tutorial)
	# else block removed after print cleanup

func _on_bag_opened_in_tutorial() -> void:
	"""Called when bag is opened during tutorial - no longer needed for FIGHT_2"""
	# Fight button is now shown immediately in FIGHT_2, no bag check needed
	pass

func _on_unit_grid_changed() -> void:
	"""Called when units are added/removed from the board during tutorial"""
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		return
	
	# Count units on the board
	var unit_count = _count_board_units()
	
	# Enable/disable fight button based on unit count (need at least 3 units)
	var fight_button = $HBoxContainer/FightMargin/VBoxContainer/FightButton
	if fight_button.visible:
		fight_button.disabled = unit_count < 3

func _count_board_units() -> int:
	"""Count the number of units currently on the board"""
	var count = 0
	for unit in board_area.unit_grid.units.values():
		if unit != null:
			count += 1
	return count

func _create_confirmation_popup() -> void:
	"""Create a styled confirmation popup similar to family tracker hover tooltip"""
	# Create canvas layer to ensure it's on top
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "ConfirmationLayer"
	canvas_layer.layer = 100  # High layer to be on top
	add_child(canvas_layer)
	
	# Create panel
	confirmation_popup = Panel.new()
	confirmation_popup.name = "ConfirmationPopup"
	confirmation_popup.visible = false
	confirmation_popup.custom_minimum_size = Vector2(400, 200)
	confirmation_popup.position = Vector2(760, 440)  # Centered on screen
	
	# Style the panel with semi-transparent background
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.1, 0.1, 0.15, 0.95)
	style_box.border_color = Color(0.8, 0.6, 0.2, 1.0)  # Gold border
	style_box.border_width_left = 3
	style_box.border_width_right = 3
	style_box.border_width_top = 3
	style_box.border_width_bottom = 3
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	confirmation_popup.add_theme_stylebox_override("panel", style_box)
	
	# Create VBoxContainer for layout
	var vbox = VBoxContainer.new()
	vbox.position = Vector2(20, 20)
	vbox.custom_minimum_size = Vector2(360, 160)
	vbox.add_theme_constant_override("separation", 20)
	
	# Create message label
	confirmation_label = RichTextLabel.new()
	confirmation_label.bbcode_enabled = true
	confirmation_label.fit_content = true
	confirmation_label.scroll_active = false
	confirmation_label.custom_minimum_size = Vector2(360, 80)
	GameState.apply_font_to_rich_label(confirmation_label)
	confirmation_label.add_theme_font_size_override("normal_font_size", 18)
	confirmation_label.add_theme_font_size_override("bold_font_size", 20)
	confirmation_label.text = "[center][color=#FFD700]Warning![/color]\n\nAre you sure you want to fight?\nYou have no cards on your board![/center]"
	
	# Create HBoxContainer for buttons
	var hbox = HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 40)
	
	# Create Yes button
	yes_button = Button.new()
	yes_button.text = "Yes, Fight!"
	yes_button.custom_minimum_size = Vector2(140, 50)
	yes_button.add_theme_font_size_override("font_size", 16)
	var yes_style = StyleBoxFlat.new()
	yes_style.bg_color = Color(0.8, 0.2, 0.2, 0.9)  # Red
	yes_style.corner_radius_top_left = 5
	yes_style.corner_radius_top_right = 5
	yes_style.corner_radius_bottom_left = 5
	yes_style.corner_radius_bottom_right = 5
	yes_button.add_theme_stylebox_override("normal", yes_style)
	yes_button.add_theme_stylebox_override("hover", yes_style)
	yes_button.add_theme_stylebox_override("pressed", yes_style)
	yes_button.pressed.connect(_on_confirmation_yes)
	
	# Create No button
	no_button = Button.new()
	no_button.text = "No, Go Back"
	no_button.custom_minimum_size = Vector2(140, 50)
	no_button.add_theme_font_size_override("font_size", 16)
	var no_style = StyleBoxFlat.new()
	no_style.bg_color = Color(0.2, 0.6, 0.2, 0.9)  # Green
	no_style.corner_radius_top_left = 5
	no_style.corner_radius_top_right = 5
	no_style.corner_radius_bottom_left = 5
	no_style.corner_radius_bottom_right = 5
	no_button.add_theme_stylebox_override("normal", no_style)
	no_button.add_theme_stylebox_override("hover", no_style)
	no_button.add_theme_stylebox_override("pressed", no_style)
	no_button.pressed.connect(_on_confirmation_no)
	
	# Add buttons to hbox
	hbox.add_child(yes_button)
	hbox.add_child(no_button)
	
	# Add everything to vbox
	vbox.add_child(confirmation_label)
	vbox.add_child(hbox)
	
	# Add vbox to panel
	confirmation_popup.add_child(vbox)
	
	# Add popup to canvas layer (not directly to scene)
	canvas_layer.add_child(confirmation_popup)

func _on_confirmation_yes() -> void:
	"""User confirmed they want to fight with no cards"""
	confirmation_popup.visible = false
	_proceed_to_fight()

func _on_confirmation_no() -> void:
	"""User canceled, hide popup and re-enable input"""
	confirmation_popup.visible = false
	$BlockInput.visible = false

func _proceed_to_fight() -> void:
	"""Actually proceed to the fight scene"""
	_cancel_all_dragging()
	var board_state = get_board_state()
	var hand_state = get_hand_state()
	GameState.save_state(board_state, hand_state)
	
	# If in main game and in CHOICE state, set to FIGHT
	if GameState.game_mode == GameState.GameMode.MAIN_GAME and GameState.main_step == GameState.MainStep.CHOICE:
		GameState.choose_fight()
	
	# Don't advance step here - let the forest board handle it after the fight ends
	_load_scene("res://scenes/forest_board/forestboard.tscn")

func _show_tutorial_popup() -> void:
	match GameState.current_step:
		GameState.GameStep.STEP_1: 
			# First step - only show shop button
			tutorial_text.text = "Welcome to the game!\n\nPress the Shop button to begin buying units."
			tutorial_popup.position.x = 960
			tutorial_popup.position.y = 600
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.disabled = false
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = true
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		
		GameState.GameStep.STEP_1_3:
			# After first shop - show fight button and explain combat
			tutorial_text.text = "Combat happens automatically.\n\nCards attack in turns, starting from the left, with random targets.\n\nHave 3 cards on board to continue."
			tutorial_popup.position.x = 1600
			tutorial_popup.position.y = 100
			tutorial_panel.size = Vector2(400, 550)
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
			# Check if player has at least 3 units before enabling
			var unit_count = _count_board_units()
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = unit_count < 3
		
		GameState.GameStep.FIGHT_1:
			# After first fight - automatically go to shop
			tutorial_popup.visible = false
			_on_shop_button_pressed()
		
		GameState.GameStep.STEP_2_9:
			# After second shop - show combine button
			tutorial_text.text = "Now let's learn about COMBINING cards!"
			tutorial_popup.position.x = 500
			tutorial_popup.position.y = 200
			tutorial_panel.size = Vector2(400, 160)
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.disabled = false
			$HBoxContainer/CombineButton.visible = true
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		
		GameState.GameStep.FIGHT_2:
			# After combine - show fight button and wish good luck
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
			# Check if player has at least 3 units before enabling
			var unit_count_2 = _count_board_units()
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = unit_count_2 < 3
			tutorial_text.text = "Good luck!"
			tutorial_popup.position.x = 1450
			tutorial_popup.position.y = 280
			tutorial_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tutorial_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			tutorial_panel.size = Vector2(300, 150)

func _spawn_units(units_data: Array, play_area: PlayArea) -> void:
	for unit_data in units_data:
		var stats = unit_data["stats"]
		var tile = unit_data["tile"]
		var unit_scene = stats.unit_scene if stats.unit_scene else preload("res://scenes/unit/unit.tscn")
		var unit = unit_scene.instantiate()
		play_area.unit_grid.add_child(unit)
		play_area.unit_grid.add_unit(tile, unit)
		unit.global_position = play_area.get_global_from_tile(tile)
		unit.stats = stats.duplicate()
		unit_mover.setup_unit(unit)

	# Family bonuses are now applied at combat start only, not in shop
	# _apply_family_bonuses_to_board()

# Family bonuses are now applied at combat start only, not in shop
# This function is no longer used
#func _apply_family_bonuses_to_board():
#	"""Apply family bonuses to all units currently on the board"""
#	var board_units = []
#
#	# Collect all living units on the board
#	for unit in board_area.unit_grid.units.values():
#		if unit and unit.stats and unit.stats.health > 0:
#			board_units.append(unit)
#
#	# Apply family bonuses through GameState
#	GameState.apply_family_bonuses_to_board(board_units)
	
func _update_ui() -> void:
	
	# Hide all buttons initially
	$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
	$HBoxContainer/CombineButton.visible = false
	$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false

	# Show buttons based on the current step
	match GameState.current_step:
		GameState.GameStep.STEP_1:
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = true
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.disabled = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		GameState.GameStep.STEP_1_3:
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
			# Check if player has at least 3 units before enabling
			var unit_count = _count_board_units()
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = unit_count < 3
		GameState.GameStep.FIGHT_1:
			# This case shouldn't be reached - after FIGHT_1, should advance to SHOP_2
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		GameState.GameStep.SHOP_2:
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = true
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.disabled = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		GameState.GameStep.STEP_2_9:
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = true
			$HBoxContainer/CombineButton.disabled = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
		GameState.GameStep.FIGHT_2:
			$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false
			$HBoxContainer/CombineButton.visible = false
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
			# Check if player has at least 3 units before enabling
			var unit_count_2 = _count_board_units()
			$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = unit_count_2 < 3
		_:
			pass

func _update_ui_for_main_game() -> void:
	# Never show shop button in main game (go directly to shop scene)
	$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.visible = false

	if GameState.main_step == GameState.MainStep.CHOICE:
		# Show combine if allowed (not boss, and not already used this round), and always show fight button
		$HBoxContainer/CombineButton.visible = GameState.can_combine_this_round()
		$HBoxContainer/CombineButton.disabled = false  # Re-enable
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = false  # Re-enable
	elif GameState.main_step == GameState.MainStep.COMBINE:
		# After combine, return to CHOICE/gameflow, so show only fight button
		$HBoxContainer/CombineButton.visible = false
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = false  # Re-enable
	elif GameState.main_step == GameState.MainStep.FIGHT:
		$HBoxContainer/CombineButton.visible = false
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = true
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = false  # Re-enable
	else:
		$HBoxContainer/CombineButton.visible = false
		$HBoxContainer/FightMargin/VBoxContainer/FightButton.visible = false
	
	# Adjust position: move 50px left when both buttons are visible, otherwise keep original position (846)
	var both_visible = $HBoxContainer/CombineButton.visible and $HBoxContainer/FightMargin/VBoxContainer/FightButton.visible
	$HBoxContainer.offset_left = 596.0 if both_visible else 846.0

func _load_scene(scene_path: String) -> void:
	GameState.change_scene_with_fade(scene_path)


func get_hand_state() -> Array:
	var hand = []
	for tile in unit_spawner.hand_area.unit_grid.units:
		var unit = unit_spawner.hand_area.unit_grid.units[tile]
		if unit:
			var unit_drag_component = unit.get_node_or_null("UnitMover")
			if unit_drag_component and unit_drag_component.is_dragging:
				continue
			
			hand.append({
				"stats": unit.stats,
				"tile": tile
			})
	return hand

func get_board_state() -> Array:
	# If you have a board area, replace 'board_area' with the correct variable
	var board = []
	for tile in board_area.unit_grid.units:
		var unit = board_area.unit_grid.units[tile]
		if unit:
			var unit_drag_component = unit.get_node_or_null("UnitMover")
			if unit_drag_component and unit_drag_component.is_dragging:
				continue
			
			board.append({
				"stats": unit.stats,
				"tile": tile
			})
	return board


func _on_fight_button_pressed() -> void:
	# Check if there are any cards on the board
	var board_state = get_board_state()
	
	# In tutorial mode, require at least 3 units on the board
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		if board_state.size() < 3:
			# Not enough units on board during tutorial - button should be disabled
			return
	
	if board_state.is_empty():
		# No cards on board - show confirmation popup
		$BlockInput.visible = true
		confirmation_popup.visible = true
		$HBoxContainer/FightMargin/VBoxContainer/FightButton/Button.play()
		return
	
	# Has cards on board - proceed normally
	# Disable button immediately to prevent double-clicks
	$HBoxContainer/FightMargin/VBoxContainer/FightButton.disabled = true
	$BlockInput.visible = true
	$HBoxContainer/FightMargin/VBoxContainer/FightButton/Button.play()
	_proceed_to_fight()

func _on_combine_button_pressed() -> void:
	# Disable button immediately to prevent double-clicks
	$HBoxContainer/CombineButton.disabled = true
	$BlockInput.visible = true
	$HBoxContainer/CombineButton/Button.play()
	# Cancel any active dragging before saving state
	_cancel_all_dragging()
	var board_state = get_board_state()
	var hand_state = get_hand_state()
	GameState.save_state(board_state, hand_state)
	
	# If in tutorial mode, advance the step
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		GameState.advance()  # This should advance to next tutorial step
	elif GameState.game_mode == GameState.GameMode.MAIN_GAME:
		GameState.choose_combine()  # Set main_step to COMBINE
	
	_load_scene("res://scenes/combine_board/combineboard.tscn")

func _on_shop_button_pressed() -> void:
	# Disable button immediately to prevent double-clicks
	$HBoxContainer/ShopMargin/VBoxContainer/ShopButton.disabled = true
	$BlockInput.visible = true
	$HBoxContainer/ShopMargin/VBoxContainer/ShopButton/Button.play()
	# Cancel any active dragging before saving state
	_cancel_all_dragging()
	var board_state = get_board_state()
	var hand_state = get_hand_state()
	GameState.save_state(board_state, hand_state)
	
	# If in tutorial mode, advance the step
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		GameState.advance()  # This should go from STEP_1 (0) to STEP_1_1 (3)
	
	_load_scene("res://scenes/board/board.tscn")

func _cancel_all_dragging():
	# Cancel any active dragging in any unit mover components
	var drag_components = get_tree().get_nodes_in_group("drag_components")
	for component in drag_components:
		if component and component.has_method("cancel_drag"):
			component.cancel_drag()
	
	# Cancel any active target selection (like Shadeblade ability)
	if UnitMover.is_selecting_target:
		UnitMover.is_selecting_target = false
		UnitMover.selecting_unit = null
		
		# Reset all unit selectable states
		var all_units = get_tree().get_nodes_in_group("units")
		for unit in all_units:
			if is_instance_valid(unit) and unit.has_method("set_selectable"):
				unit.set_selectable(false)

func _apply_fonts_to_scene() -> void:
	"""Apply the current font to all labels and buttons in the scene"""
	var font = GameState.get_current_font()
	_apply_font_recursive(self, font)

func _apply_font_recursive(node: Node, font: Font) -> void:
	"""Recursively apply font to all Label and Button nodes"""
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

# Slot Multiplier Visual System
func _update_multiplier_indicators() -> void:
	"""Creates or updates visual indicators for slots with multipliers"""
	# Clear existing indicators
	for label in multiplier_labels.values():
		if is_instance_valid(label):
			label.queue_free()
	multiplier_labels.clear()

	# Create new indicators for each multiplier slot
	for tile in GameState.slot_multipliers.keys():
		var multiplier = GameState.slot_multipliers[tile]
		_create_multiplier_indicator(tile, multiplier)

func _create_multiplier_indicator(tile: Vector2i, multiplier: int) -> void:
	"""Creates a visual indicator at the given tile position showing the multiplier value"""
	# Create a label for the multiplier
	var label = Label.new()
	label.text = "%dx" % multiplier
	label.add_theme_font_size_override("font_size", 36)
	label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3, 1.0))  # Golden color
	label.add_theme_color_override("font_outline_color", Color(0.2, 0.1, 0.0, 1.0))  # Dark outline
	label.add_theme_constant_override("outline_size", 3)

	# Apply current font
	var font = GameState.get_current_font()
	label.add_theme_font_override("font", font)

	# Position the label at the bottom center of the slot
	var slot_global_pos = board_area.get_global_from_tile(tile)
	var slot_local_pos = to_local(slot_global_pos)
	label.position = slot_local_pos + Vector2(90, 250)  # Center horizontally, near bottom
	label.pivot_offset = Vector2(label.size.x / 2.0, 0)  # Center pivot

	# Add pulsing animation
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(label, "scale", Vector2(1.15, 1.15), 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(label, "scale", Vector2(1.0, 1.0), 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Add to scene
	add_child(label)
	multiplier_labels[tile] = label
