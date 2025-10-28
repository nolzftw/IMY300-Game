class_name CombinationBoard
extends Node2D

@onready var unit_mover: UnitMover = $UnitMover
@onready var tutorial_popup = $TutorialPopup
@onready var tutorial_panel = $TutorialPopup/Panel
@onready var tutorial_text = $TutorialPopup/TutorialText
@onready var slot_one_area = $SlotOne
@onready var slot_two_area = $SlotTwo
@onready var combined_slot_area = $CombinedSlot
@onready var play_area = $PlayArea
@onready var hand_area = $HandArea
@onready var combine_button = $CombineButton
@onready var next_button = $NextButton

# Visual feedback nodes
var red_x_overlay: Node2D
var bag_warning_glow: Node2D = null

# Slot multiplier visual indicators
var multiplier_labels: Dictionary = {}  # Vector2i -> Label

# Tutorial state tracking
var tutorial_combined_unit_created: bool = false

func _show_tutorial_popup() -> void:
	match GameState.current_step:
		GameState.GameStep.COMBINE: 
			tutorial_text.text = "Drag 2 DIFFERENT cards with the glowing gem into the slots and press combine!"
			tutorial_popup.position.x = 360
			tutorial_popup.position.y = 200
			tutorial_panel.size = Vector2(400, 300)

func _ready() -> void:
	# Listen for font changes
	GameState.font_changed.connect(_apply_fonts_to_scene)
	_apply_fonts_to_scene()
	
	# Block input during spawning
	if get_node_or_null("BlockInput"):
		$BlockInput.visible = true

	$Visuals/Gem.play("Gem")
	var states = GameState.load_state()
	var board_units = states["board_units"]
	var hand_units = states["hand_units"]
	_spawn_units(board_units, $PlayArea)
	_spawn_units(hand_units, $HandArea)

	# Update multiplier indicators after spawning units
	_update_multiplier_indicators()

	# TUTORIAL: Ensure player has combinable cards
	if GameState.current_step == GameState.GameStep.COMBINE:
		_ensure_tutorial_has_combinable_cards()

	_show_tutorial_popup()

	# Track combine screen visit
	if GameState.stats_tracker:
		GameState.stats_tracker.track_combine_visit()

	# Make ambience loop by connecting to finished signal
	$Ambience.finished.connect(_on_ambience_finished)
	# Fade in the ambience music
	$Ambience.volume_db = -80.0
	$Ambience.play()
	var fade_in = create_tween()
	fade_in.tween_property($Ambience, "volume_db", -10.0, 1.0)

	# Setup visual feedback system
	_create_red_x_overlays()
	_setup_unit_visual_states()
	_connect_slot_signals()

	# Setup next button
	_setup_next_button()

	# Unblock input after a short delay to ensure all units are spawned
	await get_tree().create_timer(0.3).timeout
	if get_node_or_null("BlockInput"):
		$BlockInput.visible = false

	# Check if bag is full and show warning glow
	_check_and_show_bag_warning()

	# Connect tutorial signals
	if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.COMBINE:
		combine_button.units_combined.connect(_on_tutorial_units_combined)
		unit_mover.unit_moved_to_board.connect(_on_tutorial_unit_moved_to_board)

func _setup_next_button() -> void:
	"""Setup the next button that allows proceeding without combining"""
	if not next_button:
		push_error("NextButton not found in scene!")
		return

	# In tutorial COMBINE mode, start disabled
	if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.COMBINE:
		next_button.disabled = true

	# Connect button press signal
	if next_button.has_signal("next_pressed") and not next_button.next_pressed.is_connected(_on_next_button_pressed):
		next_button.next_pressed.connect(_on_next_button_pressed)

func _on_next_button_pressed() -> void:
	"""Handle next button press - proceed to gameflow"""
	# Check if there's a unit in combined slot - prevent continuing if so
	var combined_unit = _get_unit_in_slot_area(combined_slot_area)
	if combined_unit:
		# Re-enable the button since we're not proceeding
		if next_button:
			next_button.disabled = false

		# Hide the BlockInput to re-enable interactions (like fight button does)
		if has_node("BlockInput"):
			$BlockInput.visible = false

		# Only show popup in tutorial mode
		if GameState.game_mode == GameState.GameMode.TUTORIAL:
			tutorial_text.text = "Drag your combined card to the bag or board before continuing!"
			tutorial_popup.position.x = 360
			tutorial_popup.position.y = 200
			tutorial_panel.size = Vector2(500, 300)
			tutorial_popup.visible = true
		return

	# Check if there are units in the combine slots - prevent continuing if so
	var slot_one_unit = _get_unit_in_slot_area(slot_one_area)
	var slot_two_unit = _get_unit_in_slot_area(slot_two_area)
	if slot_one_unit or slot_two_unit:
		# Re-enable the button since we're not proceeding
		if next_button:
			next_button.disabled = false

		# Hide the BlockInput to re-enable interactions
		if has_node("BlockInput"):
			$BlockInput.visible = false

		# Only show popup in tutorial mode
		if GameState.game_mode == GameState.GameMode.TUTORIAL:
			tutorial_text.text = "You have cards in the combine slots! Combine them or remove them before continuing!"
			tutorial_popup.position.x = 360
			tutorial_popup.position.y = 200
			tutorial_panel.size = Vector2(500, 300)
			tutorial_popup.visible = true
		return

	# Disable the button to prevent double-clicks
	if next_button:
		next_button.disabled = true

	# Cancel all dragging
	_cancel_all_dragging()

	# Mark that we've used combine this round (even though we skipped)
	GameState.combined_used_this_round = true

	# Save current state
	var board_state = combine_button.get_board_state()
	var hand_state = combine_button.get_hand_state()
	GameState.save_state(board_state, hand_state)

	# Wait a moment then transition to gameflow
	await get_tree().create_timer(0.3).timeout
	combine_button.go_to_choice_scene()

func _auto_move_combined_unit_to_hand(unit: Unit) -> void:
	"""Automatically move combined unit to hand area"""
	if not unit or not hand_area or not hand_area.unit_grid:
		return

	# Find first empty slot in hand
	var hand_tile = hand_area.unit_grid.get_first_empty_tile()
	if hand_tile == Vector2i(-1, -1):
		push_warning("Hand is full, cannot auto-move combined unit")
		return

	# Remove from combined slot
	var combined_tile = _get_unit_tile_in_area(combined_slot_area, unit)
	if combined_tile != Vector2i(-1, -1):
		combined_slot_area.unit_grid.remove_unit(combined_tile)

	# Move to hand
	unit.global_position = hand_area.get_global_from_tile(hand_tile)
	unit.reparent(hand_area.unit_grid)
	hand_area.unit_grid.add_unit(hand_tile, unit)

	# Hide combined slot
	combined_slot_area.position = Vector2(-1000, -1000)

func _get_unit_tile_in_area(area: PlayArea, unit: Unit) -> Vector2i:
	"""Find the tile position of a unit in a play area"""
	if not area or not area.unit_grid:
		return Vector2i(-1, -1)

	for tile in area.unit_grid.units.keys():
		if area.unit_grid.units[tile] == unit:
			return tile

	return Vector2i(-1, -1)

func _cancel_all_dragging():
	"""Cancel dragging for all units"""
	var play_areas = [hand_area, slot_one_area, slot_two_area]
	if get_node_or_null("PlayArea"):
		play_areas.append(get_node("PlayArea"))

	for area in play_areas:
		if area and area.has_node("UnitGrid"):
			for unit in area.unit_grid.units.values():
				if unit and unit.has_node("DragAndDrop"):
					var drag_drop = unit.get_node("DragAndDrop")
					if drag_drop.dragging:
						drag_drop._cancel_dragging()

func _on_ambience_finished():
	$Ambience.play()  # Restart when finished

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

		# Hide shop coin for player units (they shouldn't show gold cost outside shop)
		if unit.shop_coin:
			unit.shop_coin.visible = false

		unit_mover.setup_unit(unit)

## Bag Full Warning System ##

func _check_and_show_bag_warning() -> void:
	"""Check if bag is full and show red glow warning on bag button"""
	const HAND_LIMIT = 12  # Maximum cards allowed in hand/bag

	# Count units in hand area
	var hand_count = 0
	if hand_area and hand_area.unit_grid:
		for unit in hand_area.unit_grid.units.values():
			if unit:
				hand_count += 1

	# Show warning if bag is full (12 or more cards)
	if hand_count >= HAND_LIMIT:
		_create_bag_warning_glow()

func _create_bag_warning_glow() -> void:
	"""Create aggressive red glow on bag button to alert user"""
	# Find the bag button
	var bag_button = get_node_or_null("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
	if not bag_button:
		push_warning("Could not find bag button for warning glow")
		return

	# Create glow container
	var glow_container = Node2D.new()
	glow_container.name = "BagWarningGlow"

	# Create the red glow rectangle
	var glow_rect = ColorRect.new()
	glow_rect.color = Color(1.0, 0.0, 0.0, 0.5)  # Red with alpha
	glow_rect.size = Vector2(100, 100)
	glow_rect.position = -Vector2(50, 50)  # Center it
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Create red border outline
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color.TRANSPARENT
	style_box.border_color = Color(1.0, 0.0, 0.0, 1.0)  # Solid red border
	style_box.border_width_left = 4
	style_box.border_width_right = 4
	style_box.border_width_top = 4
	style_box.border_width_bottom = 4
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8

	var panel = Panel.new()
	panel.add_theme_stylebox_override("panel", style_box)
	panel.size = Vector2(108, 108)
	panel.position = -Vector2(54, 54)  # Center it with border
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	glow_container.add_child(glow_rect)
	glow_container.add_child(panel)

	# Position at bag button (based on board.gd positioning)
	glow_container.global_position = Vector2(918.7, 1007)
	glow_container.scale = Vector2(0.805, 0.78)
	glow_container.z_index = 200  # High z-index to be visible

	add_child(glow_container)
	bag_warning_glow = glow_container

	# Create AGGRESSIVE pulsing animation
	var tween = create_tween()
	tween.set_loops()
	tween.set_trans(Tween.TRANS_QUAD)
	tween.set_ease(Tween.EASE_IN_OUT)

	# Fast, aggressive pulse: fully visible to semi-transparent
	tween.tween_property(glow_rect, "modulate:a", 1.0, 0.3)
	tween.tween_property(glow_rect, "modulate:a", 0.2, 0.3)

	# Also pulse the border
	tween.parallel().tween_property(panel, "modulate:a", 1.0, 0.3)
	tween.parallel().tween_property(panel, "modulate:a", 0.3, 0.3)

	# Add scale pulse for extra attention
	var scale_tween = create_tween()
	scale_tween.set_loops()
	scale_tween.set_trans(Tween.TRANS_ELASTIC)
	scale_tween.set_ease(Tween.EASE_OUT)

	var base_scale = glow_container.scale
	scale_tween.tween_property(glow_container, "scale", base_scale * 1.2, 0.4)
	scale_tween.tween_property(glow_container, "scale", base_scale, 0.4)

func _remove_bag_warning_glow() -> void:
	"""Remove the red glow from bag button"""
	if bag_warning_glow:
		bag_warning_glow.queue_free()
		bag_warning_glow = null

## Tutorial Card Management ##

func _get_all_player_units() -> Array[Unit]:
	"""Get all units from hand and play area"""
	var all_units: Array[Unit] = []

	if play_area and play_area.unit_grid:
		for unit in play_area.unit_grid.units.values():
			if unit:
				all_units.append(unit)

	if hand_area and hand_area.unit_grid:
		for unit in hand_area.unit_grid.units.values():
			if unit:
				all_units.append(unit)

	return all_units

func _has_combinable_cards() -> bool:
	"""Check if player has at least 2 different cards that can be combined"""
	var all_units = _get_all_player_units()

	# Need at least 2 units to combine
	if all_units.size() < 2:
		return false

	# Check every pair of units to see if they can combine
	for i in range(all_units.size()):
		for j in range(i + 1, all_units.size()):
			if _can_combine(all_units[i], all_units[j]):
				return true

	return false

func _find_compatible_card(existing_units: Array[Unit]) -> Resource:
	"""Find a card that can be combined with one of the existing units"""
	# Define all base unit resources
	var base_cards := {
		"Golem": preload("res://data/units/base/golem.tres"),
		"Rat": preload("res://data/units/base/rat.tres"),
		"Flame Imp": preload("res://data/units/base/flame_imp.tres"),
		"Moss Troll": preload("res://data/units/base/moss_troll.tres"),
		"Spectre": preload("res://data/units/base/spectre.tres"),
		"Tide Serpent": preload("res://data/units/base/tide_serpent.tres")
	}

	# Get combination database from combine button
	var combination_db = combine_button.combination_db if combine_button else {}
	if combination_db.is_empty():
		push_error("No combination database available")
		return null

	# Get existing unit names
	var existing_names = []
	for unit in existing_units:
		if unit and unit.stats:
			existing_names.append(unit.stats.name)

	# Find a card that can combine with an existing card but isn't already owned
	for card_name in base_cards.keys():
		# Skip if player already has this card
		if card_name in existing_names:
			continue

		# Check if this card can combine with any existing card
		for existing_name in existing_names:
			var names = [card_name, existing_name]
			names.sort()
			var key = "%s+%s" % [names[0], names[1]]

			if combination_db.has(key):
				# Found a compatible card!
				return base_cards[card_name]

	# If no compatible card found, just return the first card player doesn't have
	for card_name in base_cards.keys():
		if not card_name in existing_names:
			return base_cards[card_name]

	return null

func _ensure_tutorial_has_combinable_cards() -> bool:
	"""Ensure player has at least 2 different cards that can be combined in tutorial.
	Returns true if a card was added (skip button should be hidden), false otherwise."""

	# Check if player already has combinable cards
	if _has_combinable_cards():
		return false  # Don't hide skip button - they already have options

	# Player doesn't have combinable cards - give them one
	var all_units = _get_all_player_units()
	var compatible_card = _find_compatible_card(all_units)

	if not compatible_card:
		push_warning("Could not find a compatible card to give player")
		return false

	# Find an empty slot in hand area
	var hand_grid = hand_area.unit_grid if hand_area else null
	if not hand_grid:
		push_error("Hand area not found")
		return false

	# Find the first empty tile in hand using the built-in method
	var empty_tile = hand_grid.get_first_empty_tile()

	if empty_tile == Vector2i(-1, -1):
		push_warning("No empty slot in hand to add card")
		return false

	# Create and spawn the new unit
	var stats = compatible_card.duplicate()
	var unit_scene = stats.unit_scene if stats.unit_scene else preload("res://scenes/unit/unit.tscn")
	var unit = unit_scene.instantiate()
	hand_grid.add_child(unit)
	hand_grid.add_unit(empty_tile, unit)
	unit.global_position = hand_area.get_global_from_tile(empty_tile)
	unit.stats = stats.duplicate()
	unit_mover.setup_unit(unit)

	# Update GameState with the new unit
	var unit_data = {
		"stats": stats,
		"tile": empty_tile
	}
	var states = GameState.load_state()
	var hand_units = states["hand_units"]
	hand_units.append(unit_data)
	GameState.save_state(states["board_units"], hand_units)

	# Debug: print("Tutorial: Added ", stats.name, " to player's hand for combining")

	# Return true to indicate skip button should be hidden
	return true

## Visual Feedback System ##

func _create_red_x_overlays() -> void:
	"""Create a single red X overlay over the gem"""
	# Create a Node2D container for the X
	var x_container = Node2D.new()
	x_container.name = "RedXOverlay"
	x_container.visible = false
	x_container.z_index = 50  # Higher than cards (0-10) but lower than bag UI (100+)

	# Position it over the gem (gem is at position 960, 236)
	x_container.position = Vector2(960, 236)

	# Create two ColorRect lines forming an X
	# Line 1: Top-left to bottom-right (\)
	var line1 = ColorRect.new()
	line1.color = Color(1, 0, 0, 0.9)
	line1.size = Vector2(120, 20)
	line1.rotation = deg_to_rad(45)
	line1.pivot_offset = Vector2(60, 10)  # Rotate around center of the line
	line1.position = Vector2(-60, -10)  # Center the X
	line1.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Line 2: Top-right to bottom-left (/)
	var line2 = ColorRect.new()
	line2.color = Color(1, 0, 0, 0.9)
	line2.size = Vector2(120, 20)
	line2.rotation = deg_to_rad(-45)
	line2.pivot_offset = Vector2(60, 10)  # Rotate around center of the line
	line2.position = Vector2(-60, -10)  # Center the X
	line2.mouse_filter = Control.MOUSE_FILTER_IGNORE

	x_container.add_child(line1)
	x_container.add_child(line2)

	# Add to the Visuals node (same parent as the Gem)
	$Visuals.add_child(x_container)
	red_x_overlay = x_container

func _setup_unit_visual_states() -> void:
	"""Setup initial visual states for all units"""
	_update_all_unit_visuals()

func _connect_slot_signals() -> void:
	"""Connect to unit_mover signals to track slot changes"""
	# We'll check slot changes every frame via process
	set_process(true)

var _last_slot_one_unit: Unit = null
var _last_slot_two_unit: Unit = null
var _last_combined_slot_unit: Unit = null
var _last_play_area_count: int = 0
var _last_hand_area_count: int = 0
var _combining_in_progress: bool = false

func _process(_delta: float) -> void:
	"""Monitor slot and play area changes and update visuals"""
	# Don't update visuals if combining is in progress
	if _combining_in_progress:
		return

	var current_slot_one = _get_unit_in_slot_area(slot_one_area)
	var current_slot_two = _get_unit_in_slot_area(slot_two_area)
	var current_combined_slot = _get_unit_in_slot_area(combined_slot_area)

	# Track combined slot changes
	if current_combined_slot != _last_combined_slot_unit:
		_last_combined_slot_unit = current_combined_slot

		# Hide the popup if the combined slot becomes empty (user moved the card)
		if current_combined_slot == null and tutorial_popup and tutorial_popup.visible:
			tutorial_popup.visible = false

	# Count non-dragging units in play area and hand
	var current_play_count = 0
	var current_hand_count = 0

	if play_area and play_area.unit_grid:
		for unit in play_area.unit_grid.units.values():
			if unit:
				var is_dragging = false
				if unit.has_node("DragAndDrop"):
					var dd = unit.get_node("DragAndDrop")
					if dd and dd.dragging:
						is_dragging = true
				if not is_dragging:
					current_play_count += 1

	if hand_area and hand_area.unit_grid:
		for unit in hand_area.unit_grid.units.values():
			if unit:
				var is_dragging = false
				if unit.has_node("DragAndDrop"):
					var dd = unit.get_node("DragAndDrop")
					if dd and dd.dragging:
						is_dragging = true
				if not is_dragging:
					current_hand_count += 1

	# Check if slots changed OR if play/hand areas changed
	if current_slot_one != _last_slot_one_unit or current_slot_two != _last_slot_two_unit or current_play_count != _last_play_area_count or current_hand_count != _last_hand_area_count:
		_last_slot_one_unit = current_slot_one
		_last_slot_two_unit = current_slot_two
		_last_play_area_count = current_play_count
		_last_hand_area_count = current_hand_count
		_update_all_unit_visuals()

		# Show combine button when both slots are filled (in case it was hidden after combining)
		if current_slot_one != null and current_slot_two != null and combine_button:
			combine_button.visible = true

		# Update bag warning glow based on current hand count
		const HAND_LIMIT = 12
		if current_hand_count >= HAND_LIMIT:
			# Bag is full - create glow if not already present
			if not bag_warning_glow:
				_create_bag_warning_glow()
		else:
			# Bag is not full - remove glow if present
			if bag_warning_glow:
				_remove_bag_warning_glow()

func stop_visual_updates() -> void:
	"""Stop visual feedback updates (called when combining)"""
	_combining_in_progress = true


func _get_unit_in_slot_area(area: PlayArea) -> Unit:
	"""Get the unit in a slot area (excluding units currently being dragged)"""
	if not area or not area.unit_grid:
		return null
	for unit in area.unit_grid.units.values():
		if unit:
			# Exclude units that are currently being dragged
			if unit.has_node("DragAndDrop"):
				var drag_drop = unit.get_node("DragAndDrop")
				if drag_drop and drag_drop.dragging:
					continue  # Skip units being dragged
			return unit
	return null

func _update_all_unit_visuals() -> void:
	"""Update visual states of all units based on current slot contents"""
	var slot_one_unit = _get_unit_in_slot_area(slot_one_area)
	var slot_two_unit = _get_unit_in_slot_area(slot_two_area)

	# RED X LOGIC: Show X when combination is invalid
	var combination_invalid = false

	# Invalid case 1: Either slot has a combined unit (can't combine already-combined cards)
	if slot_one_unit != null and slot_one_unit.stats.combined:
		combination_invalid = true
	if slot_two_unit != null and slot_two_unit.stats.combined:
		combination_invalid = true

	# Invalid case 2: Both slots have identical cards (can't combine same units)
	if slot_one_unit and slot_two_unit:
		if slot_one_unit.stats.name == slot_two_unit.stats.name:
			combination_invalid = true

	# Show single red X over gem if combination is invalid
	if red_x_overlay:
		red_x_overlay.visible = combination_invalid

	# Get all units in play area and hand (excluding units already in slots and units being dragged)
	var all_available_units: Array[Unit] = []
	for unit in play_area.unit_grid.units.values():
		if unit and unit != slot_one_unit and unit != slot_two_unit:
			# Also skip units currently being dragged (they'll be in limbo)
			var is_dragging = false
			if unit.has_node("DragAndDrop"):
				var drag_drop = unit.get_node("DragAndDrop")
				if drag_drop and drag_drop.dragging:
					is_dragging = true
			if not is_dragging:
				all_available_units.append(unit)
	for unit in hand_area.unit_grid.units.values():
		if unit and unit != slot_one_unit and unit != slot_two_unit:
			# Also skip units currently being dragged (they'll be in limbo)
			var is_dragging = false
			if unit.has_node("DragAndDrop"):
				var drag_drop = unit.get_node("DragAndDrop")
				if drag_drop and drag_drop.dragging:
					is_dragging = true
			if not is_dragging:
				all_available_units.append(unit)

	# ALSO process units in slots to ensure they don't flash
	if slot_one_unit:
		_update_unit_visual_state(slot_one_unit, slot_one_unit, slot_two_unit)
	if slot_two_unit:
		_update_unit_visual_state(slot_two_unit, slot_one_unit, slot_two_unit)

	# Update each unit's visual state
	for unit in all_available_units:
		_update_unit_visual_state(unit, slot_one_unit, slot_two_unit)

func _update_unit_visual_state(unit: Unit, slot_one_unit: Unit, slot_two_unit: Unit) -> void:
	"""Update a single unit's visual state"""
	if not unit or not unit.stats:
		return

	# Check if this unit is currently IN one of the slots - if so, always keep it normal and draggable
	var is_in_slot = (unit == slot_one_unit or unit == slot_two_unit)

	# ALSO check if unit is in either slot's unit_grid (in case reference doesn't match)
	if not is_in_slot:
		# Check slot_one_area
		if slot_one_area and slot_one_area.unit_grid:
			for slot_unit in slot_one_area.unit_grid.units.values():
				if slot_unit == unit:
					is_in_slot = true
					break
		# Check slot_two_area
		if not is_in_slot and slot_two_area and slot_two_area.unit_grid:
			for slot_unit in slot_two_area.unit_grid.units.values():
				if slot_unit == unit:
					is_in_slot = true
					break

	# If unit is in a slot, stop all effects and keep it normal
	if is_in_slot:
		_stop_pulse_effect(unit)
		unit.modulate = Color(1, 1, 1, 1)
		_enable_unit_dragging(unit)
		return

	# Reset to normal state first for units NOT in slots
	unit.modulate = Color(1, 1, 1, 1)
	_stop_pulse_effect(unit)
	_enable_unit_dragging(unit)  # Always keep dragging enabled

	# Grey out if unit is already combined (cannot be combined further) - but keep it draggable
	if unit.stats.combined:
		unit.modulate = Color(0.5, 0.5, 0.5, 0.7)
		return

	# Check if this unit is a duplicate of units in slots (but don't compare unit to itself)
	var is_duplicate = false
	# Only check against slot_one_unit if this unit is NOT in slot one
	if slot_one_unit and unit != slot_one_unit and slot_one_unit.stats.name == unit.stats.name:
		is_duplicate = true
	# Only check against slot_two_unit if this unit is NOT in slot two
	if slot_two_unit and unit != slot_two_unit and slot_two_unit.stats.name == unit.stats.name:
		is_duplicate = true

	# Grey out duplicates but keep them draggable
	if is_duplicate:
		unit.modulate = Color(0.6, 0.6, 0.6, 0.7)
		return

	# PULSING LOGIC: Only pulse when EXACTLY ONE slot is filled with a non-combined card
	# - 0 slots filled: no pulse
	# - 1 slot filled (non-combined): pulse compatible cards
	# - 2 slots filled: no pulse (glowing stops)
	var should_pulse = false
	if slot_one_unit and not slot_one_unit.stats.combined and not slot_two_unit:
		# Slot one filled, slot two empty: check if this unit can combine with slot_one
		if _can_combine(unit, slot_one_unit):
			should_pulse = true
	elif slot_two_unit and not slot_two_unit.stats.combined and not slot_one_unit:
		# Slot two filled, slot one empty: check if this unit can combine with slot_two
		if _can_combine(unit, slot_two_unit):
			should_pulse = true

	if should_pulse:
		_start_pulse_effect(unit)

func _can_combine(unit1: Unit, unit2: Unit) -> bool:
	"""Check if two units can be combined"""
	if not unit1 or not unit2 or not unit1.stats or not unit2.stats:
		return false

	# Can't combine if either is already combined
	if unit1.stats.combined or unit2.stats.combined:
		return false

	# Can't combine identical units
	if unit1.stats.name == unit2.stats.name:
		return false

	# Check if combination exists in database
	var names = [unit1.stats.name, unit2.stats.name]
	names.sort()
	var key = "%s+%s" % [names[0], names[1]]

	# Get combination_db from CombineButton
	var combine_button = get_node_or_null("CombineButton")
	if combine_button and combine_button.has_method("get"):
		var combination_db = combine_button.combination_db
		return combination_db.has(key)

	return false

func _start_pulse_effect(unit: Unit) -> void:
	"""Start a pulse and glow effect on a unit"""
	if not unit:
		return

	# Don't start a new pulse if one is already running
	if unit.has_meta("pulse_tween_modulate") or unit.has_meta("pulse_tween_scale"):
		return

	# Store original scale BEFORE creating tweens
	var original_scale = unit.scale
	unit.set_meta("original_scale", original_scale)

	# Create a tween for the modulate (color/brightness) effect
	var tween_modulate = create_tween()
	tween_modulate.set_loops()
	tween_modulate.set_trans(Tween.TRANS_SINE)
	tween_modulate.set_ease(Tween.EASE_IN_OUT)

	# Pulse between normal and much brighter with golden glow
	tween_modulate.tween_property(unit, "modulate", Color(1.8, 1.8, 1.0, 1.0), 0.5)
	tween_modulate.tween_property(unit, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.5)

	# Create a second tween for scale effect
	var tween_scale = create_tween()
	tween_scale.set_loops()
	tween_scale.set_trans(Tween.TRANS_SINE)
	tween_scale.set_ease(Tween.EASE_IN_OUT)

	# Pulse the scale slightly
	tween_scale.tween_property(unit, "scale", original_scale * 1.1, 0.5)
	tween_scale.tween_property(unit, "scale", original_scale, 0.5)

	# Store tween references to stop them later
	unit.set_meta("pulse_tween_modulate", tween_modulate)
	unit.set_meta("pulse_tween_scale", tween_scale)

func _stop_pulse_effect(unit: Unit) -> void:
	"""Stop the pulse effect on a unit"""
	if not unit:
		return

	# Stop modulate tween
	if unit.has_meta("pulse_tween_modulate"):
		var tween = unit.get_meta("pulse_tween_modulate")
		if tween and is_instance_valid(tween):
			tween.kill()
		unit.remove_meta("pulse_tween_modulate")

	# Stop scale tween and restore original scale
	if unit.has_meta("pulse_tween_scale"):
		var tween = unit.get_meta("pulse_tween_scale")
		if tween and is_instance_valid(tween):
			tween.kill()
		unit.remove_meta("pulse_tween_scale")

	# Restore original scale
	if unit.has_meta("original_scale"):
		unit.scale = unit.get_meta("original_scale")
		unit.remove_meta("original_scale")

	# Force reset modulate and scale to ensure clean state
	unit.modulate = Color(1.0, 1.0, 1.0, 1.0)

	# If scale wasn't stored, reset to Vector2(1, 1) as default
	if not unit.has_meta("original_scale"):
		unit.scale = Vector2(1.0, 1.0)

func _disable_unit_dragging(unit: Unit) -> void:
	"""Disable dragging for a unit"""
	if not unit:
		return

	if unit.has_node("DragAndDrop"):
		var drag_drop = unit.get_node("DragAndDrop")
		drag_drop.enabled = false

func _enable_unit_dragging(unit: Unit) -> void:
	"""Enable dragging for a unit"""
	if not unit:
		return

	if unit.has_node("DragAndDrop"):
		var drag_drop = unit.get_node("DragAndDrop")
		drag_drop.enabled = true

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
	# Create a pulsing border for the slot
	var border = Panel.new()
	var slot_global_pos = play_area.get_global_from_tile(tile)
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

func _on_tutorial_units_combined(_combined_unit: Unit) -> void:
	"""Called when units are combined during tutorial"""
	if GameState.game_mode != GameState.GameMode.TUTORIAL or GameState.current_step != GameState.GameStep.COMBINE:
		return

	# Mark that combined unit was created
	tutorial_combined_unit_created = true

	# Update tutorial text
	tutorial_text.text = "Great! Now drag the combined unit to your board."
	tutorial_panel.size = Vector2(400, 200)
	tutorial_popup.visible = true

	# Disable the next button until unit is on board
	if next_button:
		next_button.disabled = true

func _on_tutorial_unit_moved_to_board(_unit: Unit) -> void:
	"""Called when a unit is moved to board during tutorial"""
	if GameState.game_mode != GameState.GameMode.TUTORIAL or GameState.current_step != GameState.GameStep.COMBINE:
		return

	# Only process if we've combined a unit
	if not tutorial_combined_unit_created:
		return

	# Unit moved to board, enable next button
	tutorial_text.text = "Perfect! You can now continue or combine more cards."

	# Enable the next button
	if next_button:
		next_button.disabled = false
