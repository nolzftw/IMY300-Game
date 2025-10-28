class_name UnitMover
extends Node

signal unit_moved_to_board(unit: Unit)
signal unit_moved_to_hand(unit: Unit)
signal unit_drag_started(unit: Unit)

static var is_selecting_target: bool = false
static var selecting_unit: Unit = null
@export var play_area_paths: Array[NodePath]
@export var player_stats: PlayerStats
@export var unit_pool: UnitPool
@export var shop_container: ShopContainer

var play_areas: Array[PlayArea] = []

var enabled = true
var combine_slots_disabled = false  # Set to true after combining to prevent dropping into SlotOne/SlotTwo

# Constants for CombinedSlot positioning
const COMBINED_SLOT_HIDDEN_POS = Vector2(-1000, -1000)

func set_enabled(is_enabled: bool) -> void:
	enabled = is_enabled

func disable_combine_slots() -> void:
	"""Disable SlotOne and SlotTwo after combining"""
	combine_slots_disabled = true

func _ready() -> void:
	# Use the global unit pool instead of the local one
	if not unit_pool:
		unit_pool = GameState.get_unit_pool()

	play_areas.clear()
	for path in play_area_paths:
		var node = get_node_or_null(path)
		if node and node is PlayArea:
			play_areas.append(node)
		else:
			push_error("Node at %s is not a PlayArea!" % path)
	var units := get_tree().get_nodes_in_group("units")
	for unit: Unit in units:
		setup_unit(unit)



func setup_unit(unit: Unit) -> void:
	unit.drag_and_drop.drag_started.connect(_on_unit_drag_started.bind(unit))
	unit.drag_and_drop.drag_canceled.connect(_on_unit_drag_canceled.bind(unit))
	unit.drag_and_drop.dropped.connect(_on_unit_dropped.bind(unit))



func _get_play_area_for_position(global: Vector2) -> int:
	for i in range(play_areas.size()):
		var tile := play_areas[i].get_tile_from_global(global)
		if play_areas[i].is_tile_in_bounds(tile):
			return i
	return -1


func _reset_unit_to_starting_position(starting_position: Vector2, unit: Unit) -> void:
	# Safety check: ensure unit is valid and has metadata support
	if not is_instance_valid(unit):
		return
	
	# Use stored metadata instead of recalculating from position
	var old_area_index := int(unit.get_meta("last_grid_index", -1)) if unit.has_meta("last_grid_index") else -1
	var old_tile: Vector2i = unit.get_meta("last_tile", Vector2i(-1, -1)) if unit.has_meta("last_tile") else Vector2i(-1, -1)

	# If we have valid stored data, use it
	if old_area_index != -1 and old_area_index < play_areas.size() and old_tile != Vector2i(-1, -1):
		var old_area := play_areas[old_area_index]
		unit.reset_after_dragging(starting_position)
		# Reparent the unit back to the correct grid to ensure parent is correct
		unit.reparent(old_area.unit_grid)
		old_area.unit_grid.add_unit(old_tile, unit)
		return

	# Fallback: try to calculate from starting position (legacy behavior)
	var i := _get_play_area_for_position(starting_position)
	if i == -1:
		return
	var tile := play_areas[i].get_tile_from_global(starting_position)
	if not play_areas[i].is_tile_in_bounds(tile):
		return
	unit.reset_after_dragging(starting_position)
	unit.reparent(play_areas[i].unit_grid)
	play_areas[i].unit_grid.add_unit(tile, unit)


func _move_unit(unit: Unit, play_area: PlayArea, tile: Vector2i) -> void:
	if not play_area.is_tile_in_bounds(tile):
		return
	unit.global_position = play_area.get_global_from_tile(tile)
	unit.reparent(play_area.unit_grid)
	play_area.unit_grid.add_unit(tile, unit)

	# Remove ShopCoin when moving to board or hand (not in shop anymore)
	if play_area.area_type == "board" or play_area.area_type == "hand":
		if unit.shop_coin:
			unit.shop_coin.queue_free()
			unit.shop_coin = null

	# Update unit description when placed on board (to reflect slot multipliers)
	if play_area.area_type == "board":
		if unit.has_method("_update_description") and unit.is_node_ready():
			unit.call_deferred("_update_description")

	# Update unit description when moved to hand (to restore original description)
	if play_area.area_type == "hand":
		if unit.has_method("_update_description") and unit.is_node_ready():
			unit.call_deferred("_update_description")

	# Subtle shake on successful placement on the board
	if play_area.area_type == "board":
		var cams := get_tree().get_nodes_in_group("camera_shake")
		if cams.size() > 0:
			var cam = cams[0]
			if cam and cam.has_method("shake"):
				cam.shake(3.0, 0.08, 5)

		# Emit signal for tutorial advancement when moving to board
		unit_moved_to_board.emit(unit)

	# Emit signal when moving to hand/bag area
	if play_area.area_type == "hand":
		unit_moved_to_hand.emit(unit)


func _on_unit_drag_started(unit: Unit) -> void:
	# Emit signal for tutorial highlighting
	unit_drag_started.emit(unit)

	# Find which area this unit is in
	var is_shop_unit = false
	for i in play_areas.size():
		if unit.get_parent() == play_areas[i].unit_grid:
			if play_areas[i].area_type == "shop":
				is_shop_unit = true
				break

	# Block drag start if disabled, unless it's a shop unit (for tutorial)
	if not enabled and not is_shop_unit:
		return

	for i in play_areas.size():
		if unit.get_parent() == play_areas[i].unit_grid:
			# Find the tile in this grid that contains the unit
			for tile in play_areas[i].unit_grid.units.keys():
				if play_areas[i].unit_grid.units[tile] == unit:
					play_areas[i].unit_grid.remove_unit(tile)
					unit.set_meta("last_grid_index", i)
					unit.set_meta("last_tile", tile)
					if unit is GolemUnit:
						unit.on_removed_from_board(play_areas[i])

					# Refresh auras and family display when any unit is dragged from the board
					if play_areas[i].area_type == "board":
						# Refresh Golem auras
						for u in play_areas[i].unit_grid.units.values():
							if is_instance_valid(u) and u is GolemUnit and u != unit:
								u.update_aura(play_areas[i])

						# Update family display immediately when unit leaves board
						_update_family_display()
					return


func _on_unit_drag_canceled(starting_position: Vector2, unit: Unit) -> void:
	# Check if this is a shop unit
	var is_shop_unit = false
	var old_area_index := int(unit.get_meta("last_grid_index", -1))
	if old_area_index != -1 and old_area_index < play_areas.size():
		if play_areas[old_area_index].area_type == "shop":
			is_shop_unit = true

	# Block drag cancel if disabled, unless it's a shop unit (for tutorial)
	if not enabled and not is_shop_unit:
		return

	_reset_unit_to_starting_position(starting_position, unit)

	# Check if the unit was put back on the board and refresh auras and family display
	for i in play_areas.size():
		if unit.get_parent() == play_areas[i].unit_grid and play_areas[i].area_type == "board":
			for u in play_areas[i].unit_grid.units.values():
				if is_instance_valid(u) and u is GolemUnit:
					u.update_aura(play_areas[i])

			# Update family display when unit returns to board
			_update_family_display()
			return


func _on_unit_dropped(starting_position: Vector2, unit: Unit) -> void:
	var mouse_pos := get_viewport().get_mouse_position()
	var old_area_index := int(unit.get_meta("last_grid_index", -1))
	var old_tile_variant = unit.get_meta("last_tile", null)
	var old_tile: Vector2i = old_tile_variant if typeof(old_tile_variant) == TYPE_VECTOR2I else Vector2i(-1, -1)
	var drop_area_index := _get_play_area_for_position(mouse_pos)

	# Check if this is a shop purchase - allow even when disabled (for tutorial)
	var is_shop_purchase = false
	if old_area_index != -1 and old_area_index < play_areas.size():
		var old_area := play_areas[old_area_index]
		if old_area.area_type == "shop":
			is_shop_purchase = true

	# Block all non-shop drops if disabled (tutorial mode)
	if not enabled and not is_shop_purchase:
		return

	# Special case: Drag unit to bag button
	if old_area_index != -1 and old_area_index < play_areas.size():
		var old_area := play_areas[old_area_index]
		var bag_button = _get_bag_button()
		if bag_button and _is_mouse_over_bag(mouse_pos, bag_button):
			# Tutorial restriction: In STEP_1_1, prevent shop-to-bag purchases (must go to board first)
			if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.STEP_1_1:
				if old_area.area_type == "shop":
					# Block shop-to-bag purchases in STEP_1_1
					_reset_unit_to_starting_position(starting_position, unit)
					return

			# Drag shop unit to bag → purchase and place in hand
			if old_area.area_type == "shop":
				_purchase_to_hand(unit, old_area, old_tile, starting_position)
				return
			# Drag board unit to bag → move to hand
			elif old_area.area_type == "board":
				_move_to_hand(unit, old_area, old_tile, starting_position)
				return
			# Drag combined unit to bag → move to hand
			elif old_area.area_type == "combined_slot":
				_move_to_hand(unit, old_area, old_tile, starting_position)
				return

	if drop_area_index == -1 or old_area_index == -1 or old_tile == Vector2i(-1, -1):
		_reset_unit_to_starting_position(starting_position, unit)
		return
	var old_area := play_areas[old_area_index]
	var new_area := play_areas[drop_area_index]

	# Prevent dropping to hidden areas (like hidden HandArea/bag)
	if not new_area.visible:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# SHOP PURCHASE RESTRICTIONS
	var is_purchasing_from_shop = old_area.area_type == "shop"

	# Prevent dragging units back to the shop
	if new_area.area_type == "shop":
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Prevent dragging units INTO the combined_slot (it's only for spawn results, can only drag OUT)
	if new_area.area_type == "combined_slot":
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Prevent dragging units into SlotOne and SlotTwo after combining
	if combine_slots_disabled and (new_area.area_type == "slotone" or new_area.area_type == "slottwo"):
		_reset_unit_to_starting_position(starting_position, unit)
		return

	var new_tile := new_area.get_tile_from_global(mouse_pos)
	if not new_area.is_tile_in_bounds(new_tile):
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# If purchasing from shop, validate and process purchase
	if is_purchasing_from_shop:
		if not unit or not unit.stats:
			_reset_unit_to_starting_position(starting_position, unit)
			return

		# Check if purchasing is enabled (tutorial mode restriction)
		if shop_container and not shop_container.purchasing_enabled:
			_reset_unit_to_starting_position(starting_position, unit)
			return

		# Check if player can afford the unit
		if player_stats and player_stats.tokens < unit.stats.gold_cost:
			_reset_unit_to_starting_position(starting_position, unit)
			return

		# Check if target tile is occupied - shop units can only go to empty slots
		if new_area.unit_grid.is_tile_occupied(new_tile):
			_reset_unit_to_starting_position(starting_position, unit)
			return

		# All validations passed - process the purchase
		# Deduct tokens
		if player_stats:
			player_stats.tokens -= unit.stats.gold_cost
			player_stats.changed.emit()

			# Tutorial: If player runs out of gold, give them 6 more
			if GameState.game_mode == GameState.GameMode.TUTORIAL and player_stats.tokens == 0:
				player_stats.tokens = 6
				player_stats.changed.emit()

		# Remove from unit pool
		if unit_pool:
			unit_pool.remove_unit_from_pool(unit.stats)

		# Emit unit_bought signal for tracking/tutorial
		if shop_container:
			shop_container.unit_bought.emit(unit.stats)

		# Play buy sound
		if shop_container and shop_container.has_node("BuySound"):
			shop_container.get_node("BuySound").play()

		# Remove shop unit marker since it's now purchased
		if unit.has_meta("is_shop_unit"):
			unit.remove_meta("is_shop_unit")
			# Remove ShopCoin immediately after purchase
			if unit.shop_coin:
				unit.shop_coin.queue_free()
				unit.shop_coin = null

	# Allow moving between hand and board in both directions
	# Allow swapping cards when hovering over another card
	if new_area.unit_grid.is_tile_occupied(new_tile):
		var old_unit: Unit = new_area.unit_grid.units[new_tile]
		# Allow swap in any area (hand or board)
		new_area.unit_grid.remove_unit(new_tile)
		_move_unit(old_unit, old_area, old_tile)
	_move_unit(unit, new_area, new_tile)

	# Hide CombinedSlot if unit was successfully moved to board or hand (not back to combined_slot)
	if old_area.area_type == "combined_slot" and new_area.area_type != "combined_slot":
		if not _play_area_has_units(old_area):
			old_area.position = COMBINED_SLOT_HIDDEN_POS

	if new_area.area_type == "board":
		unit.on_played(new_area)
	
	# Update unit description based on new slot multiplier
	if unit and unit.has_method("update_description_for_slot"):
		unit.update_description_for_slot()
	
	if new_area == play_areas[1]:
		# Refresh all auras when any unit is moved to the board
		for u in play_areas[1].unit_grid.units.values():
			if is_instance_valid(u) and u is GolemUnit:
				u.update_aura(play_areas[1])
			elif is_instance_valid(u) and u is GravestoneWardenUnit:
				u._remove_vigil_aura(play_areas[1])
				u._update_vigil_aura(play_areas[1])
			elif is_instance_valid(u) and u is CoralColossusUnit:
				u._apply_coral_aegis_aura()

		# Update family display (but don't apply stat bonuses - that happens at combat start)
		_update_family_display()

	# Also refresh auras when units are moved FROM the board (to handle dragging away from auras)
	if old_area == play_areas[1] and new_area != play_areas[1]:
		# Unit was removed from board - refresh remaining Golem auras
		for u in play_areas[1].unit_grid.units.values():
			if is_instance_valid(u) and u is GolemUnit:
				u.update_aura(play_areas[1])
			elif is_instance_valid(u) and u is GravestoneWardenUnit:
				u._remove_vigil_aura(play_areas[1])
				u._update_vigil_aura(play_areas[1])
			elif is_instance_valid(u) and u is CoralColossusUnit:
				u._apply_coral_aegis_aura()

		# Update family display (but don't apply stat bonuses - that happens at combat start)
		_update_family_display()

	$Place.play()

func _update_family_display():
	"""Update family counts and metadata for UI display (does not apply stat bonuses)"""
	if play_areas.size() > 1:
		var board_units = []

		# Collect all living units on the board (play_areas[1] is typically the board)
		for unit in play_areas[1].unit_grid.units.values():
			if unit and unit.stats and unit.stats.health > 0:
				board_units.append(unit)

		# Update family auras (this sets metadata for UI display)
		GameState.apply_family_bonuses_to_board(board_units)

func _get_bag_button() -> Control:
	"""Find the bag button in the UI"""
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		return root_scene.find_child("bagButton", true, false)
	return null

func _is_mouse_over_bag(mouse_pos: Vector2, bag_button: Control) -> bool:
	"""Check if mouse position is over the bag - uses expanded bag sprite if visible, otherwise bag button"""
	# First, try to find the BagSprite
	var bag_sprite: Node2D = null
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		bag_sprite = root_scene.find_child("BagSprite", true, false)

	# If bag sprite is visible (expanded), use its hitbox
	if bag_sprite and is_instance_valid(bag_sprite) and bag_sprite.visible:
		# Get the current frame's texture size
		var sprite_frames = bag_sprite.sprite_frames
		if sprite_frames:
			var current_texture = sprite_frames.get_frame_texture("default", bag_sprite.frame)
			if current_texture:
				var texture_size = current_texture.get_size()
				# Create a rect around the bag sprite position
				# The sprite is centered, so offset by half the size
				var bag_rect = Rect2(
					bag_sprite.global_position - texture_size * 0.5,
					texture_size
				)
				return bag_rect.has_point(mouse_pos)

	# Fall back to bag button if sprite not visible
	if not bag_button or not is_instance_valid(bag_button):
		return false
	var bag_rect = bag_button.get_global_rect()
	return bag_rect.has_point(mouse_pos)

func _purchase_to_hand(unit: Unit, old_area: PlayArea, old_tile: Vector2i, starting_position: Vector2) -> void:
	"""Purchase shop unit and place it in hand area"""
	if not unit or not unit.stats:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Check if purchasing is enabled (tutorial mode restriction)
	if shop_container and not shop_container.purchasing_enabled:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Check if player can afford the unit
	if player_stats and player_stats.tokens < unit.stats.gold_cost:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Find hand area (should be play_areas[0] typically)
	var hand_area: PlayArea = null
	for area in play_areas:
		if area.area_type == "hand":
			hand_area = area
			break

	if not hand_area:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Check if hand is full
	if hand_area.unit_grid.is_grid_full():
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Process purchase
	if player_stats:
		player_stats.tokens -= unit.stats.gold_cost
		player_stats.changed.emit()

		# Tutorial: If player runs out of gold, give them 6 more
		if GameState.game_mode == GameState.GameMode.TUTORIAL and player_stats.tokens == 0:
			player_stats.tokens = 6
			player_stats.changed.emit()

	if unit_pool:
		unit_pool.remove_unit_from_pool(unit.stats)

	if shop_container:
		shop_container.unit_bought.emit(unit.stats)

	# Play buy sound
	if shop_container and shop_container.has_node("BuySound"):
		shop_container.get_node("BuySound").play()

	# Remove shop unit marker and ShopCoin
	if unit.has_meta("is_shop_unit"):
		unit.remove_meta("is_shop_unit")

	# Remove the ShopCoin after purchase
	if unit.shop_coin:
		unit.shop_coin.queue_free()
		unit.shop_coin = null

	# Place in first empty hand slot
	var hand_tile = hand_area.unit_grid.get_first_empty_tile()
	if hand_tile == Vector2i(-1, -1):
		_reset_unit_to_starting_position(unit.global_position, unit)
		return

	# Capture cursor position at moment of drop
	var drop_cursor_pos = get_viewport().get_mouse_position()

	# Place into bag (no flying animation)
	_play_shrink_to_bag_animation(unit, drop_cursor_pos)

	_move_unit(unit, hand_area, hand_tile)

	# Reset drag and drop component's starting position and scale to prevent stuck hover state
	if unit.drag_and_drop:
		unit.drag_and_drop.starting_y = unit.position.y
		unit.drag_and_drop.starting_scale = Vector2.ONE  # Reset to normal scale
		unit.drag_and_drop.hovering = false

func _move_to_hand(unit: Unit, old_area: PlayArea, old_tile: Vector2i, starting_position: Vector2) -> void:
	"""Move board unit to hand area"""
	if not unit:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Find hand area
	var hand_area: PlayArea = null
	for area in play_areas:
		if area.area_type == "hand":
			hand_area = area
			break

	if not hand_area:
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Check if hand is full
	if hand_area.unit_grid.is_grid_full():
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Place in first empty hand slot
	var hand_tile = hand_area.unit_grid.get_first_empty_tile()
	if hand_tile == Vector2i(-1, -1):
		_reset_unit_to_starting_position(starting_position, unit)
		return

	# Capture cursor position at moment of drop
	var drop_cursor_pos = get_viewport().get_mouse_position()

	# Place into bag (no flying animation)
	_play_shrink_to_bag_animation(unit, drop_cursor_pos)

	_move_unit(unit, hand_area, hand_tile)

	# Reset drag and drop component's starting position and scale to prevent stuck hover state
	if unit.drag_and_drop:
		unit.drag_and_drop.starting_y = unit.position.y
		unit.drag_and_drop.starting_scale = Vector2.ONE  # Reset to normal scale
		unit.drag_and_drop.hovering = false

	# Hide CombinedSlot if unit was moved from it
	if old_area.area_type == "combined_slot" and not _play_area_has_units(old_area):
		old_area.position = COMBINED_SLOT_HIDDEN_POS

	# Refresh auras on board since a unit was removed (only if from board, not combined_slot)
	if old_area.area_type == "board" and play_areas.size() > 1 and play_areas[1].area_type == "board":
		for u in play_areas[1].unit_grid.units.values():
			if is_instance_valid(u) and u is GolemUnit:
				u.update_aura(play_areas[1])
			elif is_instance_valid(u) and u is GravestoneWardenUnit:
				u._remove_vigil_aura(play_areas[1])
				u._update_vigil_aura(play_areas[1])
			elif is_instance_valid(u) and u is CoralColossusUnit:
				u._apply_coral_aegis_aura()

		# Update family display
		_update_family_display()

func _play_shrink_to_bag_animation(unit: Unit, start_position: Vector2) -> void:
	"""Animate unit shrinking into the bag sprite position from cursor position"""
	if not unit:
		return

	# Find the bag sprite in the scene
	var bag_sprite: Node2D = null
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		bag_sprite = root_scene.find_child("BagSprite", true, false)

	# Default target position (center screen if bag not found)
	var target_global: Vector2 = get_viewport().get_visible_rect().size * 0.5
	if bag_sprite:
		target_global = bag_sprite.global_position

	# Reset unit to normal scale (not enlarged from drag/hover)
	unit.scale = Vector2.ONE

	# Store starting properties
	var starting_scale = Vector2.ONE
	var starting_z = unit.z_index

	# Set unit to the cursor position where it was dropped and make it top-level so it can shrink freely
	unit.top_level = true
	unit.z_index = 1000
	unit.global_position = start_position

	# Instantly place the unit at the bag position without animation
	unit.global_position = target_global

	# Reset unit properties immediately
	unit.top_level = false
	unit.z_index = starting_z
	# keep the unit scale unchanged (no shrink animation)
	unit.scale = starting_scale

	# Play bag shuffle sound when unit enters bag
	var bag_sound = AudioStreamPlayer.new()
	bag_sound.stream = load("res://assets/sfx/bagshuffle.mp3")
	bag_sound.volume_db = -10  # Lower volume for sfx
	add_child(bag_sound)
	bag_sound.play()
	bag_sound.finished.connect(bag_sound.queue_free)

	# Make bag sprite pop when unit enters
	if bag_sprite:
		var pop_tween = GameState.track_tween(create_tween())
		pop_tween.set_trans(Tween.TRANS_ELASTIC)
		pop_tween.set_ease(Tween.EASE_OUT)
		var original_scale: Vector2 = bag_sprite.scale
		pop_tween.tween_property(bag_sprite, "scale", original_scale * 1.15, 0.15)
		pop_tween.tween_property(bag_sprite, "scale", original_scale, 0.3)

func _play_area_has_units(area: PlayArea) -> bool:
	if not area or not is_instance_valid(area) or not area.unit_grid:
		return false
	for unit in area.unit_grid.units.values():
		if unit:
			return true
	return false
