class_name ShopContainer
extends Control

signal unit_bought(unit: UnitStats)

const UNIT_CARD = preload("res://scenes/unit_card/unit_card.tscn")

var purchasing_enabled = true

@export var unit_pool: UnitPool
@export var player_stats: PlayerStats
@export var unit_spawner: UnitSpawner
@export var shop_area: PlayArea

@onready var shop_cards: HBoxContainer = $MarginContainer2/Bottom

func _ready() -> void:
	# Use the global unit pool instead of the local one
	unit_pool = GameState.get_unit_pool()

	# Only play pulse animation if NOT in tutorial mode
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		$RerollButton/HBoxContainer/RerollButton/AnimationPlayer.play("pulse")

	for child: Node in shop_cards.get_children():
		child.queue_free()

	_roll_units()

	if unit_spawner:
		unit_spawner.hand_full_changed.connect(set_hand_full)

	# Connect to unit_bought signal to trigger auto-reroll when shop empties
	unit_bought.connect(_on_unit_bought_for_auto_reroll)

	# Connect to player stats changes to update affordability
	if player_stats:
		player_stats.changed.connect(_update_shop_affordability)

func set_hand_full(is_full: bool) -> void:
	for child in shop_cards.get_children():
		if child is UnitCard:
			var unit_card: UnitCard = child
			unit_card.hand_full = is_full
			# Instead, trigger the card's own update function
			if unit_card.has_method("_on_player_stats_changed"):
				unit_card._on_player_stats_changed()

func _is_unit_valid_for_round(unit_stats: UnitStats, current_round: int) -> bool:
	var tier = unit_stats.tier
	
	match tier:
		1: # Tier 1 - always valid (early game)
			return true
		2: # Tier 2 - valid from round 3+
			return current_round >= 3
		3: # Tier 3 - valid from round 5+
			return current_round >= 5
		4: # Tier 4 - valid from round 7+ (endgame units)
			return current_round >= 7
		_:
			return true

func _roll_units() -> void:
	if not shop_area or not shop_area.unit_grid:
		print("ShopArea not set up properly!")
		return

	# Store current units to put back in pool - but only if they're valid for current round
	var current_units = []
	for tile in shop_area.unit_grid.units:
		var unit = shop_area.unit_grid.units[tile]
		if unit and unit.stats:
			# Check if this unit should exist in the current round
			var is_valid_for_round = _is_unit_valid_for_round(unit.stats, GameState.main_round)
			if is_valid_for_round:
				current_units.append(unit.stats)

	# Put back units to pool before clearing
	for unit_stats in current_units:
		unit_pool.add_unit(unit_stats)

	# Clear existing units from shop grid
	for tile in shop_area.unit_grid.units:
		var unit = shop_area.unit_grid.units[tile]
		if unit:
			unit.queue_free()
			shop_area.unit_grid.remove_unit(tile)

	# Wait for the queue_free to process
	await get_tree().process_frame

	# Get which slots should be active
	var active_slots = get_shop_slot_positions()

	# Create and populate units for active slots only
	for i in active_slots.size():
		var unit_stats = unit_pool.get_random_unit()

		if unit_stats:
			# Spawn unit in shop grid
			var unit_scene = unit_stats.unit_scene if unit_stats.unit_scene else preload("res://scenes/unit/unit.tscn")
			var unit = unit_scene.instantiate()

			# Add unit to shop grid at tile position
			var tile = Vector2i(i, 0)
			shop_area.unit_grid.add_child(unit)
			shop_area.unit_grid.add_unit(tile, unit)
			unit.global_position = shop_area.get_global_from_tile(tile)

			# Duplicate stats to prevent shared state (preserve metadata for combined units)
			var duplicated_stats = unit_stats.duplicate_with_metadata() if unit_stats.has_method("duplicate_with_metadata") else unit_stats.duplicate()
			duplicated_stats.buff_used = false  # Reset abilities (Rat, etc.)
			unit.stats = duplicated_stats

			# Mark as shop unit to prevent selling before purchase
			unit.set_meta("is_shop_unit", true)

			# Create ShopCoin for shop units only
			if not unit.shop_coin:
				unit._create_shop_coin()

			# Update ShopCoin cost and always show it (so player sees why units are greyed out)
			if unit.shop_coin:
				var cost_label = unit.shop_coin.get_node_or_null("NinePatchRect/TextureRect/Gold")
				if cost_label:
					cost_label.text = str(unit.stats.gold_cost)

				# Always show ShopCoin in shop
				unit.shop_coin.visible = true

			# Connect to unit mover and sell portal (similar to unit_spawner)
			if unit_spawner:
				unit_spawner.unit_spawned.emit(unit)

			# Highlight new units (excluding combined units)
			if GameState.game_mode == GameState.GameMode.MAIN_GAME:
				_check_and_highlight_new_unit(unit, tile)

	# Old UnitCard system - keep this for now as fallback
	# Clear existing cards
	for child: Node in shop_cards.get_children():
		child.queue_free()

	if unit_spawner and unit_spawner.hand_area and unit_spawner.hand_area.unit_grid:
		var is_full = unit_spawner.hand_area.unit_grid.is_grid_full()
		set_hand_full(is_full)

	# Update affordability for newly spawned shop units
	_update_shop_affordability()

func get_shop_slot_positions() -> Array[int]:
	var current_round = GameState.main_round if GameState.game_mode == GameState.GameMode.MAIN_GAME else 1
	
	match current_round:
		1:
			return [0, 1]  # Middle 2 slots
		2:
			return [0, 1, 2, 3]  # Middle 4 slots
		_:
			return [0, 1, 2, 3, 4, 5]  # All 6 slots

func set_purchasing_enabled(enabled: bool) -> void:
	purchasing_enabled = enabled

	# Update shop unit affordability (will grey out and disable dragging if purchasing disabled)
	_update_shop_affordability()

	# Enable/disable all unit cards in the shop (old system)
	for child in shop_cards.get_children():
		if child is UnitCard:
			child.set_buy_enabled(enabled)

func _on_unit_bought(unit: UnitStats, card: UnitCard) -> void:
	# NOTE: This function is for the old UnitCard button system
	# With the new draggable shop system, purchases are handled via drag-and-drop
	# Keeping this commented out for reference

	## Check if purchasing is enabled
	#if not purchasing_enabled:
		#return
#
	#if player_stats.tokens < unit.gold_cost:
		#return
#
	## Prevent double-processing if the same card is already animating
	#if is_instance_valid(card) and card.has_meta("animating") and card.get_meta("animating") == true:
		#return
#
	#player_stats.tokens -= unit.gold_cost
	#player_stats.changed.emit()
#
	## Remove the unit from the pool only when bought
	#unit_pool.remove_unit_from_pool(unit)
#
	#unit_bought.emit(unit)
#
	## Play the buy animation (shrink and move toward bag)
	## Mark as animating so repeated clicks don't retrigger while flying
	#if is_instance_valid(card):
		#card.set_meta("animating", true)
	#_play_buy_animation(card)
#
	## Check if shop is now empty and auto-reroll if possible
	#await get_tree().create_timer(0.4).timeout  # Wait for buy animation to finish (reduced to match faster animation)
	#_check_and_auto_reroll()
	pass


# COMMENTED OUT: Old fly-to-bag animation for UnitCard button system
# Now using draggable units in shop grid instead
#func _play_buy_animation(card: UnitCard) -> void:
	## Safeguards
	#if card == null or not is_instance_valid(card):
		#return
#
	#var card_ref: WeakRef = weakref(card)
#
	## Make sure the card is colorful (not dimmed) during animation
	#card.modulate = Color(1, 1, 1, 1)
	#if card is Control:
		#(card as Control).disabled = false
	#var ph = card.get_node_or_null("Placeholder")
	#if ph:
		#ph.hide()
#
	## Find a target to fly to: prefer the bag button in inGameUI, else hand area, else center
	#var target_global: Vector2 = get_viewport().get_visible_rect().size * 0.5
#
	## Try to find inGameUI bag button
	#var board_scene := get_tree().get_current_scene()
	#if board_scene and board_scene.has_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton"):
		#var bag_button: Node = board_scene.get_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
		#if bag_button is Control:
			#target_global = (bag_button as Control).get_global_rect().get_center()
	#elif board_scene and board_scene.has_node("HandArea"):
		## Fallback to hand area position
		#var hand_area: Node2D = board_scene.get_node("HandArea")
		#if hand_area:
			#target_global = hand_area.global_position
#
	## Reparent card to a top-level canvas layer to tween in screen space
	#var original_parent := card.get_parent()
	#var original_index := card.get_index()
	#var original_global_rect := card.get_global_rect()
#
	## Create a placeholder to keep layout spacing while animating
	#var spacer := Control.new()
	#spacer.custom_minimum_size = card.custom_minimum_size
	#original_parent.add_child(spacer)
	#original_parent.move_child(spacer, original_index)
#
	## Create a floating copy node using a TextureRect snapshot of the card
	## If RenderingServer API is too heavy, we can just reparent the actual card temporarily
	#var root_canvas := get_tree().root
	#var anim_card := card
	## Reparent defensively in case parent freed mid-click
	#if not is_instance_valid(original_parent) or not is_instance_valid(anim_card):
		#return
	#original_parent.remove_child(anim_card)
	#root_canvas.add_child(anim_card)
	#anim_card.top_level = true
	#if anim_card is CanvasItem:
		#(anim_card as CanvasItem).z_index = 1000
	#
	## Set starting position and scale
	#if anim_card is Control:
		#(anim_card as Control).position = original_global_rect.position
	#
	#var start_scale := anim_card.scale
	#var end_scale := start_scale * 0.2
#
	## Tween position and scale
	#var tween := create_tween()
	#tween.set_trans(Tween.TRANS_QUAD)
	#tween.set_ease(Tween.EASE_IN)
#
	## Animate position (faster animation - reduced from 0.6 to 0.35)
	#if anim_card is Control:
			#tween.tween_property(anim_card, "position", target_global - original_global_rect.size * 0.1, 0.35)
	#else:
			#tween.tween_property(anim_card, "position", target_global, 0.35)
	## Animate scale
	#tween.parallel().tween_property(anim_card, "scale", end_scale, 0.35)
#
	## Await with safety: if the node is freed, exit early
	#await tween.finished
	#if not card_ref.get_ref():
		#return
#
	## Clean up: remove animated card but KEEP the spacer to maintain slot position
	#if is_instance_valid(anim_card):
		#anim_card.queue_free()
	## Don't remove the spacer - leave it as an empty slot
	## if is_instance_valid(spacer):
	## 	spacer.queue_free()
#
	## Clear animating flag on original card ref (if still valid)
	#var original_card = card_ref.get_ref()
	#if original_card and is_instance_valid(original_card):
		#if original_card.has_meta("animating"):
			#original_card.set_meta("animating", false)
#
	## Optional: make the bag button pop briefly to confirm receipt
	#if board_scene and board_scene.has_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton"):
		#var bag_button2: Node = board_scene.get_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
		#if bag_button2 is CanvasItem:
			#var pop := create_tween()
			#pop.set_trans(Tween.TRANS_BACK)
			#pop.set_ease(Tween.EASE_OUT)
			#var original_scale: Vector2 = (bag_button2 as CanvasItem).scale
			#pop.tween_property(bag_button2, "scale", original_scale * 1.1, 0.12)
			#pop.tween_property(bag_button2, "scale", original_scale, 0.12)
#
	## Optionally trigger a small bag pop sound or effect here later

func _on_reroll_button_pressed() -> void:
	$RerollButton/HBoxContainer/RerollButton/DiceIcon.play("reroll")

	var animation_player = $RerollButton/HBoxContainer/RerollButton/AnimationPlayer
	animation_player.play("bounce")

	$RerollCost/Reroll.play()

	if player_stats.tokens >= 1:
		player_stats.tokens -= 1
		player_stats.changed.emit()

		# Track reroll stats (for both manual and auto-rerolls)
		if GameState.stats_tracker:
			GameState.stats_tracker.track_reroll()
			GameState.stats_tracker.track_token_spent(1)  # Reroll costs 1 token

		# Tutorial: If player runs out of gold, give them 6 more
		if GameState.game_mode == GameState.GameMode.TUTORIAL and player_stats.tokens == 0:
			player_stats.tokens = 6
			player_stats.changed.emit()

		# The _roll_units function now handles putting units back
		_roll_units()

		# Play buy sound when new units appear
		if has_node("BuySound"):
			$BuySound.play()

	# Restart pulse animation after bounce finishes (only if not in tutorial)
	await animation_player.animation_finished
	if GameState.game_mode != GameState.GameMode.TUTORIAL:
		animation_player.play("pulse")

func enable_reroll_animation() -> void:
	"""Enable the reroll pulse animation (called when tutorial enables rerolling)"""
	var animation_player = $RerollButton/HBoxContainer/RerollButton/AnimationPlayer
	if not animation_player.is_playing():
		animation_player.play("pulse")

func _update_shop_affordability() -> void:
	"""Update affordability state for all shop units based on player tokens"""
	if not shop_area or not shop_area.unit_grid or not player_stats:
		return

	for tile in shop_area.unit_grid.units:
		var unit = shop_area.unit_grid.units[tile]
		if unit and unit.stats and unit.has_node("DragAndDrop"):
			var can_afford = player_stats.tokens >= unit.stats.gold_cost
			var drag_component = unit.get_node("DragAndDrop")

			# Enable/disable dragging based on affordability and purchasing_enabled
			drag_component.enabled = can_afford and purchasing_enabled

			# Grey out unaffordable units (50% opacity), normal for affordable
			if can_afford and purchasing_enabled:
				unit.modulate = Color(1, 1, 1, 1)  # Normal brightness
			else:
				unit.modulate = Color(0.5, 0.5, 0.5, 1)  # Dimmed

			# Always show ShopCoin in shop (even if unaffordable, so player sees the cost)
			if unit.shop_coin:
				unit.shop_coin.visible = purchasing_enabled

func _on_unit_bought_for_auto_reroll(_unit: UnitStats) -> void:
	"""Called when a unit is purchased via drag-and-drop"""
	# Wait a moment for the unit to be removed from the grid, then check for auto-reroll
	await get_tree().create_timer(0.1).timeout
	_check_and_auto_reroll()

func _check_and_auto_reroll() -> void:
	"""Check if shop is empty and auto-reroll if player has tokens"""
	if not shop_area or not shop_area.unit_grid:
		return

	# Count how many units are left in shop grid
	var unit_count = 0
	for tile in shop_area.unit_grid.units:
		var unit = shop_area.unit_grid.units[tile]
		if unit and unit.stats:
			unit_count += 1

	# If no units left and player has tokens, auto-reroll
	if unit_count == 0 and player_stats.tokens >= 1:
		# Trigger automatic reroll
		_on_reroll_button_pressed()

func _check_and_highlight_new_unit(unit: Node, tile: Vector2i) -> void:
	"""Check if unit is new and create highlight border if so"""
	if not unit or not unit.stats:
		return

	var unit_name = unit.stats.name
	var is_combined = unit.stats.combined
	var tier = unit.stats.tier

	# Skip tier 1 units (available from start), combined units, and units we've already seen
	if tier == 1 or is_combined or GameState.seen_unit_names.has(unit_name):
		return

	# Mark as seen
	GameState.seen_unit_names.append(unit_name)

	# Create highlight border
	_create_new_unit_highlight(unit, tile)

func _create_new_unit_highlight(unit: Node, tile: Vector2i) -> void:
	"""Create a pulsing border to highlight a new unit"""

	# If the slot popup is currently showing, wait until it's done before showing highlights
	# This prevents visual overload when the slot popup appears on the board
	while GameState.slot_popup_active:
		await get_tree().create_timer(0.5).timeout

	var border = Panel.new()
	border.name = "NewUnitHighlight"

	# Get the tile position in local coordinates relative to the shop area
	var tile_global_pos = shop_area.get_global_from_tile(tile)
	var tile_local_pos = shop_area.to_local(tile_global_pos)
	border.position = tile_local_pos + Vector2(9, 0)  # Offset 9px to the right
	border.size = Vector2(180, 305)  # Match cell_size
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border.z_index = 5  # Above unit but below UI

	# Create cyan/blue highlight style with semi-transparent fill
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.2, 0.7, 1.0, 0.3)  # Semi-transparent cyan/blue fill
	style_box.border_color = Color(0.2, 0.7, 1.0, 0.9)  # Bright cyan/blue border
	style_box.border_width_left = 4
	style_box.border_width_right = 4
	style_box.border_width_top = 4
	style_box.border_width_bottom = 4
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	border.add_theme_stylebox_override("panel", style_box)

	shop_area.add_child(border)

	# Store reference on the unit so it can remove the highlight on hover
	if is_instance_valid(unit):
		unit.set_meta("new_unit_highlight", border)

	# Pulsing animation
	var tween = create_tween()
	tween.set_loops()
	tween.tween_method(func(alpha):
		style_box.border_color = Color(0.2, 0.7, 1.0, alpha)
	, 0.4, 1.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(func(alpha):
		style_box.border_color = Color(0.2, 0.7, 1.0, alpha)
	, 1.0, 0.4, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Auto-remove after 4 seconds
	await get_tree().create_timer(4.0).timeout
	if is_instance_valid(border):
		# Fade out
		var fade_tween = create_tween()
		fade_tween.tween_property(border, "modulate:a", 0.0, 0.3)
		await fade_tween.finished
		# Check validity after await
		if is_instance_valid(border):
			border.queue_free()
