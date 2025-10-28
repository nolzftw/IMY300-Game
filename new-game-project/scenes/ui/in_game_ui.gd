extends Control

const PAUSE_MENU_SCENE = preload("res://scenes/pause_menu/pause_menu.tscn")

@onready var pause_btn := $buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/pauseButton
@onready var heart1 := $playerAvatar/Heart1
@onready var heart2 := $playerAvatar/Heart2
@onready var heart3 := $playerAvatar/Heart3

# Map control nodes
@onready var map_g := $map/MarginContainer/map_g
@onready var map_b := $map/MarginContainer/map_b
@onready var map_r := $map/MarginContainer/map_r
@onready var bar := $map/bar

# Bag sprite for drag animation
@onready var bag_sprite := $BagSprite

# Boss effect display
@onready var boss_effect_container := $BossEffect
@onready var effect_text_label: Label = $BossEffect/EffectText
@onready var boss_name_label: Label = $BossEffect/BossNameText
@onready var boss_icon: AnimatedSprite2D = $BossEffect/BossIcon

@export var player_stats: Resource = preload("res://data/player/player_stats.tres")

var pause_menu: Node = null
var pause_menu_layer: CanvasLayer = null
var paused = false
var is_dragging_unit = false  # Track if any unit is being dragged
 

func _ready() -> void:
	pause_btn.pressed.connect(pauseMenu)

	# Update hearts display on ready
	_update_hearts_display()

	# Update level label on ready
	_update_level_label()

	# Update map display on ready
	_update_map_display()

	# Initialize bag sprite to first frame and hide it
	if bag_sprite:
		bag_sprite.stop()
		bag_sprite.frame = 0
		bag_sprite.visible = false

	# Hide fullMapMenu initially
	var full_map_menu = get_node_or_null("fullMapMenu")
	if full_map_menu:
		full_map_menu.visible = false

	# Connect to player stats changes to update hearts in real-time
	if player_stats:
		player_stats.changed.connect(_update_hearts_display)

	# Initialize boss effect display
	_initialize_boss_effect_display()

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		# First check if a card is zoomed, and unzoom it
		var zoomed_card = _find_zoomed_card()
		if zoomed_card:
			zoomed_card._unzoom_card()
			return
		
		# Then check if bag is open, and close it
		if _is_bag_open():
			_close_bag()
			return
		
		# Only open pause menu if nothing else is open
		pauseMenu()

	# Check if any unit is being dragged
	var dragging_units = get_tree().get_nodes_in_group("dragging")
	var currently_dragging = dragging_units.size() > 0

	if currently_dragging and not is_dragging_unit:
		# Just started dragging
		_on_unit_drag_started()
	elif not currently_dragging and is_dragging_unit:
		# Just stopped dragging
		_on_unit_drag_ended()

	is_dragging_unit = currently_dragging

func pauseMenu():
	if paused:
		# Close pause menu
		if is_instance_valid(pause_menu_layer):
			pause_menu_layer.queue_free()
		pause_menu_layer = null
		pause_menu = null
		Engine.time_scale = 1
		paused = false
	else:
		# Create a CanvasLayer with the highest possible layer value
		pause_menu_layer = CanvasLayer.new()
		pause_menu_layer.name = "PauseMenuLayer"
		pause_menu_layer.layer = 1000  # Highest layer - will be on top of EVERYTHING

		# Open pause menu
		pause_menu = PAUSE_MENU_SCENE.instantiate()

		# Center and fill the screen with pause menu
		if pause_menu is Control:
			pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
			pause_menu.offset_left = 0
			pause_menu.offset_top = 0
			pause_menu.offset_right = 0
			pause_menu.offset_bottom = 0

		# Add pause menu to the layer, then layer to root
		pause_menu_layer.add_child(pause_menu)
		get_tree().root.add_child(pause_menu_layer)

		# Connect to tree_exiting signal to know when it's removed
		pause_menu.tree_exiting.connect(_on_pause_menu_removed)

		Engine.time_scale = 0
		paused = true

func _on_pause_menu_removed():
	if is_instance_valid(pause_menu_layer):
		pause_menu_layer.queue_free()
	pause_menu_layer = null
	pause_menu = null
	paused = false
	Engine.time_scale = 1

func _update_hearts_display() -> void:
	# Show/hide hearts based on current player hearts
	if player_stats:
		var current_hearts = player_stats.hearts
		
		# Heart 1 (first heart)
		if heart1:
			heart1.visible = current_hearts >= 1
		
		# Heart 2 (second heart)
		if heart2:
			heart2.visible = current_hearts >= 2
		
		# Heart 3 (third heart)
		if heart3:
			heart3.visible = current_hearts >= 3

func _update_level_label() -> void:
	# Get the Level Label node
	var level_label: Label = get_node_or_null("mapMenu/VBoxContainer/MarginContainer/VBoxContainer/Level")
	if not is_instance_valid(level_label):
		return

	# Calculate dungeon and level based on current round
	var current_round := GameState.main_round
	var dungeon := int(floor((current_round - 1.0) / 4.0)) + 1
	var current_level := ((current_round - 1) % 4) + 1

	# Set text: "1-1", "1-2", "1-3", "Boss", "2-1", etc.
	level_label.text = "Boss" if current_level == 4 else "%d-%d" % [dungeon, current_level]

func _update_map_display() -> void:
	# Only update if we're in main game mode
	if GameState.game_mode != GameState.GameMode.MAIN_GAME:
		return

	# Make sure all map nodes exist
	if not is_instance_valid(map_g) or not is_instance_valid(map_b) or not is_instance_valid(map_r) or not is_instance_valid(bar):
		return

	# Calculate act (dungeon) and level based on current round
	var current_round := GameState.main_round
	var act := int(floor((current_round - 1.0) / 4.0)) + 1  # Act 1, 2, or 3
	var level := ((current_round - 1) % 4) + 1  # Level 1, 2, 3, or 4 within the act

	# Show the correct map based on act
	map_g.visible = (act == 1)  # Act 1: Green map
	map_b.visible = (act == 2)  # Act 2: Blue map
	map_r.visible = (act == 3)  # Act 3: Red/Glitch map

	# Position the bar under the correct icon
	# The map is 800px wide with 4 icons evenly spaced
	# Icon positions: ~100px, ~266px, ~433px, ~600px
	# Bar positions (accounting for bar width of 16px, centered under icons):
	var bar_positions = [40.0, 238.0, 445.0, 645.0]  # X positions for levels 1-4

	if level >= 1 and level <= 4:
		# Account for pivot offset in X position (8 pixels * 7 scale = 56 pixels), then move 8px left
		bar.position.x = bar_positions[level - 1] + 56.0 - 8.0
		# Adjust Y position to compensate for center pivot (8 pixels * 7 scale = 56 pixels), then move 5px up
		bar.position.y = 144.99982 + 56.0 - 5.0

	# Start the pulsing animation
	_start_bar_pulse()

func _start_bar_pulse() -> void:
	# Make sure bar exists
	if not is_instance_valid(bar):
		return

	# Set the pivot point to the center of the bar so it scales from the center
	# The bar texture is 16x16 pixels, so center is at (8, 8)
	bar.pivot_offset = Vector2(8, 8)

	# Kill any existing tweens on the bar to avoid conflicts
	var existing_tweens = get_tree().get_processed_tweens()
	for tween in existing_tweens:
		if tween.is_valid():
			tween.kill()

	# Get the bar's base scale
	var base_scale = Vector2(7, 7)
	var expanded_scale = Vector2(8.4, 7)  # Grow 20% wider horizontally, keep vertical same

	# Create a smooth growing animation (left and right)
	var tween = create_tween()
	tween.set_loops()  # Loop infinitely
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.set_trans(Tween.TRANS_QUAD)

	# Smoothly grow and shrink horizontally
	tween.tween_property(bar, "scale", expanded_scale, 1.2)
	tween.tween_property(bar, "scale", base_scale, 1.2)

func _on_unit_drag_started() -> void:
	"""Play bag animation forward when dragging a unit"""
	if not bag_sprite:
		return

	# Stop any existing tweens to allow animation to restart
	var tree = get_tree()
	if tree:
		for tween in tree.get_processed_tweens():
			if tween.is_valid():
				tween.kill()

	# Reset and show the bag sprite starting small
	bag_sprite.stop()
	bag_sprite.visible = true
	bag_sprite.scale = Vector2(0.1, 0.1)
	bag_sprite.frame = 0

	# Create a cool pop-in animation
	var tween = create_tween()
	tween.set_trans(Tween.TRANS_BACK)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(bag_sprite, "scale", Vector2(1.0, 1.0), 0.4)

	# Play the default animation forward while growing
	bag_sprite.play("default")

	# Wait for animation to finish, then pause on last frame
	await bag_sprite.animation_finished
	bag_sprite.stop()
	bag_sprite.frame = bag_sprite.sprite_frames.get_frame_count("default") - 1

	# Disable dragging for hand units when bag is open
	_set_hand_units_draggable(false)

func _on_unit_drag_ended() -> void:
	"""Play bag animation in reverse when dropping a unit (only if no more units are being dragged)"""
	if not bag_sprite:
		return

	# Wait a tiny bit to see if another unit is being picked up
	await get_tree().create_timer(0.05).timeout

	# Check if any other units are still being dragged
	var dragging_units = get_tree().get_nodes_in_group("dragging")
	if dragging_units.size() > 0:
		# Another unit is being dragged, keep bag open
		return

	# Get the total number of frames
	var total_frames = bag_sprite.sprite_frames.get_frame_count("default")

	# Play animation backwards manually using a tween
	var current_frame = bag_sprite.frame
	var frame_tween = create_tween()

	# Calculate duration based on fps (12 fps in the animation)
	var fps = 12.0
	var duration = current_frame / fps

	# Animate frame property from current to 0
	frame_tween.tween_method(_set_bag_frame, float(current_frame), 0.0, duration)

	# Wait for frame animation to finish
	await frame_tween.finished

	# Shrink the bag down with a cool animation
	var scale_tween = create_tween()
	scale_tween.set_trans(Tween.TRANS_BACK)
	scale_tween.set_ease(Tween.EASE_IN)
	scale_tween.tween_property(bag_sprite, "scale", Vector2(0.1, 0.1), 0.3)

	# Wait for shrink animation to finish, then hide
	await scale_tween.finished

	# Fully hide and reset the bag sprite
	bag_sprite.visible = false
	bag_sprite.frame = 0
	bag_sprite.scale = Vector2(1.0, 1.0)

	# Re-enable dragging for hand units when bag is closed
	_set_hand_units_draggable(true)

func _set_hand_units_draggable(enabled: bool) -> void:
	"""Enable or disable dragging for all units in the hand area"""
	var root_scene = get_tree().get_current_scene()
	if not root_scene:
		return

	# Find the HandArea
	var hand_area = root_scene.find_child("HandArea", true, false)
	if not hand_area:
		return

	# Find the UnitGrid within HandArea
	var unit_grid = hand_area.find_child("UnitGrid", true, false)
	if not unit_grid:
		return

	# Enable/disable drag_and_drop for all units in the grid
	for unit in unit_grid.get_children():
		if unit.has_node("DragAndDrop"):
			var drag_component = unit.get_node("DragAndDrop")
			drag_component.enabled = enabled

func _set_bag_frame(frame_float: float) -> void:
	"""Helper function to set bag sprite frame from float value"""
	if bag_sprite:
		bag_sprite.frame = int(frame_float)

func play_map_progression_animation() -> void:
	"""Show fullMapMenu and play the progression animation based on current round"""
	var full_map_menu = get_node_or_null("fullMapMenu")
	if not full_map_menu:
		push_error("fullMapMenu node not found!")
		return

	# Get the Necromancer AnimationPlayer
	var necromancer = full_map_menu.get_node_or_null("Necromancer")
	if not necromancer:
		push_error("Necromancer node not found!")
		return

	var anim_player = necromancer.get_node_or_null("AnimationPlayer")
	if not anim_player:
		push_error("AnimationPlayer not found on Necromancer!")
		return

	# Determine which animation to play based on main_round
	var animation_name = _get_map_animation_for_round(GameState.main_round)

	if animation_name == "":
		# No animation for this round
		return

	# Verify the animation exists before trying to play it
	if not anim_player.has_animation(animation_name):
		push_error("Animation '" + animation_name + "' not found in AnimationPlayer!")
		return

	# Show the fullMapMenu (initially invisible)
	full_map_menu.visible = true
	full_map_menu.z_index = 200  # Make sure it's on top
	full_map_menu.modulate = Color(1, 1, 1, 0)  # Start fully transparent

	# Fade in the map (0.5s)
	var fade_in = create_tween()
	fade_in.set_trans(Tween.TRANS_QUAD)
	fade_in.set_ease(Tween.EASE_IN_OUT)
	fade_in.tween_property(full_map_menu, "modulate:a", 1.0, 0.5)
	await fade_in.finished

	# Play the animation with error handling
	anim_player.play(animation_name)

	# Verify animation is actually playing before awaiting
	if anim_player.is_playing():
		# Wait for animation to finish
		await anim_player.animation_finished
	else:
		push_error("Animation failed to start playing: " + animation_name)
		return

	# Hold the map on screen for a moment after animation finishes
	await get_tree().create_timer(1.5).timeout

	# Fade out the map (0.5s)
	var fade_out = create_tween()
	fade_out.set_trans(Tween.TRANS_QUAD)
	fade_out.set_ease(Tween.EASE_IN_OUT)
	fade_out.tween_property(full_map_menu, "modulate:a", 0.0, 0.5)
	await fade_out.finished

	# Hide the fullMapMenu
	full_map_menu.visible = false
	full_map_menu.modulate = Color(1, 1, 1, 1)  # Reset for next time

func _get_map_animation_for_round(round: int) -> String:
	"""Get the map animation name for the given round number"""
	# Map progression sequence:
	# Act 1: Rounds 1-4 (animations 1-2, 1-3, 1-4, 2-1)
	# Act 2: Rounds 5-8 (animations 2-2, 2-3, 2-4, 3-1)
	# Act 3: Rounds 9-12 (animations 3-2, 3-3, ?, ?)

	match round:
		1: return "1-2"
		2: return "1-3"
		3: return "1-4"
		4: return "2-1"
		5: return "2-2"
		6: return "2-3"
		7: return "2-4"
		8: return "3-1"
		9: return "3-2"
		10: return "3-3"
		11: return ""  # No animation for round 11
		12: return ""  # No animation for final boss
		_: return ""

func _initialize_boss_effect_display() -> void:
	"""Initialize the boss effect display - show throughout game except in combat"""
	if not boss_effect_container or not effect_text_label or not boss_name_label or not boss_icon:
		return

	# Check if we're in the combat scene (forestboard)
	var in_combat_scene = get_tree().get_first_node_in_group("forestboard") != null

	# Hide in combat, show everywhere else
	if in_combat_scene:
		boss_effect_container.visible = false
		return

	# Determine which boss to show info for
	var boss_round = _get_relevant_boss_round(GameState.main_round)
	if boss_round == 0:
		# No boss to show (game over or past all bosses)
		boss_effect_container.visible = false
		return

	# Get boss color and icon animation based on which boss
	var boss_color: Color
	var boss_animation: String
	match boss_round:
		4:
			boss_color = Color(1.0, 0.6, 0.2)  # Orange for Boss 1
			boss_animation = "1-4"
		8:
			boss_color = Color(0.3, 0.9, 0.9)  # Cyan for Boss 2
			boss_animation = "2-4"
		12:
			boss_color = Color(0.7, 0.5, 0.9)  # Purple for Boss 3
			boss_animation = "3-4"

	# Set boss icon animation
	boss_icon.play(boss_animation)

	# Style both labels to match the boss fight text
	boss_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	GameState.apply_font_to_label(boss_name_label)
	boss_name_label.add_theme_font_size_override("font_size", 42)
	boss_name_label.add_theme_color_override("font_color", boss_color)
	boss_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	boss_name_label.add_theme_constant_override("outline_size", 4)

	effect_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	effect_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	GameState.apply_font_to_label(effect_text_label)
	effect_text_label.add_theme_font_size_override("font_size", 20)
	effect_text_label.add_theme_color_override("font_color", boss_color.lightened(0.3))
	effect_text_label.add_theme_color_override("font_outline_color", Color.BLACK)
	effect_text_label.add_theme_constant_override("outline_size", 3)
	effect_text_label.add_theme_constant_override("line_spacing", -5)

	# Set the text
	boss_name_label.text = _get_boss_name_for_round(boss_round)
	effect_text_label.text = _get_boss_effect_description_for_round(boss_round)

	boss_effect_container.visible = true

func _get_relevant_boss_round(current_round: int) -> int:
	"""Get the boss round that's relevant to show (current or upcoming)"""
	if current_round <= 4:
		return 4  # Show Boss 1
	elif current_round <= 8:
		return 8  # Show Boss 2
	elif current_round <= 12:
		return 12  # Show Boss 3
	else:
		return 0  # No boss to show

func _get_boss_name_for_round(round: int) -> String:
	"""Get the boss name for a given round"""
	match round:
		4:  # Boss 1
			return "Next Boss:"
		8:  # Boss 2
			return "Next Boss:"
		12:  # Boss 3
			return "Next Boss:"
		_:
			return ""

func _get_boss_effect_description_for_round(round: int) -> String:
	"""Get the boss effect description for a given round"""
	match round:
		4:  # Boss 1: Ashfang
			return "All enemy cards attack twice.\n\nThey are invulnerable during their first attack."
		8:  # Boss 2: Dread Admiral Brine
			return "Your cards are drowning!\n\nAfter every attack, all your cards take 2 damage."
		12:  # Boss 3: The Gravebinder
			return "Just a normal boss fight.\n\nCould resurrect some cards, maybe..."
		_:
			return ""

func _find_zoomed_card() -> Node:
	"""Find if any card is currently zoomed by checking for CardZoomLayer"""
	var root = get_tree().get_root()
	if not root:
		return null
	
	# Look for the CardZoomLayer
	for child in root.get_children():
		if child.name == "CardZoomLayer":
			# Find the Unit node in this layer (should be the second child after the blocker)
			for layer_child in child.get_children():
				if layer_child.has_method("_unzoom_card"):
					return layer_child
	
	return null

func _is_bag_open() -> bool:
	"""Check if the bag menu is currently open"""
	var bag_menu = get_node_or_null("bagMenu")
	if bag_menu:
		return bag_menu.visible
	return false

func _close_bag() -> void:
	"""Close the bag menu"""
	var button_menu = get_node_or_null("buttonMenu")
	if button_menu and button_menu.has_method("close_bag"):
		button_menu.close_bag()
