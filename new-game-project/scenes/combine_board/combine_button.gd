extends TextureButton

const HAND_LIMIT = 12  # Maximum cards allowed in hand/bag
const COMBINED_SLOT_VISIBLE_POS = Vector2(861, 82)  # Between SlotOne and SlotTwo
const COMBINED_SLOT_HIDDEN_POS = Vector2(-1000, -1000)  # Off-screen

var confirmation_popup: Panel = null
var confirmation_label: RichTextLabel = null
var yes_button: Button = null
var no_button: Button = null

func _ready() -> void:
	# In tutorial mode, start with hover animation to show it's ready
	if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.COMBINE:
		$CombineSprite/CombineAnimation.play("Combine_hover")
	else:
		$CombineSprite/CombineAnimation.play("Combine_idle")

	if get_node_or_null("../BlockInput"):
		$"../BlockInput".visible = false

	# Create confirmation popup
	_create_confirmation_popup()

func _create_confirmation_popup() -> void:
	"""Create a styled confirmation popup for empty slots warning"""
	# Create canvas layer to ensure it's on top
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "CombineConfirmationLayer"
	canvas_layer.layer = 100  # High layer to be on top
	
	# Add to root to ensure it's visible above everything
	var root = get_tree().root
	root.add_child(canvas_layer)
	
	# Create panel
	confirmation_popup = Panel.new()
	confirmation_popup.name = "CombineConfirmationPopup"
	confirmation_popup.visible = false
	confirmation_popup.custom_minimum_size = Vector2(400, 200)
	
	# Center the panel on screen using anchors
	confirmation_popup.anchor_left = 0.5
	confirmation_popup.anchor_top = 0.5
	confirmation_popup.anchor_right = 0.5
	confirmation_popup.anchor_bottom = 0.5
	confirmation_popup.offset_left = -200  # Half of width
	confirmation_popup.offset_top = -100   # Half of height
	confirmation_popup.offset_right = 200
	confirmation_popup.offset_bottom = 100
	confirmation_popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	confirmation_popup.grow_vertical = Control.GROW_DIRECTION_BOTH
	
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
	confirmation_label.text = "[center][color=#FFD700]Proceed Without Combining?[/color]\n\nBoth slots are empty!\nAre you sure you want to continue?[/center]"
	
	# Create HBoxContainer for buttons
	var hbox = HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 40)
	
	# Create Yes button
	yes_button = Button.new()
	yes_button.text = "Yes, Continue"
	yes_button.custom_minimum_size = Vector2(140, 50)
	yes_button.add_theme_font_size_override("font_size", 16)
	var yes_style = StyleBoxFlat.new()
	yes_style.bg_color = Color(0.2, 0.6, 0.2, 0.9)  # Green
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
	no_style.bg_color = Color(0.8, 0.2, 0.2, 0.9)  # Red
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
	"""User confirmed they want to continue with empty slots"""
	confirmation_popup.visible = false
	# Treat this as opting out of combining for this round to avoid CHOICE->COMBINE loop
	GameState.combined_used_this_round = true
	$Button.play()
	await get_tree().create_timer(3).timeout
	go_to_choice_scene()

func _on_confirmation_no() -> void:
	"""User canceled, hide popup and re-enable input"""
	confirmation_popup.visible = false
	_reset_after_error()

func _on_pressed() -> void:
	if disabled:
		return
		
	# Only block input if not selecting a target (for Rat and similar abilities)
	if get_node_or_null("../BlockInput") and not UnitMover.is_selecting_target:
		$"../BlockInput".visible = true
	
	# Disable button immediately to prevent double-clicks
	disabled = true
	
	# Cancel all dragging before combining
	_cancel_all_dragging()
	
	# Disable all drag and drop
	_disable_all_drag_and_drop()

	# If both slots are empty, show confirmation popup and stop (avoid crash)
	var slot_one_unit_check = _get_unit_in_slot(slot_one_area)
	var slot_two_unit_check = _get_unit_in_slot(slot_two_area)
	if slot_one_unit_check == null and slot_two_unit_check == null:
		if confirmation_popup:
			confirmation_popup.visible = true
			return
		else:
			# Fallback safety: just re-enable inputs if popup missing
			_reset_after_error()
			return
	
	# Try to combine
	var valid = await combine_units()  # Now awaits the 1 second delay
	if valid:
		$"../Visuals/CombineAnimation".play("default")
		$Button.play()

		# Disable SlotOne and SlotTwo so combined unit can't be dropped there
		var unit_mover = get_node_or_null("../UnitMover")
		if unit_mover and unit_mover.has_method("disable_combine_slots"):
			unit_mover.disable_combine_slots()

		# Re-enable input so player can drag the combined unit
		if get_node_or_null("../BlockInput"):
			$"../BlockInput".visible = false

		# Re-enable the combine button
		disabled = false

		# Re-enable all drag and drop
		_enable_all_drag_and_drop()

		# Re-enable UnitMover
		if unit_mover:
			unit_mover.set_enabled(true)
	else:
		$Error.play()
		_reset_after_error()

func _reset_after_error() -> void:
	"""Re-enable all input after an error occurs"""
	# Hide block input
	if get_node_or_null("../BlockInput"):
		$"../BlockInput".visible = false
	
	# Re-enable the combine button
	disabled = false
	
	# Re-enable all drag and drop components
	_enable_all_drag_and_drop()
	
	# Re-enable UnitMover component
	if get_node_or_null("../UnitMover"):
		$"../UnitMover".set_enabled(true)
	
	# Re-enable UI menu buttons
	if get_node_or_null("../InGameUI/ButtonMenu"):
		get_node("../InGameUI/ButtonMenu").set_process_input(true)

func _enable_all_drag_and_drop():
	"""Re-enable all DragAndDrop components"""
	var all_units = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if is_instance_valid(unit) and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = true

func _disable_bag_button() -> void:
	"""Disable the bag button and make HandArea non-interactive after combining"""
	# Find the bag button in the UI
	var root = get_tree().get_current_scene()
	if root:
		var bag_button = root.find_child("bagButton", true, false)
		if bag_button and bag_button is BaseButton:
			bag_button.disabled = true
			# Dim the button to show it's disabled
			if bag_button is CanvasItem:
				bag_button.modulate = Color(0.5, 0.5, 0.5, 0.7)
		
		# Make HandArea non-interactive (disable dragging from it)
		var hand_area_node = root.find_child("HandArea", true, false)
		if hand_area_node:
			# Disable all units in the hand area from being dragged
			if hand_area_node.has_node("UnitGrid"):
				var unit_grid = hand_area_node.get_node("UnitGrid")
				for unit in unit_grid.units.values():
					if unit and unit.has_node("DragAndDrop"):
						unit.get_node("DragAndDrop").enabled = false
			
			# Also dim the hand area visually
			if hand_area_node is CanvasItem:
				hand_area_node.modulate = Color(0.7, 0.7, 0.7, 0.8)

func _move_unit_from_bag_to_board() -> bool:
	"""Move a unit from the bag (hand_area) to the board (PlayArea) to make space. Returns true if successful."""
	# Find the board PlayArea
	var board_area: PlayArea = null
	if get_node_or_null("../PlayArea"):
		board_area = get_node("../PlayArea") as PlayArea
	
	if not board_area:
		return false
	
	# Find an empty tile on the board
	var empty_tile: Vector2i = Vector2i(-1, -1)
	for tile in board_area.unit_grid.tiles:
		if not board_area.unit_grid.units.has(tile) or board_area.unit_grid.units[tile] == null:
			empty_tile = tile
			break
	
	if empty_tile == Vector2i(-1, -1):
		# Board is full, can't move
		return false
	
	# Find a unit in the bag to move
	var unit_to_move: Unit = null
	var unit_tile: Vector2i = Vector2i(-1, -1)
	for tile in hand_area.unit_grid.units.keys():
		var unit = hand_area.unit_grid.units[tile]
		if unit:
			unit_to_move = unit
			unit_tile = tile
			break
	
	if not unit_to_move:
		return false
	
	# Move the unit from bag to board
	hand_area.unit_grid.remove_unit(unit_tile)
	board_area.unit_grid.add_unit(empty_tile, unit_to_move)
	unit_to_move.global_position = board_area.get_global_from_tile(empty_tile)
	
	return true



func go_to_choice_scene():
	# Dragging already canceled in _on_pressed()
	var board_state = get_board_state()
	var hand_state = get_hand_state()
	GameState.save_state(board_state, hand_state)
	
	# Handle tutorial vs main game progression differently
	if GameState.game_mode == GameState.GameMode.TUTORIAL:
		GameState.update_step()  # Use tutorial-specific step advancement
	else:
		# Main game: advance from COMBINE back to CHOICE (with combine disabled)
		GameState.advance()
	
	# Use faster fade for combine (0.4 seconds instead of 0.8)
	GameState.change_scene_with_fade("res://scenes/game_flow_manager/GameFlowManager.tscn", 0.4)

func _cancel_all_dragging():
	# Cancel dragging for all units in all play areas
	var play_areas = [hand_area, slot_one_area, slot_two_area]
	if get_node_or_null("../PlayArea"):
		play_areas.append(get_node("../PlayArea"))
	
	for area in play_areas:
		if area and area.has_node("UnitGrid"):
			for unit in area.unit_grid.units.values():
				if unit and unit.has_node("DragAndDrop"):
					var drag_drop = unit.get_node("DragAndDrop")
					if drag_drop.dragging:
						drag_drop._cancel_dragging()
	
	# Cancel any active target selection
	if UnitMover.is_selecting_target:
		UnitMover.is_selecting_target = false
		UnitMover.selecting_unit = null
		
		var all_units = get_tree().get_nodes_in_group("units")
		for unit in all_units:
			if is_instance_valid(unit) and unit.has_method("set_selectable"):
				unit.set_selectable(false)

func _disable_all_drag_and_drop():
	# Disable all DragAndDrop components to prevent any new input
	var all_units = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if is_instance_valid(unit) and unit.has_node("DragAndDrop"):
			unit.get_node("DragAndDrop").enabled = false
	
	# Also disable UnitMover component
	if get_node_or_null("../UnitMover"):
		$"../UnitMover".set_enabled(false)


func _on_mouse_entered() -> void:
	$"../Visuals/CombineAnimation".play("default")

func _on_mouse_exited() -> void:
	$"../Visuals/CombineAnimation".stop()

var combination_db := {
	"Golem+Rat": preload("res://data/units/combined/rolet.tres"),
	"Flame Imp+Rat": preload("res://data/units/combined/ashfang_scoundrel.tres"),
	"Flame Imp+Golem": preload("res://data/units/combined/magma_sentinel.tres"),
	"Golem+Moss Troll": preload("res://data/units/combined/bogbound_colossus.tres"),
	"Golem+Spectre": preload("res://data/units/combined/gravestone_warden.tres"),
	"Flame Imp+Moss Troll": preload("res://data/units/combined/blightflame_shaman.tres"),
	"Flame Imp+Spectre": preload("res://data/units/combined/ashwraith.tres"),
	"Moss Troll+Spectre": preload("res://data/units/combined/rotshroud.tres"),
	"Rat+Spectre": preload("res://data/units/combined/shadeblade.tres"),
	"Moss Troll+Rat": preload("res://data/units/combined/rootsnare_bandit.tres"),
	"Moss Troll+Tide Serpent": preload("res://data/units/combined/bog_leviathan.tres"),
	"Golem+Tide Serpent": preload("res://data/units/combined/coral_colossus.tres"),
	"Spectre+Tide Serpent": preload("res://data/units/combined/drowned_shade.tres"),
	"Rat+Tide Serpent": preload("res://data/units/combined/drownfang_raider.tres"),
	"Flame Imp+Tide Serpent": preload("res://data/units/combined/steam_djinn.tres"),
	"Golem+Storm Harpy": preload("res://data/units/combined/thunder_colossus.tres"),
	"Flame Imp+Storm Harpy": preload("res://data/units/combined/ashen_harpy.tres"),
	"Spectre+Storm Harpy": preload("res://data/units/combined/thunder_wraith.tres"),
	"Storm Harpy+Tide Serpent": preload("res://data/units/combined/tempest_siren.tres"),
	"Moss Troll+Storm Harpy": preload("res://data/units/combined/stormwood_shaman.tres"),
	"Rat+Storm Harpy": preload("res://data/units/combined/stormclaw_stalker.tres")
}

@export var slot_one_area: PlayArea
@export var slot_two_area: PlayArea
@export var hand_area: PlayArea
@export var combined_slot_area: PlayArea
@export var unit_spawner: UnitSpawner

signal units_combined(combined_unit: Unit)

func combine_units() -> bool:
	var slot_one_unit = _get_unit_in_slot(slot_one_area)
	var slot_two_unit = _get_unit_in_slot(slot_two_area)
	
	var combined_stats = _get_combined_stats(slot_one_unit, slot_two_unit)
	if combined_stats == null:
		return false
	
	# Create a duplicate of the combined stats to modify (preserving any existing metadata)
	var buffed_combined_stats = combined_stats.duplicate_with_metadata() if combined_stats.has_method("duplicate_with_metadata") else combined_stats.duplicate()
	
	# Initialize base stats for the combined unit FIRST
	if buffed_combined_stats.has_method("initialize_base_stats"):
		buffed_combined_stats.initialize_base_stats()
	
	# Calculate total buffs from both units (current stats - base stats = buffs)
	var slot_one_attack_buff = slot_one_unit.stats.attack - slot_one_unit.base_attack
	var slot_one_health_buff = slot_one_unit.stats.health - slot_one_unit.base_health
	var slot_two_attack_buff = slot_two_unit.stats.attack - slot_two_unit.base_attack
	var slot_two_health_buff = slot_two_unit.stats.health - slot_two_unit.base_health
	
	# Apply the combined buffs to the new unit's stats (only current stats, NOT base stats)
	buffed_combined_stats.attack += slot_one_attack_buff + slot_two_attack_buff
	buffed_combined_stats.health += slot_one_health_buff + slot_two_health_buff

	# Store which base units were combined and in what order for icon display
	buffed_combined_stats.set_meta("slot1_base", slot_one_unit.stats.name)
	buffed_combined_stats.set_meta("slot2_base", slot_two_unit.stats.name)

	# Check if this combined unit is already in the pool
	var pool = GameState.get_unit_pool()
	if pool:
		var already_exists = false
		for existing_unit in pool.unit_pool:
			if existing_unit.name == combined_stats.name:
				already_exists = true
				break

		if not already_exists:
			pool.add_unit(combined_stats)

	# Validate combined slot exists
	if not combined_slot_area:
		push_error("Combine: CombinedSlot not set!")
		return false

	GameState.begin_animation_block()

	# Move CombinedSlot on-screen FIRST (before animation starts)
	combined_slot_area.position = COMBINED_SLOT_VISIBLE_POS

	# Brief pause to let the slot appear on screen
	await get_tree().create_timer(0.15).timeout

	# Start combining animation - show visual feedback on units
	_play_combining_animation(slot_one_unit, slot_two_unit)

	# Wait for combining animation to play (adjusted for new shorter animation ~1.1s)
	await get_tree().create_timer(1.2).timeout

	# Remove units from slots
	slot_one_area.unit_grid.remove_unit(_get_unit_tile(slot_one_area, slot_one_unit))
	slot_two_area.unit_grid.remove_unit(_get_unit_tile(slot_two_area, slot_two_unit))
	slot_one_unit.queue_free()
	slot_two_unit.queue_free()

	# Track combination stats
	if GameState.stats_tracker:
		GameState.stats_tracker.track_unit_combined()

	# Create the combined unit
	var unit_scene = buffed_combined_stats.unit_scene if buffed_combined_stats.unit_scene else preload("res://scenes/unit/unit.tscn")
	var combined_unit = unit_scene.instantiate()

	# Add to CombinedSlot grid at tile 0,0
	var tile = Vector2i(0, 0)
	combined_slot_area.unit_grid.add_child(combined_unit)
	combined_slot_area.unit_grid.add_unit(tile, combined_unit)
	combined_unit.global_position = combined_slot_area.get_global_from_tile(tile)
	combined_unit.set_stats(buffed_combined_stats)

	# Setup drag and drop for the unit
	var unit_mover = get_node_or_null("../UnitMover")
	if unit_mover and unit_mover.has_method("setup_unit"):
		unit_mover.setup_unit(combined_unit)

	# Play reveal animation for the combined unit
	_play_reveal_animation(combined_unit)

	$Combination.play()

	# Hide the combine button after successful combination
	visible = false

	emit_signal("units_combined", combined_unit)
	GameState.end_animation_block()
	return true

func _get_unit_in_slot(area: PlayArea) -> Unit:
	for unit in area.unit_grid.units.values():
		if unit:
			return unit
	return null

func _get_unit_tile(area: PlayArea, unit: Unit) -> Vector2i:
	for tile in area.unit_grid.units.keys():
		if area.unit_grid.units[tile] == unit:
			return tile
	return Vector2i(-1, -1)

func _get_combined_stats(slot_one_unit: Unit, slot_two_unit: Unit) -> UnitStats:
	# Guard against null units to avoid crashes when slots are empty
	if slot_one_unit == null or slot_two_unit == null:
		return null
	var names = [slot_one_unit.stats.name, slot_two_unit.stats.name]
	names.sort()
	var key = "%s+%s" % [names[0], names[1]]
	var result_stats = combination_db.get(key, null)
	if result_stats == null:
		push_error("No combination found for %s + %s" % [slot_one_unit.stats.name, slot_two_unit.stats.name])
		return null
	return result_stats


func get_hand_state() -> Array:
	var hand = []
	for tile in hand_area.unit_grid.units:
		var unit = hand_area.unit_grid.units[tile]
		if unit:
			# Safety check: don't save units that are currently being dragged
			var unit_mover = unit.get_node_or_null("UnitMover")
			if unit_mover and unit_mover.is_dragging:
				continue
			
			hand.append({
				"stats": unit.stats,
				"tile": tile
			})
	return hand

func get_board_state() -> Array:
	var board = []
	if has_node("../PlayArea"):
		var board_area = get_node("../PlayArea") as PlayArea
		for tile in board_area.unit_grid.units:
			var unit = board_area.unit_grid.units[tile]
			if unit:
				# Safety check: don't save units that are currently being dragged
				var unit_mover = unit.get_node_or_null("UnitMover")
				if unit_mover and unit_mover.is_dragging:
					continue
				
				board.append({
					"stats": unit.stats,
					"tile": tile
				})
	return board

func _on_reward_ui_closed():
	$OverlayLayer/Dimmer.visible = false
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		GameState.advance()
		if GameState.is_main_complete():
			call_deferred("change_scene", "res://scenes/main_menu/main_menu.tscn")
		else:
			call_deferred("change_scene", "res://scenes/game_flow_manager/GameFlowManager.tscn")

func _play_reveal_animation(unit: Unit) -> void:
	if not unit or not is_instance_valid(unit):
		return
	var reveal_tween := create_tween()
	reveal_tween.set_parallel(true)
	reveal_tween.set_trans(Tween.TRANS_BACK)
	reveal_tween.set_ease(Tween.EASE_OUT)
	reveal_tween.tween_property(unit, "scale", unit.scale, 0.25).from(unit.scale * 0.6)
	reveal_tween.tween_property(unit, "modulate:a", 1.0, 0.25).from(0.0)
	reveal_tween.finished.connect(func():
		unit.scale = unit.scale
	, Object.CONNECT_ONE_SHOT)

func _play_combine_animation(unit: Unit, stats: UnitStats) -> void:
	"""Animate a visual copy of the combined unit flying into the bag, matching shop animation exactly"""
	if unit == null or not is_instance_valid(unit):
		return
	
	# Create a visual copy (UnitCard) to animate instead of the actual unit
	const UNIT_CARD = preload("res://scenes/unit_card/unit_card.tscn")
	var anim_card: Control = UNIT_CARD.instantiate()
	anim_card.unit_stats = stats
	
	# Find the bag button target
	var target_global: Vector2 = get_viewport().get_visible_rect().size * 0.5
	
	var combine_board_scene := get_tree().get_current_scene()
	if combine_board_scene and combine_board_scene.has_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton"):
		var bag_button: Node = combine_board_scene.get_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
		if bag_button is Control:
			target_global = (bag_button as Control).get_global_rect().get_center()
	elif combine_board_scene and combine_board_scene.has_node("HandArea"):
		var hand_area_node: Node2D = combine_board_scene.get_node("HandArea")
		if hand_area_node:
			target_global = hand_area_node.global_position
	
	# Determine a reasonable starting position for the animation independent of hand spawn
	var start_pos: Vector2 = unit.global_position
	# Prefer the midpoint between SlotOne and SlotTwo if available
	if slot_one_area and slot_two_area:
		start_pos = (slot_one_area.global_position + slot_two_area.global_position) * 0.5
	elif slot_one_area:
		start_pos = slot_one_area.global_position
	elif slot_two_area:
		start_pos = slot_two_area.global_position
	# Fallback to a Gem marker if present
	var gem_node = get_node_or_null("../Visuals/Gem")
	if gem_node and gem_node is Node2D:
		start_pos = (gem_node as Node2D).global_position

	var original_global_rect := Rect2(start_pos, Vector2(100, 140))  # Approximate card size
	
	# Add the card copy to root canvas for animation
	var root_canvas := get_tree().root
	root_canvas.add_child(anim_card)
	anim_card.top_level = true
	if anim_card is CanvasItem:
		(anim_card as CanvasItem).z_index = 1000
	
	# Make sure the card is colorful (not dimmed) during animation
	anim_card.modulate = Color(1, 1, 1, 1)
	
	# Wait one frame for the card to be ready
	await get_tree().process_frame
	
	# Set starting position
	anim_card.position = original_global_rect.position
	var start_scale := anim_card.scale
	var end_scale := start_scale * 0.2
	
	# Create tween for animation
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD)
	tween.set_ease(Tween.EASE_IN)
	
	# Animate position and scale (matching shop exactly)
	tween.tween_property(anim_card, "position", target_global - original_global_rect.size * 0.1, 0.6)
	tween.parallel().tween_property(anim_card, "scale", end_scale, 0.6)
	
	# Wait for animation to finish
	await tween.finished
	
	# Clean up animated card copy
	if is_instance_valid(anim_card):
		anim_card.queue_free()
	
	# Make the bag button pop
	if combine_board_scene and combine_board_scene.has_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton"):
		var bag_button2: Node = combine_board_scene.get_node("inGameUI/buttonMenu/VBoxContainer/baseMenu/NinePatchRect/MarginContainer/buttonContainer/bagButton")
		if bag_button2 is CanvasItem:
			var pop := create_tween()
			pop.set_trans(Tween.TRANS_BACK)
			pop.set_ease(Tween.EASE_OUT)
			var original_scale: Vector2 = (bag_button2 as CanvasItem).scale
			pop.tween_property(bag_button2, "scale", original_scale * 1.1, 0.12)
			pop.tween_property(bag_button2, "scale", original_scale, 0.12)

func _show_bag_full_popup() -> void:
	"""Show a popup warning the user that their bag is full"""
	# Create a canvas layer for the popup
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "BagFullPopupLayer"
	canvas_layer.layer = 100
	get_tree().root.add_child(canvas_layer)
	
	# Create the popup panel
	var popup = Panel.new()
	popup.name = "BagFullPopup"
	popup.custom_minimum_size = Vector2(400, 200)
	popup.position = get_viewport().get_visible_rect().size / 2 - popup.custom_minimum_size / 2
	
	# Style the panel
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.15, 0.15, 0.2, 0.95)
	style_box.border_color = Color(0.8, 0.3, 0.3, 1.0)
	style_box.border_width_left = 3
	style_box.border_width_right = 3
	style_box.border_width_top = 3
	style_box.border_width_bottom = 3
	style_box.corner_radius_top_left = 10
	style_box.corner_radius_top_right = 10
	style_box.corner_radius_bottom_left = 10
	style_box.corner_radius_bottom_right = 10
	popup.add_theme_stylebox_override("panel", style_box)
	
	# Create vertical box for layout
	var vbox = VBoxContainer.new()
	vbox.position = Vector2(20, 20)
	vbox.size = Vector2(360, 160)
	vbox.add_theme_constant_override("separation", 20)
	
	# Create warning label
	var label = Label.new()
	label.text = "BAG IS FULL!"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3, 1.0))

	# Create description label
	var desc_label = Label.new()
	desc_label.text = "You cannot combine units when your bag is full.\nSell or place units on the board first."
	desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameState.apply_font_to_label(desc_label)
	desc_label.add_theme_font_size_override("font_size", 18)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	
	# Create OK button
	var ok_button = Button.new()
	ok_button.text = "OK"
	ok_button.custom_minimum_size = Vector2(100, 40)
	var button_container = HBoxContainer.new()
	button_container.alignment = BoxContainer.ALIGNMENT_CENTER
	button_container.add_child(ok_button)
	
	# Add all elements to vbox
	vbox.add_child(label)
	vbox.add_child(desc_label)
	vbox.add_child(button_container)
	
	popup.add_child(vbox)
	canvas_layer.add_child(popup)
	
	# Connect OK button to close popup
	ok_button.pressed.connect(func():
		canvas_layer.queue_free()
	)
	
	# Auto-close after 3 seconds
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(canvas_layer):
		canvas_layer.queue_free()

func _play_combining_animation(unit1: Unit, unit2: Unit) -> void:
	"""Play a subtle, elegant combining animation while the units merge"""
	if not unit1 or not unit2:
		return

	# Store original positions and scales
	var original_pos1 = unit1.global_position
	var original_pos2 = unit2.global_position
	var original_scale1 = unit1.scale
	var original_scale2 = unit2.scale
	var original_z_index1 = unit1.z_index
	var original_z_index2 = unit2.z_index

	# Raise z_index so animation plays on top of combination slot
	unit1.z_index = 100
	unit2.z_index = 100

	# Calculate the target position
	var combined_slot_global_pos = combined_slot_area.get_global_from_tile(Vector2i(0, 0))

	# Phase 1: Gentle glow and lift (0.25s)
	var glow_tween = create_tween()
	glow_tween.set_parallel(true)
	glow_tween.set_trans(Tween.TRANS_QUAD)
	glow_tween.set_ease(Tween.EASE_OUT)

	glow_tween.tween_property(unit1, "modulate", Color(1.8, 1.5, 0.5, 1.0), 0.25)
	glow_tween.tween_property(unit2, "modulate", Color(1.8, 1.5, 0.5, 1.0), 0.25)
	glow_tween.tween_property(unit1, "global_position", original_pos1 + Vector2(0, -20), 0.25)
	glow_tween.tween_property(unit2, "global_position", original_pos2 + Vector2(0, -20), 0.25)
	glow_tween.tween_property(unit1, "scale", original_scale1 * 1.05, 0.25)
	glow_tween.tween_property(unit2, "scale", original_scale2 * 1.05, 0.25)

	await glow_tween.finished

	# Phase 2: Smooth slide toward each other to combined slot (0.5s)
	var slide_tween = create_tween()
	slide_tween.set_parallel(true)
	slide_tween.set_trans(Tween.TRANS_CUBIC)
	slide_tween.set_ease(Tween.EASE_IN_OUT)

	# Smooth movement to center with gentle rotation
	slide_tween.tween_property(unit1, "global_position", combined_slot_global_pos, 0.5)
	slide_tween.tween_property(unit2, "global_position", combined_slot_global_pos, 0.5)
	slide_tween.tween_property(unit1, "rotation", deg_to_rad(15), 0.5)
	slide_tween.tween_property(unit2, "rotation", deg_to_rad(-15), 0.5)
	slide_tween.tween_property(unit1, "scale", original_scale1 * 0.9, 0.5)
	slide_tween.tween_property(unit2, "scale", original_scale2 * 0.9, 0.5)

	await slide_tween.finished

	# Phase 3: Overlap and dissolve merge (0.35s)
	var merge_tween = create_tween()
	merge_tween.set_parallel(true)
	merge_tween.set_trans(Tween.TRANS_QUAD)
	merge_tween.set_ease(Tween.EASE_IN)

	# Both units brighten then fade out
	merge_tween.tween_property(unit1, "modulate", Color(2.5, 2.0, 0.8, 0.0), 0.35)
	merge_tween.tween_property(unit2, "modulate", Color(2.5, 2.0, 0.8, 0.0), 0.35)
	# Slight scale pulse during merge
	merge_tween.tween_property(unit1, "scale", original_scale1 * 1.1, 0.35)
	merge_tween.tween_property(unit2, "scale", original_scale2 * 1.1, 0.35)
	# Counter-rotate back to center
	merge_tween.tween_property(unit1, "rotation", deg_to_rad(0), 0.35)
	merge_tween.tween_property(unit2, "rotation", deg_to_rad(0), 0.35)

	await merge_tween.finished

	# Brief pause before reveal
	await get_tree().create_timer(0.1).timeout

	# Restore original z_index
	if is_instance_valid(unit1):
		unit1.z_index = original_z_index1
	if is_instance_valid(unit2):
		unit2.z_index = original_z_index2
