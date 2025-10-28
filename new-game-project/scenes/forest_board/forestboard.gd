class_name ForestBoard
extends Node2D

@onready var unit_mover: UnitMover = $UnitMover
@onready var player_area: PlayArea = $PlayArea
@onready var hand_area: PlayArea = $HandArea
@onready var enemy_area: PlayArea = $EnemyArea
@export var player_stats: Resource
var enemy_stats: EnemyStats
@onready var tutorial_popup = $TutorialPopup
@onready var tutorial_text = $TutorialPopup/TutorialText
@onready var camera_shake: Node = $Camera2D
@onready var enemy_avatar_display: Sprite2D = $Visuals/Goblin

# Slot multiplier visual indicators
var multiplier_labels: Dictionary = {}  # Vector2i -> Label

# Input blocker for combat phases
var input_blocker: ColorRect = null
var input_blocker_layer: CanvasLayer = null

# Message bar for objective display
var message_bar: CanvasLayer = null

# Combat turn order
var first_attacker: String = "player"  # "player" or "enemy"

# Enemy stun mechanic (Tempest Siren)
var enemy_stun_turns: int = 0
var enemy_stunned_hp_storage: Dictionary = {}  # Store original HP values during stun
# Player stun mechanic (enemy Tempest Siren)
var player_stun_turns: int = 0
var player_stunned_attack_storage: Dictionary = {}

# Boss Effect Manager
var boss_effect_manager

# Track original unit positions and stats for respawning
var original_board_units = []
var original_hand_units = []
var loaded_hand_units = []  # Store hand units from loaded state (they aren't spawned in combat)
# Track units that died during combat with their final stats
var dead_units_final_stats = {}

# Boss health system
var boss_max_health: int = 0
var boss_current_health: int = 0
var boss_berserk_triggered: bool = false
var boss_is_berserk: bool = false
var boss_frenzied_unit: Unit = null  # The one unit that gets to attack twice
var is_second_berserk_attack: bool = false  # Track if current attack is the second attack

# Boss 2 (Drowned) - Drowning mechanic
var boss_drowning_triggered: bool = false
var boss_is_drowning: bool = false

# Boss 3 (Skeleton) - Resurrection mechanic
var boss_resurrection_triggered: bool = false
var boss_resurrected: bool = false
var original_boss_units: Array = []  # Store original unit data for resurrection
var showing_fake_victory: bool = false  # Prevents scene transition during resurrection

# Attack/combat timing (adjust in Inspector)
@export var combat_start_delay: float = 3
@export var attack_move_duration: float = 0.35
@export var attack_return_duration: float = 0.35
@export var attack_cooldown: float = 0.5

# Boss intro settings (assign in Inspector; DIY-friendly)
@export var boss_intro_enabled: bool = true
@export var boss_intro_fade_in: float = 0.5
@export var boss_intro_hold: float = 3
@export var boss_intro_fade_out: float = 0.5
@export var boss_music_fade_out: float = 0.25
@export var boss_music_fade_in: float = 0.4
@export var boss_intro_image: Texture2D
@export var boss_music_stream: AudioStream

const DEFAULT_BOSS_INTRO_IMAGE_PATH := "res://assets/backgrounds/00_boss_intro.png"
const DEFAULT_BOSS_MUSIC_PATH := "res://assets/sfx/boss_fight.mp3"

@onready var intro_layer: CanvasLayer = $IntroLayer if has_node("IntroLayer") else null
@onready var boss_intro: Control = $IntroLayer/BossIntro if has_node("IntroLayer/BossIntro") else null
@onready var intro_texrect: TextureRect = $IntroLayer/BossIntro/TextureRect if has_node("IntroLayer/BossIntro/TextureRect") else null
@onready var music: AudioStreamPlayer2D = $Music if has_node("Music") else null

func _exit_tree() -> void:
	# Clean up message bar when leaving the scene
	if message_bar and is_instance_valid(message_bar):
		message_bar.queue_free()
		message_bar = null

	# Clean up input blocker
	if input_blocker_layer and is_instance_valid(input_blocker_layer):
		input_blocker_layer.queue_free()
		input_blocker_layer = null

func _ready() -> void:
	$inGameUI/statsMenu.visible = true  # Keep family display visible during combat
	randomize()
	
	# Listen for font changes
	GameState.font_changed.connect(_apply_fonts_to_scene)
	_apply_fonts_to_scene()

	# DON'T create input blocker - it was causing issues
	# _create_input_blocker()

	# Disable bag button immediately when scene loads
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		var bag_button = root_scene.find_child("bagButton", true, false)
		if bag_button and bag_button is BaseButton:
			bag_button.disabled = true
			if bag_button is CanvasItem:
				bag_button.modulate = Color(0.5, 0.5, 0.5, 0.7)
	
	# Reset stun mechanics for new battle
	enemy_stun_turns = 0
	player_stun_turns = 0
	player_stunned_attack_storage.clear()

	# Initialize Boss Effect Manager
	var BossEffectManagerClass = preload("res://components/boss_effect_manager.gd")
	boss_effect_manager = BossEffectManagerClass.new()
	add_child(boss_effect_manager)
	
	# Get enemies for the current round FIRST
	enemy_stats = GameState.get_enemies_for_round(GameState.main_round)
	if not enemy_stats:
		# Fallback to a default enemy if needed
		enemy_stats = preload("res://data/enemy/goblin.tres")
	
	# Initialize boss effects if this is a boss fight
	boss_effect_manager.initialize_boss_effects(enemy_stats)
	
	# Set the enemy avatar (skin) based on the current enemy
	_set_enemy_avatar()
	
	# Set the background based on the current round
	_set_background_for_round()
	
	# Load and play the appropriate music for this fight
	_load_fight_music()

	# Show boss intro FIRST if this is a boss round (before anything else)
	if (GameState.main_round == 4 or GameState.main_round == 8 or GameState.main_round == 12) and boss_intro_enabled and enemy_stats.is_boss:
		await show_boss_intro()
		# Show boss UI immediately after intro
		_create_boss_ui_early()

	# Show objective message immediately (don't wait for fade)
	message_bar = _show_objective_message_immediate()

	# Wait for scene fade in to complete (fade duration from GameState)
	await get_tree().create_timer(GameState.fade_duration).timeout
	
	# Wait for user to click to continue
	await _wait_for_user_click(message_bar)
	
	# Safety check: ensure we're still in the tree after user interaction
	if not is_inside_tree() or get_tree() == null:
		return
	
	var states = GameState.load_state()
	var board_units = states["board_units"]
	loaded_hand_units = states["hand_units"]  # Store hand units to preserve them (they won't be spawned in combat)

	# Update message bar for player spawning
	_update_message_bar(message_bar, "Spawning player cards")

	# Wait before starting to spawn units
	await get_tree().create_timer(1.0 / GameState.combat_setup_speed).timeout

	# Sequential spawning: only spawn board units (not hand/bag units)
	await _spawn_units_sequential(board_units, player_area)

	# Update multiplier indicators after spawning player units
	_update_multiplier_indicators()

	# Small delay before spawning enemies
	await get_tree().create_timer(0.75 / GameState.combat_setup_speed).timeout

	# Update message bar for enemy spawning
	_update_message_bar(message_bar, "Spawning enemy cards")

	# Wait before starting to spawn enemy cards
	await get_tree().create_timer(1.0 / GameState.combat_setup_speed).timeout
	
	await _spawn_enemy_units_sequential()

	# Store original boss units for Boss 3 resurrection mechanic (must be after units are spawned)
	if GameState.main_round == 12:
		_store_original_boss_units()

	# Remove the message bar
	if message_bar and is_instance_valid(message_bar):
		message_bar.queue_free()

	# Make HandArea non-interactive while in the fight scene (bag button already disabled at start)
	# Reuse root_scene variable from earlier
	var hand_area_node = root_scene.find_child("HandArea", true, false)
	if hand_area_node:
		if hand_area_node.has_node("UnitGrid"):
			var unit_grid = hand_area_node.get_node("UnitGrid")
			for unit in unit_grid.units.values():
				if unit and unit.has_node("DragAndDrop"):
					unit.get_node("DragAndDrop").enabled = false
		if hand_area_node is CanvasItem:
			hand_area_node.modulate = Color(0.7, 0.7, 0.7, 0.8)

	_set_all_drag_and_drop_enabled(false)
	_set_all_units_enabled(false)
	unit_mover.set_enabled(false)

	# Run the setup phase (abilities trigger left to right)
	await _run_setup_phase()

	# Activate boss mechanics AFTER setup phase (so they don't block setup damage)
	if enemy_stats.is_boss:
		if GameState.main_round == 4:
			_trigger_boss_berserk()
		elif GameState.main_round == 8:
			_trigger_boss_drowning()

	# After setup phase, wait for user input before starting combat
	await _show_setup_complete_message()

	# Flip coin to determine who goes first
	await _coin_flip_who_goes_first()

	# Now start the actual combat
	start_combat()

func _create_boss_ui_early() -> void:
	"""Create boss UI immediately after intro, before units spawn"""
	if not enemy_stats.is_boss:
		return

	# Check if container already exists
	if get_node_or_null("BossHealthBarContainer"):
		return

	# Get boss theme colors based on boss type
	var boss_color: Color

	match GameState.main_round:
		4:  # Ashfang - Fire/Orange theme
			boss_color = Color(1.0, 0.6, 0.2)  # Orange
		8:  # Dread Admiral Brine - Cyan/Water theme
			boss_color = Color(0.3, 0.9, 0.9)  # Cyan
		12:  # The Gravebinder - Purple/Death theme
			boss_color = Color(0.7, 0.5, 0.9)  # Purple
		_:
			boss_color = Color.RED

	# Create container for the entire boss UI
	var container = Control.new()
	container.position = Vector2(740, 70)
	container.size = Vector2(900, 120)

	# Add boss name label (right-aligned)
	var boss_name_label = Label.new()
	boss_name_label.text = (enemy_stats.boss_name if enemy_stats.boss_name else "BOSS").to_upper()
	boss_name_label.position = Vector2(0, 10)
	boss_name_label.size = Vector2(900, 40)
	boss_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	GameState.apply_font_to_label(boss_name_label)
	boss_name_label.add_theme_font_size_override("font_size", 42)
	boss_name_label.add_theme_color_override("font_color", boss_color)
	boss_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	boss_name_label.add_theme_constant_override("outline_size", 4)
	container.add_child(boss_name_label)

	# Add boss effect description (right-aligned)
	var effect_label = Label.new()
	if boss_effect_manager:
		effect_label.text = boss_effect_manager.get_boss_effect_description()
	else:
		effect_label.text = "No effect"
	effect_label.position = Vector2(0, 55)
	effect_label.size = Vector2(900, 30)
	effect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	GameState.apply_font_to_label(effect_label)
	effect_label.add_theme_font_size_override("font_size", 20)
	effect_label.add_theme_color_override("font_color", boss_color.lightened(0.3))
	effect_label.add_theme_color_override("font_outline_color", Color.BLACK)
	effect_label.add_theme_constant_override("outline_size", 3)
	effect_label.add_theme_constant_override("line_spacing", -5)
	container.add_child(effect_label)

	# Add to scene
	add_child(container)
	container.name = "BossHealthBarContainer"

func show_boss_intro() -> void:
	$Ambience.stop()
	# Safeguards: require overlay nodes; if missing, fall back
	if boss_intro == null or intro_texrect == null:
		return

	# Fallback: allow unassigned assets by loading defaults
	if boss_intro_image == null:
		var intro_path = ""
		match GameState.main_round:
			4:
				intro_path = "res://assets/backgrounds/00_boss_intro.png"
			8:
				intro_path = "res://assets/backgrounds/10_boss_intro.png"
			12:
				intro_path = "res://assets/backgrounds/20_boss_intro.png"
		
		var tex: Texture2D = load(intro_path)
		if tex:
			boss_intro_image = tex

	# If we still don't have an image, skip the intro gracefully
	if boss_intro_image == null:
		return


	# Set image and fade in
	intro_texrect.texture = boss_intro_image
	boss_intro.visible = true
	boss_intro.modulate.a = 0.0
	var t_in = create_tween()
	t_in.tween_property(boss_intro, "modulate:a", 1.0, boss_intro_fade_in)
	await t_in.finished

	# Music is already loaded by _load_fight_music(), no need to swap here
	
	# Hold, then fade out
	await get_tree().create_timer(boss_intro_hold).timeout
	var t_out = create_tween()
	t_out.tween_property(boss_intro, "modulate:a", 0.0, boss_intro_fade_out)
	await t_out.finished
	boss_intro.visible = false

func _show_objective_message() -> CanvasLayer:
	"""Show objective message bar and wait for user click to continue. Returns the message layer for later updates."""

	# Create canvas layer for the message
	var message_layer = CanvasLayer.new()
	message_layer.name = "ObjectiveMessageLayer"
	message_layer.layer = 100  # High layer to be on top

	# Create semi-transparent black bar
	var bar = ColorRect.new()
	bar.name = "ObjectiveBar"
	bar.color = Color(0, 0, 0, 0.7)  # Semi-transparent black
	bar.size = Vector2(1920, 150)
	bar.position = Vector2(0, 465)  # Center vertically (1080/2 - 150/2)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Let clicks pass through to click catcher
	
	# Create objective text
	var label = Label.new()
	label.name = "ObjectiveLabel"
	label.text = "Defeat all the enemy cards to win"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = Vector2(1920, 150)
	label.position = Vector2(0, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 48)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 3)
	label.add_theme_constant_override("shadow_offset_y", 3)
	
	# Create "Click to continue" text
	var continue_label = Label.new()
	continue_label.name = "ContinueLabel"
	continue_label.text = "(Click to continue)"
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	continue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	continue_label.size = Vector2(1920, 40)
	continue_label.position = Vector2(0, 100)
	continue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(continue_label)
	continue_label.add_theme_font_size_override("font_size", 24)
	continue_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	continue_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	continue_label.add_theme_constant_override("shadow_offset_x", 2)
	continue_label.add_theme_constant_override("shadow_offset_y", 2)
	
	# Add pulsing animation to continue label
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(continue_label, "modulate:a", 0.3, 0.8)
	tween.tween_property(continue_label, "modulate:a", 1.0, 0.8)
	
	# Create a full-screen invisible click catcher to allow clicking anywhere
	var click_catcher = ColorRect.new()
	click_catcher.name = "ClickCatcher"
	click_catcher.color = Color(0, 0, 0, 0)  # Fully transparent
	click_catcher.size = Vector2(1920, 1080)
	click_catcher.position = Vector2.ZERO
	click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP  # Capture all clicks

	# Assemble the UI
	bar.add_child(label)
	bar.add_child(continue_label)
	message_layer.add_child(click_catcher)  # Add click catcher first (behind bar)
	message_layer.add_child(bar)
	add_child(message_layer)  # Add to ForestBoard instead of root

	# Wait for mouse click using input event
	await get_tree().process_frame  # Ensure UI is rendered

	# Wait for any mouse click anywhere on the screen
	click_catcher.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			# Signal that we can continue
			bar.set_meta("clicked", true)
	)

	# Wait until clicked
	while not bar.get_meta("clicked", false):
		if not is_inside_tree():
			return null  # Scene is being freed, exit safely
		await get_tree().process_frame

	return message_layer

func _show_objective_message_immediate() -> CanvasLayer:
	"""Show objective message bar immediately without waiting for click. Returns the message layer for later updates."""
	
	# Create canvas layer for the message
	var message_layer = CanvasLayer.new()
	message_layer.name = "ObjectiveMessageLayer"
	message_layer.layer = 100  # High layer to be on top
	
	# Create semi-transparent black bar
	var bar = ColorRect.new()
	bar.name = "ObjectiveBar"
	bar.color = Color(0, 0, 0, 0.7)  # Semi-transparent black
	bar.size = Vector2(1920, 150)
	bar.position = Vector2(0, 465)  # Center vertically (1080/2 - 150/2)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Let clicks pass through to click catcher
	
	# Create objective text
	var label = Label.new()
	label.name = "ObjectiveLabel"
	label.text = "Defeat all the enemy cards to win"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = Vector2(1920, 150)
	label.position = Vector2(0, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 48)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 3)
	label.add_theme_constant_override("shadow_offset_y", 3)
	
	# Create "Click to continue" text
	var continue_label = Label.new()
	continue_label.name = "ContinueLabel"
	continue_label.text = "(Click to continue)"
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	continue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	continue_label.size = Vector2(1920, 40)
	continue_label.position = Vector2(0, 100)
	continue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(continue_label)
	continue_label.add_theme_font_size_override("font_size", 24)
	continue_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	continue_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	continue_label.add_theme_constant_override("shadow_offset_x", 2)
	continue_label.add_theme_constant_override("shadow_offset_y", 2)
	
	# Add pulsing animation to continue label
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(continue_label, "modulate:a", 0.3, 0.8)
	tween.tween_property(continue_label, "modulate:a", 1.0, 0.8)
	
	# Store the tween reference in the bar so we can kill it later
	bar.set_meta("pulse_tween", tween)

	# Create a full-screen invisible click catcher to allow clicking anywhere
	var click_catcher = ColorRect.new()
	click_catcher.name = "ClickCatcher"
	click_catcher.color = Color(0, 0, 0, 0)  # Fully transparent
	click_catcher.size = Vector2(1920, 1080)
	click_catcher.position = Vector2.ZERO
	click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP  # Capture all clicks

	# Assemble the UI
	bar.add_child(label)
	bar.add_child(continue_label)
	message_layer.add_child(click_catcher)  # Add click catcher first (behind bar)
	message_layer.add_child(bar)
	add_child(message_layer)  # Add to ForestBoard instead of root

	# Setup click handler for anywhere on screen
	click_catcher.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			bar.set_meta("clicked", true)
	)

	return message_layer

func _wait_for_user_click(message_layer: CanvasLayer) -> void:
	"""Wait for user to click the message bar to continue"""
	if not message_layer or not is_instance_valid(message_layer):
		return
	
	var bar = message_layer.get_node_or_null("ObjectiveBar")
	if not bar:
		return
	
	# Wait until clicked
	while is_instance_valid(bar) and not bar.get_meta("clicked", false):
		if not is_inside_tree() or get_tree() == null:
			return  # Scene is being freed, exit safely
		await get_tree().process_frame
	
	# Check if bar is still valid and we're still in the tree after the loop
	if not is_instance_valid(bar) or not is_inside_tree() or get_tree() == null:
		return
	
	# Kill the pulsing tween
	var pulse_tween = bar.get_meta("pulse_tween", null)
	if pulse_tween and is_instance_valid(pulse_tween):
		pulse_tween.kill()
	
	# Clean up the continue label
	var continue_label = bar.get_node_or_null("ContinueLabel")
	if continue_label:
		continue_label.queue_free()
	
	# Move bar to top and return it for later updates
	var move_tween = create_tween()
	move_tween.tween_property(bar, "position:y", 20, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	# Shrink the bar height
	move_tween.parallel().tween_property(bar, "size:y", 80, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	# Update label size and font
	var obj_label = bar.get_node("ObjectiveLabel")
	move_tween.parallel().tween_property(obj_label, "size:y", 80, 0.3)
	move_tween.parallel().tween_callback(func():
		obj_label.add_theme_font_size_override("font_size", 32)
	)
	
	await move_tween.finished
	
	# Disable mouse filter since we don't need clicks anymore
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _update_message_bar(message_layer: CanvasLayer, new_text: String) -> void:
	"""Update the message bar text"""
	if not message_layer or not is_instance_valid(message_layer):
		return
	
	var bar = message_layer.get_node_or_null("ObjectiveBar")
	if not bar:
		return
	
	var label = bar.get_node_or_null("ObjectiveLabel")
	if label:
		label.text = new_text

func _run_setup_phase() -> void:
	"""Run the setup phase where unit abilities trigger sequentially from left to right"""
	# Create message bar for setup phase
	message_bar = _create_setup_message_bar("Player Setup Phase")
	
	# Wait a frame to ensure everything is ready
	await get_tree().process_frame
	
	# Prepare all units for combat (from start_combat)
	await _prepare_units_for_combat()

	# Apply family bonuses to all player units before combat starts
	await _apply_family_bonuses()

	# Trigger boss effects for round start
	if boss_effect_manager:
		boss_effect_manager.on_combat_round_start(player_area, enemy_area)
	
	# Process player units from left to right
	await _trigger_abilities_left_to_right(player_area, enemy_area, player_area)
	
	# Update message for enemy setup
	_update_message_bar(message_bar, "Enemy Setup Phase")
	await get_tree().create_timer(1.5 / GameState.combat_setup_speed).timeout
	
	# Process enemy units from left to right
	await _trigger_abilities_left_to_right(enemy_area, player_area, enemy_area)
	
	# Clean up the message bar
	if message_bar and is_instance_valid(message_bar):
		message_bar.queue_free()

func _trigger_abilities_left_to_right(unit_area: PlayArea, target_area: PlayArea, friendly_area: PlayArea) -> void:
	"""Trigger on_combat_start abilities for units from left to right"""
	# Skip hand_area - only process player_area and enemy_area
	if unit_area == hand_area:
		return

	# Get all units sorted by position (left to right)
	var sorted_positions = []
	for tile in unit_area.unit_grid.units.keys():
		var unit = unit_area.unit_grid.units[tile]
		if unit and unit.stats and unit.stats.health > 0:
			sorted_positions.append({"tile": tile, "unit": unit})
	
	# Sort by x position (left to right), then y position (top to bottom)
	sorted_positions.sort_custom(func(a, b):
		if a["tile"].x == b["tile"].x:
			return a["tile"].y < b["tile"].y
		return a["tile"].x < b["tile"].x
	)
	
	# Trigger abilities one by one
	for entry in sorted_positions:
		var unit = entry["unit"]
		if unit and is_instance_valid(unit) and unit.has_method("on_combat_start"):
			# Trigger the ability
			unit.call("on_combat_start", target_area, friendly_area)
			# Wait a moment to let the ability play out
			await get_tree().create_timer(2.0 / GameState.combat_setup_speed).timeout

func _create_setup_message_bar(message_text: String) -> CanvasLayer:
	"""Create a message bar at the top showing setup phase"""
	
	# Create canvas layer for the message
	var message_layer = CanvasLayer.new()
	message_layer.name = "SetupMessageLayer"
	message_layer.layer = 100
	
	# Create semi-transparent black bar at the top
	var bar = ColorRect.new()
	bar.name = "ObjectiveBar"
	bar.color = Color(0, 0, 0, 0.7)
	bar.size = Vector2(1920, 80)
	bar.position = Vector2(0, 20)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Create label
	var label = Label.new()
	label.name = "ObjectiveLabel"
	label.text = message_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = Vector2(1920, 80)
	label.position = Vector2(0, 0)
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 3)
	label.add_theme_constant_override("shadow_offset_y", 3)
	
	bar.add_child(label)
	message_layer.add_child(bar)
	add_child(message_layer)  # Add to ForestBoard instead of root
	
	return message_layer

func _show_setup_complete_message() -> void:
	"""Show 'Setup Complete' message and wait for user click"""

	# Create canvas layer for the message
	var message_layer = CanvasLayer.new()
	message_layer.name = "SetupCompleteLayer"
	message_layer.layer = 100

	# Create semi-transparent black bar in the center
	var bar = ColorRect.new()
	bar.name = "CompleteBar"
	bar.color = Color(0, 0, 0, 0.7)
	bar.size = Vector2(1920, 150)
	bar.position = Vector2(0, 465)  # Center vertically
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Let clicks pass through to click catcher
	
	# Create main text
	var label = Label.new()
	label.name = "CompleteLabel"
	label.text = "Setup Complete"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = Vector2(1920, 150)
	label.position = Vector2(0, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 48)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 3)
	label.add_theme_constant_override("shadow_offset_y", 3)
	
	# Create "Click to begin combat" text
	var continue_label = Label.new()
	continue_label.name = "ContinueLabel"
	continue_label.text = "(Click to begin combat)"
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	continue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	continue_label.size = Vector2(1920, 40)
	continue_label.position = Vector2(0, 100)
	continue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(continue_label)
	continue_label.add_theme_font_size_override("font_size", 24)
	continue_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	continue_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	continue_label.add_theme_constant_override("shadow_offset_x", 2)
	continue_label.add_theme_constant_override("shadow_offset_y", 2)
	
	# Add pulsing animation
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(continue_label, "modulate:a", 0.3, 0.8)
	tween.tween_property(continue_label, "modulate:a", 1.0, 0.8)

	# Create a full-screen invisible click catcher to allow clicking anywhere
	var click_catcher = ColorRect.new()
	click_catcher.name = "ClickCatcher"
	click_catcher.color = Color(0, 0, 0, 0)  # Fully transparent
	click_catcher.size = Vector2(1920, 1080)
	click_catcher.position = Vector2.ZERO
	click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP  # Capture all clicks

	# Assemble UI
	bar.add_child(label)
	bar.add_child(continue_label)
	message_layer.add_child(click_catcher)  # Add click catcher first (behind bar)
	message_layer.add_child(bar)
	add_child(message_layer)  # Add to ForestBoard instead of root

	# Wait for click
	await get_tree().process_frame

	# Wait for any mouse click anywhere on the screen
	click_catcher.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			bar.set_meta("clicked", true)
	)

	while not bar.get_meta("clicked", false):
		if not is_inside_tree():
			return  # Scene is being freed, exit safely
		await get_tree().process_frame

	# Clean up
	tween.kill()
	message_layer.queue_free()

func _coin_flip_who_goes_first() -> void:
	"""Flip a coin to determine who attacks first, display result and wait for user input"""

	# Check if all enemy units have 0 attack (stunned)
	var all_enemies_stunned = true
	for tile in enemy_area.unit_grid.units.keys():
		var unit = enemy_area.unit_grid.units[tile]
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.attack > 0:
			all_enemies_stunned = false
			break

	# If all enemies are stunned, player always goes first
	if all_enemies_stunned:
		first_attacker = "player"
	else:
		# Randomly determine who goes first
		first_attacker = "player" if randf() > 0.5 else "enemy"

	# Create canvas layer for the coin flip message
	var message_layer = CanvasLayer.new()
	message_layer.name = "CoinFlipLayer"
	message_layer.layer = 100

	# Create semi-transparent black bar (same position as setup phase messages)
	var bar = ColorRect.new()
	bar.name = "CoinFlipBar"
	bar.color = Color(0, 0, 0, 0.7)
	bar.size = Vector2(1920, 110)
	bar.position = Vector2(0, 20)  # Same as setup phase messages
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Let clicks pass through to click catcher

	# Create main text showing result (in the bar)
	var result_label = Label.new()
	result_label.name = "ResultLabel"
	result_label.text = ""  # Will be set after animation
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result_label.size = Vector2(1920, 70)
	result_label.position = Vector2(0, 0)
	result_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(result_label)
	result_label.add_theme_font_size_override("font_size", 32)
	result_label.add_theme_color_override("font_color", Color.WHITE)
	result_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	result_label.add_theme_constant_override("shadow_offset_x", 3)
	result_label.add_theme_constant_override("shadow_offset_y", 3)
	result_label.modulate.a = 0.0  # Start invisible

	# Create "Click to continue" text (inside the bar, below result)
	var continue_label = Label.new()
	continue_label.name = "ContinueLabel"
	continue_label.text = "(Click to continue)"
	continue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	continue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	continue_label.size = Vector2(1920, 40)
	continue_label.position = Vector2(0, 70)
	continue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	GameState.apply_font_to_label(continue_label)
	continue_label.add_theme_font_size_override("font_size", 20)
	continue_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	continue_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	continue_label.add_theme_constant_override("shadow_offset_x", 2)
	continue_label.add_theme_constant_override("shadow_offset_y", 2)
	continue_label.modulate.a = 0.0  # Start invisible

	# Create coin sprite in center of screen (separate from bar)
	var coin_sprite = Sprite2D.new()
	coin_sprite.name = "Coin"
	coin_sprite.texture = load("res://assets/miscellaneous/coinflip_placeholder.png")
	coin_sprite.position = Vector2(960, 540)  # Center of screen
	coin_sprite.scale = Vector2(6.0, 6.0)  # Much bigger
	coin_sprite.z_index = 10  # Above everything

	# Create a full-screen invisible click catcher
	var click_catcher = ColorRect.new()
	click_catcher.name = "ClickCatcher"
	click_catcher.color = Color(0, 0, 0, 0)  # Fully transparent
	click_catcher.size = Vector2(1920, 1080)
	click_catcher.position = Vector2.ZERO
	click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP

	# Assemble UI
	bar.add_child(result_label)
	bar.add_child(continue_label)  # Inside bar
	message_layer.add_child(click_catcher)
	message_layer.add_child(bar)
	message_layer.add_child(coin_sprite)  # Coin separate from bar, in center
	add_child(message_layer)

	# Play coinflip sound
	var coinflip_sound = AudioStreamPlayer.new()
	coinflip_sound.stream = load("res://assets/sfx/headtails.mp3")
	coinflip_sound.volume_db = -10.0  # Lower volume for sfx
	add_child(coinflip_sound)
	coinflip_sound.play()
	coinflip_sound.finished.connect(coinflip_sound.queue_free)

	# Animate coin flip (rotate multiple times and scale for effect)
	var flip_tween = create_tween()
	flip_tween.set_parallel(true)
	flip_tween.tween_property(coin_sprite, "rotation", PI * 6, 1.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	flip_tween.tween_property(coin_sprite, "scale:y", 0.3, 0.75).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	flip_tween.tween_property(coin_sprite, "scale:y", 6.0, 0.75).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE).set_delay(0.75)
	await flip_tween.finished

	# Change coin texture to show result (heads = player, tails = enemy)
	coin_sprite.texture = load("res://assets/miscellaneous/coinflip_heads.png") if first_attacker == "player" else load("res://assets/miscellaneous/coinflip_tails.png")
	coin_sprite.rotation = 0  # Reset rotation

	# Show result text
	var winner_text = "You" if first_attacker == "player" else "Enemy"
	result_label.text = "%s attack first!" % winner_text

	# Fade in result text
	var fade_tween = create_tween()
	fade_tween.set_parallel(true)
	fade_tween.tween_property(result_label, "modulate:a", 1.0, 0.5)
	fade_tween.tween_property(continue_label, "modulate:a", 1.0, 0.5)
	await fade_tween.finished

	# Add pulsing animation to continue label
	var pulse_tween = create_tween()
	pulse_tween.set_loops()
	pulse_tween.tween_property(continue_label, "modulate:a", 0.3, 0.8)
	pulse_tween.tween_property(continue_label, "modulate:a", 1.0, 0.8)

	# Wait for click
	await get_tree().process_frame

	click_catcher.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			bar.set_meta("clicked", true)
	)

	while not bar.get_meta("clicked", false):
		if not is_inside_tree():
			return  # Scene is being freed, exit safely
		await get_tree().process_frame

	# Clean up
	pulse_tween.kill()
	message_layer.queue_free()

func _set_enemy_avatar() -> void:
	if enemy_stats and enemy_stats.skin and enemy_avatar_display:
		enemy_avatar_display.texture = enemy_stats.skin

func _set_background_for_round() -> void:
	# Assuming you have a background node in your scene
	var background_node = $Visuals/Background  # Adjust the path to your background node
	
	match GameState.main_round:
		1:
			background_node.texture = preload("res://assets/backgrounds/stages/00_Forest_board.png")
		2:
			background_node.texture = preload("res://assets/backgrounds/stages/10_Grave_Hollow.png")
		3:
			background_node.texture = preload("res://assets/backgrounds/stages/20_Scorched_Gate.png")
		4:
			background_node.texture = preload("res://assets/backgrounds/stages/30_Ashfangs_Keep.png")
		5:
			background_node.texture = preload("res://assets/backgrounds/stages/00_Forest_board_b.png")
		6:
			background_node.texture = preload("res://assets/backgrounds/stages/10_Grave_Hollow_b.png")
		7:
			background_node.texture = preload("res://assets/backgrounds/stages/20_Scorched_Gate_b.png")
		8:
			background_node.texture = preload("res://assets/backgrounds/stages/30_Ashfangs_Keep_b.png")
		9:
			background_node.texture = preload("res://assets/backgrounds/stages/00_Forest_board_r.png")
		10:
			background_node.texture = preload("res://assets/backgrounds/stages/10_Grave_Hollow_r.png")
		11:
			background_node.texture = preload("res://assets/backgrounds/stages/20_Scorched_Gate_r.png")
		12:
			background_node.texture = preload("res://assets/backgrounds/stages/30_Ashfangs_Keep_r.png")

func _load_fight_music() -> void:
	if not music:
		return

	# Stop any existing music first
	if music.playing:
		music.stop()

	# Calculate area (1, 2, or 3) and fight number (1-4) based on main_round
	# Rounds 1-4 = Area 1, Rounds 5-8 = Area 2, Rounds 9-12 = Area 3
	# Calculate area (1, 2, or 3) and ensure integer result (use float division then cast)
	var area = int(((GameState.main_round - 1) / 4.0) + 1)
	var fight = ((GameState.main_round - 1) % 4) + 1

	# Build the music file path
	var music_path = "res://assets/sfx/music/%d-%d.mp3" % [area, fight]

	# Try to load the music file
	if ResourceLoader.exists(music_path):
		var music_stream = load(music_path)
		if music_stream:
			music.stream = music_stream

			# Make boss music loop (rounds 4, 8, 12)
			if GameState.main_round == 4 or GameState.main_round == 8 or GameState.main_round == 12:
				if music_stream is AudioStreamMP3:
					music_stream.loop = true
				elif music_stream is AudioStreamWAV:
					music_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD

			# Fade in the fight music
			music.volume_db = -80.0
			music.play()
			var fade_in = create_tween()
			fade_in.tween_property(music, "volume_db", 0.0, 1.0)
	# else block removed after print cleanup

func _spawn_units(units_data: Array, play_area: PlayArea) -> void:
	for unit_data in units_data:
		var stats = unit_data["stats"]
		var tile = unit_data["tile"]
		
		# Clean up any persistent Golem aura effects from saved stats
		if stats.has_meta("golem_aura_active"):
			var original_attack = stats.get_meta("golem_original_attack")
			var original_health = stats.get_meta("golem_original_health")
			
			# Restore original stats
			stats.attack = original_attack
			stats.health = original_health
			
			# Clean up metadata
			stats.remove_meta("golem_aura_active")
			stats.remove_meta("golem_original_attack")
			stats.remove_meta("golem_original_health")
		
		var unit_scene = stats.unit_scene if stats.unit_scene else preload("res://scenes/unit/unit.tscn")
		var unit = unit_scene.instantiate()
		play_area.unit_grid.add_child(unit)
		play_area.unit_grid.add_unit(tile, unit)
		unit.global_position = play_area.get_global_from_tile(tile)
		unit.stats = stats.duplicate()

		# Hide shop coin for player units in combat (they shouldn't show gold cost)
		if unit.shop_coin:
			unit.shop_coin.visible = false

		# Initialize max_health_reached to current health
		unit.max_health_reached = unit.stats.health
	
	# After all units are spawned, refresh Golem auras (for player units, not enemies)
	await get_tree().process_frame  # Wait one frame for units to be fully initialized
	if play_area != enemy_area:  # Apply auras for player units but not enemies
		for unit in play_area.unit_grid.units.values():
			if unit and is_instance_valid(unit) and unit is GolemUnit:
				unit.update_aura(play_area)

func _spawn_enemy_units() -> void:
	for i in range(enemy_stats.units.size()):
		var unit_scene = enemy_stats.units[i]
		var tile = Vector2i(i, 0)
		var unit = unit_scene.instantiate()
		enemy_area.unit_grid.add_child(unit)
		enemy_area.unit_grid.add_unit(tile, unit)
		unit.global_position = enemy_area.get_global_from_tile(tile)
		if i < enemy_stats.unit_stats.size() and enemy_stats.unit_stats[i]:
			unit.stats = enemy_stats.unit_stats[i].duplicate()
		else:
			unit.stats = null

		# Hide the gem for enemy units
		if unit.has_node("Gem"):
			unit.get_node("Gem").visible = false

		# Hide shop coin for enemy units (they shouldn't show gold cost)
		if unit.shop_coin:
			unit.shop_coin.visible = false

	# Set boss unit reference if this is a boss fight
	if boss_effect_manager and enemy_stats.is_boss:
		boss_effect_manager.set_boss_unit(enemy_area)

	# Create boss health bar if this is a boss fight
	if enemy_stats.is_boss:
		_create_boss_health_bar()

# Sequential spawning function for player units
func _spawn_units_sequential(units_data: Array, play_area: PlayArea) -> void:
	# Sort units by tile position (left to right, top to bottom)
	var sorted_units = units_data.duplicate()
	sorted_units.sort_custom(func(a, b): 
		if a["tile"].x == b["tile"].x:
			return a["tile"].y < b["tile"].y
		return a["tile"].x < b["tile"].x
	)
	
	for unit_data in sorted_units:
		var stats = unit_data["stats"]
		var tile = unit_data["tile"]
		
		# Clean up any persistent Golem aura effects from saved stats
		if stats.has_meta("golem_aura_active"):
			var original_attack = stats.get_meta("golem_original_attack")
			var original_health = stats.get_meta("golem_original_health")
			
			# Restore original stats
			stats.attack = original_attack
			stats.health = original_health
			
			# Clean up metadata
			stats.remove_meta("golem_aura_active")
			stats.remove_meta("golem_original_attack")
			stats.remove_meta("golem_original_health")
		
		var unit_scene = stats.unit_scene if stats.unit_scene else preload("res://scenes/unit/unit.tscn")
		var unit = unit_scene.instantiate()
		play_area.unit_grid.add_child(unit)
		play_area.unit_grid.add_unit(tile, unit)
		
		# Set stats BEFORE animation so the visual is correct during the tween
		unit.stats = stats.duplicate()
		unit.max_health_reached = unit.stats.health

		# Hide shop coin for player units in combat (they shouldn't show gold cost)
		if unit.shop_coin:
			unit.shop_coin.visible = false

		# Get the target position on the board
		var target_position = play_area.get_global_from_tile(tile)
		
		# Get the player avatar position (Necromancer sprite)
		var start_position = Vector2(138, 954)
		
		# Start small and at the avatar position
		unit.global_position = start_position
		unit.scale = Vector2(0.1, 0.1)
		unit.modulate.a = 0.5
		
		# Animate to the board position (apply speed multiplier)
		var tween = create_tween()
		tween.set_parallel(true)
		tween.tween_property(unit, "global_position", target_position, 0.4 / GameState.combat_setup_speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(unit, "scale", Vector2(1.0, 1.0), 0.4 / GameState.combat_setup_speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(unit, "modulate:a", 1.0, 0.2 / GameState.combat_setup_speed)
		
		await tween.finished
		
		# Play the place sound
		if has_node("UnitMover/Place"):
			$UnitMover/Place.play()

		# Wait a brief moment before spawning the next unit
		await get_tree().create_timer(0.15 / GameState.combat_setup_speed).timeout

	# After all units are spawned, refresh Golem auras (for player units, not enemies)
	await get_tree().process_frame  # Wait one frame for units to be fully initialized
	if play_area != enemy_area:  # Apply auras for player units but not enemies
		for unit in play_area.unit_grid.units.values():
			if unit and is_instance_valid(unit) and unit is GolemUnit:
				unit.update_aura(play_area)
	
	# Start pulsing icons for units with active effects
	for unit in play_area.unit_grid.units.values():
		if unit and is_instance_valid(unit):
			_start_active_effect_pulses(unit)

# Sequential spawning function for enemy units
func _spawn_enemy_units_sequential() -> void:
	for i in range(enemy_stats.units.size()):
		var unit_scene = enemy_stats.units[i]
		var tile = Vector2i(i, 0)
		var unit = unit_scene.instantiate()
		enemy_area.unit_grid.add_child(unit)
		enemy_area.unit_grid.add_unit(tile, unit)
		
		# Set stats BEFORE animation so the visual is correct during the tween
		if i < enemy_stats.unit_stats.size() and enemy_stats.unit_stats[i]:
			unit.set_stats(enemy_stats.unit_stats[i].duplicate())
		else:
			unit.stats = null
		
		# Hide the gem for enemy units
		if unit.has_node("Gem"):
			unit.get_node("Gem").visible = false

		# Hide shop coin for enemy units (they shouldn't show gold cost)
		if unit.shop_coin:
			unit.shop_coin.visible = false

		# Get the target position on the board
		var target_position = enemy_area.get_global_from_tile(tile)
		
		# Get the enemy avatar position (Goblin sprite)
		var start_position = Vector2(1779, 130)
		
		# Start small and at the avatar position
		unit.global_position = start_position
		unit.scale = Vector2(0.1, 0.1)
		unit.modulate.a = 0.5
		
		# Animate to the board position (apply speed multiplier)
		var tween = create_tween()
		tween.set_parallel(true)
		tween.tween_property(unit, "global_position", target_position, 0.4 / GameState.combat_setup_speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(unit, "scale", Vector2(1.0, 1.0), 0.4 / GameState.combat_setup_speed).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(unit, "modulate:a", 1.0, 0.2 / GameState.combat_setup_speed)
		
		await tween.finished
		
		# Play the place sound
		if has_node("UnitMover/Place"):
			$UnitMover/Place.play()

		# Wait a brief moment before spawning the next unit
		await get_tree().create_timer(0.15 / GameState.combat_setup_speed).timeout

	# Set boss unit reference if this is a boss fight
	if boss_effect_manager and enemy_stats.is_boss:
		boss_effect_manager.set_boss_unit(enemy_area)

	# Create boss health bar if this is a boss fight
	if enemy_stats.is_boss:
		_create_boss_health_bar()

		# Note: Boss mechanics (berserk/drowning) are now activated AFTER setup phase
		# to prevent them from blocking setup phase damage

func _create_boss_health_bar() -> void:
	# Calculate total boss health
	boss_max_health = 0
	boss_current_health = 0
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats:
			boss_max_health += unit.stats.health
			boss_current_health += unit.stats.health

	# Check if UI already exists (created early after intro)
	if get_node_or_null("BossHealthBarContainer"):
		return  # UI already created, don't duplicate

	# Reset boss mechanic states
	boss_berserk_triggered = false
	boss_is_berserk = false
	boss_frenzied_unit = null
	boss_drowning_triggered = false
	boss_is_drowning = false
	boss_resurrection_triggered = false
	boss_resurrected = false
	original_boss_units.clear()

func _update_boss_health() -> void:
	if not enemy_stats.is_boss:
		return

	# Calculate current total boss health
	boss_current_health = 0
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			boss_current_health += unit.stats.health

	# Check for boss-specific triggers at 50% HP
	if boss_current_health <= boss_max_health / 2.0:
		# Boss 1 (Round 4) - Frenzy already active from start, no 50% trigger
		# Boss 2 (Round 8) - Drowning already active from start, no 50% trigger
		pass

func _trigger_boss_berserk() -> void:
	boss_berserk_triggered = true
	boss_is_berserk = true

	# Collect all living boss units
	var living_boss_units: Array[Unit] = []
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			living_boss_units.append(unit)
			# Mark all boss units as berserk for special ability immunity AND double attack
			unit.stats.set_meta("is_berserk_boss", true)
			unit.stats.set_meta("is_frenzied", true)

	print("Boss FRENZY activated! All %d cards are now frenzied!" % living_boss_units.size())

func _trigger_boss_drowning() -> void:
	boss_drowning_triggered = true
	boss_is_drowning = true

	# Mark all living boss units with drowning status
	var living_boss_units: Array[Unit] = []
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			living_boss_units.append(unit)
			# Mark all boss units as drowning
			unit.stats.set_meta("is_drowning", true)

	print("Boss DROWNING activated! All %d cards cause drowning damage!" % living_boss_units.size())

func _apply_drowning_damage() -> void:
	"""Apply 2 drowning damage to all living player units"""
	var drowned_units: Array[Unit] = []

	# Collect all living player units
	for unit in player_area.unit_grid.units.values():
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
			drowned_units.append(unit)

	if drowned_units.size() == 0:
		return

	print("🌊 DROWNING! %d cards take 2 damage from the rising waters" % drowned_units.size())


	# Blue water flash effect
	var water_flash = ColorRect.new()
	water_flash.color = Color(0, 0.6, 1, 0.3)
	water_flash.size = Vector2(1920, 1080)
	water_flash.position = Vector2.ZERO
	add_child(water_flash)

	var flash_tween = create_tween()
	flash_tween.tween_property(water_flash, "modulate:a", 0, 0.4)
	flash_tween.tween_callback(water_flash.queue_free)

	# Apply damage and visual effects to each unit
	for unit in drowned_units:
		# Apply 2 drowning damage
		unit.stats.health -= 2

		# Update unit display
		unit.set_stats(unit.stats)
		if unit.has_method("refresh_stats_display"):
			unit.refresh_stats_display()

		# Show damage effect with water/drowning theme
		if unit.has_method("show_debuff_effect"):
			unit.show_debuff_effect(0, 2)  # 0 attack, 2 health damage

		# Play water/drowning sound effect if available
		if unit.has_node("Debuff"):
			unit.get_node("Debuff").play()

	# Brief pause to see the drowning damage
	await get_tree().create_timer(0.6).timeout

	# Check for units that died from drowning and handle their deaths
	for unit in drowned_units:
		if is_instance_valid(unit) and unit.stats and unit.stats.health <= 0:
			await _handle_unit_death(unit, null)  # null = no killer (drowned)

func _store_original_boss_units() -> void:
	"""Store the original boss units for Boss 3 resurrection mechanic"""
	original_boss_units.clear()

	for tile in enemy_area.unit_grid.units.keys():
		var unit = enemy_area.unit_grid.units[tile]
		if unit and unit.stats:
			# Store a copy of the unit data
			var unit_data = {
				"tile": tile,
				"stats": unit.stats.duplicate(),  # Duplicate the stats resource
				"unit_scene": unit.scene_file_path
			}
			original_boss_units.append(unit_data)

	print("💀 BOSS 3: Stored %d units for resurrection" % original_boss_units.size())

func _trigger_boss_resurrection() -> void:
	"""Boss 3 resurrection: Show fake victory, glitch out, respawn units"""
	boss_resurrection_triggered = true
	showing_fake_victory = true  # Prevent scene transition

	print("💀 BOSS 3: Triggering resurrection sequence!")

	# Play victory sound for fake-out
	$Win.play()

	# Load the actual reward UI scene
	var reward_ui_scene = preload("res://scenes/rewards/reward_ui.tscn")
	var reward_ui = reward_ui_scene.instantiate()

	# Set the text
	reward_ui.get_node("Title").text = "Victory!"
	reward_ui.get_node("Description").text = "Proceeding to next challenge..."

	var next_button = reward_ui.get_node("NextButton")
	if next_button:
		# Disconnect the signal so clicking does nothing
		if next_button.is_connected("pressed", Callable(reward_ui, "_on_close_button_pressed")):
			next_button.disconnect("pressed", Callable(reward_ui, "_on_close_button_pressed"))
		next_button.disabled = true
		next_button.mouse_filter = Control.MOUSE_FILTER_IGNORE

	$OverlayLayer/Dimmer.visible = true
	$OverlayLayer.add_child(reward_ui)

	# Don't connect to _on_reward_ui_closed - we'll handle it manually
	# This prevents automatic scene transition

	await get_tree().create_timer(2.0).timeout

	# GLITCH EFFECT START
	print("💀 BOSS 3: GLITCH SEQUENCE!")

	# Play boss laugh sound
	var laugh_sound = AudioStreamPlayer.new()
	laugh_sound.stream = load("res://assets/sfx/3-4_laugh.mp3")
	laugh_sound.volume_db = -10.0  # Lower volume for sfx
	add_child(laugh_sound)
	laugh_sound.play()
	laugh_sound.finished.connect(laugh_sound.queue_free)

	# Glitch the reward UI (check if still valid)
	if reward_ui and is_instance_valid(reward_ui):
		for i in range(5):
			reward_ui.position.x = randf_range(-30, 30)
			reward_ui.position.y = randf_range(-20, 20)
			reward_ui.modulate = Color(randf(), randf(), randf(), 1.0)
			await get_tree().create_timer(0.1).timeout

	# Rapid color flashing
	for i in range(8):
		var glitch_flash = ColorRect.new()
		glitch_flash.color = Color(randf(), randf(), randf(), 0.7)
		glitch_flash.size = Vector2(1920, 1080)
		glitch_flash.position = Vector2.ZERO
		glitch_flash.z_index = 300
		add_child(glitch_flash)

		var glitch_tween = create_tween()
		glitch_tween.tween_property(glitch_flash, "modulate:a", 0, 0.1)
		glitch_tween.tween_callback(glitch_flash.queue_free)

		await get_tree().create_timer(0.15).timeout

	# Camera shake
	if camera_shake and camera_shake.has_method("shake"):
		camera_shake.shake(20.0, 0.5, 10)

	# Big red flash
	var red_flash = ColorRect.new()
	red_flash.color = Color(0.5, 0, 0, 0.8)
	red_flash.size = Vector2(1920, 1080)
	red_flash.position = Vector2.ZERO
	red_flash.z_index = 300
	add_child(red_flash)

	var red_tween = create_tween()
	red_tween.tween_property(red_flash, "modulate:a", 0, 0.5)
	red_tween.tween_callback(red_flash.queue_free)

	# Fade out and remove the reward UI
	var fade_out = create_tween()
	fade_out.tween_property(reward_ui, "modulate:a", 0.0, 0.3)
	await fade_out.finished
	# Check validity after await
	if is_instance_valid(reward_ui):
		reward_ui.queue_free()
	$OverlayLayer/Dimmer.visible = false

	await get_tree().create_timer(0.3).timeout

	# RESURRECTION: Respawn all boss units with tombstone effect
	_resurrect_boss_units()

	# Mark as resurrected so next defeat is real
	boss_resurrected = true

	# Reset boss health bar to full
	boss_current_health = 0
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			boss_current_health += unit.stats.health
	boss_max_health = boss_current_health

	print("💀 BOSS 3: Resurrection complete! Combat resumes...")

	# Clear the fake victory flag
	showing_fake_victory = false

	# Resume combat automatically
	await get_tree().create_timer(0.5).timeout
	start_combat()

func _resurrect_boss_units() -> void:
	"""Respawn all the original boss units"""
	print("💀 BOSS 3: Respawning %d cards..." % original_boss_units.size())

	for unit_data in original_boss_units:
		var tile = unit_data.tile
		var stats = unit_data.stats
		var unit_scene_path = unit_data.unit_scene

		# Load the unit scene
		var unit_scene = load(unit_scene_path)
		if not unit_scene:
			print("ERROR: Could not load unit scene: %s" % unit_scene_path)
			continue

		# Instantiate the unit
		var unit_instance = unit_scene.instantiate()

		# Add to scene tree first
		enemy_area.unit_grid.add_child(unit_instance)

		# Register unit at tile position
		enemy_area.unit_grid.add_unit(tile, unit_instance)

		# Set the global position
		unit_instance.global_position = enemy_area.get_global_from_tile(tile)

		# Set the stats (already duplicated, so fresh copy)
		unit_instance.set_stats(stats.duplicate())

		# Initialize max_health_reached
		unit_instance.max_health_reached = unit_instance.stats.health

		# Disable drag-and-drop for enemy units (they should never be draggable in combat)
		if unit_instance.has_node("DragAndDrop"):
			unit_instance.get_node("DragAndDrop").enabled = false

		# Spawn effect
		if unit_instance.has_node("Spawn"):
			unit_instance.get_node("Spawn").play()

		# Tombstone resurrection effect
		_show_tombstone_flash(unit_instance)

	print("💀 BOSS 3: All units resurrected!")

func _show_tombstone_flash(unit: Unit) -> void:
	"""Show a tombstone icon flash on a resurrected unit"""
	# Create tombstone icon
	var tombstone = Sprite2D.new()
	tombstone.texture = load("res://assets/icons/icon_tombstone.png")
	tombstone.centered = true
	tombstone.position = Vector2(100, 100)  # Center above unit portrait
	tombstone.scale = Vector2(6.0, 6.0)  # Much bigger tombstone
	tombstone.modulate.a = 0.0
	tombstone.z_index = 100
	unit.add_child(tombstone)

	# Flash animation
	var flash_tween = create_tween()
	flash_tween.set_parallel(true)

	# Fade in quickly
	flash_tween.tween_property(tombstone, "modulate:a", 1.0, 0.2)

	# Slight scale pulse
	flash_tween.tween_property(tombstone, "scale", Vector2(7.0, 7.0), 0.3)
	flash_tween.chain().tween_property(tombstone, "scale", Vector2(6.0, 6.0), 0.2)

	# Hold for a moment
	flash_tween.chain().tween_interval(0.5)

	# Fade out and float upward
	flash_tween.chain().set_parallel(true)
	flash_tween.tween_property(tombstone, "modulate:a", 0.0, 0.5)
	flash_tween.tween_property(tombstone, "position:y", 50, 0.5)

	# Clean up
	flash_tween.chain().tween_callback(tombstone.queue_free)

func get_living_unit_count(unit_grid) -> int:
	var count = 0
	for unit in unit_grid.units.values():
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
			count += 1
	return count

func show_reward_ui(title_text: String, description_text: String) -> void:
	$OverlayLayer/Dimmer.visible = true  # Show the dimmer
	var reward_ui_scene = preload("res://scenes/rewards/reward_ui.tscn")
	var reward_ui = reward_ui_scene.instantiate()
	$OverlayLayer.add_child(reward_ui)
	reward_ui.get_node("Title").text = title_text
	reward_ui.get_node("Description").text = description_text

	# Optionally, hide the dimmer when the reward UI is closed
	reward_ui.connect("tree_exited", Callable(self, "_on_reward_ui_closed"))

func _play_hp_loss_animation() -> void:
	# Create red flash overlay (blood effect)
	var flash = ColorRect.new()
	flash.color = Color(1, 0, 0, 0.6)  # Red with 60% opacity
	flash.size = Vector2(1920, 1080)
	flash.position = Vector2.ZERO
	flash.z_index = 150  # Above most UI elements
	add_child(flash)

	# Fade in flash quickly
	flash.modulate.a = 0.0
	var fade_in = create_tween()
	fade_in.tween_property(flash, "modulate:a", 1.0, 0.1)
	await fade_in.finished

	# Shake the screen hard
	camera_shake.shake(30.0, 0.5, 12)

	# Hold flash briefly
	await get_tree().create_timer(0.3).timeout

	# Fade out flash
	var fade_out = create_tween()
	fade_out.tween_property(flash, "modulate:a", 0.0, 0.4)
	await fade_out.finished

	# Clean up
	flash.queue_free()

# Tracks whether the last battle resulted in a win-like outcome
var _last_battle_was_win: bool = false

func _on_reward_ui_closed():
	# Ensure the node is still in the scene tree
	if not is_inside_tree():
		return

	# Don't process scene transitions during fake victory (boss resurrection)
	if showing_fake_victory:
		return

	# Ensure any global animation blocker is cleared so UI can accept input
	if GameState:
		GameState.clear_animation_block()	
	
	# Remove any combat input blocker that may be sitting above the overlay
	_remove_input_blocker()	
	
	# Let the dimmer pass mouse events to its children (reward UI)
	if $OverlayLayer and $OverlayLayer.has_node("Dimmer"):
		$OverlayLayer.get_node("Dimmer").mouse_filter = Control.MOUSE_FILTER_IGNORE

	

	$OverlayLayer/Dimmer.visible = false

	# Show map progression animation after winning (not on loss/retry) in main game
	if _last_battle_was_win and GameState.game_mode == GameState.GameMode.MAIN_GAME:
		var in_game_ui := get_node_or_null("inGameUI")
		if in_game_ui and in_game_ui.has_method("play_map_progression_animation"):
			# Temporarily block UI input while the overlay animation runs
			in_game_ui.mouse_filter = Control.MOUSE_FILTER_STOP
			in_game_ui.set_process_input(false)

			# Play animation with safety check
			if is_inside_tree():
				await in_game_ui.play_map_progression_animation()

			# Restore UI input if still valid
			if is_instance_valid(in_game_ui) and is_inside_tree():
				in_game_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
				in_game_ui.set_process_input(true)


	# Handle scene transition based on game mode
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		# In tutorial mode, advance the tutorial step safely.
		GameState.update_step()
		
		# After final fight (FIGHT_2), tutorial completion screen is already shown in combat ending
		# Just transition scenes based on which step we're at
		if GameState.current_step == GameState.GameStep.FIGHT_2:
			# Do nothing - tutorial completion screen handles everything
			pass
		# After first fight (FIGHT_1), go to shop
		elif GameState.current_step == GameState.GameStep.SHOP_2:
			call_deferred("change_scene", "res://scenes/board/board.tscn")
	elif GameState.game_mode == GameState.GameMode.MAIN_GAME:
		# Check if player is dead
		if player_stats.hearts <= 0:
			# Game Over - Reset game and go to main menu
			GameState.reset_state()  # Clear board/hand
			player_stats.hearts = 3  # Reset hearts
			player_stats.tokens = 4  # Reset tokens
			player_stats.changed.emit()
			call_deferred("change_scene", "res://scenes/main_menu/main_menu.tscn")
		# After fight, advance step first
		else:
			GameState.advance()
			# Check if game is complete after advancing
			if GameState.is_main_complete():
				# Victory! Return to main menu
				GameState.reset_state()
				player_stats.hearts = 3
				player_stats.tokens = 4
				player_stats.changed.emit()

				# Ensure scene is still valid before transition
				if is_inside_tree():
					call_deferred("change_scene", "res://scenes/main_menu/main_menu.tscn")
			else:
				# Continue to shop - ensure state is saved and scene is valid
				if is_inside_tree():
					# Add a small delay to ensure all cleanup is complete
					await get_tree().create_timer(0.1).timeout
					if is_inside_tree():
						call_deferred("change_scene", "res://scenes/board/board.tscn")

func _show_stats_screen(victory: bool, game_over: bool) -> void:
	# Stop all background music and ambience
	if has_node("Music"):
		$Music.stop()
	if has_node("Ambience"):
		$Ambience.stop()

	# Play appropriate sound based on outcome
	if victory:
		# Beat the game - play victory music
		var beat_sound = AudioStreamPlayer.new()
		beat_sound.stream = load("res://assets/sfx/beat_game.mp3")
		beat_sound.volume_db = -10  # Lower volume for sfx
		add_child(beat_sound)
		beat_sound.play()
		beat_sound.finished.connect(beat_sound.queue_free)
	elif game_over:
		# Lost the game (ran out of hearts) - play game over music
		var lost_sound = AudioStreamPlayer.new()
		lost_sound.stream = load("res://assets/sfx/lost_game.mp3")
		lost_sound.volume_db = -10  # Lower volume for sfx
		add_child(lost_sound)
		lost_sound.play()
		lost_sound.finished.connect(lost_sound.queue_free)

	# Load and display the stats screen
	var stats_screen_scene = preload("res://scenes/ui/stats_screen.tscn")
	var stats_screen = stats_screen_scene.instantiate()
	$OverlayLayer.add_child(stats_screen)

	# Get stats from tracker
	var stats_data = {}
	if GameState.stats_tracker:
		stats_data = GameState.stats_tracker.get_stats_summary()

	# Display the stats
	stats_screen.display_stats(stats_data, victory, game_over)

	# Connect signals
	stats_screen.continue_pressed.connect(_on_stats_continue)
	stats_screen.main_menu_pressed.connect(_on_stats_main_menu)

func _show_tutorial_completion_screen() -> void:
	# Stop all background music and ambience
	if has_node("Music"):
		$Music.stop()
	if has_node("Ambience"):
		$Ambience.stop()
	
	$Win.play()
	
	# Load and display the stats screen for tutorial completion
	var stats_screen_scene = preload("res://scenes/ui/stats_screen.tscn")
	var stats_screen = stats_screen_scene.instantiate()
	$OverlayLayer.add_child(stats_screen)
	
	# Get stats from tracker
	var stats_data = {}
	if GameState.stats_tracker:
		stats_data = GameState.stats_tracker.get_stats_summary()
	
	# Display the stats - use victory=true, game_over=false like a normal win
	stats_screen.display_stats(stats_data, true, false)
	
	# Override the title for tutorial
	await get_tree().process_frame  # Wait for the scene to be ready
	if stats_screen.has_node("Panel/Title"):
		var title_node = stats_screen.get_node("Panel/Title")
		title_node.text = "TUTORIAL COMPLETE!"
		title_node.add_theme_color_override("font_color", Color(1.0, 0.84, 0.0))
	
	if stats_screen.has_node("Panel/ButtonContainer/MainMenuButton"):
		stats_screen.get_node("Panel/ButtonContainer/MainMenuButton").text = "Main Menu"
	
	# Connect signals for tutorial completion - use main menu button to either start run or go to menu
	# We'll repurpose the main_menu signal to start a run, and add a second button for actual main menu
	stats_screen.main_menu_pressed.connect(_on_tutorial_main_menu)

func _on_stats_continue() -> void:
	# Same behavior as the old reward UI close
	_on_reward_ui_closed()

func _on_stats_main_menu() -> void:
	# Go to main menu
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
	call_deferred("change_scene", "res://scenes/main_menu/main_menu.tscn")

func _on_tutorial_start_run() -> void:
	# Start a new run after tutorial completion
	GameState.reset_state()
	GameState.reset_step()
	GameState.game_mode = GameState.GameMode.MAIN_GAME
	player_stats.hearts = 3
	player_stats.tokens = 4
	player_stats.changed.emit()
	call_deferred("change_scene", "res://scenes/game_flow_manager/GameFlowManager.tscn")

func _on_tutorial_main_menu() -> void:
	# Go to main menu after tutorial completion
	GameState.reset_state()
	GameState.reset_step()
	player_stats.hearts = 3
	player_stats.tokens = 4
	player_stats.changed.emit()
	call_deferred("change_scene", "res://scenes/main_menu/main_menu.tscn")

func change_scene(scene_path: String) -> void:
	# Cancel any active target selection before scene change
	if UnitMover.is_selecting_target:
		UnitMover.is_selecting_target = false
		UnitMover.selecting_unit = null
		
		# Reset all unit selectable states
		var all_units = get_tree().get_nodes_in_group("units")
		for unit in all_units:
			if is_instance_valid(unit) and unit.has_method("set_selectable"):
				unit.set_selectable(false)
	
	if get_tree():
		GameState.change_scene_with_fade(scene_path)

# Apply enemy stun (called by Tempest Siren unit)
func apply_enemy_stun(duration: int) -> void:
	"""Stun the enemy for a number of turns, setting their attack to 0"""
	enemy_stun_turns = duration

	# Store original attack values and set to 0

	for tile in enemy_area.unit_grid.units.keys():
		var unit = enemy_area.unit_grid.units[tile]
		if unit and is_instance_valid(unit) and unit.stats:
			# Store original attack value BEFORE setting to 0
			var original_attack = unit.stats.attack
			if not enemy_stunned_hp_storage.has(tile):
				enemy_stunned_hp_storage[tile] = original_attack

			# Set attack to 0 to show stun
			unit.stats.attack = 0

			# Update display
			if unit.has_method("set_stats"):
				unit.set_stats(unit.stats)

# Restore enemy attack values after stun wears off
func _restore_enemy_attack_after_stun() -> void:
	"""Restore enemy units' attack to their original values"""
	for tile in enemy_stunned_hp_storage.keys():
		if enemy_area.unit_grid.units.has(tile):
			var unit = enemy_area.unit_grid.units[tile]
			if unit and is_instance_valid(unit) and unit.stats:
				var original_attack = enemy_stunned_hp_storage[tile]

				# Restore original attack
				unit.stats.attack = original_attack

				# Update display
				if unit.has_method("set_stats"):
					unit.set_stats(unit.stats)

	# Clear storage
	enemy_stunned_hp_storage.clear()

func apply_player_stun(duration: int) -> void:
	"""Stun the player team for a number of turns, setting their attack to 0"""
	player_stun_turns = duration

	for tile in player_area.unit_grid.units.keys():
		var unit = player_area.unit_grid.units[tile]
		if unit and is_instance_valid(unit) and unit.stats:
			if not player_stunned_attack_storage.has(tile):
				player_stunned_attack_storage[tile] = unit.stats.attack
			unit.stats.attack = 0
			if unit.has_method("set_stats"):
				unit.set_stats(unit.stats)

func _restore_player_attack_after_stun() -> void:
	"""Restore player units' attack after stun ends"""
	for tile in player_stunned_attack_storage.keys():
		if player_area.unit_grid.units.has(tile):
			var unit = player_area.unit_grid.units[tile]
			if unit and is_instance_valid(unit) and unit.stats:
				var original_attack = player_stunned_attack_storage[tile]
				unit.stats.attack = original_attack
				if unit.has_method("set_stats"):
					unit.set_stats(unit.stats)
	player_stunned_attack_storage.clear()

func start_combat() -> void:
	# Remove the input blocker now that combat is actually starting
	_remove_input_blocker()

	# Store original unit states at combat start (before any deaths)
	_store_original_unit_states()

	# Reset resurrection flag for new combat
	_resurrection_used_this_combat = false

	# NOTE: Don't reset enemy_stun_turns here - it was set during setup phase by Tempest Siren

	# Start tracking combat stats
	if GameState.stats_tracker:
		GameState.stats_tracker.start_combat_tracking()

	# Note: Unit preparation, family bonuses, and ability triggers are now handled
	# in the _run_setup_phase() function before this is called

	# Start the combat loop
	while get_living_unit_count(player_area.unit_grid) > 0 and get_living_unit_count(enemy_area.unit_grid) > 0:
		var combat_successful = await _combat_round()

		# If safety limit was hit, end combat immediately
		if not combat_successful:
			push_error("Combat ended due to safety limit. This indicates a bug in combat logic.")
			break

		# Double-check the living unit counts after each round to ensure proper exit conditions
		var current_player_count = get_living_unit_count(player_area.unit_grid)
		var current_enemy_count = get_living_unit_count(enemy_area.unit_grid)
		# Safety break in case the while condition isn't properly evaluated
		if current_player_count == 0 or current_enemy_count == 0:
			break

	# End combat stats tracking
	if GameState.stats_tracker:
		GameState.stats_tracker.end_combat_tracking()

	# Reset Tide Serpent effects at end of combat
	_reset_tide_serpent_effects(player_area)
	_reset_tide_serpent_effects(enemy_area)

	# Safety cleanup: Remove any units with 0 or negative health that weren't properly cleaned up
	# This fixes rare bugs where units (especially rats) remain visible after combat ends
	_cleanup_dead_units()

	# Save the updated unit states (including any Soul Drain bonuses)
	_save_combat_results()
	
	# Determine the outcome
	var player_units_alive = get_living_unit_count(player_area.unit_grid)
	var enemy_units_alive = get_living_unit_count(enemy_area.unit_grid)
	if player_units_alive == 0 and enemy_units_alive == 0:
		# Draw - treat as a win (progress to next enemy)

		# Track stats
		if GameState.stats_tracker:
			GameState.stats_tracker.track_round_win(enemy_stats.is_boss, GameState.main_round)

		# Don't set retry flag - we're progressing forward
		GameState.should_retry_enemy = false

		_last_battle_was_win = true

		# Delay before showing reward screen
		await get_tree().create_timer(1.0).timeout

		# Check if this is tutorial mode and final fight (FIGHT_2)
		if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.FIGHT_2:
			# Show tutorial completion screen instead of regular reward UI
			_show_tutorial_completion_screen()
		# Check if this was the final boss (round 12)
		elif GameState.main_round == 12 and enemy_stats.is_boss:
			# Final boss defeated - show stats screen
			_show_stats_screen(true, false)
		else:
			# Regular win - show normal reward UI
			if enemy_stats.is_boss:
				show_reward_ui("Draw!", "Both armies were wiped out!\n\nYou advance to the next area!")
			else:
				show_reward_ui("Draw!", "Both armies were wiped out!\n\nYou advance to the next enemy!")
		
	elif player_units_alive == 0:
		# Player loses - lose 1 heart and retry same enemy
		$Lose.play()
		player_stats.hearts -= 1

		# Play HP loss animation before updating UI
		await _play_hp_loss_animation()

		#$Visuals/HealthDisplay/Health.text = str(player_stats.hearts)
		player_stats.changed.emit()

		# Delay before showing reward screen to let player see the updated hearts
		await get_tree().create_timer(1.0).timeout

		# Track stats
		if GameState.stats_tracker:
			GameState.stats_tracker.track_round_loss()
			GameState.stats_tracker.track_heart_lost()

		# If this is the tutorial final fight, finish the tutorial regardless of remaining hearts
		if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.FIGHT_2:
			_show_tutorial_completion_screen()
			return

		# Check if player is dead (0 or less hearts)
		if player_stats.hearts <= 0:
			# Game Over - show stats screen
			_show_stats_screen(false, true)
		else:
			# Mark that we should retry this enemy
			GameState.should_retry_enemy = true
			# Still alive - show loss screen with retry message
			show_reward_ui("You Lose", "You lost 1 heart!\n(" + str(enemy_units_alive) + " enemies remain)\n\nYou'll fight this enemy again.")
		
	elif enemy_units_alive == 0:
		# Player wins - no rewards, just progress to next enemy

		# Track stats
		if GameState.stats_tracker:
			GameState.stats_tracker.track_round_win(enemy_stats.is_boss, GameState.main_round)

		# Assign slot multipliers after boss kills (strategic depth system)
		if enemy_stats.is_boss and GameState.game_mode == GameState.GameMode.MAIN_GAME:
			if GameState.main_round == 4:
				# First boss defeated - assign 2x multiplier
				GameState.assign_random_slot_multiplier(2)
			elif GameState.main_round == 8:
				# Second boss defeated - assign 3x multiplier
				GameState.assign_random_slot_multiplier(3)

		GameState.should_retry_enemy = false
		_last_battle_was_win = true

		# Delay before showing reward screen
		await get_tree().create_timer(1.0).timeout

		# Check if this is tutorial mode and final fight (FIGHT_2)
		if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.FIGHT_2:
			# Show tutorial completion screen instead of regular reward UI
			_show_tutorial_completion_screen()
		# Check if this was the final boss (round 12) in main game
		elif GameState.main_round == 12 and enemy_stats.is_boss:
			# Boss 3 (Skeleton) - Resurrection mechanic
			if not boss_resurrected:
				# First defeat - trigger fake victory and resurrection
				await _trigger_boss_resurrection()
				return  # Don't continue after resurrection - the nested start_combat() handles everything
			else:
				# Second defeat (after resurrection) - real victory!
				_show_stats_screen(true, false)
		else:
			# Regular win - show normal reward UI
			show_reward_ui("You Win", "Victory!\n\nProceeding to the next challenge...")

func _player_turn() -> void:
	var living_player_tiles = []
	for tile in player_area.unit_grid.units.keys():
		var unit = player_area.unit_grid.units[tile]
		if unit and unit.stats and unit.stats.health > 0:
			living_player_tiles.append(tile)
	if living_player_tiles.size() == 0:
		return

	var player_tile = living_player_tiles[randi() % living_player_tiles.size()]
	var player_unit = player_area.unit_grid.units[player_tile]

	# Get all living enemy tiles
	var living_enemy_tiles = []
	for tile in enemy_area.unit_grid.units.keys():
		var unit = enemy_area.unit_grid.units[tile]
		if unit and unit.stats and unit.stats.health > 0:
			living_enemy_tiles.append(tile)
	if living_enemy_tiles.size() == 0:
		return

	var enemy_tile = living_enemy_tiles[randi() % living_enemy_tiles.size()]
	var enemy_unit = enemy_area.unit_grid.units[enemy_tile]

	_attack(player_unit, enemy_unit)

# Taunt system is now integrated directly into _combat_round()
# Old _enemy_turn() function removed as it was not being called

func _attack(attacker, defender) -> void:
	if attacker == null or defender == null:
		return
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return

	var original_pos = attacker.global_position
	var target_pos = defender.global_position
	var original_z = attacker.z_index

	# Bring attacker to front
	attacker.z_index = defender.z_index + 1

	# Animate attacker moving to defender (apply combat speed multiplier)
	var tween = create_tween()
	tween.tween_property(attacker, "global_position", target_pos, attack_move_duration / GameState.combat_setup_speed)
	await tween.finished
	
	# Play attack sound for attacker's family
	_play_family_attack_sound(attacker)

	# Both units deal damage to each other
	if camera_shake and camera_shake.has_method("shake"):
		camera_shake.shake(10.0, 0.2, 8)
	
	# Check if attacker or defender is a berserk boss (invulnerable on first attack only)
	var attacker_is_berserk_boss = (enemy_stats.is_boss and boss_is_berserk and attacker in enemy_area.unit_grid.units.values() and not is_second_berserk_attack)
	var defender_is_berserk_boss = (enemy_stats.is_boss and boss_is_berserk and defender in enemy_area.unit_grid.units.values() and not is_second_berserk_attack)
	
	# Check for Blightflame Shaman's toxic touch ability
	var attacker_has_toxic = attacker.stats and attacker.stats.has_meta("has_toxic_touch")
	var defender_has_toxic = defender.stats and defender.stats.has_meta("has_toxic_touch")

	# Track if toxic touch actually killed both units
	var toxic_killed_defender = false
	var toxic_killed_attacker = false

	if attacker_has_toxic or defender_has_toxic:
		# Toxic touch - both units die instantly, BUT respect boss invulnerability
		if not defender_is_berserk_boss:
			defender.stats.health = 0
			toxic_killed_defender = true
			# Show tombstone for toxic death
			_show_tombstone_flash(defender)
		if not attacker_is_berserk_boss:
			attacker.stats.health = 0
			toxic_killed_attacker = true
			# Show tombstone for toxic death
			_show_tombstone_flash(attacker)

	# Apply normal damage if toxic touch didn't kill both units
	if not (toxic_killed_defender and toxic_killed_attacker):
		# Normal combat - apply damage with reduction calculations
		var defender_damage = attacker.stats.attack
		var attacker_damage = defender.stats.attack

		# Boss phase 2 mechanics:
		# When boss ATTACKS (attacker_is_berserk_boss = true):
		#   - Boss deals damage to defender
		#   - Defender deals NO counter-damage to boss
		# When boss DEFENDS (defender_is_berserk_boss = true):
		#   - Attacker deals damage to boss
		#   - Boss deals counter-damage to attacker
		if attacker_is_berserk_boss:
			attacker_damage = 0  # Boss attacking: no counter-damage taken

		# Apply family bonus damage modifiers
		defender_damage = _apply_family_damage_bonus(attacker, defender_damage)
		if attacker_damage > 0:
			attacker_damage = _apply_family_damage_bonus(defender, attacker_damage)

		# Apply damage reduction for defender (if protected by Gravestone Warden and not invulnerable)
		if defender_damage > 0 and defender.has_meta("damage_reduction"):
			var reduction = defender.get_meta("damage_reduction", 0)
			defender_damage = max(1, defender_damage - reduction)  # Minimum 1 damage
		# Apply damage reduction for attacker (if protected by Gravestone Warden and not invulnerable)
		if attacker_damage > 0 and attacker.has_meta("damage_reduction"):
			var reduction = attacker.get_meta("damage_reduction", 0)
			attacker_damage = max(1, attacker_damage - reduction)  # Minimum 1 damage
		# Apply family defense bonuses (armor, fortress, dodge) only if damage > 0
		if defender_damage > 0:
			defender_damage = _apply_family_defense_bonus(defender, defender_damage)
		if attacker_damage > 0:
			attacker_damage = _apply_family_defense_bonus(attacker, attacker_damage)

		# Check for Coral Colossus immunity before applying damage (only if damage > 0)
		if defender_damage > 0:
			defender_damage = _apply_coral_aegis_immunity(defender, defender_damage)
		if attacker_damage > 0:
			attacker_damage = _apply_coral_aegis_immunity(attacker, attacker_damage)

		# Track damage for stats (before applying it)
		if GameState.stats_tracker:
			# Track damage dealt by player units
			if attacker in player_area.unit_grid.units.values() and attacker.stats:
				GameState.stats_tracker.track_damage_dealt(attacker.stats.name, defender_damage, defender.stats.health - defender_damage)
			if defender in player_area.unit_grid.units.values() and defender.stats:
				GameState.stats_tracker.track_damage_taken(defender.stats.name, defender_damage)
			
			# Track damage taken by player units from enemy attacks
			if attacker in enemy_area.unit_grid.units.values() and defender in player_area.unit_grid.units.values() and defender.stats:
				GameState.stats_tracker.track_damage_taken(defender.stats.name, attacker_damage)
		
		# Store health before damage for overkill calculations
		var defender_health_before = defender.stats.health
		var _attacker_health_before = attacker.stats.health

		# Apply Thunder Shield absorption for defender
		if defender_damage > 0 and defender.has_meta("thunder_shield"):
			var shield = defender.get_meta("thunder_shield")
			if shield > 0:
				var absorbed = min(shield, defender_damage)
				defender_damage -= absorbed
				defender.set_meta("thunder_shield", shield - absorbed)
				
				# Show shield effect when damage is absorbed
				if absorbed > 0 and defender.has_method("show_shield_effect"):
					defender.show_shield_effect()

				# Remove shield metadata if depleted
				if defender.get_meta("thunder_shield") <= 0:
					defender.remove_meta("thunder_shield")

		# Apply Thunder Shield absorption for attacker
		if attacker_damage > 0 and attacker.has_meta("thunder_shield"):
			var shield = attacker.get_meta("thunder_shield")
			if shield > 0:
				var absorbed = min(shield, attacker_damage)
				attacker_damage -= absorbed
				attacker.set_meta("thunder_shield", shield - absorbed)
				
				# Show shield effect when damage is absorbed
				if absorbed > 0 and attacker.has_method("show_shield_effect"):
					attacker.show_shield_effect()

				# Remove shield metadata if depleted
				if attacker.get_meta("thunder_shield") <= 0:
					attacker.remove_meta("thunder_shield")

		defender.stats.health -= defender_damage
		attacker.stats.health -= attacker_damage

		# Show damage popups
		# Defender's popup shows at their current position (they didn't move)
		if defender_damage > 0:
			_show_damage_popup(defender, defender_damage)
		# Attacker's popup follows them as they move back
		if attacker_damage > 0:
			_show_damage_popup_following(attacker, attacker_damage)

		# Notify boss effect manager of the attack
		if boss_effect_manager:
			boss_effect_manager.on_unit_attack(attacker, defender, defender_damage)
			boss_effect_manager.on_unit_attack(defender, attacker, attacker_damage)

		# Handle Storm Harpy overkill damage (chain excess damage to adjacent enemies on attack only)
		if attacker.stats and attacker is StormHarpyUnit and defender.stats.health <= 0:
			# Calculate overkill damage (damage dealt - health before attack)
			var overkill = defender_damage - defender_health_before
			if overkill > 0 and attacker in player_area.unit_grid.units.values():
				# Attacker is a player's Storm Harpy that dealt overkill to an enemy
				await attacker.apply_overkill_damage(defender, overkill, enemy_area)
	
	# Handle Steam Djinn cleave attacks (after primary damage has been dealt)
	# ...existing code...
	if attacker.stats and attacker.stats.has_meta("has_steam_cleave"):
		if attacker.has_method("apply_cleave_damage"):
			# Attacker cleaves enemies in the defender's area
			var defender_area = enemy_area if attacker in player_area.unit_grid.units.values() else player_area
			attacker.call("apply_cleave_damage", defender, defender_area)
	if defender.stats and defender.stats.has_meta("has_steam_cleave"):
		if defender.has_method("apply_cleave_damage"):
			# Defender cleaves enemies in the attacker's area
			var attacker_area = player_area if defender in enemy_area.unit_grid.units.values() else enemy_area
			defender.call("apply_cleave_damage", attacker, attacker_area)

	# Handle Leviathan splash damage (Tidal Surge and Tsunami)
	if attacker.stats and attacker in player_area.unit_grid.units.values():
		await _apply_leviathan_splash_damage(attacker, defender)
	if defender.stats and defender in player_area.unit_grid.units.values():
		await _apply_leviathan_splash_damage(defender, attacker)

	_update_health_display(defender)
	_update_health_display(attacker)

	# Update boss health bar if this is a boss fight
	if enemy_stats.is_boss:
		_update_boss_health()

	# Animate attacker moving back to original position (apply combat speed multiplier)
	var tween_back = create_tween()
	tween_back.tween_property(attacker, "global_position", original_pos, attack_return_duration / GameState.combat_setup_speed)
	await tween_back.finished

	# Restore original z_index
	attacker.z_index = original_z

	# Check if both units died and trigger on_kill for both BEFORE processing deaths
	var defender_died = defender.stats.health <= 0
	var attacker_died = attacker.stats.health <= 0
	var defender_saved_by_submerge = false
	var attacker_saved_by_submerge = false

	# Check submerge abilities first
	if defender_died:
		defender_saved_by_submerge = _handle_submerge_ability(defender)
		defender_died = not defender_saved_by_submerge
	if attacker_died:
		attacker_saved_by_submerge = _handle_submerge_ability(attacker)
		attacker_died = not attacker_saved_by_submerge

	# If both died, trigger on_kill for both BEFORE removing either from the board
	if defender_died and attacker_died:
		# Attacker killed defender
		if attacker.has_method("on_kill") and is_instance_valid(attacker) and attacker.stats:
			attacker.on_kill(defender)
		# Defender killed attacker (via counter-attack)
		if defender.has_method("on_kill") and is_instance_valid(defender) and defender.stats:
			defender.on_kill(attacker)

	# Now handle deaths (removal, animations, etc.)
	# Pass skip_on_kill=true when both died to avoid calling on_kill twice
	if defender_died:
		_handle_unit_death(defender, attacker, defender_died and attacker_died)
	if attacker_died:
		_handle_unit_death(attacker, defender, defender_died and attacker_died)

	# Apply drowning damage after every attack if boss drowning is active
	if enemy_stats.is_boss and boss_is_drowning:
		await _apply_drowning_damage()

	$Attack.play()

func _show_damage_popup(unit: Unit, damage: int) -> void:
	"""Show a Hearthstone-style damage number popup on the unit at its current position"""
	if not unit or not is_instance_valid(unit):
		return

	# Get the unit's Skin node global position (which is the center of the card visual)
	var center_position = unit.global_position + Vector2(100, 152)
	if unit.has_node("Skin"):
		var skin = unit.get_node("Skin")
		center_position = skin.global_position

	# Check if this damage killed the unit (health is already reduced when this is called)
	var is_lethal = unit.stats and unit.stats.health <= 0

	_create_damage_popup(damage, center_position, is_lethal)

func _show_damage_popup_following(unit: Unit, damage: int) -> void:
	"""Show a damage popup that follows the unit (attached to the unit as a child)"""
	if not unit or not is_instance_valid(unit):
		return

	# Check if this damage killed the unit (health is already reduced when this is called)
	var is_lethal = unit.stats and unit.stats.health <= 0

	# Create a container node to hold both the sprite and label
	var popup_container = Node2D.new()
	popup_container.z_index = 100

	# Position relative to the unit's Skin center
	var offset = Vector2(100, 152)
	if unit.has_node("Skin"):
		var skin = unit.get_node("Skin")
		offset = skin.position

	popup_container.position = offset

	# Add as child to the unit so it moves with the unit
	unit.add_child(popup_container)

	if is_lethal:
		# Show skull icon instead of damage number for lethal damage
		var skull_sprite = Sprite2D.new()
		skull_sprite.texture = load("res://assets/icons/icon_enemy.png")
		skull_sprite.centered = true
		skull_sprite.scale = Vector2(6.0, 6.0)  # Same size as tombstone
		popup_container.add_child(skull_sprite)
	else:
		# Create the damage indicator background sprite (scaled down)
		var damage_sprite = Sprite2D.new()
		damage_sprite.texture = load("res://assets/miscellaneous/damage_indicator.png")
		damage_sprite.centered = true
		damage_sprite.scale = Vector2(0.6, 0.6)  # Made bigger
		popup_container.add_child(damage_sprite)

		# Create the damage label on top of the sprite
		var damage_label = Label.new()
		damage_label.text = "-" + str(damage)
		GameState.apply_font_to_label(damage_label)
		damage_label.add_theme_font_size_override("font_size", 65)  # Made bigger
		damage_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
		damage_label.add_theme_color_override("font_outline_color", Color.BLACK)
		damage_label.add_theme_constant_override("outline_size", 12)  # Made bigger
		damage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		damage_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		damage_label.z_index = 1

		# Center the label over the sprite
		var label_size = Vector2(150, 100)  # Made bigger
		damage_label.size = label_size
		damage_label.position = -label_size / 2
		popup_container.add_child(damage_label)
	
	# Start with container invisible
	popup_container.modulate.a = 0.0
	
	# Create the animation - static position with scale bounce
	var tween = create_tween()
	tween.set_parallel(true)
	
	# Fade in quickly, hold, then fade out
	tween.tween_property(popup_container, "modulate:a", 1.0, 0.1)
	tween.chain().tween_property(popup_container, "modulate:a", 0.0, 0.3).set_delay(0.5)
	
	# Pop in with scale bounce, hold, then pop out
	tween.tween_property(popup_container, "scale", Vector2(1.2, 1.2), 0.15).from(Vector2(0.5, 0.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(popup_container, "scale", Vector2(1.0, 1.0), 0.1)
	tween.chain().tween_interval(0.35)
	tween.chain().tween_property(popup_container, "scale", Vector2(0.8, 0.8), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	
	# Clean up after animation - check if still valid first
	await tween.finished
	if is_instance_valid(popup_container):
		popup_container.queue_free()

func _show_damage_popup_at_position(unit: Unit, damage: int, popup_position: Vector2) -> void:
	"""Show a Hearthstone-style damage number popup at a specific position"""
	if not unit or not is_instance_valid(unit):
		return

	# Calculate the center offset from the unit's current position to where we want to show the popup
	var center_offset = Vector2(100, 152)
	if unit.has_node("Skin"):
		var skin = unit.get_node("Skin")
		# Get the offset from unit position to skin position
		center_offset = skin.global_position - unit.global_position

	var center_position = popup_position + center_offset

	# Check if this damage killed the unit (health is already reduced when this is called)
	var is_lethal = unit.stats and unit.stats.health <= 0

	_create_damage_popup(damage, center_position, is_lethal)

func _create_damage_popup(damage: int, center_position: Vector2, is_lethal: bool = false) -> void:
	"""Create and animate a damage popup at the specified position"""
	# Create a container node to hold both the sprite and label
	var popup_container = Node2D.new()
	popup_container.z_index = 100
	popup_container.global_position = center_position
	add_child(popup_container)

	if is_lethal:
		# Show skull icon instead of damage number for lethal damage
		var skull_sprite = Sprite2D.new()
		skull_sprite.texture = load("res://assets/icons/icon_enemy.png")
		skull_sprite.centered = true
		skull_sprite.scale = Vector2(6.0, 6.0)  # Same size as tombstone
		popup_container.add_child(skull_sprite)
	else:
		# Create the damage indicator background sprite (scaled down)
		var damage_sprite = Sprite2D.new()
		damage_sprite.texture = load("res://assets/miscellaneous/damage_indicator.png")
		damage_sprite.centered = true
		damage_sprite.scale = Vector2(0.6, 0.6)  # Made bigger to match following popup
		popup_container.add_child(damage_sprite)

		# Create the damage label on top of the sprite
		var damage_label = Label.new()
		damage_label.text = "-" + str(damage)
		GameState.apply_font_to_label(damage_label)
		damage_label.add_theme_font_size_override("font_size", 65)  # Made bigger to match following popup
		damage_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))  # White color
		damage_label.add_theme_color_override("font_outline_color", Color.BLACK)
		damage_label.add_theme_constant_override("outline_size", 12)  # Made bigger to match following popup
		damage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		damage_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		damage_label.z_index = 1  # Ensure label is in front of the sprite

		# Center the label over the sprite
		var label_size = Vector2(150, 100)  # Made bigger to match following popup
		damage_label.size = label_size
		damage_label.position = -label_size / 2
		popup_container.add_child(damage_label)
	
	# Start with container invisible
	popup_container.modulate.a = 0.0
	
	# Create the animation - static position with scale bounce
	var tween = create_tween()
	tween.set_parallel(true)
	
	# Fade in quickly, hold, then fade out
	tween.tween_property(popup_container, "modulate:a", 1.0, 0.1)
	tween.chain().tween_property(popup_container, "modulate:a", 0.0, 0.3).set_delay(0.5)
	
	# Pop in with scale bounce, hold, then pop out
	tween.tween_property(popup_container, "scale", Vector2(1.2, 1.2), 0.15).from(Vector2(0.5, 0.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(popup_container, "scale", Vector2(1.0, 1.0), 0.1)
	tween.chain().tween_interval(0.35)
	tween.chain().tween_property(popup_container, "scale", Vector2(0.8, 0.8), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	
	# Clean up after animation
	await tween.finished
	if is_instance_valid(popup_container):
		popup_container.queue_free()

# Helper function to handle unit death properly
func _handle_unit_death(dead_unit: Unit, killer_unit: Unit = null, skip_on_kill: bool = false) -> void:
	if not is_instance_valid(dead_unit) or not dead_unit.stats or dead_unit.stats.health > 0:
		return
	
	# If a unit with Tide Serpent effect dies, restore its original attack
	if dead_unit.stats.has_meta("tideserpent_original_attack"):
		var original_attack = dead_unit.stats.get_meta("tideserpent_original_attack")
		dead_unit.stats.attack = original_attack
		dead_unit.stats.remove_meta("tideserpent_original_attack")
	
	# Track stats for kills/deaths
	if GameState.stats_tracker:
		# Track death
		if dead_unit in player_area.unit_grid.units.values() and dead_unit.stats:
			GameState.stats_tracker.track_death(dead_unit.stats.name)
		
		# Track kill (if killer is a player unit)
		if killer_unit and killer_unit in player_area.unit_grid.units.values() and killer_unit.stats:
			GameState.stats_tracker.track_kill(killer_unit.stats.name)
	
	# Notify boss effect manager of the death
	if boss_effect_manager:
		boss_effect_manager.on_unit_death(dead_unit, killer_unit)
	
	# Check for Shadow Resurrection FIRST (before removing from grid)
	var was_resurrected = false
	if dead_unit in player_area.unit_grid.units.values():
		was_resurrected = _try_shadow_resurrection(dead_unit)
	
	# If resurrected, don't process death
	if was_resurrected:
		return
	
	# Trigger Infernal Harvest only if a friendly unit died
	if dead_unit in player_area.unit_grid.units.values():
		_trigger_infernal_harvest()
	
	# Check for Stone Inheritance (Rolet death effect) - calculate based on max health or damage taken
	if dead_unit is RoletUnit and dead_unit in player_area.unit_grid.units.values():
		# Use the unit's max health reached as the inheritance amount (represents its "full" health)
		var rolet_inheritance = max(1, dead_unit.max_health_reached if dead_unit.max_health_reached > 0 else dead_unit.stats.base_health)
		_trigger_stone_inheritance(dead_unit, rolet_inheritance)
	
	# Save final stats of player units that die (for proper respawning with bonuses)
	if dead_unit in player_area.unit_grid.units.values():
		var tile = player_area.unit_grid.units.keys()[player_area.unit_grid.units.values().find(dead_unit)]
		var stored_stats = dead_unit.stats.duplicate()
		
		# Calculate the adjusted max_health_reached by subtracting temporary bonuses
		var adjusted_max_health = dead_unit.max_health_reached
		if stored_stats.has_meta("imp_temp_health"):
			var temp_health = int(stored_stats.get_meta("imp_temp_health"))
			adjusted_max_health -= temp_health
		if stored_stats.has_meta("troll_temp_health"):
			var temp_health = int(stored_stats.get_meta("troll_temp_health"))
			adjusted_max_health -= temp_health
		
		_clear_troll_temp_bonuses_on_stats(stored_stats)
		_clear_imp_temp_bonuses_on_stats(stored_stats)
		_clear_tideserpent_temp_bonuses_on_stats(stored_stats)
		dead_units_final_stats[tile] = {
			"stats": stored_stats,
			"max_health_reached": adjusted_max_health
		}
	
	# Trigger on_kill for the killer if it exists (even if killer died from counterattack)
	# This allows Spectre and similar units to gain bonuses even when trading
	# Skip if we already called on_kill (when both units died)
	if not skip_on_kill and killer_unit and is_instance_valid(killer_unit) and killer_unit.stats:
		killer_unit.on_kill(dead_unit)

	# Apply Imp family death effects (Infernal Chains and Infernal Sacrifice)
	await _apply_imp_death_effects(dead_unit, killer_unit)

	# The imp effects might free the unit (e.g. resurrection/replacement logic)
	if not dead_unit or not is_instance_valid(dead_unit):
		return

	# Apply Spectre family death effects (Death Curse)
	await _apply_spectre_death_effects(dead_unit)

	# ===== ADD THE FIX BELOW THIS LINE =====
	# The spectre effects might free the unit as well
	if not dead_unit or not is_instance_valid(dead_unit):
		return
	# ===== END OF FIX =====

	# Call unit-specific on_death effect if it exists
	if dead_unit.has_method("on_death"):
		# Determine which play area is the enemy (needed for some on_death effects)
		var enemy_play_area = null
		var is_in_player_area = dead_unit in player_area.unit_grid.units.values()
		var is_in_enemy_area = dead_unit in enemy_area.unit_grid.units.values()
		
		if is_in_player_area:
			enemy_play_area = enemy_area
		elif is_in_enemy_area:
			enemy_play_area = player_area
		else:
			# Unit not found in either grid - default to enemy_area
			enemy_play_area = enemy_area
		
		# Check specific unit types that need PlayArea argument
		if dead_unit is ThunderWraithUnit:
			await dead_unit.on_death(enemy_play_area)
		# Check unit types that need Unit argument (killer)
		elif dead_unit is RoletUnit or dead_unit is BogLeviathanUnit:
			await dead_unit.on_death(killer_unit)
		# Default: try to detect the argument requirement using reflection
		else:
			var arg_count := 0
			var arg_info := []
			var script: Script = dead_unit.get_script()
			if script:
				var method_list = script.get_method_list()
				for method_data in method_list:
					var method_name = ""
					if method_data.has("name"):
						method_name = str(method_data["name"])
					if method_name == "on_death":
						if method_data.has("args"):
							arg_info = method_data["args"]
							arg_count = arg_info.size()
						break

			if arg_count > 0:
				var call_args: Array = []
				var first_arg := {}
				if arg_info.size() > 0:
					first_arg = arg_info[0]
				var type_class := ""
				if first_arg is Dictionary and first_arg.has("type_class"):
					type_class = str(first_arg["type_class"])

				if type_class == "PlayArea":
					call_args.append(enemy_play_area)
				elif type_class == "Unit":
					call_args.append(killer_unit if killer_unit else null)

				# Call with the arguments we've prepared
				await dead_unit.callv("on_death", call_args)
			else:
				await dead_unit.on_death()

	# Remove unit from the appropriate grid
	if dead_unit in player_area.unit_grid.units.values():
		var tile = player_area.unit_grid.units.keys()[player_area.unit_grid.units.values().find(dead_unit)]
		player_area.unit_grid.remove_unit(tile)
	elif dead_unit in enemy_area.unit_grid.units.values():
		var tile = enemy_area.unit_grid.units.keys()[enemy_area.unit_grid.units.values().find(dead_unit)]
		enemy_area.unit_grid.remove_unit(tile)

	# Immediately hide the unit to prevent visual bugs (queue_free takes a frame to execute)
	dead_unit.visible = false

	# Queue the unit for deletion
	dead_unit.queue_free()

func _cleanup_dead_units() -> void:
	"""Safety cleanup to remove any units with 0 or negative health that weren't properly removed during combat"""
	var units_to_remove = []

	# Check player area
	for tile in player_area.unit_grid.units.keys():
		var unit = player_area.unit_grid.units[tile]
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health <= 0:
			units_to_remove.append({"area": player_area, "tile": tile, "unit": unit})

	# Check enemy area
	for tile in enemy_area.unit_grid.units.keys():
		var unit = enemy_area.unit_grid.units[tile]
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health <= 0:
			units_to_remove.append({"area": enemy_area, "tile": tile, "unit": unit})

	# Remove all dead units
	for entry in units_to_remove:
		var area = entry["area"]
		var tile = entry["tile"]
		var unit = entry["unit"]

		# Remove from grid
		area.unit_grid.remove_unit(tile)

		# Hide immediately
		unit.visible = false

		# Queue for deletion
		unit.queue_free()

func _update_health_display(unit):
	# Validate unit and stats before accessing
	if not is_instance_valid(unit) or not unit.stats:
		return
		
	# Update max_health_reached if current health is higher (for healing)
	if unit.stats.health > unit.max_health_reached:
		unit.max_health_reached = unit.stats.health
	
	# Use the unit's own display update functions instead of directly setting text
	if unit.has_method("update_stat_display_health") and unit.unit_hp:
		unit.update_stat_display_health(unit.unit_hp, unit.stats.health, unit.base_health, unit.max_health_reached)
	
	# Also update attack display in case it changed
	if unit.has_method("update_stat_display_attack") and unit.unit_atk:
		unit.update_stat_display_attack(unit.unit_atk, unit.stats.attack, unit.base_attack)

func _set_all_units_enabled(enabled: bool) -> void:
	for unit in player_area.unit_grid.units.values():
		if unit and unit.has_method("set_enabled"):
			unit.set_enabled(enabled)
	for unit in hand_area.unit_grid.units.values():
		if unit and unit.has_method("set_enabled"):
			unit.set_enabled(enabled)
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.has_method("set_enabled"):
			unit.set_enabled(enabled)

func _set_all_drag_and_drop_enabled(enabled: bool) -> void:
	for unit in player_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = enabled
	for unit in hand_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = enabled
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = enabled

func _combat_round() -> bool:
	# Strict alternating combat: Player attacks, then Enemy attacks, repeat
	var player_attack_index = 0
	var enemy_attack_index = 0
	
	# Safety counter to prevent infinite loops (max 1000 iterations)
	var safety_counter = 0
	const MAX_ITERATIONS = 1000
	
	# Track who just attacked to ensure strict alternation
	var last_attacker = ""  # "player" or "enemy"
	
	# Continue until one side has no units left
	while true:
		# Infinite loop protection
		safety_counter += 1
		if safety_counter > MAX_ITERATIONS:
			push_error("Combat loop safety limit reached! Breaking to prevent freeze.")
			return false  # Indicate that safety limit was hit
		
		# Get current living units (sorted left to right)
		var living_player_units = []
		for tile in player_area.unit_grid.units.keys():
			var unit = player_area.unit_grid.units[tile]
			if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
				living_player_units.append({"tile": tile, "unit": unit})
		
		var living_enemy_units = []
		for tile in enemy_area.unit_grid.units.keys():
			var unit = enemy_area.unit_grid.units[tile]
			if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
				living_enemy_units.append({"tile": tile, "unit": unit})
		
		# Sort units left to right (x position, then y position)
		living_player_units.sort_custom(func(a, b): 
			return a.tile.y < b.tile.y if a.tile.x == b.tile.x else a.tile.x < b.tile.x
		)
		living_enemy_units.sort_custom(func(a, b): 
			return a.tile.y < b.tile.y if a.tile.x == b.tile.x else a.tile.x < b.tile.x
		)
		
		# If no units left on either side, end combat
		if living_player_units.size() == 0 or living_enemy_units.size() == 0:
			return true  # Combat completed normally
		
		# Check whose turn it is based on indices
		var player_can_attack = player_attack_index < living_player_units.size()
		var enemy_can_attack = enemy_attack_index < living_enemy_units.size()
		
		# If both sides have finished all attacks this round, combat continues to next round
		if not player_can_attack and not enemy_can_attack:
			# Reset for next round - combat continues
			player_attack_index = 0
			enemy_attack_index = 0
			# DON'T reset last_attacker - turn alternation must persist across rounds!
			# ...existing code...
			continue
		
		# STRICT ALTERNATION: Determine whose turn it is
		# Coin flip determines who goes first at start, then strict alternation based on who attacked last
		var is_player_turn = false

		if last_attacker == "":
			# Start of combat: use coin flip result to determine who goes first
			is_player_turn = (first_attacker == "player")
			# ...existing code...
		elif last_attacker == "enemy":
			# Enemy just attacked, player's turn now
			is_player_turn = true
			# ...existing code...
		elif last_attacker == "player":
			# Player just attacked, enemy's turn now
			is_player_turn = false
			# ...existing code...
		
		# ...existing code...
		
		# PLAYER'S TURN - Only executes if it's actually player's turn
		if player_can_attack and is_player_turn:
			# CHECK FOR STUN: If player is stunned, skip their turn
			if player_stun_turns > 0:
				player_stun_turns -= 1
				if player_stun_turns == 0:
					_restore_player_attack_after_stun()

				player_attack_index += 1
				last_attacker = "player"
				await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout
				continue

			# SAFETY CHECK: Prevent player from attacking twice in a row
			if last_attacker == "player":
				push_error("VIOLATION: Player attempted to attack twice in a row!")
				enemy_attack_index += 1  # Force enemy turn
				continue
			
			# ...existing code...
			
			# Check if the player unit that was supposed to attack is still alive
			var player_unit = living_player_units[player_attack_index].unit
			
			# If the player unit is dead/invalid, pick any living player to attack
			if not is_instance_valid(player_unit) or not player_unit.stats or player_unit.stats.health <= 0:
				# Find first living player
				player_unit = null
				for player_data in living_player_units:
					if is_instance_valid(player_data.unit) and player_data.unit.stats and player_data.unit.stats.health > 0:
						player_unit = player_data.unit
						break
				
				# If no living players found, increment and skip this turn BUT mark that player tried
				if not player_unit:
					player_attack_index += 1
					last_attacker = "player"  # Player's turn is consumed even if unit was dead
					continue
			
			# Pick a random enemy target
			var enemy_target = living_enemy_units[randi() % living_enemy_units.size()].unit
			# ...existing code...
			await _attack(player_unit, enemy_target)

			# Apply troll battle bonuses after combat round (check validity first - drowning may have killed them)
			if is_instance_valid(player_unit) and is_instance_valid(enemy_target):
				await _apply_troll_battle_bonuses(player_unit, enemy_target)

			# Check for double attack (Stormclaw Stalker)
			if is_instance_valid(player_unit) and player_unit.stats and player_unit.stats.has_meta("has_double_attack"):
				# Refresh enemy list before second attack (first attack may have killed enemies)
				living_enemy_units.clear()
				for tile in enemy_area.unit_grid.units.keys():
					var unit = enemy_area.unit_grid.units[tile]
					if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
						living_enemy_units.append({"tile": tile, "unit": unit})

				# Only attack again if there are still enemies alive
				if living_enemy_units.size() > 0:
					await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout

					# Pick a new random enemy target for second attack
					var second_enemy_target = living_enemy_units[randi() % living_enemy_units.size()].unit
					await _attack(player_unit, second_enemy_target)

					# Apply troll bonuses again after second attack
					if is_instance_valid(player_unit) and is_instance_valid(second_enemy_target):
						await _apply_troll_battle_bonuses(player_unit, second_enemy_target)

			await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout
			player_attack_index += 1
			last_attacker = "player"  # Mark that player just attacked
			
			# Refresh living units after player attack (some may have died)
			living_enemy_units.clear()
			for tile in enemy_area.unit_grid.units.keys():
				var unit = enemy_area.unit_grid.units[tile]
				if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
					living_enemy_units.append({"tile": tile, "unit": unit})
			
			# If no enemies left, end combat
			if living_enemy_units.size() == 0:
				break
			
			# Re-sort enemies after deaths
			living_enemy_units.sort_custom(func(a, b): 
				return a.tile.y < b.tile.y if a.tile.x == b.tile.x else a.tile.x < b.tile.x
			)
			
			# Player attacked - now it's enemy's turn, continue to next iteration
			continue
		
		# ENEMY'S TURN (only if player didn't just attack)
		elif enemy_can_attack and not is_player_turn:
			# CHECK FOR STUN: If enemy is stunned, skip their turn
			if enemy_stun_turns > 0:
				# Decrement stun duration FIRST
				enemy_stun_turns -= 1

				# Restore attacks when stun expires
				if enemy_stun_turns == 0:
					_restore_enemy_attack_after_stun()

				# Enemy is stunned, skip their attack
				enemy_attack_index += 1
				last_attacker = "enemy"  # Mark enemy's turn as consumed

				await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout
				continue

			# SAFETY CHECK: Prevent enemy from attacking twice in a row (except boss phase 2)
			if last_attacker == "enemy":
				push_error("VIOLATION: Enemy attempted to attack twice in a row!")
				player_attack_index += 1  # Force player turn
				continue

			# ...existing code...
			
			# Check if the enemy unit that was supposed to attack is still alive
			var enemy_unit = living_enemy_units[enemy_attack_index].unit

			# If the enemy unit is dead/invalid, pick any living enemy to attack
			if not is_instance_valid(enemy_unit) or not enemy_unit.stats or enemy_unit.stats.health <= 0:
				# Find first living enemy
				enemy_unit = null
				for enemy_data in living_enemy_units:
					if is_instance_valid(enemy_data.unit) and enemy_data.unit.stats and enemy_data.unit.stats.health > 0:
						enemy_unit = enemy_data.unit
						break
				
				# If no living enemies found, increment and skip this turn BUT mark that enemy tried
				if not enemy_unit:
					enemy_attack_index += 1
					last_attacker = "enemy"  # Enemy's turn is consumed even if unit was dead
					continue
			
			# Check for taunt units
			var living_player_tiles = []
			var taunt_tiles = []
			
			for tile in player_area.unit_grid.units.keys():
				var unit = player_area.unit_grid.units[tile]
				if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
					living_player_tiles.append(tile)
					if unit.stats.has_meta("has_taunt") and unit.stats.get_meta("has_taunt"):
						taunt_tiles.append(tile)
			
			if living_player_tiles.size() == 0:
				break  # No player units left
			
			# Pick target: prioritize taunt units
			var player_tile
			if taunt_tiles.size() > 0:
				player_tile = taunt_tiles[randi() % taunt_tiles.size()]
			else:
				player_tile = living_player_tiles[randi() % living_player_tiles.size()]
			
			var player_target = player_area.unit_grid.units[player_tile]

			# ...existing code...
			await _attack(enemy_unit, player_target)

			# Apply troll battle bonuses after combat round (check validity first - drowning may have killed them)
			if is_instance_valid(enemy_unit) and is_instance_valid(player_target):
				await _apply_troll_battle_bonuses(enemy_unit, player_target)

			await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout
			enemy_attack_index += 1
			last_attacker = "enemy"  # Mark that enemy just attacked

			# BOSS FRENZY: Second attack immediately after first (ALL frenzied units)
			if enemy_stats.is_boss and boss_is_berserk and is_instance_valid(enemy_unit) and enemy_unit.stats and enemy_unit.stats.has_meta("is_frenzied"):
				# ...existing code...
				# Refresh targets for second attack
				living_player_tiles = []
				taunt_tiles = []
				
				for tile in player_area.unit_grid.units.keys():
					var unit = player_area.unit_grid.units[tile]
					if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
						living_player_tiles.append(tile)
						if unit.stats.has_meta("has_taunt") and unit.stats.get_meta("has_taunt"):
							taunt_tiles.append(tile)
				
				if living_player_tiles.size() > 0:
					if taunt_tiles.size() > 0:
						player_tile = taunt_tiles[randi() % taunt_tiles.size()]
					else:
						player_tile = living_player_tiles[randi() % living_player_tiles.size()]

					player_target = player_area.unit_grid.units[player_tile]
					if is_instance_valid(player_target) and player_target.stats:
						# Mark this as the second berserk attack (no invulnerability)
						is_second_berserk_attack = true
						# ...existing code...
						await _attack(enemy_unit, player_target)
						# Reset for next unit's attacks
						is_second_berserk_attack = false

						# Apply troll battle bonuses after boss's second attack (check validity first - drowning may have killed them)
						if is_instance_valid(enemy_unit) and is_instance_valid(player_target):
							await _apply_troll_battle_bonuses(enemy_unit, player_target)

						await get_tree().create_timer(attack_cooldown / GameState.combat_setup_speed).timeout

						# Boss double attack complete - last_attacker remains "enemy"
			
			# Refresh living player units after enemy attack
			living_player_units.clear()
			for tile in player_area.unit_grid.units.keys():
				var unit = player_area.unit_grid.units[tile]
				if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
					living_player_units.append({"tile": tile, "unit": unit})
			
			# If no players left, end combat
			if living_player_units.size() == 0:
				break
			
			# Re-sort players after deaths
			living_player_units.sort_custom(func(a, b): 
				return a.tile.y < b.tile.y if a.tile.x == b.tile.x else a.tile.x < b.tile.x
			)
			
			# Enemy attacked - now it's player's turn, continue to next iteration
			continue
		
		# SAFETY: If neither player nor enemy attacked, we're stuck - force progress
		else:
			push_warning("Combat stuck - neither side can attack. Forcing progression.")
			# Force both indices forward to trigger round reset
			player_attack_index = living_player_units.size()
			enemy_attack_index = living_enemy_units.size()

	# Should never reach here, but return true as fallback
	return true

func _save_combat_results() -> void:
	# First, reset all Scoundrel's Deal temporary effects before processing stats
	# This prevents the temporary attack bonus from affecting Spectre health calculations

	# Restore any stun-modified attacks before saving
	if enemy_stun_turns > 0:
		_restore_enemy_attack_after_stun()
		enemy_stun_turns = 0
	if player_stun_turns > 0:
		_restore_player_attack_after_stun()
		player_stun_turns = 0
	
	# Reset Infernal Harvest metadata after combat ends
	AshwraithUnit.reset_all_infernal_harvest(player_area)

	# Reset Tidal Haunting effects on enemies and Drowned Shade's temporary attack
	DrownedShadeUnit.reset_all_tidal_haunting(enemy_area, player_area)

	# Reset Rolet's Stone Inheritance temporary health
	RoletUnit.reset_all_stone_inheritance(player_area)

	# Do NOT reset Tide Serpent's Crushing Depths effects here
	# Only reset when changing scenes (see below)
	
	# NOTE: Do NOT reset family bonuses yet - we need the metadata to properly save stats
	# Family bonuses will be reset AFTER saving
	
	# Collect unit states using original stored units (includes dead units)
	var updated_board_state = []
	var updated_hand_state = []
	
	# Restore all original board units (including those that died)
	for unit_data in original_board_units:
		var stats = unit_data["stats"]
		var tile = unit_data["tile"]
		var stored_max_health = unit_data["max_health_reached"]
		
		# Check if unit is still alive to get current buffed state
		var current_unit = player_area.unit_grid.units.get(tile)
		if current_unit and is_instance_valid(current_unit) and current_unit.stats:
			# Unit survived - use its current buffed stats but restore health
			stats = current_unit.stats.duplicate()
			
			# Now restore health based on unit type
			if stats.name == "Spectre":
				# The correct health should match the attack pattern
				var attack_bonus = stats.attack - stats.base_attack
				var correct_health = stats.base_health + attack_bonus
				stats.health = correct_health
			else:
				# For all units, restore health to the highest value reached during combat
				# We need to subtract temp bonuses from max_health_reached since it may have been inflated
				var target_health = current_unit.max_health_reached if current_unit.max_health_reached > 0 else stats.base_health
				
				if current_unit.stats.has_meta("imp_temp_health"):
					var temp_health = int(current_unit.stats.get_meta("imp_temp_health"))
					target_health -= temp_health
				if current_unit.stats.has_meta("troll_temp_health"):
					var temp_health = int(current_unit.stats.get_meta("troll_temp_health"))
					target_health -= temp_health
				
				stats.health = target_health
			
			# Clear temporary bonuses AFTER setting health
			_clear_troll_temp_bonuses_on_stats(stats)
			_clear_imp_temp_bonuses_on_stats(stats)
			_clear_tideserpent_temp_bonuses_on_stats(stats)
		else:
			# Unit died - check if we have final stats saved
			if dead_units_final_stats.has(tile):
				var final_data = dead_units_final_stats[tile]
				stats = final_data["stats"].duplicate()
				var final_max_health = final_data["max_health_reached"]
				
				if stats.name == "Spectre":
					# For Spectres, maintain any Soul Drain bonuses they had when they died
					var attack_bonus = stats.attack - stats.base_attack
					stats.health = stats.base_health + attack_bonus
				else:
					# For other units, restore to their max health reached
					stats.health = final_max_health if final_max_health > 0 else stats.base_health
			else:
				# Fallback to original stored stats (shouldn't happen with proper tracking)
				if stats.name == "Spectre":
					var attack_bonus = stats.attack - stats.base_attack
					stats.health = stats.base_health + attack_bonus
				else:
					stats.health = stored_max_health if stored_max_health > 0 else stats.base_health

		_clear_troll_temp_bonuses_on_stats(stats)
		_clear_imp_temp_bonuses_on_stats(stats)
		_clear_tideserpent_temp_bonuses_on_stats(stats)
		
		updated_board_state.append({
			"stats": stats,
			"tile": tile
		})
	
	# Save all hand units (use original stored states since hand units don't change during combat)
	for unit_data in original_hand_units:
		var stats = unit_data["stats"]
		var tile = unit_data["tile"]

		_clear_troll_temp_bonuses_on_stats(stats)
		_clear_imp_temp_bonuses_on_stats(stats)
		_clear_tideserpent_temp_bonuses_on_stats(stats)
		
		updated_hand_state.append({
			"stats": stats,
			"tile": tile
		})
	
	# Save the updated state back to GameState
	GameState.save_state(updated_board_state, updated_hand_state)
	
	# NOW reset the visual display of living units (after saving the correct stats)
	_reset_troll_family_bonuses(player_area)
	_reset_imp_family_bonuses(player_area)

# Try to resurrect a dead player unit immediately if Shadeblade is present
var _resurrection_used_this_combat = false

func _try_shadow_resurrection(dead_unit: Unit) -> bool:
	# Check if resurrection was already used this combat
	if _resurrection_used_this_combat:
		return false

	# Check if there's a living Shadeblade on the board
	var has_shadeblade = false
	for unit in player_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0 and unit.stats.name == "Shadeblade":
			has_shadeblade = true
			break

	if not has_shadeblade:
		return false

	# Find the original tile where the unit died
	var original_tile = null
	for tile in player_area.unit_grid.units.keys():
		if player_area.unit_grid.units[tile] == dead_unit:
			original_tile = tile
			break

	# Check if there's actually an empty space available on the board
	var resurrection_tile = null
	var has_empty_space = false

	# Try to find any empty slot
	for x in range(player_area.unit_grid.size.x):
		for y in range(player_area.unit_grid.size.y):
			var tile = Vector2i(x, y)
			if not player_area.unit_grid.units.has(tile) or player_area.unit_grid.units[tile] == null:
				has_empty_space = true
				# Prefer a slot that's not the original
				if tile != original_tile and resurrection_tile == null:
					resurrection_tile = tile
				# But keep track of original tile as fallback
				elif tile == original_tile and resurrection_tile == null:
					resurrection_tile = tile
		if resurrection_tile and resurrection_tile != original_tile:
			break

	# If board is full (no empty space), don't use resurrection - wait for next death
	if not has_empty_space:
		return false

	# If no tile was found, don't resurrect
	if not resurrection_tile:
		return false

	# Revive the unit with 1 HP
	dead_unit.stats.health = 1
	dead_unit.max_health_reached = max(dead_unit.max_health_reached, 1)

	# Add unit back to grid at resurrection tile
	player_area.unit_grid.add_unit(resurrection_tile, dead_unit)
	dead_unit.global_position = player_area.get_global_from_tile(resurrection_tile)
	
	# Update the visual display
	if dead_unit.unit_hp:
		dead_unit.update_stat_display_health(dead_unit.unit_hp, dead_unit.stats.health, dead_unit.base_health, dead_unit.stats.health)
	
	# Mark resurrection as used for this combat
	_resurrection_used_this_combat = true

	return true

# Store original unit states at the start of combat for later respawning
func _store_original_unit_states() -> void:
	original_board_units.clear()
	original_hand_units.clear()
	dead_units_final_stats.clear()
	# Reset resurrection for new combat
	_resurrection_used_this_combat = false
	
	# Store all board units
	for tile in player_area.unit_grid.units.keys():
		var unit = player_area.unit_grid.units[tile]
		if unit and unit.stats:
			var unit_stats_copy = unit.stats.duplicate()
			_clear_troll_temp_bonuses_on_stats(unit_stats_copy)
			_clear_imp_temp_bonuses_on_stats(unit_stats_copy)
			original_board_units.append({
				"stats": unit_stats_copy,
				"tile": tile,
				"max_health_reached": unit.max_health_reached
			})
	
	# Store all hand units from the loaded state (hand units aren't spawned in combat scene)
	for unit_data in loaded_hand_units:
		var stored_stats = unit_data["stats"].duplicate() if unit_data.has("stats") and unit_data["stats"] else null
		if stored_stats:
			_clear_troll_temp_bonuses_on_stats(stored_stats)
			_clear_imp_temp_bonuses_on_stats(stored_stats)
		original_hand_units.append({
			"stats": stored_stats,
			"tile": unit_data["tile"] if unit_data.has("tile") else Vector2i(-1, -1)
		})
	

# Prepare all units for combat by ensuring stats are loaded and ready
func _prepare_units_for_combat() -> void:
	
	# Check all player units and ensure their stats are properly loaded
	for unit in player_area.unit_grid.units.values():
		if unit != null:
			# Give units a chance to load their stats if they haven't yet
			if not unit.stats:
				# Wait for stats to load
				var attempts = 0
				while not unit.stats and attempts < 10:
					await get_tree().process_frame
					attempts += 1
	

# Apply family bonuses to all player units
func _apply_family_bonuses() -> void:
	var board_units = []

	# Collect all living units on the board
	for unit in player_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			board_units.append(unit)

	# Update family aura metadata through GameState
	GameState.apply_family_bonuses_to_board(board_units)

	# Apply combat start bonuses that need health modifications
	await _apply_combat_start_family_bonuses(board_units)

	# ...existing code...

# Apply combat start family bonuses (like troll health)
func _apply_combat_start_family_bonuses(units: Array) -> void:
	var any_bonus_applied = false
	var buff_sound_played = false  # Track if we've already played the buff sound once
	for unit in units:
		if unit and unit.stats:
			var attack_gained = 0
			var health_gained = 0

			# === HEALTH BONUSES ===

			# Troll Combat Health - +2 health at combat start for trolls when 2+ trolls
			if unit.stats.has_meta("family_troll_combat_health"):
				unit.stats.health += 2
				health_gained += 2
				# Update max health tracking
				if unit.max_health_reached < unit.stats.health:
					unit.max_health_reached = unit.stats.health

			# Rat Health - +1 health for all rats when 3+ rats
			if unit.stats.has_meta("family_rat_health"):
				unit.stats.health += 1
				health_gained += 1
				# Update max health tracking
				if unit.max_health_reached < unit.stats.health:
					unit.max_health_reached = unit.stats.health

			# Golem Health - +1 health for all units when 2+ golems
			if unit.stats.has_meta("family_golem_health"):
				unit.stats.health += 1
				health_gained += 1
				# Update max health tracking
				if unit.max_health_reached < unit.stats.health:
					unit.max_health_reached = unit.stats.health

			# Leviathan Health - +2 health for all leviathans when 2+ leviathans
			if unit.stats.has_meta("family_leviathan_health"):
				unit.stats.health += 2
				health_gained += 2
				# Update max health tracking
				if unit.max_health_reached < unit.stats.health:
					unit.max_health_reached = unit.stats.health

			# === ATTACK BONUSES ===

			# Rat Attack - +1 attack for all rats when 2+ rats
			if unit.stats.has_meta("family_rat_attack"):
				unit.stats.attack += 1
				attack_gained += 1

			# Imp Attack - +1 attack for all imps when 2+ imps
			if unit.stats.has_meta("family_imp_attack"):
				unit.stats.attack += 1
				attack_gained += 1

			# Spectre Attack - +1 attack for all spectres when 2+ spectres
			if unit.stats.has_meta("family_spectre_attack"):
				unit.stats.attack += 1
				attack_gained += 1

			# Harpy Attack - Attack bonus based on harpy count (2+: +1, 4+: +2)
			if unit.stats.has_meta("family_harpy_attack_bonus"):
				var harpy_bonus = unit.stats.get_meta("family_harpy_attack_bonus")
				unit.stats.attack += harpy_bonus
				attack_gained += harpy_bonus
			elif unit.stats.has_meta("family_harpy_attack"):
				unit.stats.attack += 1
				attack_gained += 1
			
			# === APPLY VISUAL EFFECTS ===

			if attack_gained > 0 or health_gained > 0:
				# Update the display
				unit.set_stats(unit.stats)

				# Pulse the family icon when bonuses are applied
				_pulse_family_icon(unit)

				# Show appropriate visual effect
				if attack_gained > 0 and health_gained > 0:
					# Both attack and health gained
					if unit.has_method("show_mixed_effect"):
						unit.show_mixed_effect(attack_gained, health_gained, 0, 0)
				elif attack_gained > 0:
					# Only attack gained
					if unit.has_method("show_buff_effect"):
						unit.show_buff_effect(attack_gained, 0)
				elif health_gained > 0:
					# Only health gained
					if unit.has_method("show_heal_effect"):
						unit.show_heal_effect(health_gained)

				# Play buff sound effect (only once for all bonuses)
				if not buff_sound_played and unit.has_node("Buff"):
					unit.get_node("Buff").play()
					buff_sound_played = true

				any_bonus_applied = true

	# Wait for effects to finish before continuing to individual abilities
	if any_bonus_applied:
		await get_tree().create_timer(1.2 / GameState.combat_setup_speed).timeout
# Apply family damage bonuses using dynamic calculation
func _apply_family_damage_bonus(attacker: Unit, base_damage: int) -> int:
	var final_damage = base_damage

	# Only apply family bonuses to player units
	if not attacker in player_area.unit_grid.units.values():
		return final_damage

	# Pack Hunter - dynamic bonus based on living rats (applied during combat, not at start)
	# This is dynamic because it changes as rats die during combat
	if attacker.stats.has_meta("family_pack_hunter"):
		# Count living rats on the board
		var living_rats = 0
		for unit in player_area.unit_grid.units.values():
			if unit and unit.stats and unit.stats.health > 0:
				var unit_families = GameState.family_system.get_unit_families(unit.stats.name)
				if GameState.family_system.FamilyType.RAT in unit_families:
					living_rats += 1

		# +1 damage per other rat
		var pack_hunter_bonus = max(0, living_rats - 1)
		if pack_hunter_bonus > 0:
			final_damage += pack_hunter_bonus
			# Pulse the family icon when bonus is applied
			_pulse_family_icon(attacker)

	return final_damage

# Apply family defense bonuses using metadata
func _apply_family_defense_bonus(defender: Unit, incoming_damage: int) -> int:
	var final_damage = incoming_damage

	# Only apply family bonuses to player units
	if not defender in player_area.unit_grid.units.values():
		return final_damage

	# Golem Armor - reduce damage by 1 when 3+ golems
	if defender.stats.has_meta("family_golem_armor"):
		var armor_value = 1  # Flat reduction of 1
		final_damage = max(1, final_damage - armor_value)
		# Pulse the family icon when armor is applied
		_pulse_family_icon(defender)

	# Golem Fortress - reduce damage by 2 when 4+ golems
	if defender.stats.has_meta("family_golem_fortress"):
		var fortress_value = 2  # Flat reduction of 2
		final_damage = max(1, final_damage - fortress_value)
		# Pulse the family icon when fortress is applied
		_pulse_family_icon(defender)

	# Spectre Ethereal Form - 25% chance to avoid damage when 4+ spectres
	if defender.stats.has_meta("family_spectre_dodge"):
		var dodge_chance = 25.0  # 25% dodge chance
		if randf() < (dodge_chance / 100.0):
			final_damage = 0
			# Pulse the family icon when dodge is successful
			_pulse_family_icon(defender)
	return final_damage

func _pulse_family_icon(unit: Unit) -> void:
	"""Pulse the family icon on a unit when a family effect triggers"""
	if not unit or not is_instance_valid(unit):
		print("DEBUG: Unit is null or invalid")
		return

	# Find the Icon node in the unit's StatsBar
	var icon_container = unit.get_node_or_null("Stats/StatsBar/Icon")
	if not icon_container:
		print("DEBUG: Icon container not found for unit: ", unit.stats.name if unit.stats else "unknown")
		return

	# Get the first child (the actual icon sprite)
	if icon_container.get_child_count() == 0:
		print("DEBUG: Icon container has no children for unit: ", unit.stats.name if unit.stats else "unknown")
		return

	var icon = icon_container.get_child(0)
	if not icon:
		print("DEBUG: Icon child is null for unit: ", unit.stats.name if unit.stats else "unknown")
		return

	# Animate the icon container itself, not the child TextureRect
	# (The container has fixed size, so scaling the child gets clipped)
	print("DEBUG: Pulsing icon for unit: ", unit.stats.name if unit.stats else "unknown")
	print("DEBUG: Icon container scale: ", icon_container.scale)

	# Set pivot offset to center for scaling from center
	icon_container.pivot_offset = icon_container.size / 2.0

	# Store original scale and calculate target
	var original_scale = icon_container.scale
	var target_scale = original_scale * 2.0  # 2x bigger

	print("DEBUG: Target scale: ", target_scale)

	# Create a tween on the icon container
	var tween = icon_container.create_tween()
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_BACK)

	# Scale up then back down (chained sequentially)
	tween.tween_property(icon_container, "scale", target_scale, 0.6)
	tween.tween_property(icon_container, "scale", original_scale, 0.6)

	# Also pulse the corresponding family tracker icon
	_pulse_family_tracker_icon(unit)

func _pulse_family_tracker_icon(unit: Unit) -> void:
	"""Pulse the family tracker icon that matches the unit's family"""
	if not unit or not unit.stats:
		return

	# Get the unit's family
	var unit_families = GameState.family_system.get_unit_families(unit.stats.name)
	if unit_families.size() == 0:
		return

	var family_type = unit_families[0]  # Get the first family

	# Map family enum to icon node name
	var family_icon_names = {
		FamilySystem.FamilyType.RAT: "rat",
		FamilySystem.FamilyType.GOLEM: "golem",
		FamilySystem.FamilyType.IMP: "imp",
		FamilySystem.FamilyType.TROLL: "troll",
		FamilySystem.FamilyType.SPECTRE: "spetre",  # Note: typo in the original scene
		FamilySystem.FamilyType.LEVIATHAN: "leviathan",
		FamilySystem.FamilyType.HARPY: "leviathan"  # Using leviathan as placeholder
	}

	var icon_name = family_icon_names.get(family_type)
	if not icon_name:
		return

	# Find the family tracker icon
	var family_icon = get_node_or_null("inGameUI/statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/" + icon_name)
	if not family_icon:
		print("DEBUG: Family tracker icon not found for: ", icon_name)
		return

	print("DEBUG: Pulsing family tracker icon: ", icon_name)

	# Set pivot offset to center for scaling from center
	family_icon.pivot_offset = family_icon.size / 2.0

	# Store original scale and calculate target
	var original_scale = family_icon.scale
	var target_scale = original_scale * 2.0  # 2x bigger

	# Create a tween on the family icon
	var tween = family_icon.create_tween()
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_BACK)

	# Scale up then back down (chained sequentially)
	tween.tween_property(family_icon, "scale", target_scale, 0.6)
	tween.tween_property(family_icon, "scale", original_scale, 0.6)

# Apply Imp family death effects (Infernal Chains and Infernal Sacrifice)
func _apply_imp_death_effects(dead_imp: Unit, killer: Unit) -> void:
	"""Apply Infernal Chains and Infernal Sacrifice when an Imp dies"""
	# Validate the unit is still valid and not already freed
	if not dead_imp or not is_instance_valid(dead_imp):
		return

	if not dead_imp.stats:
		return

	# Only apply to player imps
	if not dead_imp in player_area.unit_grid.units.values():
		return

	# Check if dead unit is an Imp
	var imp_families = GameState.family_system.get_unit_families(dead_imp.stats.name)
	if not (GameState.family_system.FamilyType.IMP in imp_families):
		return

	# Infernal Chains (Tier 3) - Killer takes 2 damage
	if dead_imp.stats.has_meta("family_imp_chains"):
		if killer and is_instance_valid(killer) and killer.stats and killer.stats.health > 0:
			# Check if killer is berserk boss (don't damage them)
			var killer_is_berserk_boss = (enemy_stats.is_boss and boss_is_berserk and killer in enemy_area.unit_grid.units.values())
			if not killer_is_berserk_boss:
				# Pulse the family icon on the dead imp
				_pulse_family_icon(dead_imp)
				killer.stats.health -= 2
				_update_health_display(killer)
				_show_damage_popup(killer, 2)
				
				# Update boss health bar if this is a boss fight
				if enemy_stats.is_boss:
					_update_boss_health()
				
				await get_tree().create_timer(0.3 / GameState.combat_setup_speed).timeout

	# Infernal Sacrifice (Tier 4) - All other living Imps gain +1/+1 (TEMPORARY - resets after combat)
	if dead_imp.stats.has_meta("family_imp_sacrifice"):
		var living_imps = []

		# Find all living Imps in the player area
		for unit in player_area.unit_grid.units.values():
			if unit and unit != dead_imp and unit.stats and unit.stats.health > 0:
				var unit_families = GameState.family_system.get_unit_families(unit.stats.name)
				if GameState.family_system.FamilyType.IMP in unit_families:
					living_imps.append(unit)

		# Apply +1/+1 buff to each living Imp (temporary - doesn't modify base stats)
		var buff_sound_played = false  # Track if we've already played the buff sound once
		for imp in living_imps:
			imp.stats.attack += 1
			imp.stats.health += 1

			var temp_attack_bonus = imp.stats.get_meta("imp_temp_attack") if imp.stats.has_meta("imp_temp_attack") else 0
			var temp_health_bonus = imp.stats.get_meta("imp_temp_health") if imp.stats.has_meta("imp_temp_health") else 0
			imp.stats.set_meta("imp_temp_attack", temp_attack_bonus + 1)
			imp.stats.set_meta("imp_temp_health", temp_health_bonus + 1)

			# DO NOT update max_health_reached for temporary bonuses
			# This ensures units respawn at correct health after combat

			# Update display
			imp.set_stats(imp.stats)

			# Pulse the family icon when receiving sacrifice buff
			_pulse_family_icon(imp)

			# Show mixed effect (attack and health buff)
			if imp.has_method("show_mixed_effect"):
				imp.show_mixed_effect(1, 1, 0, 0)

			# Play buff sound (only once for all imps)
			if not buff_sound_played and imp.has_node("Buff"):
				imp.get_node("Buff").play()
				buff_sound_played = true

		if living_imps.size() > 0:
			await get_tree().create_timer(0.8 / GameState.combat_setup_speed).timeout

# Apply Spectre death effects (Death Curse)
func _apply_spectre_death_effects(dead_spectre: Unit) -> void:
	"""Apply Death Curse when a Spectre dies - reduce all enemy attack by 1"""
	# Validate the unit is still valid and not already freed
	if not dead_spectre or not is_instance_valid(dead_spectre):
		return

	if not dead_spectre.stats:
		return

	# Only apply to player spectres
	if not dead_spectre in player_area.unit_grid.units.values():
		return

	# Check if dead unit is a Spectre
	var spectre_families = GameState.family_system.get_unit_families(dead_spectre.stats.name)
	if not (GameState.family_system.FamilyType.SPECTRE in spectre_families):
		return

	# Check if this Spectre has the Death Curse ability
	if not dead_spectre.stats.has_meta("family_spectre_death_curse"):
		return

	# Pulse the family icon on the dead spectre
	_pulse_family_icon(dead_spectre)

	# Reduce attack of ALL enemy units by 1
	var cursed_enemies = []
	for unit in enemy_area.unit_grid.units.values():
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
			# Reduce attack by 1 (minimum 1)
			if unit.stats.attack > 1:
				unit.stats.attack -= 1
				unit.stats.base_attack -= 1
				cursed_enemies.append(unit)

	# Apply visual effects to all cursed enemies
	for enemy in cursed_enemies:
		# Update display
		enemy.set_stats(enemy.stats)

		# Show debuff effect (negative attack)
		if enemy.has_method("show_debuff_effect"):
			enemy.show_debuff_effect(1, 0)

		# Play debuff sound
		if enemy.has_node("Debuff"):
			enemy.get_node("Debuff").play()

	# Add a delay if any enemies were cursed
	if cursed_enemies.size() > 0:
		await get_tree().create_timer(0.8 / GameState.combat_setup_speed).timeout

# Apply Leviathan splash damage (Tidal Surge and Tsunami)
func _apply_leviathan_splash_damage(leviathan: Unit, primary_target: Unit) -> void:
	"""Apply splash damage after Leviathan attacks"""
	if not leviathan or not leviathan.stats:
		return

	# Only apply to player Leviathans
	if not leviathan in player_area.unit_grid.units.values():
		return

	# Check if this unit is a Leviathan
	var leviathan_families = GameState.family_system.get_unit_families(leviathan.stats.name)
	if not (GameState.family_system.FamilyType.LEVIATHAN in leviathan_families):
		return

	# Determine which tier of splash damage
	var has_tsunami = leviathan.stats.has_meta("family_leviathan_tsunami")
	var has_tidal_surge = leviathan.stats.has_meta("family_leviathan_tidal_surge")

	if not has_tsunami and not has_tidal_surge:
		return

	# Get enemy area (where the splash should hit)
	var target_area = enemy_area

	# Collect living enemies (excluding the primary target)
	var splash_targets = []
	for unit in target_area.unit_grid.units.values():
		if unit and is_instance_valid(unit) and unit.stats and unit.stats.health > 0:
			if unit != primary_target:  # Don't splash the unit we just attacked
				splash_targets.append(unit)

	if splash_targets.size() == 0:
		return  # No valid splash targets

	var splash_damage = 0
	var targets_to_hit = []

	if has_tsunami:
		# Tier 4: Deal 2 splash damage to ALL other enemies
		splash_damage = 2
		targets_to_hit = splash_targets
	elif has_tidal_surge:
		# Tier 3: Deal 1 splash damage to a random enemy
		splash_damage = 1
		var random_target = splash_targets[randi() % splash_targets.size()]
		targets_to_hit = [random_target]

	# Apply splash damage to each target
	for target in targets_to_hit:
		if not target or not is_instance_valid(target) or not target.stats:
			continue

		# Check if target is a berserk boss (invulnerable)
		var is_berserk_boss = (enemy_stats.is_boss and boss_is_berserk and target in enemy_area.unit_grid.units.values())
		if is_berserk_boss:
			continue  # Skip invulnerable boss

		# Apply damage
		target.stats.health -= splash_damage

		# Update max health tracking
		if target.max_health_reached < target.stats.health:
			target.max_health_reached = target.stats.health

		# Update display
		target.set_stats(target.stats)
		_update_health_display(target)

		# Show damage popup
		_show_damage_popup(target, splash_damage)
		
		# Handle death if unit died from splash
		if target.stats.health <= 0:
			call_deferred("_handle_unit_death", target, leviathan)

	# Update boss health bar if this is a boss fight
	if enemy_stats.is_boss:
		_update_boss_health()

	# Add a small delay if splash damage was dealt
	if targets_to_hit.size() > 0:
		await get_tree().create_timer(0.3 / GameState.combat_setup_speed).timeout

# Apply troll battle bonuses after surviving a combat round
func _apply_troll_battle_bonuses(unit_a: Unit, unit_b: Unit) -> void:
	"""Apply Battle Rage (Tier 3) or Unstoppable (Tier 4) to trolls that survived combat"""
	var trolls_to_buff = []

	# Check both units that just fought
	for unit in [unit_a, unit_b]:
		if not unit or not is_instance_valid(unit):
			continue
		if not unit.stats or unit.stats.health <= 0:
			continue

		# Only apply to player trolls
		if not unit in player_area.unit_grid.units.values():
			continue

		# Check if this unit is a troll
		var unit_families = GameState.family_system.get_unit_families(unit.stats.name)
		if not (GameState.family_system.FamilyType.TROLL in unit_families):
			continue

		# Check which tier bonus they have
		var has_unstoppable = unit.stats.has_meta("family_troll_unstoppable")
		var has_battle_rage = unit.stats.has_meta("family_troll_battle_rage")

		if has_unstoppable or has_battle_rage:
			trolls_to_buff.append({
				"unit": unit,
				"unstoppable": has_unstoppable
			})

	# Apply bonuses to all trolls that survived
	var buff_sound_played = false  # Track if we've already played the buff sound once
	for troll_data in trolls_to_buff:
		var troll = troll_data.unit
		var is_unstoppable = troll_data.unstoppable

		if is_unstoppable:
			# Tier 4: +1 attack and +1 health (TEMPORARY - resets after combat)
			var attack_gain = 1
			var health_gain = 1
			troll.stats.attack += attack_gain
			troll.stats.health += health_gain
			
			# Track the temporary bonuses
			var accumulated_attack = troll.stats.get_meta("troll_temp_attack") if troll.stats.has_meta("troll_temp_attack") else 0
			var accumulated_health = troll.stats.get_meta("troll_temp_health") if troll.stats.has_meta("troll_temp_health") else 0
			troll.stats.set_meta("troll_temp_attack", accumulated_attack + attack_gain)
			troll.stats.set_meta("troll_temp_health", accumulated_health + health_gain)

			# Update max health tracking
			if troll.max_health_reached < troll.stats.health:
				troll.max_health_reached = troll.stats.health

			# Update display
			troll.set_stats(troll.stats)

			# Pulse the family icon
			_pulse_family_icon(troll)

			# Show visual effect
			if troll.has_method("show_mixed_effect"):
				troll.show_mixed_effect(attack_gain, health_gain, 0, 0)

			# Play buff sound (only once for all trolls)
			if not buff_sound_played and troll.has_node("Buff"):
				troll.get_node("Buff").play()
				buff_sound_played = true
		else:
			# Tier 3: +1 attack only (TEMPORARY - resets after combat)
			var attack_gain = 1
			troll.stats.attack += attack_gain
			
			# Track the temporary bonus
			var accumulated_attack = troll.stats.get_meta("troll_temp_attack") if troll.stats.has_meta("troll_temp_attack") else 0
			troll.stats.set_meta("troll_temp_attack", accumulated_attack + attack_gain)

			# Update display
			troll.set_stats(troll.stats)

			# Pulse the family icon
			_pulse_family_icon(troll)

			# Show visual effect
			if troll.has_method("show_buff_effect"):
				troll.show_buff_effect(attack_gain, 0)

			# Play buff sound (only once for all trolls)
			if not buff_sound_played and troll.has_node("Buff"):
				troll.get_node("Buff").play()
				buff_sound_played = true

	# Add a small delay if any trolls were buffed
	if trolls_to_buff.size() > 0:
		await get_tree().create_timer(0.6 / GameState.combat_setup_speed).timeout

# Trigger Infernal Harvest for all Ashwraiths when a friendly unit dies
func _trigger_infernal_harvest():
	for unit in player_area.unit_grid.units.values():
		if unit != null and unit is AshwraithUnit and unit.stats.has_meta("infernal_harvest_active"):
			unit.on_friendly_unit_death()

# Trigger Stone Inheritance when a Rolet dies
func _trigger_stone_inheritance(dead_rolet: RoletUnit, inherited_health: int):
	if inherited_health <= 0:
		return
	
	# Find all living friendly units (excluding the dead Rolet)
	var living_allies = []
	for unit in player_area.unit_grid.units.values():
		if unit != null and unit != dead_rolet and unit.stats and unit.stats.health > 0:
			living_allies.append(unit)
	
	if living_allies.size() == 0:
		return
	
	# Pick a random ally to inherit the health
	var heir = living_allies[randi() % living_allies.size()]
	
	# Give the heir temporary health for this combat only
	heir.stats.health += inherited_health
	heir.set_stats(heir.stats)
	# Play inheritance sound effect
	if dead_rolet.has_node("Buff"):
		dead_rolet.get_node("Buff").play()

# Apply Coral Colossus immunity to damage calculation
func _apply_coral_aegis_immunity(unit: Unit, damage: int) -> int:
	if not unit or not unit.stats:
		return damage
	
	# Check if this unit has first damage immunity and hasn't used it yet
	if unit.stats.has_meta("coral_first_damage_immunity"):
		# Remove the immunity (first instance only)
		unit.stats.remove_meta("coral_first_damage_immunity")
		if unit.has_method("show_shield_effect"):
			unit.show_shield_effect()
		# Ignore this damage
		return 0
	
	# Normal damage
	return damage

# Handle Submerge ability when units take lethal damage (Drownfang Raider ability)
func _handle_submerge_ability(unit: Unit) -> bool:
	if not unit or not unit.stats:
		return false

	# Check if this unit has Submerge and hasn't used it yet
	if unit.stats.has_meta("submerge_active"):
		# Remove the submerge ability (one-time use)
		unit.stats.remove_meta("submerge_active")
		# Set health to 1 instead of dying
		unit.stats.health = 1
		unit.set_stats(unit.stats)

		# Show Drownfang icon animation
		if unit.has_method("show_submerge_effect"):
			unit.show_submerge_effect()

		return true  # Indicate that death was prevented

	return false

# Play attack sound based on unit's family
func _play_family_attack_sound(unit: Unit) -> void:
	if not unit or not unit.stats:
		return
	
	var sound_name = ""
	
	# Check if this is a worm enemy unit
	if unit.stats.name == "Worm":
		sound_name = "worm"
	else:
		# Get unit's families for player units
		var families = GameState.family_system.get_unit_families(unit.stats.name)
		
		if families.is_empty():
			return
		
		# If unit has multiple families, pick one randomly
		var chosen_family = families[randi() % families.size()]
		
		# Map family enum to sound file name
		match chosen_family:
			GameState.family_system.FamilyType.RAT:
				sound_name = "rat"
			GameState.family_system.FamilyType.GOLEM:
				sound_name = "golem"
			GameState.family_system.FamilyType.IMP:
				sound_name = "imp"
			GameState.family_system.FamilyType.TROLL:
				sound_name = "troll"
			GameState.family_system.FamilyType.SPECTRE:
				sound_name = "spectre"
			GameState.family_system.FamilyType.LEVIATHAN:
				sound_name = "leviathan"
	
	if sound_name == "":
		return
	
	# Load and play the sound
	var sound_path = "res://assets/sfx/units/%s.mp3" % sound_name
	if ResourceLoader.exists(sound_path):
		var sound = load(sound_path)
		var audio_player = AudioStreamPlayer.new()
		add_child(audio_player)
		audio_player.stream = sound
		audio_player.volume_db = -20.0
		audio_player.play()
		# Clean up after playing (don't await, let it play independently)
		audio_player.finished.connect(func(): audio_player.queue_free())


# Call this ONLY when changing scenes (e.g., in _exit_tree, _ready for new scene, or when returning to main menu)
func _reset_tide_serpent_effects(area: PlayArea) -> void:
	if not area:
		return
	# Do NOT restore crushed attack during combat or on unit death
	# Only restore attacks when the scene changes (see comment above)
	# Then restore any remaining crushed attacks (safety fallback)
	for unit in area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.has_meta("tideserpent_original_attack"):
			var original_attack = unit.stats.get_meta("tideserpent_original_attack")
			unit.stats.attack = original_attack
			unit.stats.remove_meta("tideserpent_original_attack")
			unit.set_stats(unit.stats)

func _reset_troll_family_bonuses(area: PlayArea) -> void:
	"""Reset temporary troll family bonuses gained during combat"""
	if not area:
		return
	
	for unit in area.unit_grid.units.values():
		if unit and unit.stats:
			_clear_troll_temp_bonuses_on_stats(unit.stats)
			unit.set_stats(unit.stats)

func _reset_imp_family_bonuses(area: PlayArea) -> void:
	"""Reset temporary imp family bonuses gained during combat"""
	if not area:
		return
	
	for unit in area.unit_grid.units.values():
		if unit and unit.stats:
			_clear_imp_temp_bonuses_on_stats(unit.stats)
			unit.set_stats(unit.stats)

func _clear_troll_temp_bonuses_on_stats(stats: UnitStats) -> void:
	if not stats:
		return

	if stats.has_method("initialize_base_stats"):
		stats.initialize_base_stats()

	var base_attack = stats.base_attack if "base_attack" in stats and stats.base_attack > 0 else stats.attack
	var base_health = stats.base_health if "base_health" in stats and stats.base_health > 0 else stats.health

	if stats.has_meta("troll_temp_attack"):
		var temp_attack = int(stats.get_meta("troll_temp_attack"))
		stats.attack = max(base_attack, stats.attack - temp_attack)
		stats.remove_meta("troll_temp_attack")

	if stats.has_meta("troll_temp_health"):
		var temp_health = int(stats.get_meta("troll_temp_health"))
		stats.health = max(base_health, stats.health - temp_health)
		stats.remove_meta("troll_temp_health")

func _clear_imp_temp_bonuses_on_stats(stats: UnitStats) -> void:
	if not stats:
		return

	# Initialize base stats if the method exists
	if stats.has_method("initialize_base_stats"):
		stats.initialize_base_stats()

	var base_attack = stats.base_attack if "base_attack" in stats and stats.base_attack > 0 else stats.attack
	var base_health = stats.base_health if "base_health" in stats and stats.base_health > 0 else stats.health

	# Clear imp temporary attack bonus
	if stats.has_meta("imp_temp_attack"):
		var temp_attack = int(stats.get_meta("imp_temp_attack"))
		stats.attack = max(base_attack, stats.attack - temp_attack)
		stats.remove_meta("imp_temp_attack")

	# Clear imp temporary health bonus
	if stats.has_meta("imp_temp_health"):
		var temp_health = int(stats.get_meta("imp_temp_health"))
		stats.health = max(base_health, stats.health - temp_health)
		stats.remove_meta("imp_temp_health")

func _clear_tideserpent_temp_bonuses_on_stats(stats: UnitStats) -> void:
	if not stats:
		return
	
	# Restore original attack if it was crushed by Tide Serpent
	if stats.has_meta("tideserpent_original_attack"):
		var original_attack = stats.get_meta("tideserpent_original_attack")
		stats.attack = original_attack
		stats.remove_meta("tideserpent_original_attack")

## Input Blocking for Combat Phases ##

func _create_input_blocker() -> void:
	"""Create a transparent overlay that blocks all input to cards during setup phase"""
	# Create a CanvasLayer to ensure it's on top
	input_blocker_layer = CanvasLayer.new()
	input_blocker_layer.name = "CombatInputBlockerLayer"
	input_blocker_layer.layer = 200  # Above overlay layer to block reward UI buttons

	# Create the blocking ColorRect
	input_blocker = ColorRect.new()
	input_blocker.name = "CombatInputBlocker"
	input_blocker.color = Color(0, 0, 0, 0)  # Fully transparent
	input_blocker.mouse_filter = Control.MOUSE_FILTER_STOP  # Block all mouse input

	# Cover the entire screen
	input_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	input_blocker.offset_left = 0
	input_blocker.offset_top = 0
	input_blocker.offset_right = 0
	input_blocker.offset_bottom = 0

	# Add blocker to layer, then layer to scene
	input_blocker_layer.add_child(input_blocker)
	add_child(input_blocker_layer)

func _remove_input_blocker() -> void:
	"""Remove the input blocker when combat actually starts"""
	if input_blocker_layer and is_instance_valid(input_blocker_layer):
		input_blocker_layer.queue_free()
		input_blocker_layer = null
		input_blocker = null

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
	var slot_global_pos = player_area.get_global_from_tile(tile)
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

func _start_active_effect_pulses(unit: Unit) -> void:
	"""Start pulsing the icon for units with active effects like shields, taunt, etc."""
	if not unit or not unit.stats:
		return
	
	# Check for Thunder Shield
	if unit.has_meta("thunder_shield"):
		if unit.has_method("_start_ability_icon_pulse"):
			unit.call("_start_ability_icon_pulse")
	
	# Check for Taunt (Magma Sentinel)
	if unit.stats.has_meta("has_taunt") and unit.stats.get_meta("has_taunt"):
		if unit.has_method("_start_ability_icon_pulse"):
			unit.call("_start_ability_icon_pulse")
	
	# Check for Coral Aegis immunity
	if unit.stats.has_meta("coral_first_damage_immunity"):
		if unit.has_method("_start_ability_icon_pulse"):
			unit.call("_start_ability_icon_pulse")
	
	# Check for Ashen Harpy attack buff
	if unit.stats.has_meta("ashen_harpy_attack_buff"):
		if unit.has_method("_start_ability_icon_pulse"):
			unit.call("_start_ability_icon_pulse")
