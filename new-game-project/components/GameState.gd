extends Node

# Signals
signal font_changed()  # Emitted when font setting changes

# Define the game steps
# Tutorial flow: Shop1 -> Fight1 -> Shop2 -> Combine -> Fight2 (final)
enum GameStep {
	STEP_1,        # Initial game flow screen - show Shop button
	STEP_1_1,      # First shop: Buy unit to board, put in bag (advances when in bag)
	STEP_1_1B,     # First shop: Open bag (advances when bag opens)
	STEP_1_2,      # First shop: Drag unit back to board (advances when back on board)
	STEP_1_3,      # First shop: Place 2 more units to get 3 total (click Next when ready)
	FIGHT_1,       # First fight (during combat)
	SHOP_2,        # Second shop visit (after first fight)
	STEP_2_9,      # Back to game flow manager - show Combine button (after second shop)
	COMBINE,       # Combine screen
	FIGHT_2        # Final fight (tutorial complete after this)
}

# Track the current step
var current_step: GameStep = GameStep.STEP_1

# Store board and hand states
var board_units: Array = []
var hand_units: Array = []
var hand_units_count: int = 0

var global_unit_pool: UnitPool
var last_generated_round: int = -1

# Family system
var family_system: FamilySystem

# Stats tracking system
var stats_tracker: Node  # CombatStatsTracker

# Fade transition settings
var fade_overlay: ColorRect = null
var loading_label: Label = null
var fade_duration: float = 0.8  # Longer to allow button sounds to play
var fade_in_progress: bool = false

# Global animation input blocker
var animation_block_layer: CanvasLayer = null
var animation_blocker: ColorRect = null
var animation_block_count: int = 0

# Intro screen settings
var intro_target_scene: String = ""  # Used to pass target scene to intro screen

# Settings
var master_volume: float = 50.0  # 0-100
var combat_setup_speed: float = 1.0  # 1x, 2x, or 4x speed multiplier for setup phase and combat
var use_pixel_font: bool = true  # true = pixel font (calamity.otf), false = normal font

# Font resources
var pixel_font: FontFile = null
var normal_font: Font = null

@export var round_1_enemies: Array[EnemyStats] = []
@export var round_2_enemies: Array[EnemyStats] = []
@export var round_3_enemies: Array[EnemyStats] = []
@export var round_4_enemies: Array[EnemyStats] = []

func _ready():
	# Load the unit pool but don't generate it yet
	global_unit_pool = preload("res://data/unit_pool/unit_pool.tres")

	# Load font resources
	pixel_font = load("res://assets/font/calamity.otf")
	# Create a SystemFont for normal font - clean sans-serif
	normal_font = SystemFont.new()
	# Use clean sans-serif fonts for readability
	normal_font.font_names = ["Arial", "Helvetica", "Liberation Sans", "DejaVu Sans", "Verdana"]
	# Slightly increase weight for better readability
	normal_font.font_weight = 600
	# Make it slightly condensed to better fit UI layouts designed for pixel font
	normal_font.font_stretch = 90  # 90% width (default is 100)

	# Load saved settings
	load_settings()

	# Initialize family system
	family_system = FamilySystem.new()
	add_child(family_system)

	# Initialize stats tracker
	var CombatStatsTrackerClass = load("res://components/combat_stats_tracker.gd")
	stats_tracker = CombatStatsTrackerClass.new()
	add_child(stats_tracker)

	# Apply loaded audio volume
	var db_value = linear_to_db(master_volume / 100.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), db_value)

# Get the current font based on settings
func get_current_font() -> Font:
	if use_pixel_font:
		return pixel_font
	else:
		return normal_font

# Apply the current font to a label
func apply_font_to_label(label: Label) -> void:
	if not label:
		return
	var font = get_current_font()
	label.add_theme_font_override("font", font)

# Apply the current font to a RichTextLabel
func apply_font_to_rich_label(label: RichTextLabel) -> void:
	if not label:
		return
	var font = get_current_font()
	label.add_theme_font_override("normal_font", font)
	label.add_theme_font_override("bold_font", font)
	label.add_theme_font_override("italics_font", font)

# Save settings to file
func save_settings() -> void:
	var config = ConfigFile.new()
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("gameplay", "combat_setup_speed", combat_setup_speed)
	config.set_value("display", "use_pixel_font", use_pixel_font)

	var error = config.save("user://settings.cfg")
	if error != OK:
		push_error("Failed to save settings: " + str(error))

# Load settings from file
func load_settings() -> void:
	var config = ConfigFile.new()
	var error = config.load("user://settings.cfg")

	if error == OK:
		master_volume = config.get_value("audio", "master_volume", 50.0)
		combat_setup_speed = config.get_value("gameplay", "combat_setup_speed", 1.0)
		use_pixel_font = config.get_value("display", "use_pixel_font", true)

func save_state(board_state: Array, hand_state: Array) -> void:
	board_units = board_state
	hand_units = hand_state

func save_hand_count(count: int) -> void:
	hand_units_count = count

func get_hand_count() -> int:
	return hand_units_count

func load_state() -> Dictionary:
	return { 
		"board_units": board_units,
		"hand_units": hand_units,
		"hand_units_count": hand_units_count
	}

func update_step() -> void:
	match current_step:
		GameStep.STEP_1:
			current_step = GameStep.STEP_1_1
		GameStep.STEP_1_1:
			current_step = GameStep.STEP_1_1B
		GameStep.STEP_1_1B:
			current_step = GameStep.STEP_1_2
		GameStep.STEP_1_2:
			current_step = GameStep.STEP_1_3
		GameStep.STEP_1_3:
			current_step = GameStep.FIGHT_1  # After first shop, go to fight
		GameStep.FIGHT_1:
			current_step = GameStep.SHOP_2  # After first fight, go to second shop
		GameStep.SHOP_2:
			current_step = GameStep.STEP_2_9  # After second shop, go to game flow manager (combine button)
		GameStep.STEP_2_9:
			current_step = GameStep.COMBINE  # After combine button pressed, go to combine scene
		GameStep.COMBINE:
			current_step = GameStep.FIGHT_2  # After combine, go to final fight
		GameStep.FIGHT_2:
			# Tutorial complete - stay at FIGHT_2
			pass

func reset_state() -> void:
	board_units = []
	hand_units = []
	
	# Reset family system counts
	if family_system:
		family_system.reset_family_counts()

func reset_step() -> void:
	current_step = GameStep.STEP_1

# Add game modes (keep your existing tutorial enum/steps untouched)
enum GameMode { TUTORIAL, MAIN_GAME }
var game_mode: GameMode = GameMode.TUTORIAL

# Add a lightweight main-game loop (shop -> choice of combine/fight -> fight)
enum MainStep { SHOP, CHOICE, COMBINE, FIGHT }
var main_step: MainStep = MainStep.SHOP
var main_round: int = 1
const MAIN_MAX_ROUNDS: int = 12
var main_complete: bool = false
var should_retry_enemy: bool = false  # Track if we need to retry the same enemy
var combined_used_this_round: bool = false  # Track if player already combined this round

# Slot multiplier system - adds strategic depth after boss kills
# Maps board tile position (Vector2i) to multiplier value (int: 2x, 3x, etc.)
var slot_multipliers: Dictionary = {}  # Vector2i -> int
var first_slot_popup_shown: bool = false  # Track if first slot explanation popup has been shown
var slot_popup_active: bool = false  # Track if slot popup is currently displaying
var seen_unit_names: Array[String] = []  # Track which units the player has seen in shop

# UX toggles
# If true, show the map overlay briefly after winning a fight; default false to disable.
var show_map_after_win: bool = false

# Helper API (does not change your existing tutorial update_step)
func start_tutorial() -> void:
	game_mode = GameMode.TUTORIAL
	current_step = GameStep.STEP_1_1  # Start directly at the first board tutorial step

func start_main_game() -> void:
	game_mode = GameMode.MAIN_GAME
	main_step = MainStep.SHOP
	main_round = 1
	main_complete = false
	reset_state() # keep your existing board/hand clear
	combined_used_this_round = false
	slot_multipliers.clear()  # Clear multipliers for new game
	first_slot_popup_shown = false  # Reset popup flag for new game
	seen_unit_names.clear()  # Clear seen units for new game

	# Reset stats for new game
	if stats_tracker:
		stats_tracker.reset_stats()
	
	# Clear the unit pool to remove any leftover combined units from previous games
	if global_unit_pool:
		global_unit_pool.generate_unit_pool_for_round(main_round)
		last_generated_round = main_round

func advance() -> void:
	if game_mode == GameMode.TUTORIAL:
		update_step() # use your existing tutorial progression
	else:
		_advance_main_step()

func _advance_main_step() -> void:
	match main_step:
		MainStep.SHOP:
			# After shop, always go to CHOICE (combine/fight menu)
			main_step = MainStep.CHOICE
			combined_used_this_round = false  # entering a new planning phase for this round
		MainStep.CHOICE:
			# Player will manually set to COMBINE or FIGHT via choose_combine/choose_fight
			pass
		MainStep.COMBINE:
			# After combine, always go back to CHOICE/gameflow (with only fight button visible)
			main_step = MainStep.CHOICE
		MainStep.FIGHT:
			# If we're retrying, go back to shop but keep same round
			if should_retry_enemy:
				should_retry_enemy = false
				main_step = MainStep.SHOP
				# Reset combine availability on retry shop visit
				combined_used_this_round = false
			# Otherwise progress to next round
			elif main_round < MAIN_MAX_ROUNDS:
				main_round += 1
				main_step = MainStep.SHOP
				combined_used_this_round = false
			else:
				main_complete = true

# Check if current round is a boss (every 4th round: 4, 8, 12)
func is_boss_round() -> bool:
	return main_round % 4 == 0

# Check if combine is available this round (not available on boss rounds)
func can_combine_this_round() -> bool:
	# Can't combine on boss rounds, and only once per round
	return not combined_used_this_round

# Slot Multiplier System Functions
func assign_random_slot_multiplier(multiplier: int) -> Vector2i:
	"""Assigns a multiplier to a random slot that doesn't already have one.
	Returns the tile position that was assigned, or Vector2i(-1, -1) if all slots are taken.

	This ensures that 3x won't be placed on the same slot as 2x."""

	# Get all possible board slots (6x1 grid)
	var available_slots: Array[Vector2i] = []
	for x in range(6):
		var tile = Vector2i(x, 0)
		# Only add slots that DON'T already have a multiplier
		if not slot_multipliers.has(tile):
			available_slots.append(tile)

	if available_slots.size() == 0:
		print("WARNING: All slots already have multipliers!")
		return Vector2(-1, -1)  # No slots available

	# Pick a random slot from the available ones
	var chosen_slot = available_slots[randi() % available_slots.size()]
	slot_multipliers[chosen_slot] = multiplier

	print("✓ Assigned %dx multiplier to slot %s (from %d available slots)" % [multiplier, chosen_slot, available_slots.size()])
	return chosen_slot

func get_slot_multiplier(tile: Vector2i) -> int:
	"""Returns the multiplier for a given slot. Returns 1 if no multiplier is active."""
	return slot_multipliers.get(tile, 1)

func get_next_scene_path() -> String:
	if game_mode == GameMode.MAIN_GAME:
		match main_step:
			MainStep.SHOP:
				return "res://scenes/board/board.tscn"
			MainStep.CHOICE:
				return "res://scenes/game_flow_manager/GameFlowManager.tscn"
			MainStep.COMBINE:
				return "res://scenes/combine_board/combineboard.tscn"
			MainStep.FIGHT:
				return "res://scenes/forest_board/forestboard.tscn"
		return ""
	# Tutorial flow is driven by your UI in game_flow_manager, so stay there.
	return "res://scenes/game_flow_manager/GameFlowManager.tscn"

# Helper function to manually choose Combine (from CHOICE state)
func choose_combine() -> void:
	if game_mode == GameMode.MAIN_GAME and main_step == MainStep.CHOICE:
		main_step = MainStep.COMBINE

# Helper function to manually skip to Fight (from CHOICE state)
func choose_fight() -> void:
	if game_mode == GameMode.MAIN_GAME and main_step == MainStep.CHOICE:
		main_step = MainStep.FIGHT

func is_main_complete() -> bool:
	return main_complete

func get_unit_pool() -> UnitPool:
	if not global_unit_pool:
		global_unit_pool = preload("res://data/unit_pool/unit_pool.tres")
		global_unit_pool.generate_unit_pool_for_round(main_round)
		last_generated_round = main_round
	elif last_generated_round != main_round:
		# Only regenerate base pool, but preserve any added units
		var added_units = []
		# Save any combined units first
		for unit in global_unit_pool.unit_pool:
			if not unit.name in ["Rat", "Golem", "Flame Imp", "Moss Troll", "Spectre"]:  # Your base units
				added_units.append(unit)
		
		global_unit_pool.generate_unit_pool_for_round(main_round)
		
		# Add back the combined units
		for unit in added_units:
			global_unit_pool.add_unit(unit)
		
		last_generated_round = main_round
	
	return global_unit_pool

func get_enemies_for_round(current_round: int) -> EnemyStats:
	var enemy_pool: Array[EnemyStats] = []
	
	match current_round:
		1:
			enemy_pool = [
				preload("res://data/enemy/goblin.tres")
			]
		2:
			enemy_pool = [
				preload("res://data/enemy/goblin2.tres")
			]
		3:
			enemy_pool = [
				preload("res://data/enemy/goblin3.tres") 
			]
		4:
			enemy_pool = [
				preload("res://data/enemy/goblin_boss.tres") 
			]
		5:  enemy_pool = [
				preload("res://data/enemy/drowned.tres")
			] 
		6:
			enemy_pool = [
				preload("res://data/enemy/drowned2.tres")
			]
		7:
			enemy_pool = [
				preload("res://data/enemy/drowned3.tres") 
			]
		8:
			enemy_pool = [
				preload("res://data/enemy/drowned_boss.tres") 
			]
		9:
			enemy_pool = [
				preload("res://data/enemy/skeleton.tres") 
			]
		10:
			enemy_pool = [
				preload("res://data/enemy/skeleton2.tres") 
			]
		11:
			enemy_pool = [
				preload("res://data/enemy/skeleton3.tres") 
			]
		12:
			enemy_pool = [
				preload("res://data/enemy/skeleton_boss.tres") 
			]
	
	if enemy_pool.size() == 0:
		return null
	
	# Pick a random enemy from the pool
	var selected_enemy = enemy_pool[randi() % enemy_pool.size()]
	return selected_enemy

# Family system functions
func apply_family_bonuses_to_board(units_on_board: Array) -> void:
	if family_system:
		family_system.update_family_auras(units_on_board)

func get_active_family_bonuses() -> Dictionary:
	if family_system:
		return family_system.get_active_bonuses()
	return {}

func get_family_counts() -> Dictionary:
	if family_system:
		return family_system.get_family_counts()
	return {}

# Fade transition system
func change_scene_with_fade(scene_path: String, custom_duration: float = -1.0) -> void:
	var tree = get_tree()
	if not tree:
		return

	var root = tree.root
	if not root:
		return

	if fade_in_progress:
		return
	fade_in_progress = true
	_begin_animation_block()

	# Use custom duration if provided, otherwise use default
	var duration = custom_duration if custom_duration > 0 else fade_duration

	# Fade out all music/ambience in the current scene
	var current_scene = tree.current_scene
	if current_scene:
		var audio_players = []
		# Find all AudioStreamPlayer and AudioStreamPlayer2D nodes
		for node in current_scene.get_children():
			if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
				if node.playing:
					audio_players.append(node)

		# Recursively find audio players in children
		var stack = current_scene.get_children()
		while stack.size() > 0:
			var current = stack.pop_back()
			for child in current.get_children():
				if child is AudioStreamPlayer or child is AudioStreamPlayer2D:
					if child.playing and not audio_players.has(child):
						audio_players.append(child)
				stack.append(child)

		# Fade out all playing audio
		if audio_players.size() > 0:
			var audio_tween = root.create_tween()
			audio_tween.set_parallel(true)
			for player in audio_players:
				audio_tween.tween_property(player, "volume_db", -80.0, duration)

	# Create fade overlay if it doesn't exist
	if not fade_overlay:
		fade_overlay = ColorRect.new()
		fade_overlay.color = Color.BLACK
		fade_overlay.size = Vector2(1920, 1080)
		fade_overlay.position = Vector2.ZERO
		fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fade_overlay.modulate.a = 0.0

		# Add to a CanvasLayer to ensure it's on top
		var canvas_layer = CanvasLayer.new()
		canvas_layer.name = "FadeLayer"
		canvas_layer.layer = 1000
		canvas_layer.add_child(fade_overlay)
		root.add_child(canvas_layer)

	# Create loading label if it doesn't exist
	if not loading_label:
		loading_label = Label.new()
		loading_label.text = "Loading..."
		apply_font_to_label(loading_label)
		loading_label.add_theme_font_size_override("font_size", 48)
		loading_label.add_theme_color_override("font_color", Color.WHITE)
		loading_label.position = Vector2(1920 / 2 - 100, 1080 / 2 - 30)
		loading_label.size = Vector2(200, 60)
		loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		loading_label.visible = false
		loading_label.z_index = 10

		# Add to the fade layer
		var fade_layer = root.get_node_or_null("FadeLayer")
		if fade_layer:
			fade_layer.add_child(loading_label)

	var previous_mouse_filter = fade_overlay.mouse_filter
	fade_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	# Fade out
	var tween_out = root.create_tween()
	tween_out.tween_property(fade_overlay, "modulate:a", 1.0, duration)
	await tween_out.finished

	# Show loading text immediately after fade out (before blocking scene change)
	if loading_label:
		loading_label.visible = true

	# Give the UI a frame to render the loading text
	await tree.process_frame

	# Change scene (this is a blocking operation)
	tree.change_scene_to_file(scene_path)
	await tree.process_frame

	# Hide loading label after scene is loaded
	if loading_label:
		loading_label.visible = false

	# Fade in
	var tween_in = root.create_tween()
	tween_in.tween_property(fade_overlay, "modulate:a", 0.0, duration)
	await tween_in.finished

	fade_overlay.mouse_filter = previous_mouse_filter
	fade_in_progress = false
	_end_animation_block()

# Start intro screen with threaded loading of target scene
func start_intro_with_loading(intro_scene_path: String, target_scene_path: String) -> void:
	var tree = get_tree()
	if not tree:
		return

	var root = tree.root
	if not root:
		return

	if fade_in_progress:
		return
	fade_in_progress = true
	_begin_animation_block()

	# Store target scene in global variable so intro screen can access it
	intro_target_scene = target_scene_path

	# Fade out all music/ambience in the current scene
	var current_scene = tree.current_scene
	if current_scene:
		var audio_players = []
		# Find all AudioStreamPlayer and AudioStreamPlayer2D nodes
		for node in current_scene.get_children():
			if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
				if node.playing:
					audio_players.append(node)

		# Recursively find audio players in children
		var stack = current_scene.get_children()
		while stack.size() > 0:
			var current = stack.pop_back()
			for child in current.get_children():
				if child is AudioStreamPlayer or child is AudioStreamPlayer2D:
					if child.playing and not audio_players.has(child):
						audio_players.append(child)
				stack.append(child)

		# Fade out all playing audio
		if audio_players.size() > 0:
			var audio_tween = root.create_tween()
			audio_tween.set_parallel(true)
			for player in audio_players:
				audio_tween.tween_property(player, "volume_db", -80.0, fade_duration)

	# Create fade overlay if it doesn't exist
	if not fade_overlay:
		fade_overlay = ColorRect.new()
		fade_overlay.color = Color.BLACK
		fade_overlay.size = Vector2(1920, 1080)
		fade_overlay.position = Vector2.ZERO
		fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fade_overlay.modulate.a = 0.0

		# Add to a CanvasLayer to ensure it's on top
		var canvas_layer = CanvasLayer.new()
		canvas_layer.name = "FadeLayer"
		canvas_layer.layer = 1000
		canvas_layer.add_child(fade_overlay)
		root.add_child(canvas_layer)

	# Create loading label if it doesn't exist
	if not loading_label:
		loading_label = Label.new()
		loading_label.text = "Loading..."
		apply_font_to_label(loading_label)
		loading_label.add_theme_font_size_override("font_size", 48)
		loading_label.add_theme_color_override("font_color", Color.WHITE)
		loading_label.position = Vector2(1920 / 2 - 100, 1080 / 2 - 30)
		loading_label.size = Vector2(200, 60)
		loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		loading_label.visible = false
		loading_label.z_index = 10

		# Add to the fade layer
		var fade_layer = root.get_node_or_null("FadeLayer")
		if fade_layer:
			fade_layer.add_child(loading_label)

	var previous_mouse_filter = fade_overlay.mouse_filter
	fade_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	# Fade out
	var tween_out = root.create_tween()
	tween_out.tween_property(fade_overlay, "modulate:a", 1.0, fade_duration)
	await tween_out.finished

	# Show loading text immediately after fade out
	if loading_label:
		loading_label.visible = true

	# Give the UI a frame to render the loading text
	await tree.process_frame

	# Change to intro scene (fast load)
	tree.change_scene_to_file(intro_scene_path)
	await tree.process_frame

	# Hide loading label after scene is loaded
	if loading_label:
		loading_label.visible = false

	# Fade in
	var tween_in = root.create_tween()
	tween_in.tween_property(fade_overlay, "modulate:a", 0.0, fade_duration)
	await tween_in.finished

	fade_overlay.mouse_filter = previous_mouse_filter
	fade_in_progress = false
	_end_animation_block()

func _begin_animation_block() -> void:
	# Animation blocker removed: function is now a no-op to avoid creating
	# UI elements that intercept input. Kept as a stub so existing callers
	# don't need to be changed across the codebase.
	return

func _end_animation_block() -> void:
	# No-op: animation blocker has been removed. Keep stub for compatibility.
	return

func _ensure_animation_blocker() -> void:
	# Removed: no longer creates a top-level CanvasLayer/ColorRect that blocks input.
	return

func track_tween(tween: Tween) -> Tween:
	# Do not track tweens with an input-blocker anymore. Return tween unchanged.
	return tween

func begin_animation_block() -> void:
	# Stub kept for compatibility; no-op now.
	return

func end_animation_block() -> void:
	# Stub kept for compatibility; no-op now.
	return

# Force-clear any animation block state (use when UI must accept input immediately)
func clear_animation_block() -> void:
	# No-op: animation blocker removed. Kept to avoid changing callers.
	return
