class_name Shop
extends Node2D

const CELL_SIZE := Vector2(180, 305)

@onready var unit_mover: UnitMover = $UnitMover
@onready var unit_spawner: UnitSpawner = $UnitSpawner
@onready var sell_portal_node: Node = $SellPortal
var sell_portal: SellPortal = null
@onready var tooltip: TooltipClass = $Tooltip  # Ensure TooltipClass node exists
@onready var shop_container: ShopContainer = $ShopContainer
@onready var board_area: PlayArea = $PlayArea
@onready var hand_area: PlayArea = $HandArea
@onready var tutorial_popup = $TutorialPopup
@onready var tutorial_panel = $TutorialPopup/Panel
@onready var tutorial_text = $TutorialPopup/TutorialLabel

var hovered_unit: Node = null  # To store the currently hovered unit
var time_hover_started: float = -1.0  # To track the time when hover started (in milliseconds)
var hover_delay: float = 1000.0  # 1 second delay before showing tooltip (in milliseconds)

# --- Tutorial State History ---
var tutorial_state_history := {}
var player_stats := preload("res://data/player/player_stats.tres")

# Tutorial hint glow effects
var hint_timer: Timer = null
var shop_cards_glow: Node2D = null
var bag_button_glow: Node2D = null
var board_grid_glow: Node2D = null
var hand_area_glow: Node2D = null

# Slot multiplier visual indicators
var multiplier_labels: Dictionary = {}  # Vector2i -> Label
var slot_dimmer_overlay: CanvasLayer = null  # Dimmer overlay to highlight slot

func _ready() -> void:
	sell_portal = sell_portal_node as SellPortal
	if not sell_portal:
		push_error("SellPortal node is missing its script. Please ensure sell_portal.gd is attached.")
		return

	unit_spawner.unit_spawned.connect(unit_mover.setup_unit)
	unit_spawner.unit_spawned.connect(sell_portal.setup_unit)
	shop_container.unit_bought.connect(_on_unit_bought)
	$FightButton.fight_pressed.connect(_on_fight_button_pressed)
	
	# Listen for font changes
	GameState.font_changed.connect(_apply_fonts_to_scene)
	_apply_fonts_to_scene()
	
	# Start with idle animation if in tutorial, otherwise default
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		$Visuals/SellPortalAnimation.play("idle")
	else:
		$Visuals/SellPortalAnimation.play("default")
	
	# Connect to reroll button for tutorial advancement
	if shop_container.has_node("ShopContainer/RerollButton/HBoxContainer/RerollButton"):
		shop_container.get_node("ShopContainer/RerollButton/HBoxContainer/RerollButton").pressed.connect(_on_reroll_pressed)
	
	# Connect to sell portal for tutorial advancement
	sell_portal.unit_sold.connect(_on_unit_sold)
	
	# Connect to unit mover for tutorial advancement
	unit_mover.unit_moved_to_board.connect(_on_unit_moved_to_board)
	unit_mover.unit_moved_to_hand.connect(_on_unit_moved_to_hand)
	unit_mover.unit_drag_started.connect(_on_unit_drag_started)

	# Connect to bag open action so tutorial can advance only when the player opens the bag
	var button_menu = get_node_or_null("inGameUI/buttonMenu")
	if button_menu and button_menu.has_signal("bag_opened"):
		button_menu.bag_opened.connect(_on_bag_opened)

	# Reset tokens at the start of each shop phase
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		player_stats.tokens = 4
	elif GameState.game_mode == GameState.GameMode.TUTORIAL:
		player_stats.tokens = 6
	player_stats.changed.emit()

	# Restore the saved state with validation
	var states = GameState.load_state()
	if not states or not states.has("board_units") or not states.has("hand_units"):
		push_error("Failed to load game state or state is incomplete!")
		return

	var board_units = states["board_units"]
	var hand_units = states["hand_units"]

	# Validate play areas before spawning
	if not board_area or not is_instance_valid(board_area):
		push_error("board_area is not valid!")
		return

	if not hand_area or not is_instance_valid(hand_area):
		push_error("hand_area is not valid!")
		return

	_spawn_units(board_units, board_area)
	_spawn_units(hand_units, hand_area)

	# Update multiplier indicators after spawning units
	_update_multiplier_indicators()

	# Show first slot explanation popup if this is the first time seeing a multiplier slot
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		if GameState.slot_multipliers.size() > 0 and not GameState.first_slot_popup_shown:
			GameState.first_slot_popup_shown = true
			call_deferred("_show_first_slot_popup")

	# Initialize tutorial state history if in tutorial
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		tutorial_state_history.clear()
		tutorial_state_history[GameState.current_step] = {
			"board": get_board_state(),
			"hand": get_hand_state(),
			"tokens": player_stats.tokens
		}
		# Use call_deferred to ensure shop_container is fully ready
		call_deferred("_show_step_popup")
	else:
		# Main game mode - enable all interactions
		_enable_all_interactions()


func _on_unit_bought(unit_stats: UnitStats) -> void:
	# NOTE: With the new drag-based shop system, the unit already exists in the shop grid
	# and is being dragged to hand/board, so we DON'T spawn a duplicate here.
	# The old click-based system needed to spawn a unit, but drag system doesn't.
	# unit_spawner.spawn_unit(unit_stats)  # REMOVED - prevents duplicate spawning

	# Track stats
	if GameState.stats_tracker:
		GameState.stats_tracker.track_unit_bought()
		GameState.stats_tracker.track_token_spent(unit_stats.gold_cost)

	# Auto-close the bag if it is currently open (applies to both tutorial and main game)
	var button_menu = get_node_or_null("inGameUI/buttonMenu")
	if button_menu:
		var bag_menu = get_node_or_null("inGameUI/bagMenu")
		if bag_menu and bag_menu.visible:
			# Prefer deterministic close to ensure HandArea moves back to hidden position
			if button_menu.has_method("close_bag"):
				button_menu.close_bag()
			elif button_menu.has_method("_on_bag_button_pressed"):
				button_menu._on_bag_button_pressed()

# Tooltip handlers
func _on_unit_hovered(unit: Node) -> void:
	# Only start the hover tracking if the unit is not being dragged
	var drag_and_drop = unit.get_node("DragAndDrop")
	if drag_and_drop and drag_and_drop.dragging:
		return  # Don't show tooltip if unit is being dragged

	hovered_unit = unit  # Store the currently hovered unit
	time_hover_started = Time.get_ticks_msec()  # Start tracking hover time (in milliseconds)


func _on_unit_exited(_unit: Node) -> void:
	# Hide the tooltip when mouse exits the unit
	tooltip.hide_tooltip()  # Ensure tooltip is hidden when exiting
	hovered_unit = null
	time_hover_started = -1.0  # Reset the hover timer


# Drag event handlers
func _on_unit_drag_started(_unit: Unit = null) -> void:
	# Hide the tooltip when the unit starts dragging
	tooltip.hide_tooltip()  # Hide the tooltip during dragging

	# Tutorial: Remove glow when dragging starts and restart timer
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		if GameState.current_step == GameState.GameStep.STEP_1_1:
			# Remove the shop cards glow when dragging starts in STEP_1_1
			_remove_shop_cards_glow()
			# Restart the hint timer to show glow again after 5 seconds of inactivity
			_show_shop_cards_glow()
		elif GameState.current_step == GameState.GameStep.STEP_1_2:
			# Remove the hand area glow when dragging starts in STEP_1_2
			_remove_hand_area_glow()
			# Restart the hint timer to show glow again after 5 seconds of inactivity
			_show_hand_area_glow()



# Check the hover time each frame
func _process(_delta: float) -> void:
	if hovered_unit != null and time_hover_started >= 0:
		# Calculate how much time has passed since hover started (in milliseconds)
		var hover_duration = Time.get_ticks_msec() - time_hover_started

		if hover_duration >= hover_delay:
			# Ensure unit is not being dragged before showing tooltip
			var drag_and_drop = hovered_unit.get_node("DragAndDrop")  # Adjust path as needed
			if drag_and_drop and drag_and_drop.dragging:
				return  # Do not show tooltip if unit is being dragged

			# Show the tooltip after the delay
			var unit_stats = hovered_unit.stats  # Assuming unit has a 'stats' variable with relevant data
			tooltip.show_unit_tooltip(unit_stats)  # Show the unit's name and image
			tooltip.global_position = get_global_mouse_position() + Vector2(16, 16)  # Position the tooltip near the mouse
			time_hover_started = -1.0  # Reset so the tooltip isn't shown again

func get_hand_state() -> Array:
	var hand = []
	
	for tile in unit_spawner.hand_area.unit_grid.units:
		var unit = unit_spawner.hand_area.unit_grid.units[tile]
		if unit:
			# Only save units that aren't currently being dragged
			var is_dragging = false
			if unit.has_node("DragAndDrop"):
				is_dragging = unit.get_node("DragAndDrop").dragging
			
			if not is_dragging:
				hand.append({
					"stats": unit.stats,
					"tile": tile
				})
	
	# Note: Cleanup will happen during spawning in the new scene

	return hand

func get_board_state() -> Array:
	# If you have a board area, replace 'board_area' with the correct variable
	var board = []
	
	for tile in board_area.unit_grid.units:
		var unit = board_area.unit_grid.units[tile]
		if unit:
			# Only save units that aren't currently being dragged
			var is_dragging = false
			if unit.has_node("DragAndDrop"):
				is_dragging = unit.get_node("DragAndDrop").dragging
			
			if not is_dragging:
				board.append({
					"stats": unit.stats,
					"tile": tile
				})
	
	# Note: Cleanup will happen during spawning in the new scene

	return board

func _on_fight_button_pressed() -> void:
	# Special check for STEP_1_3 and SHOP_2: require at least 3 units on board
	if GameState.game_mode == GameState.GameMode.TUTORIAL and (GameState.current_step == GameState.GameStep.STEP_1_3 or GameState.current_step == GameState.GameStep.SHOP_2):
		var board_unit_count = 0
		for unit in board_area.unit_grid.units.values():
			if unit:
				board_unit_count += 1
		
		if board_unit_count < 3:
			# Hide the BlockInput to re-enable interactions
			if has_node("BlockInput"):
				$BlockInput.visible = false

			# Show reminder message and keep interactions enabled
			tutorial_text.text = "You need at least 3 cards on your board before fighting!"
			tutorial_popup.visible = true
			_set_tutorial_interactions(true, true, true, true)  # Re-enable all interactions

			# Explicitly disable fight button
			if has_node("FightButton"):
				$FightButton.disabled = true
			return
	
	# Cancel any active dragging before scene change
	_cancel_all_dragging()

	# Disable bag button and make HandArea non-interactive (mirrors combine flow behavior)
	# Find the bag button in the UI and disable it
	var root = get_tree().get_current_scene()
	if root:
		var bag_button = root.find_child("bagButton", true, false)
		if bag_button and bag_button is BaseButton:
			bag_button.disabled = true
			if bag_button is CanvasItem:
				bag_button.modulate = Color(0.5, 0.5, 0.5, 0.7)

		# Make HandArea non-interactive (disable dragging from it)
		var hand_area_node = root.find_child("HandArea", true, false)
		if hand_area_node:
			if hand_area_node.has_node("UnitGrid"):
				var unit_grid = hand_area_node.get_node("UnitGrid")
				for unit in unit_grid.units.values():
					if unit and unit.has_node("DragAndDrop"):
						unit.get_node("DragAndDrop").enabled = false
			if hand_area_node is CanvasItem:
				hand_area_node.modulate = Color(0.7, 0.7, 0.7, 0.8)

	# Also disable the Fight button itself to prevent double-press
	if has_node("FightButton"):
		$FightButton.disabled = true
	
	var board_state = get_board_state()
	var hand_state = get_hand_state()
	
	# Save state before transitioning
	GameState.save_state(board_state, hand_state)
	
	# Handle tutorial vs main game progression differently
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		# Always go back to game flow manager after shop in tutorial
		if GameState.current_step == GameState.GameStep.SHOP_2:
			GameState.update_step()  # Advance to STEP_2_9
		GameState.change_scene_with_fade("res://scenes/game_flow_manager/GameFlowManager.tscn")
	else:
		# Main game: advance from SHOP to CHOICE
		GameState.advance()
		GameState.change_scene_with_fade("res://scenes/game_flow_manager/GameFlowManager.tscn")

func _spawn_units(units_data: Array, play_area: PlayArea) -> void:
	# Validate inputs
	if not play_area or not is_instance_valid(play_area):
		push_error("_spawn_units: Invalid play_area!")
		return

	if not play_area.unit_grid or not is_instance_valid(play_area.unit_grid):
		push_error("_spawn_units: Invalid unit_grid in play_area!")
		return

	for unit_data in units_data:
		if not unit_data or not unit_data.has("stats") or not unit_data.has("tile"):
			push_warning("_spawn_units: Skipping invalid unit_data")
			continue

		var stats = unit_data["stats"]
		var tile = unit_data["tile"]

		if not stats or not is_instance_valid(stats):
			push_warning("_spawn_units: Skipping unit with invalid stats")
			continue

		# Clean up any persistent Golem aura effects from saved stats
		if stats.has_meta("golem_aura_active"):
			if stats.has_meta("golem_original_attack") and stats.has_meta("golem_original_health"):
				var original_attack = stats.get_meta("golem_original_attack")
				var original_health = stats.get_meta("golem_original_health")

				# Restore original stats
				stats.attack = original_attack
				stats.health = original_health

			# Clean up metadata
			stats.remove_meta("golem_aura_active")
			if stats.has_meta("golem_original_attack"):
				stats.remove_meta("golem_original_attack")
			if stats.has_meta("golem_original_health"):
				stats.remove_meta("golem_original_health")

		var unit_scene = stats.unit_scene if stats.unit_scene else preload("res://scenes/unit/unit.tscn")
		var unit = unit_scene.instantiate()
		play_area.unit_grid.add_child(unit)
		play_area.unit_grid.add_unit(tile, unit)
		unit.global_position = play_area.get_global_from_tile(tile)
		
		# Duplicate the stats
		var duplicated_stats = stats.duplicate()

		unit.stats = duplicated_stats

		# Hide shop coin for player units (they shouldn't show gold cost outside shop)
		if unit.shop_coin:
			unit.shop_coin.visible = false

		unit_mover.setup_unit(unit)
		sell_portal.setup_unit(unit)  # ADD THIS LINE
	
	# After all units are spawned, refresh Golem auras (only for board area)
	if is_inside_tree():
		await get_tree().process_frame  # Wait one frame for units to be fully initialized

	# Verify everything is still valid before updating auras
	if play_area and is_instance_valid(play_area) and play_area.area_type == "board":
		# Only apply auras on the board, not in hand
		for unit in play_area.unit_grid.units.values():
			if unit and is_instance_valid(unit) and unit is GolemUnit:
				# Verify play_area is still valid before calling update_aura
				if is_instance_valid(play_area):
					unit.update_aura(play_area)

func _show_step_popup() -> void:
	
	# Only show tutorial popups if in Tutorial Mode
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		tutorial_popup.visible = false
		_enable_all_interactions()  # Enable everything in main game
		return
	
	# If we're in tutorial mode but at STEP_1, advance to STEP_1_1
	if GameState.current_step == GameState.GameStep.STEP_1:
		GameState.current_step = GameState.GameStep.STEP_1_1
	
	# If we're at FIGHT_1 (just finished first fight), advance to SHOP_2 and show tutorial
	if GameState.current_step == GameState.GameStep.FIGHT_1:
		GameState.current_step = GameState.GameStep.SHOP_2
	
	# Show tutorial popups based on the current step
	match GameState.current_step:
		GameState.GameStep.STEP_1_1:
			tutorial_text.text = "Drag a card from the shop to your board."
			tutorial_popup.position.x = 1100
			tutorial_popup.position.y = 350
			# Resize the panel for this step
			tutorial_panel.size = Vector2(400, 150)
			tutorial_popup.visible = true
			_set_tutorial_interactions(true, true, false, false)  # Enable buying and placing

			# Disable bag button during STEP_1_1 but keep it visible
			var bag_button = get_tree().get_current_scene().find_child("bagButton", true, false)
			if bag_button and bag_button is BaseButton:
				bag_button.disabled = true
				# Keep button visible even when disabled
				if bag_button is CanvasItem:
					bag_button.modulate = Color(1, 1, 1, 1)
					bag_button.visible = true

			# Show shop cards glow after 5 seconds
			_show_shop_cards_glow()

		GameState.GameStep.STEP_1_1B:
			tutorial_text.text = "Open your bag to retrieve your card."
			tutorial_popup.position.x = 1100
			tutorial_popup.position.y = 350
			tutorial_panel.size = Vector2(400, 150)
			tutorial_popup.visible = true
			_set_tutorial_interactions(false, false, false, false)  # Disable everything

			# Enable only the bag button
			var bag_button = get_tree().get_current_scene().find_child("bagButton", true, false)
			if bag_button and bag_button is BaseButton:
				bag_button.disabled = false
				# Reset modulate to make button fully visible
				if bag_button is CanvasItem:
					bag_button.modulate = Color(1, 1, 1, 1)

		GameState.GameStep.STEP_1_2:
			tutorial_text.text = "Use this space to store cards for later. Now drag the card from your bag back to your board."
			tutorial_popup.position.x = 1100
			tutorial_popup.position.y = 350
			tutorial_panel.size = Vector2(400, 300)
			tutorial_popup.visible = true
			_set_tutorial_interactions(false, true, false, false)  # Only enable moving

			# Show hand area glow after 5 seconds when bag is open
			_show_hand_area_glow()

		GameState.GameStep.STEP_1_3:
			tutorial_text.text = "Perfect! Now place 2 more cards on your board to get 3 total."
			tutorial_popup.visible = true
			_set_tutorial_interactions(true, true, true, true)  # Enable everything
			# Note: Fight button is controlled by _set_tutorial_interactions based on unit count


		# --- Second shop tutorial steps ---
		GameState.GameStep.SHOP_2:
			# Coming back from the first fight; no popup, just enable everything
			tutorial_popup.visible = false
			_set_tutorial_interactions(true, true, true, true)  # Enable all interactions
			# Enable reroll animation for second shop
			if shop_container.has_method("enable_reroll_animation"):
				shop_container.enable_reroll_animation()
			
		_:
			tutorial_popup.visible = false
			_enable_all_interactions()  # Enable everything if no match

func _set_tutorial_interactions(shopping: bool, moving: bool, rerolling: bool, selling: bool) -> void:
	# Control shop buying
	shop_container.set_purchasing_enabled(shopping)

	# Control unit moving
	unit_mover.set_enabled(moving)
	_set_all_drag_and_drop_enabled(moving)

	# Control reroll button
	if shop_container.has_node("RerollButton/HBoxContainer/RerollButton"):
		var reroll_btn = shop_container.get_node("RerollButton/HBoxContainer/RerollButton")
		reroll_btn.disabled = !rerolling
		# Set opacity based on disabled state
		reroll_btn.modulate.a = 0.5 if !rerolling else 1.0

		# Enable/disable reroll animation
		if rerolling and shop_container.has_method("enable_reroll_animation"):
			shop_container.enable_reroll_animation()

	# Control selling
	sell_portal.set_enabled(selling)
	# Update sell portal animation based on enabled state
	if has_node("Visuals/SellPortalAnimation"):
		var portal_anim = $Visuals/SellPortalAnimation
		if selling:
			portal_anim.play("default")
		else:
			portal_anim.play("idle")

	# Control fight button - enable when tutorial reaches STEP_1_3 or SHOP_2 AND has 3+ units
	var fight_enabled = false
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		fight_enabled = true
	elif GameState.current_step == GameState.GameStep.STEP_1_3 or GameState.current_step == GameState.GameStep.SHOP_2:
		# Count units on board
		var board_unit_count = 0
		for unit in board_area.unit_grid.units.values():
			if unit:
				board_unit_count += 1
		fight_enabled = board_unit_count >= 3

	if has_node("FightButton"):
		$FightButton.disabled = !fight_enabled
		# Update fight button animation based on enabled state
		if $FightButton.has_node("FightSprite/FightAnimation"):
			var fight_anim = $FightButton.get_node("FightSprite/FightAnimation")
			if fight_enabled:
				fight_anim.play("Next_hover")
			else:
				fight_anim.play("Next_idle")
	

func _enable_all_interactions() -> void:
	_set_tutorial_interactions(true, true, true, true)

func _set_all_drag_and_drop_enabled(enabled: bool) -> void:
	var _hand_count = 0
	var _board_count = 0
	
	# Enable/disable drag and drop for units in hand
	for unit in hand_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = enabled
			_hand_count += 1
	
	# Enable/disable drag and drop for units on board
	for unit in board_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = enabled
			_board_count += 1
	

func _on_next_step_pressed() -> void:
	# Save current state before advancing
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		tutorial_state_history[GameState.current_step] = {
			"board": get_board_state(),
			"hand": get_hand_state(),
			"tokens": player_stats.tokens
		}
	GameState.update_step()
	_show_step_popup()

func _clear_play_areas() -> void:
	# Remove all units from board and hand
	for unit in board_area.unit_grid.units.values():
		if is_instance_valid(unit):
			unit.queue_free()
	board_area.unit_grid.units.clear()
	for unit in hand_area.unit_grid.units.values():
		if is_instance_valid(unit):
			unit.queue_free()
	hand_area.unit_grid.units.clear()

func _on_reroll_pressed() -> void:
	# Stats tracking is now handled in shop_container.gd's _on_reroll_button_pressed()
	# This ensures both manual clicks and auto-rerolls are tracked
	pass

func _on_unit_sold(_unit: Unit) -> void:
	# Track stats
	if GameState.stats_tracker:
		GameState.stats_tracker.track_unit_sold()

	# Tutorial: Update fight button state when units are sold
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		if GameState.current_step == GameState.GameStep.STEP_1_3 or GameState.current_step == GameState.GameStep.SHOP_2:
			_set_tutorial_interactions(true, true, true, true)

func _on_bag_opened() -> void:
	# Only process tutorial advancement in tutorial mode
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		return

	# STEP_1_1B: When bag is opened, advance to STEP_1_2
	if GameState.current_step == GameState.GameStep.STEP_1_1B:
		# Advance to STEP_1_2 state (will enable dragging via _show_step_popup)
		GameState.update_step()
		call_deferred("_show_step_popup")

func _on_unit_moved_to_hand(_unit: Unit) -> void:
	# Only process tutorial advancement in tutorial mode
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		return

	# Update fight button state when units are moved to hand in STEP_1_3 or SHOP_2
	if GameState.current_step == GameState.GameStep.STEP_1_3 or GameState.current_step == GameState.GameStep.SHOP_2:
		_set_tutorial_interactions(true, true, true, true)

	# STEP_1_1: When unit is moved from board to bag, tell them to open the bag
	if GameState.current_step == GameState.GameStep.STEP_1_1:
		# Check that unit is actually in hand/bag now
		var unit_in_hand = hand_area.unit_grid.units.size() > 0
		if unit_in_hand:
			# Remove shop cards glow
			_remove_shop_cards_glow()

			# Remove bag button glow
			_remove_bag_button_glow()

			# Update text to tell them to open bag
			tutorial_text.text = "Great! Now open your bag to retrieve your card."
			tutorial_popup.position.x = 1100
			tutorial_popup.position.y = 700
			tutorial_panel.size = Vector2(400, 200)

			# Disable everything except bag button
			_set_tutorial_interactions(false, false, false, false)

			# NOW enable the bag button since we're asking them to click it
			var bag_button = get_tree().get_current_scene().find_child("bagButton", true, false)
			if bag_button and bag_button is BaseButton:
				bag_button.disabled = false
				# Make button fully visible and clickable
				if bag_button is CanvasItem:
					bag_button.modulate = Color(1, 1, 1, 1)
					bag_button.visible = true

			# Advance to STEP_1_1B (waiting for bag open)
			GameState.update_step()
			call_deferred("_show_step_popup")

func _on_unit_moved_to_board(_unit: Unit) -> void:
	# In main game mode, hide the first slot popup and dimmer when a unit is placed
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		if GameState.first_slot_popup_shown and tutorial_popup.visible:
			tutorial_popup.visible = false
			# Mark popup as no longer active
			GameState.slot_popup_active = false

			# Restore tutorial popup to its original parent if it's in a CanvasLayer
			var popup_layer = get_node_or_null("TutorialPopupLayer")
			if popup_layer and is_instance_valid(popup_layer):
				var original_position = popup_layer.get_meta("original_popup_position", Vector2.ZERO)
				popup_layer.remove_child(tutorial_popup)
				add_child(tutorial_popup)
				tutorial_popup.position = original_position
				popup_layer.queue_free()

		# Fade out and remove the dimmer overlay
		if slot_dimmer_overlay and is_instance_valid(slot_dimmer_overlay):
			var dimmer_container = slot_dimmer_overlay.get_node("SlotDimmerOverlay")
			if dimmer_container:
				var fade_out = create_tween()
				fade_out.tween_property(dimmer_container, "modulate:a", 0.0, 0.3)
				await fade_out.finished
			# Check validity after await
			if is_instance_valid(slot_dimmer_overlay):
				slot_dimmer_overlay.queue_free()
			slot_dimmer_overlay = null
		return

	# Only process tutorial advancement in tutorial mode
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		return

	# STEP_1_1: When first unit is placed on board, show instruction to put in bag
	if GameState.current_step == GameState.GameStep.STEP_1_1:
		# Check that unit is actually on the board
		var unit_count = board_area.unit_grid.units.size()
		if unit_count >= 1:
			# Remove shop cards glow
			_remove_shop_cards_glow()

			# Update tutorial text to instruct putting unit in bag
			tutorial_text.text = "Now drag that card from your board to the bag icon to store it."
			tutorial_popup.position.x = 1100
			tutorial_popup.position.y = 700
			tutorial_panel.size = Vector2(400, 200)

			# Disable buying more units
			_set_tutorial_interactions(false, true, false, false)  # Only allow moving units

			# Keep the bag button disabled but visible (user must drag to bag icon, not click button)
			var bag_button = get_tree().get_current_scene().find_child("bagButton", true, false)
			if bag_button and bag_button is BaseButton:
				bag_button.disabled = true
				# Keep button visible even when disabled
				if bag_button is CanvasItem:
					bag_button.modulate = Color(1, 1, 1, 1)
					bag_button.visible = true

	# STEP_1_2: When unit is moved to board, close bag and enable buying
	elif GameState.current_step == GameState.GameStep.STEP_1_2:
		# Remove hand area glow since bag is closing
		_remove_hand_area_glow()

		# Close the bag
		var button_menu = get_node_or_null("inGameUI/buttonMenu")
		if button_menu and button_menu.has_method("close_bag"):
			button_menu.close_bag()

		# Update text to tell them to get 3 units
		tutorial_text.text = "Perfect! Now place 2 more cards on your board to get 3 total."
		tutorial_panel.size = Vector2(400, 180)
		# Enable everything
		_set_tutorial_interactions(true, true, true, true)

		# Advance to STEP_1_3 state (waiting for 3 units)
		GameState.update_step()

	# STEP_1_3: Check if player has exactly 3 units on board, then show "ready" message
	elif GameState.current_step == GameState.GameStep.STEP_1_3:
		# Count only actual units on the player board (not shop units)
		var unit_count = 0
		for tile in board_area.unit_grid.units:
			var unit = board_area.unit_grid.units[tile]
			if unit != null:
				unit_count += 1

		if unit_count >= 3:
			# Player has 3 units, update text and enable Next button
			tutorial_text.text = "Excellent! You have 3 cards ready. Click Next to continue to battle."
			tutorial_panel.size = Vector2(400, 220)

		# Update interactions to sync fight button state based on unit count
		_set_tutorial_interactions(true, true, true, true)

func _cancel_all_dragging() -> void:
	# Cancel dragging for all units in hand
	for unit in hand_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			var drag_drop = unit.get_node("DragAndDrop")
			if drag_drop.dragging:
				drag_drop._cancel_dragging()
	
	# Cancel dragging for all units on board
	for unit in board_area.unit_grid.units.values():
		if unit and unit.has_node("DragAndDrop"):
			var drag_drop = unit.get_node("DragAndDrop")
			if drag_drop.dragging:
				drag_drop._cancel_dragging()
	
	# Cancel any active target selection (like Shadeblade ability)
	if UnitMover.is_selecting_target:
		UnitMover.is_selecting_target = false
		UnitMover.selecting_unit = null
		
		# Reset all unit selectable states
		var all_units = get_tree().get_nodes_in_group("units")
		for unit in all_units:
			if is_instance_valid(unit) and unit.has_method("set_selectable"):
				unit.set_selectable(false)


func _on_sell_portal_mouse_entered() -> void:
	# Only play hover animation if portal is enabled
	if sell_portal.enabled:
		$Visuals/SellPortalAnimation.play("hover")
	else:
		$Visuals/SellPortalAnimation.play("idle")

func _on_sell_portal_mouse_exited() -> void:
	# Return to default animation if enabled, idle if disabled
	if sell_portal.enabled:
		$Visuals/SellPortalAnimation.play("default")
	else:
		$Visuals/SellPortalAnimation.play("idle")

func _show_first_slot_popup() -> void:
	"""Show popup explaining the 2x slot when it first appears after first boss"""
	# Find the first slot with a multiplier
	if GameState.slot_multipliers.size() == 0:
		return

	var first_slot_tile = GameState.slot_multipliers.keys()[0]
	var slot_global_pos = board_area.get_global_from_tile(first_slot_tile)
	var slot_local_pos = to_local(slot_global_pos)

	# Mark popup as active
	GameState.slot_popup_active = true

	# Create dimmer overlay to highlight the slot
	_create_slot_dimmer_overlay(first_slot_tile)

	# Create a CanvasLayer for the tutorial popup to ensure it's above the dimmer
	var popup_canvas_layer = CanvasLayer.new()
	popup_canvas_layer.name = "TutorialPopupLayer"
	popup_canvas_layer.layer = 10  # Above the dimmer layer (which is at 3)

	# Store metadata for restoring later
	popup_canvas_layer.set_meta("original_popup_position", tutorial_popup.position)

	# Reparent tutorial popup to the canvas layer temporarily
	var original_parent = tutorial_popup.get_parent()
	original_parent.remove_child(tutorial_popup)
	popup_canvas_layer.add_child(tutorial_popup)
	add_child(popup_canvas_layer)

	# Position popup above the slot (using global coordinates since it's in a CanvasLayer now)
	tutorial_popup.position = slot_global_pos + Vector2(0, -250)
	tutorial_panel.size = Vector2(450, 240)
	tutorial_text.text = "You've unlocked a 2x slot! Cards placed here will have their effect doubled!"
	tutorial_popup.visible = true

	# Auto-hide after 10 seconds
	await get_tree().create_timer(10.0).timeout
	if tutorial_popup.visible:
		tutorial_popup.visible = false

	# Restore tutorial popup to original parent (check validity first - may have been cleaned up early)
	if is_instance_valid(popup_canvas_layer) and is_instance_valid(original_parent):
		var original_position = popup_canvas_layer.get_meta("original_popup_position", Vector2.ZERO)
		if popup_canvas_layer.is_ancestor_of(tutorial_popup):
			popup_canvas_layer.remove_child(tutorial_popup)
		if is_instance_valid(original_parent) and not original_parent.is_ancestor_of(tutorial_popup):
			original_parent.add_child(tutorial_popup)
		tutorial_popup.position = original_position
		popup_canvas_layer.queue_free()
	# Also fade out the dimmer overlay after timeout
	if slot_dimmer_overlay and is_instance_valid(slot_dimmer_overlay):
		var dimmer_container = slot_dimmer_overlay.get_node("SlotDimmerOverlay")
		if dimmer_container:
			var fade_out = create_tween()
			fade_out.tween_property(dimmer_container, "modulate:a", 0.0, 0.3)
			await fade_out.finished
		# Check validity after await
		if is_instance_valid(slot_dimmer_overlay):
			slot_dimmer_overlay.queue_free()
		slot_dimmer_overlay = null

	# Mark popup as no longer active
	GameState.slot_popup_active = false

## Tutorial Glow/Hint System ##

func _create_glow_effect(target_node: Node, size: Vector2, offset: Vector2 = Vector2.ZERO) -> Node2D:
	"""Create a pulsing glow effect around a target node"""
	var glow_container = Node2D.new()
	glow_container.name = "TutorialGlow"

	# Create the glow using a ColorRect with a shader or simple pulse
	var glow_rect = ColorRect.new()
	glow_rect.color = Color(0.4, 0.7, 1.0, 0.3)  # Light blue glow
	glow_rect.size = size
	glow_rect.position = -size / 2 + offset
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Add a border outline
	var border = ColorRect.new()
	border.color = Color.TRANSPARENT
	border.size = size + Vector2(8, 8)
	border.position = -size / 2 - Vector2(4, 4) + offset
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Create border using StyleBox
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color.TRANSPARENT
	style_box.border_color = Color(0.4, 0.7, 1.0, 0.8)
	style_box.border_width_left = 3
	style_box.border_width_right = 3
	style_box.border_width_top = 3
	style_box.border_width_bottom = 3
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	border.add_theme_stylebox_override("panel", style_box)

	var panel = Panel.new()
	panel.add_theme_stylebox_override("panel", style_box)
	panel.size = size + Vector2(8, 8)
	panel.position = -size / 2 - Vector2(4, 4) + offset
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	glow_container.add_child(glow_rect)
	glow_container.add_child(panel)

	# Position the glow at the target
	if target_node is Control:
		glow_container.global_position = (target_node as Control).get_global_rect().get_center()
	elif target_node is Node2D:
		glow_container.global_position = (target_node as Node2D).global_position

	# Keep the glow static (no pulsing) - sonar effect will be added separately

	return glow_container

func _add_sonar_effect_to_glow(glow_node: Node2D, size: Vector2) -> void:
	"""Add a sonar/ripple effect that expands outwards and fades out"""
	if not glow_node:
		return

	# Create a timer to spawn sonar rings periodically
	var sonar_timer = Timer.new()
	sonar_timer.wait_time = 1.5  # Spawn a new ring every 1.5 seconds
	sonar_timer.one_shot = false
	glow_node.add_child(sonar_timer)

	# Function to create a single sonar ring
	var create_ring = func():
		if not is_instance_valid(glow_node):
			return

		# Create a ring that will expand and fade
		var ring = ColorRect.new()
		ring.color = Color(0.4, 0.7, 1.0, 0.5)  # Light blue, semi-transparent
		ring.size = size
		ring.position = -size / 2  # Center it
		ring.pivot_offset = size / 2  # Set pivot to center for scaling from middle
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE

		# Add border to the ring
		var border_style = StyleBoxFlat.new()
		border_style.bg_color = Color.TRANSPARENT
		border_style.border_color = Color(0.4, 0.7, 1.0, 0.8)
		border_style.border_width_left = 3
		border_style.border_width_right = 3
		border_style.border_width_top = 3
		border_style.border_width_bottom = 3
		border_style.corner_radius_top_left = 8
		border_style.corner_radius_top_right = 8
		border_style.corner_radius_bottom_left = 8
		border_style.corner_radius_bottom_right = 8

		var border_panel = Panel.new()
		border_panel.add_theme_stylebox_override("panel", border_style)
		border_panel.size = size
		border_panel.position = -size / 2
		border_panel.pivot_offset = size / 2  # Set pivot to center for scaling from middle
		border_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		glow_node.add_child(ring)
		glow_node.add_child(border_panel)

		# Animate: expand from 1.0 to 1.3 scale and fade out (slightly smaller expansion)
		var ring_tween = create_tween()
		ring_tween.set_parallel(true)
		ring_tween.set_ease(Tween.EASE_OUT)
		ring_tween.set_trans(Tween.TRANS_QUAD)

		# Expand the ring
		ring_tween.tween_property(ring, "scale", Vector2(1.3, 1.3), 1.2)
		ring_tween.tween_property(border_panel, "scale", Vector2(1.3, 1.3), 1.2)

		# Fade out
		ring_tween.tween_property(ring, "modulate:a", 0.0, 1.2)
		ring_tween.tween_property(border_panel, "modulate:a", 0.0, 1.2)

		# Clean up after animation
		await ring_tween.finished
		if is_instance_valid(ring):
			ring.queue_free()
		if is_instance_valid(border_panel):
			border_panel.queue_free()

	# Connect timer to create rings
	sonar_timer.timeout.connect(create_ring)
	sonar_timer.start()

	# Create the first ring immediately
	create_ring.call()

func _show_shop_cards_glow() -> void:
	"""Show glow effect on shop cards after 5 seconds in STEP_1_1"""
	if hint_timer:
		hint_timer.queue_free()

	hint_timer = Timer.new()
	hint_timer.wait_time = 5.0
	hint_timer.one_shot = true
	add_child(hint_timer)
	hint_timer.timeout.connect(_create_shop_cards_glow)
	hint_timer.start()

func _create_shop_cards_glow() -> void:
	"""Create the actual glow on shop cards"""
	var shop_cards_container = shop_container.get_node_or_null("MarginContainer2/Bottom")
	if shop_cards_container:
		shop_cards_glow = _create_glow_effect(shop_cards_container, Vector2(1000, 200), Vector2(0, 0))
		shop_cards_glow.scale = Vector2(1.22, 1.5)
		shop_cards_glow.z_index = 10
		add_child(shop_cards_glow)
		_add_sonar_effect_to_glow(shop_cards_glow, Vector2(1000, 200))

func _remove_shop_cards_glow() -> void:
	"""Remove the glow effect from shop cards"""
	if shop_cards_glow:
		shop_cards_glow.queue_free()
		shop_cards_glow = null
	if hint_timer:
		hint_timer.queue_free()
		hint_timer = null

func _show_bag_button_glow() -> void:
	"""Show glow effect on bag button after 5 seconds"""
	if hint_timer:
		hint_timer.queue_free()

	hint_timer = Timer.new()
	hint_timer.wait_time = 5.0
	hint_timer.one_shot = true
	add_child(hint_timer)
	hint_timer.timeout.connect(_create_bag_button_glow)
	hint_timer.start()

func _create_bag_button_glow() -> void:
	"""Create the actual glow on bag button"""
	var bag_button = get_node_or_null("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
	if bag_button:
		bag_button_glow = _create_glow_effect(bag_button, Vector2(100, 100), Vector2(0, 0))
		bag_button_glow.global_position = Vector2(918.7, 1007)
		bag_button_glow.scale = Vector2(0.805, 0.78)
		bag_button_glow.z_index = 200
		add_child(bag_button_glow)
		_add_sonar_effect_to_glow(bag_button_glow, Vector2(100, 100))

func _remove_bag_button_glow() -> void:
	"""Remove the glow effect from bag button"""
	if bag_button_glow:
		bag_button_glow.queue_free()
		bag_button_glow = null
	if hint_timer:
		hint_timer.queue_free()
		hint_timer = null

func _show_hand_area_glow() -> void:
	"""Show glow effect on hand/bag area after 5 seconds"""
	if hint_timer:
		hint_timer.queue_free()

	hint_timer = Timer.new()
	hint_timer.wait_time = 5.0
	hint_timer.one_shot = true
	add_child(hint_timer)
	hint_timer.timeout.connect(_create_hand_area_glow)
	hint_timer.start()

func _create_hand_area_glow() -> void:
	"""Create the actual glow on hand/bag grid"""
	var hand_grid = hand_area.get_node_or_null("HandUnitGrid")
	if hand_grid:
		hand_area_glow = _create_glow_effect(hand_grid, Vector2(1000, 200), Vector2(0, 0))
		hand_area_glow.global_position = Vector2(960.5, 371.5)
		hand_area_glow.scale = Vector2(1.22, 1.5)
		hand_area_glow.z_index = 10
		add_child(hand_area_glow)
		_add_sonar_effect_to_glow(hand_area_glow, Vector2(1000, 200))

func _remove_hand_area_glow() -> void:
	"""Remove the glow effect from hand/bag area"""
	if hand_area_glow:
		hand_area_glow.queue_free()
		hand_area_glow = null
	if hint_timer:
		hint_timer.queue_free()
		hint_timer = null

func _show_board_grid_glow() -> void:
	"""Show glow effect on board grid after 5 seconds in STEP_1_2"""
	if hint_timer:
		hint_timer.queue_free()

	hint_timer = Timer.new()
	hint_timer.wait_time = 5.0
	hint_timer.one_shot = true
	add_child(hint_timer)
	hint_timer.timeout.connect(_create_board_grid_glow)
	hint_timer.start()

func _create_board_grid_glow() -> void:
	"""Create the actual glow on board grid"""
	if board_area:
		# Use the same size as shop cards glow for consistency
		board_grid_glow = _create_glow_effect(board_area, Vector2(1000, 200), Vector2(0, 0))
		board_grid_glow.global_position = Vector2(956, 705)
		board_grid_glow.scale = Vector2(1.22, 1.5)
		board_grid_glow.z_index = 5
		add_child(board_grid_glow)
		_add_sonar_effect_to_glow(board_grid_glow, Vector2(1000, 200))

func _remove_board_grid_glow() -> void:
	"""Remove the glow effect from board grid"""
	if board_grid_glow:
		board_grid_glow.queue_free()
		board_grid_glow = null
	if hint_timer:
		hint_timer.queue_free()
		hint_timer = null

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

	# Clear existing dimmer overlay
	if slot_dimmer_overlay and is_instance_valid(slot_dimmer_overlay):
		slot_dimmer_overlay.queue_free()
		slot_dimmer_overlay = null

	# Debug: Print current multipliers
	if GameState.slot_multipliers.size() > 0:
		print("Updating multiplier indicators. Current multipliers: ", GameState.slot_multipliers)
	
	# Create new indicators for each multiplier slot
	for tile in GameState.slot_multipliers.keys():
		var multiplier = GameState.slot_multipliers[tile]
		_create_multiplier_indicator(tile, multiplier)

func _create_multiplier_indicator(tile: Vector2i, multiplier: int) -> void:
	"""Creates a visual indicator at the given tile position showing the multiplier value"""
	# Create a pulsing border for the slot
	var border = Panel.new()
	var slot_global_pos = board_area.get_global_from_tile(tile)
	var slot_local_pos = to_local(slot_global_pos)
	border.position = slot_local_pos + Vector2(9, 0)  # Offset 9px to the right
	border.size = Vector2(180, 305)  # Match cell_size from PlayArea
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't intercept clicks

	# Create golden border style - start invisible
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0, 0, 0, 0)  # Transparent background
	style_box.border_color = Color(1.0, 0.85, 0.3, 0.0)  # Golden border - start invisible
	style_box.border_width_left = 4
	style_box.border_width_right = 4
	style_box.border_width_top = 4
	style_box.border_width_bottom = 4
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	border.add_theme_stylebox_override("panel", style_box)

	add_child(border)

	# Fade-in animation (0.5s delay, then 0.6s fade-in)
	var fade_in_tween = create_tween()
	fade_in_tween.tween_method(func(alpha):
		style_box.border_color = Color(1.0, 0.85, 0.3, alpha)
	, 0.0, 0.8, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).set_delay(0.5)

	# After fade-in completes, start pulsing glow animation
	await fade_in_tween.finished

	var border_tween = create_tween()
	border_tween.set_loops()
	border_tween.tween_method(func(alpha):
		style_box.border_color = Color(1.0, 0.85, 0.3, alpha)
	, 0.4, 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	border_tween.tween_method(func(alpha):
		style_box.border_color = Color(1.0, 0.85, 0.3, alpha)
	, 1.0, 0.4, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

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

func _create_slot_dimmer_overlay(tile: Vector2i) -> void:
	"""Create a dimmer overlay that darkens everything except the highlighted slot"""
	# Only create one dimmer (for the first slot)
	if slot_dimmer_overlay != null:
		return

	# Get slot position in global coordinates (offset 9px to the right to match the border)
	var slot_global_pos = board_area.get_global_from_tile(tile)
	var slot_rect = Rect2(slot_global_pos + Vector2(9, 0), Vector2(180, 305))

	# Create a CanvasLayer to ensure it's on top
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "SlotDimmerLayer"
	canvas_layer.layer = 3  # Below tutorial popup (which is at layer 100)

	# Create container for all dimmer pieces
	var dimmer_container = Control.new()
	dimmer_container.name = "SlotDimmerOverlay"
	dimmer_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer_container.set_anchors_preset(Control.PRESET_FULL_RECT)  # Fill the screen

	# Get viewport size
	var viewport_size = get_viewport_rect().size

	# Create 4 ColorRects that cover everything except the slot
	# Top area
	var top_rect = ColorRect.new()
	top_rect.color = Color(0, 0, 0, 0.6)  # Semi-transparent black
	top_rect.position = Vector2(0, 0)
	top_rect.size = Vector2(viewport_size.x, slot_rect.position.y)
	top_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer_container.add_child(top_rect)

	# Bottom area
	var bottom_rect = ColorRect.new()
	bottom_rect.color = Color(0, 0, 0, 0.6)
	bottom_rect.position = Vector2(0, slot_rect.position.y + slot_rect.size.y)
	bottom_rect.size = Vector2(viewport_size.x, viewport_size.y - (slot_rect.position.y + slot_rect.size.y))
	bottom_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer_container.add_child(bottom_rect)

	# Left area (only the middle strip at slot height)
	var left_rect = ColorRect.new()
	left_rect.color = Color(0, 0, 0, 0.6)
	left_rect.position = Vector2(0, slot_rect.position.y)
	left_rect.size = Vector2(slot_rect.position.x, slot_rect.size.y)
	left_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer_container.add_child(left_rect)

	# Right area (only the middle strip at slot height)
	var right_rect = ColorRect.new()
	right_rect.color = Color(0, 0, 0, 0.6)
	right_rect.position = Vector2(slot_rect.position.x + slot_rect.size.x, slot_rect.position.y)
	right_rect.size = Vector2(viewport_size.x - (slot_rect.position.x + slot_rect.size.x), slot_rect.size.y)
	right_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer_container.add_child(right_rect)

	# Start invisible
	dimmer_container.modulate.a = 0.0

	canvas_layer.add_child(dimmer_container)
	add_child(canvas_layer)
	slot_dimmer_overlay = canvas_layer

	# Fade in the dimmer
	var fade_tween = create_tween()
	fade_tween.tween_property(dimmer_container, "modulate:a", 1.0, 0.6).set_delay(0.5)
