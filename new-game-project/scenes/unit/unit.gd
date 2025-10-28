@tool
class_name Unit
extends Area2D

@export var stats: Resource : set = set_stats


@onready var skin: Sprite2D = $Skin
@onready var drag_and_drop: DragAndDrop = $DragAndDrop
@onready var unit_atk: Label = $Stats/StatsBar/AttackContainer/AttackStat
@onready var unit_hp: Label = $Stats/StatsBar/HealthContainer/HealthStat
@onready var unit_name: Label = $Stats/TextContent/VBoxContainer/Name
@onready var unit_description: Label = $Stats/TextContent/VBoxContainer/Description
@onready var shop_coin: MarginContainer = get_node_or_null("ShopCoin")

# Global flag to prevent multiple animations from interfering with each other
static var animation_in_progress: bool = false
static var disabled_drag_states: Array = []

signal hovered(stats)
signal selected(unit)

var selectable: bool = false
var enabled: bool = true

# Add these properties to store original stats and max health
var original_stats: Resource
var base_attack: int
var base_health: int
var max_health_reached: int = 0  # Track the highest health this unit has ever had

# Card zoom variables
var zoom_layer: CanvasLayer = null
var is_zoomed: bool = false
var is_zooming: bool = false  # Track if currently animating
var original_parent: Node = null
var original_position: Vector2
var original_z_index: int

func set_selectable(value: bool) -> void:
	selectable = value
	# Modulate is now handled by the individual unit's pulsing effect
	# No need to set purple color here anymore

func set_enabled(value: bool) -> void:
	enabled = value
	# Also disable Area2D input when unit is disabled
	input_pickable = value
	monitorable = value
	monitoring = value

func _ready() -> void:
	# Connect mouse entered/exited signals if not already connected
	if not mouse_entered.is_connected(_on_mouse_entered):
		mouse_entered.connect(_on_mouse_entered)
	if not mouse_exited.is_connected(_on_mouse_exited):
		mouse_exited.connect(_on_mouse_exited)
	
	# Don't create ShopCoin here - it will be created by shop_container.gd only for shop units

	if stats:
		call_deferred("refresh_stats_display")
		call_deferred("_scale_stats_bar_to_fit")

func _input_event(_viewport, event, _shape_idx):
	if not enabled:
		return
	
	if selectable and event is InputEventMouseButton and event.pressed:
		emit_signal("selected", self)
	
	# Handle right-click to toggle zoom (Slay the Spire style)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if is_zoomed:
			_unzoom_card()
		else:
			_zoom_card()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	"""Handle clicks outside the zoomed card to unzoom"""
	if not enabled or Engine.is_editor_hint():
		return
	
	# Only right-click when zoomed to unzoom
	if is_zoomed and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_unzoom_card()
		get_viewport().set_input_as_handled()

func set_stats(value: Resource) -> void:
	stats = value
	
	if value == null:
		return
	
	# Initialize base stats in the UnitStats if not already set
	if value.has_method("initialize_base_stats"):
		value.initialize_base_stats()
	
	# Use base stats from the UnitStats resource
	if value.has_method("get") and "base_attack" in value:
		base_attack = value.base_attack
		base_health = value.base_health
	else:
		# Fallback if UnitStats doesn't have base stats yet
		base_attack = value.attack
		base_health = value.health
	
	# Track the maximum health this unit has reached
	if stats.health > max_health_reached:
		max_health_reached = stats.health
	
	
	if not is_node_ready():
		await ready
	
	# Check if nodes exist before using them
	if skin:
		skin.texture = stats.skin
	if unit_name:
		unit_name.text = stats.name
	
	# Always update visual formatting - use effective stats with family bonuses
	if unit_atk and base_attack > 0:
		var effective_attack = _get_effective_attack_with_family_bonuses()
		update_stat_display_attack(unit_atk, effective_attack, base_attack)
	if unit_hp and base_health > 0:
		var effective_health = _get_effective_health_with_family_bonuses()
		update_stat_display_health(unit_hp, effective_health, base_health, max_health_reached)
	
	if unit_description:
		unit_description.text = stats.description

	# Show combination icon if this is a combined unit
	_update_combination_icon()

func update_stat_display_attack(label: Label, current_value: int, base_value: int) -> void:
	if not label:
		return
	
	# Simple display without BBCode formatting - just show the number
	label.text = str(current_value)

func update_stat_display_health(label: Label, current_value: int, base_value: int, max_value: int) -> void:
	if not label:
		return
	
	# Simple display without BBCode formatting - just show the number
	label.text = str(current_value)


func _on_mouse_entered() -> void:
	if not enabled:
		return
	if drag_and_drop.dragging:
		return
	if is_zoomed:
		return

	z_index = 1
	emit_signal("hovered", stats)
	
	# Remove new unit highlight on first hover
	if has_meta("new_unit_highlight"):
		var highlight = get_meta("new_unit_highlight")
		if is_instance_valid(highlight):
			# Fade out the highlight
			var fade_tween = create_tween()
			fade_tween.tween_property(highlight, "modulate:a", 0.0, 0.3)
			await fade_tween.finished
			# Check again after await - node might have been freed
			if is_instance_valid(highlight):
				highlight.queue_free()
		remove_meta("new_unit_highlight")


func _on_mouse_exited() -> void:
	if drag_and_drop.dragging:
		return
	if is_zoomed:
		return
	
	z_index = 0


func reset_after_dragging(starting_position: Vector2) -> void:
	# Immediately snap back to starting position (no flying animation)
	global_position = starting_position


func on_played(_play_area: PlayArea) -> void:
	pass

# Called when this unit kills another unit in combat
func on_kill(_killed_unit: Unit) -> void:
	pass

# Slot Multiplier System - Gets the multiplier for this unit's current slot
func get_slot_multiplier() -> int:
	"""Returns the multiplier for the slot this unit is in (1 if no multiplier or not on board)"""
	# Find the play area this unit is in
	var play_area = _get_parent_play_area()
	if not play_area:
		return 1

	# IMPORTANT: Slot multipliers only apply to player units in the PlayArea
	# Enemy units and hand units do NOT get multiplier bonuses
	if play_area.name != "PlayArea":
		return 1

	# Find this unit's tile position
	var my_tile = _find_my_tile(play_area)
	if my_tile == Vector2i(-1, -1):
		return 1

	# Return the multiplier for this slot
	return GameState.get_slot_multiplier(my_tile)

func _get_parent_play_area() -> PlayArea:
	"""Walk up the parent tree to find the PlayArea this unit is in"""
	var current_parent = get_parent()
	while current_parent != null:
		if current_parent is PlayArea:
			return current_parent
		current_parent = current_parent.get_parent()
	return null

func _find_my_tile(play_area: PlayArea) -> Vector2i:
	"""Find this unit's tile position in the given PlayArea"""
	if not play_area or not play_area.unit_grid:
		return Vector2i(-1, -1)

	for tile in play_area.unit_grid.units.keys():
		if play_area.unit_grid.units[tile] == self:
			return tile

	return Vector2i(-1, -1)

func _begin_stat_animation_block() -> bool:
	if GameState and GameState.has_method("begin_animation_block"):
		GameState.begin_animation_block()
		return true
	return false

func _end_stat_animation_block(blocked: bool) -> void:
	if blocked and GameState and GameState.has_method("end_animation_block"):
		GameState.end_animation_block()

# Called when unit is moved to a new slot to update its description
func update_description_for_slot() -> void:
	"""Updates the unit description based on current slot multiplier.
	Called automatically when a unit is moved between slots."""
	if has_method("_update_description"):
		call("_update_description")
		
func refresh_stats_display() -> void:

	if stats and unit_atk and unit_hp and base_attack > 0:
		var effective_attack = _get_effective_attack_with_family_bonuses()
		var effective_health = _get_effective_health_with_family_bonuses()
		update_stat_display_attack(unit_atk, effective_attack, base_attack)
		update_stat_display_health(unit_hp, effective_health, base_health, max_health_reached)

	# Update combination icon when family bonuses change
	_update_combination_icon()

	# Apply family visual effects to match family display
	_apply_family_visual_effects()

	# Re-scale stats bar after stats update
	call_deferred("_scale_stats_bar_to_fit")

# Get effective attack including family bonuses
func _get_effective_attack_with_family_bonuses() -> int:
	if not Engine.is_editor_hint() and GameState and "family_system" in GameState and GameState.family_system and stats:
		return GameState.family_system.get_effective_attack(self)
	return stats.attack if stats else 0

# Get effective health including family bonuses
func _get_effective_health_with_family_bonuses() -> int:
	if not Engine.is_editor_hint() and GameState and "family_system" in GameState and GameState.family_system and stats:
		return GameState.family_system.get_effective_health(self)
	return stats.health if stats else 0

# Universal buff effect - handles attack only, health only, or both
func show_buff_effect(attack_amount: int = 0, health_amount: int = 0) -> void:
	"""Display sword and/or heart icons with +numbers based on what stats were buffed"""
	if attack_amount <= 0 and health_amount <= 0:
		return

	var animation_blocked = _begin_stat_animation_block()

	# Temporarily set unit to always process to prevent freezing during drag
	var original_process_mode = process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Only disable dragging if not already disabled by another animation
	var should_manage_dragging = false
	if not animation_in_progress:
		animation_in_progress = true
		should_manage_dragging = true
		_disable_all_unit_dragging(disabled_drag_states)

	# Create a container for the effect
	var effect_container = Node2D.new()
	effect_container.position = Vector2(100, 152)  # Center of the portrait
	effect_container.z_index = 100
	effect_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process, even when dragging cards
	add_child(effect_container)

	var label_size = Vector2(150, 100)
	var icons_to_animate = []
	var labels_to_animate = []
	var attack_items = []  # Track attack-related items for downward movement
	var health_items = []  # Track health-related items for upward movement

	# Attack only - show sword centered
	if attack_amount > 0 and health_amount <= 0:
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate.a = 0.0
		effect_container.add_child(sword_icon)
		icons_to_animate.append(sword_icon)
		attack_items.append(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "+" + str(attack_amount)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = -label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))  # Green for buff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		effect_container.add_child(attack_label)
		labels_to_animate.append(attack_label)
		attack_items.append(attack_label)

	# Health only - show heart centered
	elif health_amount > 0 and attack_amount <= 0:
		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate.a = 0.0
		effect_container.add_child(heart_icon)
		icons_to_animate.append(heart_icon)
		health_items.append(heart_icon)

		var health_label = Label.new()
		health_label.text = "+" + str(health_amount)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = -label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		effect_container.add_child(health_label)
		labels_to_animate.append(health_label)
		health_items.append(health_label)

	# Both - show sword and heart side by side
	else:
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.position = Vector2(-30, 0)
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate.a = 0.0
		effect_container.add_child(sword_icon)
		icons_to_animate.append(sword_icon)
		attack_items.append(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "+" + str(attack_amount)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = Vector2(-30, 0) - label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))  # Green for buff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		effect_container.add_child(attack_label)
		labels_to_animate.append(attack_label)
		attack_items.append(attack_label)

		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.position = Vector2(30, 0)
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate.a = 0.0
		effect_container.add_child(heart_icon)
		icons_to_animate.append(heart_icon)
		health_items.append(heart_icon)

		var health_label = Label.new()
		health_label.text = "+" + str(health_amount)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = Vector2(30, 0) - label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		effect_container.add_child(health_label)
		labels_to_animate.append(health_label)
		health_items.append(health_label)

	# Animate all icons and labels
	var tween = create_tween()
	tween.set_parallel(true)

	for icon in icons_to_animate:
		tween.tween_property(icon, "modulate:a", 1.0, 0.2)
		# Scale the icons up slightly during animation - sword is 2.5, heart is 0.6
		var target_scale = icon.scale * 1.2  # 20% larger during animation
		tween.tween_property(icon, "scale", target_scale, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	for label in labels_to_animate:
		tween.tween_property(label, "modulate:a", 1.0, 0.2)

	# Hold for a moment (longer so player can see the effect)
	await get_tree().create_timer(1.2).timeout

	# Fade out with directional movement - attack items move DOWN, health items move UP
	var tween_out = create_tween()
	tween_out.set_parallel(true)
	tween_out.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process to avoid freezing

	# Move attack items DOWN
	for item in attack_items:
		tween_out.tween_property(item, "position:y", item.position.y + 30, 0.8)
		tween_out.tween_property(item, "modulate:a", 0.0, 0.8)

	# Move health items UP
	for item in health_items:
		tween_out.tween_property(item, "position:y", item.position.y - 30, 0.8)
		tween_out.tween_property(item, "modulate:a", 0.0, 0.8)

	await tween_out.finished

	# Clean up
	effect_container.queue_free()

	# Restore original process mode
	process_mode = original_process_mode
	
	# Re-enable dragging only if we were the one who disabled it
	if should_manage_dragging:
		_restore_all_unit_dragging(disabled_drag_states)
		animation_in_progress = false

	_end_stat_animation_block(animation_blocked)

# Universal debuff effect - handles attack reduction, health reduction, or both
func show_debuff_effect(attack_amount: int = 0, health_amount: int = 0) -> void:
	"""Display sword and/or heart icons with -numbers based on what stats were debuffed"""
	if attack_amount <= 0 and health_amount <= 0:
		return

	var animation_blocked = _begin_stat_animation_block()

	# Temporarily set unit to always process to prevent freezing during drag
	var original_process_mode = process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Only disable dragging if not already disabled by another animation
	var should_manage_dragging = false
	if not animation_in_progress:
		animation_in_progress = true
		should_manage_dragging = true
		_disable_all_unit_dragging(disabled_drag_states)

	# Create a container for the effect
	var effect_container = Node2D.new()
	effect_container.position = Vector2(100, 152)  # Center of the portrait
	effect_container.z_index = 100
	effect_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process, even when dragging cards
	add_child(effect_container)

	var label_size = Vector2(150, 100)
	var icons_to_animate = []
	var labels_to_animate = []

	# Attack only - show sword centered
	if attack_amount > 0 and health_amount <= 0:
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		effect_container.add_child(sword_icon)
		icons_to_animate.append(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "-" + str(attack_amount)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = -label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		effect_container.add_child(attack_label)
		labels_to_animate.append(attack_label)

	# Health only - show heart centered
	elif health_amount > 0 and attack_amount <= 0:
		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		effect_container.add_child(heart_icon)
		icons_to_animate.append(heart_icon)

		var health_label = Label.new()
		health_label.text = "-" + str(health_amount)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = -label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		effect_container.add_child(health_label)
		labels_to_animate.append(health_label)

	# Both - show sword and heart side by side
	else:
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.position = Vector2(-30, 0)
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		effect_container.add_child(sword_icon)
		icons_to_animate.append(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "-" + str(attack_amount)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = Vector2(-30, 0) - label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		effect_container.add_child(attack_label)
		labels_to_animate.append(attack_label)

		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.position = Vector2(30, 0)
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		effect_container.add_child(heart_icon)
		icons_to_animate.append(heart_icon)

		var health_label = Label.new()
		health_label.text = "-" + str(health_amount)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = Vector2(30, 0) - label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		effect_container.add_child(health_label)
		labels_to_animate.append(health_label)

	# Animate all icons and labels
	var tween = create_tween()
	tween.set_parallel(true)
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process to avoid freezing

	for icon in icons_to_animate:
		tween.tween_property(icon, "modulate:a", 1.0, 0.2)
		# Scale the icons up slightly during animation - sword is 2.5, heart is 0.6
		var target_scale = icon.scale * 1.2  # 20% larger during animation
		tween.tween_property(icon, "scale", target_scale, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	for label in labels_to_animate:
		tween.tween_property(label, "modulate:a", 1.0, 0.2)

	# Hold for a moment (longer so player can see the effect)
	await get_tree().create_timer(1.2, true, false, true).timeout  # Use physics timer

	# Fade out and move DOWN (opposite of buff, slower fade for better visibility)
	var tween_out = create_tween()
	tween_out.set_parallel(true)
	tween_out.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process to avoid freezing
	tween_out.tween_property(effect_container, "position:y", effect_container.position.y + 30, 0.8)  # Move down for debuff
	for icon in icons_to_animate:
		tween_out.tween_property(icon, "modulate:a", 0.0, 0.8)
	for label in labels_to_animate:
		tween_out.tween_property(label, "modulate:a", 0.0, 0.8)

	await tween_out.finished

	# Clean up
	effect_container.queue_free()

	# Restore original process mode
	process_mode = original_process_mode
	
	# Re-enable dragging only if we were the one who disabled it
	if should_manage_dragging:
		_restore_all_unit_dragging(disabled_drag_states)
		animation_in_progress = false

	_end_stat_animation_block(animation_blocked)

# Mixed buff/debuff effect - shows buffs and debuffs side by side
func show_mixed_effect(attack_buff: int = 0, health_buff: int = 0, attack_debuff: int = 0, health_debuff: int = 0) -> void:
	"""Display buff and debuff icons - buffs move up in green, debuffs move down in red"""
	if attack_buff <= 0 and health_buff <= 0 and attack_debuff <= 0 and health_debuff <= 0:
		return

	var animation_blocked = _begin_stat_animation_block()

	# Temporarily set unit to always process to prevent freezing during drag
	var original_process_mode = process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Only disable dragging if not already disabled by another animation
	var should_manage_dragging = false
	if not animation_in_progress:
		animation_in_progress = true
		should_manage_dragging = true
		_disable_all_unit_dragging(disabled_drag_states)

	var label_size = Vector2(150, 100)
	var buff_containers = []  # Track containers that move up
	var debuff_containers = []  # Track containers that move down

	# === BUFFS (Green, move UP) ===
	
	# Attack buff (sword on left)
	if attack_buff > 0:
		var buff_container = Node2D.new()
		buff_container.position = Vector2(60, 152)  # Left side, center
		buff_container.z_index = 100
		buff_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process
		add_child(buff_container)
		buff_containers.append(buff_container)
		
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.position = Vector2(0, 0)
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate.a = 0.0
		buff_container.add_child(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "+" + str(attack_buff)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = Vector2(0, 0) - label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))  # Green for buff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		buff_container.add_child(attack_label)
		
		# Animate fade in
		var tween = create_tween()
		tween.set_parallel(true)
		tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process
		tween.tween_property(sword_icon, "modulate:a", 1.0, 0.2)
		tween.tween_property(sword_icon, "scale", sword_icon.scale * 1.2, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(attack_label, "modulate:a", 1.0, 0.2)

	# Health buff (heart on right)
	if health_buff > 0:
		var buff_container = Node2D.new()
		buff_container.position = Vector2(140, 152)  # Right side, center
		buff_container.z_index = 100
		buff_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process
		add_child(buff_container)
		buff_containers.append(buff_container)
		
		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.position = Vector2(0, 0)
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate.a = 0.0
		buff_container.add_child(heart_icon)

		var health_label = Label.new()
		health_label.text = "+" + str(health_buff)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = Vector2(0, 0) - label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(0.2, 1.0, 0.2))  # Green for buff
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		buff_container.add_child(health_label)
		
		# Animate fade in
		var tween = create_tween()
		tween.set_parallel(true)
		tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process
		tween.tween_property(heart_icon, "modulate:a", 1.0, 0.2)
		tween.tween_property(heart_icon, "scale", heart_icon.scale * 1.2, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(health_label, "modulate:a", 1.0, 0.2)

	# === DEBUFFS (Red, move DOWN) ===
	
	# Attack debuff (sword on left)
	if attack_debuff > 0:
		var debuff_container = Node2D.new()
		debuff_container.position = Vector2(60, 152)  # Left side, center
		debuff_container.z_index = 100
		debuff_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process
		add_child(debuff_container)
		debuff_containers.append(debuff_container)
		
		var sword_icon = Sprite2D.new()
		sword_icon.texture = load("res://assets/units/frame_sword.png")
		sword_icon.centered = true
		sword_icon.position = Vector2(0, 0)
		sword_icon.scale = Vector2(2.5, 2.5)
		sword_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		debuff_container.add_child(sword_icon)

		var attack_label = Label.new()
		attack_label.text = "-" + str(attack_debuff)
		attack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		attack_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		attack_label.size = label_size
		attack_label.position = Vector2(0, 0) - label_size / 2
		attack_label.add_theme_font_size_override("font_size", 38)
		attack_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		attack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		attack_label.add_theme_constant_override("outline_size", 8)
		attack_label.z_index = 1
		attack_label.modulate.a = 0.0
		debuff_container.add_child(attack_label)
		
		# Animate fade in
		var tween = create_tween()
		tween.set_parallel(true)
		tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process
		tween.tween_property(sword_icon, "modulate:a", 1.0, 0.2)
		tween.tween_property(sword_icon, "scale", sword_icon.scale * 1.2, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(attack_label, "modulate:a", 1.0, 0.2)

	# Health debuff (heart on right)
	if health_debuff > 0:
		var debuff_container = Node2D.new()
		debuff_container.position = Vector2(140, 152)  # Right side, center
		debuff_container.z_index = 100
		debuff_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process
		add_child(debuff_container)
		debuff_containers.append(debuff_container)
		
		var heart_icon = Sprite2D.new()
		heart_icon.texture = load("res://assets/miscellaneous/Health.png")
		heart_icon.centered = true
		heart_icon.position = Vector2(0, 0)
		heart_icon.scale = Vector2(0.6, 0.6)
		heart_icon.modulate = Color(1.0, 0.3, 0.3, 0.0)  # Red tint for debuff
		debuff_container.add_child(heart_icon)

		var health_label = Label.new()
		health_label.text = "-" + str(health_debuff)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		health_label.size = label_size
		health_label.position = Vector2(0, 0) - label_size / 2
		health_label.add_theme_font_size_override("font_size", 38)
		health_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))  # Red for debuff
		health_label.add_theme_color_override("font_outline_color", Color.BLACK)
		health_label.add_theme_constant_override("outline_size", 8)
		health_label.z_index = 1
		health_label.modulate.a = 0.0
		debuff_container.add_child(health_label)
		
		# Animate fade in
		var tween = create_tween()
		tween.set_parallel(true)
		tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process
		tween.tween_property(heart_icon, "modulate:a", 1.0, 0.2)
		tween.tween_property(heart_icon, "scale", heart_icon.scale * 1.2, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(health_label, "modulate:a", 1.0, 0.2)

	# Hold for a moment
	await get_tree().create_timer(1.2, true, false, true).timeout  # Use physics timer

	# Fade out - buffs move UP, debuffs move DOWN
	var tween_out = create_tween()
	tween_out.set_parallel(true)
	tween_out.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process
	
	for container in buff_containers:
		tween_out.tween_property(container, "position:y", container.position.y - 40, 0.8)  # Move UP
		tween_out.tween_property(container, "modulate:a", 0.0, 0.8)
	
	for container in debuff_containers:
		tween_out.tween_property(container, "position:y", container.position.y + 40, 0.8)  # Move DOWN
		tween_out.tween_property(container, "modulate:a", 0.0, 0.8)

	await tween_out.finished

	# Clean up all containers
	for container in buff_containers:
		if is_instance_valid(container):
			container.queue_free()
	for container in debuff_containers:
		if is_instance_valid(container):
			container.queue_free()

	# Restore original process mode
	process_mode = original_process_mode
	
	# Re-enable dragging only if we were the one who disabled it
	if should_manage_dragging:
		_restore_all_unit_dragging(disabled_drag_states)
		animation_in_progress = false

	_end_stat_animation_block(animation_blocked)


# Convenience wrappers for backwards compatibility
func show_heal_effect(amount: int) -> void:
	show_buff_effect(0, amount)

func show_attack_effect(amount: int) -> void:
	show_buff_effect(amount, 0)

func show_submerge_effect() -> void:
	"""Display Drownfang icon when Submerge ability saves a unit"""

	# Temporarily set unit to always process to prevent freezing during drag
	var original_process_mode = process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	# Only disable dragging if not already disabled by another animation
	var should_manage_dragging = false
	if not animation_in_progress:
		animation_in_progress = true
		should_manage_dragging = true
		_disable_all_unit_dragging(disabled_drag_states)

	var animation_blocked = _begin_stat_animation_block()
	
	# Create a container for the effect
	var effect_container = Node2D.new()
	effect_container.position = Vector2(100, 152)  # Center of the portrait
	effect_container.z_index = 100
	effect_container.process_mode = Node.PROCESS_MODE_ALWAYS  # Always process, even when dragging cards
	add_child(effect_container)

	# Create the Drownfang icon
	var drownfang_icon = Sprite2D.new()
	drownfang_icon.texture = load("res://assets/icons/icon_drownedfang.png")
	drownfang_icon.centered = true
	drownfang_icon.scale = Vector2(3.0, 3.0)
	drownfang_icon.modulate.a = 0.0
	effect_container.add_child(drownfang_icon)

	# Animate the icon
	var tween = create_tween()
	tween.set_parallel(true)
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process to avoid freezing
	tween.tween_property(drownfang_icon, "modulate:a", 1.0, 0.2)
	# Scale the icon up slightly during animation
	var target_scale = drownfang_icon.scale * 1.2  # 20% larger during animation
	tween.tween_property(drownfang_icon, "scale", target_scale, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# Hold for a moment so player can see the effect
	await get_tree().create_timer(1.2, true, false, true).timeout  # Use physics timer

	# Fade out with upward movement (like health items)
	var tween_out = create_tween()
	tween_out.set_parallel(true)
	tween_out.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)  # Use physics process to avoid freezing
	tween_out.tween_property(drownfang_icon, "position:y", drownfang_icon.position.y - 30, 0.8)
	tween_out.tween_property(drownfang_icon, "modulate:a", 0.0, 0.8)

	await tween_out.finished

	# Clean up
	effect_container.queue_free()

	# Restore original process mode
	process_mode = original_process_mode
	
	# Re-enable dragging only if we were the one who disabled it
	if should_manage_dragging:
		_restore_all_unit_dragging(disabled_drag_states)
		animation_in_progress = false

	_end_stat_animation_block(animation_blocked)

func show_shield_effect() -> void:
	"""Display a shield icon to indicate damage was absorbed"""
	var animation_blocked = _begin_stat_animation_block()

	var original_process_mode = process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS

	var should_manage_dragging = false
	if not animation_in_progress:
		animation_in_progress = true
		should_manage_dragging = true
		_disable_all_unit_dragging(disabled_drag_states)

	# Play golem_armour sound
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/golem_armour.mp3")
	add_child(sound)
	sound.volume_db = -10
	sound.play()

	var effect_container = Node2D.new()
	effect_container.position = Vector2(100, 152)
	effect_container.z_index = 100
	effect_container.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(effect_container)

	var shield_icon = Sprite2D.new()
	shield_icon.texture = load("res://assets/icons/icon_shield.png")
	shield_icon.centered = true
	shield_icon.scale = Vector2(6.0, 6.0)
	shield_icon.modulate.a = 0.0
	effect_container.add_child(shield_icon)

	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(shield_icon, "modulate:a", 1.0, 0.15)
	tween.tween_property(shield_icon, "scale", shield_icon.scale * 1.1, 0.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	await get_tree().create_timer(0.9).timeout

	var tween_out = create_tween()
	tween_out.set_parallel(true)
	tween_out.tween_property(shield_icon, "modulate:a", 0.0, 0.6)
	tween_out.tween_property(shield_icon, "position:y", shield_icon.position.y - 25, 0.6)

	await tween_out.finished

	if is_instance_valid(shield_icon):
		shield_icon.queue_free()
	if is_instance_valid(effect_container):
		effect_container.queue_free()
	
	# Clean up sound
	if is_instance_valid(sound):
		sound.queue_free()

	process_mode = original_process_mode

	if should_manage_dragging:
		_restore_all_unit_dragging(disabled_drag_states)
		animation_in_progress = false

	_end_stat_animation_block(animation_blocked)

# Update combination icon display for combined units and family bonuses
func _update_combination_icon() -> void:
	"""Show family icon in the Icon node for all units (base or combined)"""
	if not stats or not is_node_ready():
		return

	# Find the Icon node where the family/combination icon should go
	var icon_container = get_node_or_null("Stats/StatsBar/Icon")
	if not icon_container:
		return

	# Clear any existing icons
	for child in icon_container.get_children():
		child.queue_free()

	var icon_path = ""
	
	# Map family enum to icon name strings
	var family_to_icon = {
		FamilySystem.FamilyType.RAT: "rat",
		FamilySystem.FamilyType.GOLEM: "golem",
		FamilySystem.FamilyType.IMP: "imp",
		FamilySystem.FamilyType.TROLL: "troll",
		FamilySystem.FamilyType.SPECTRE: "spectre",
		FamilySystem.FamilyType.LEVIATHAN: "leviathan",
		FamilySystem.FamilyType.HARPY: "harpy"
	}

	# Get families from family system (works for both base and combined units)
	var unit_families = []
	if not Engine.is_editor_hint() and GameState and "family_system" in GameState and GameState.family_system:
		unit_families = GameState.family_system.get_unit_families(stats.name)
	
	# Combined units have 2 families, base units have 1
	if unit_families.size() == 2:
		# This is a combined unit - show combination icon with both families
		var family1_icon = family_to_icon.get(unit_families[0], "")
		var family2_icon = family_to_icon.get(unit_families[1], "")
		
		if family1_icon != "" and family2_icon != "":
			# Try combined icon path
			icon_path = "res://assets/icons/combinations/icon_%s+%s.png" % [family1_icon, family2_icon]
			
			# If that doesn't exist, try the reverse order
			if not ResourceLoader.exists(icon_path):
				icon_path = "res://assets/icons/combinations/icon_%s+%s.png" % [family2_icon, family1_icon]
	
	# For base units (single family), show single family icon
	if icon_path == "" or not ResourceLoader.exists(icon_path):
		if unit_families.size() > 0:
			# Use the first family for single-family units
			var my_family = unit_families[0]
			var my_icon = family_to_icon.get(my_family, "")
			if my_icon != "":
				# Use the single unit icon for base units only
				icon_path = "res://assets/icons/icon_%s.png" % my_icon

	# If we have an icon path, try to load it
	if icon_path != "" and ResourceLoader.exists(icon_path):
		# Create the family icon
		var icon = TextureRect.new()
		icon.texture = load(icon_path)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL

		# Fill the entire Icon container
		icon.anchor_left = 0.0
		icon.anchor_top = 0.0
		icon.anchor_right = 1.0
		icon.anchor_bottom = 1.0
		icon.offset_left = 0.0
		icon.offset_top = 0.0
		icon.offset_right = 0.0
		icon.offset_bottom = 0.0

		icon_container.add_child(icon)

func _apply_family_visual_effects() -> void:
	"""Apply the same visual effects as the family display (glow/burn) to the unit's icon"""
	if not stats or not is_node_ready():
		return

	# Find the Icon container
	var icon_container = get_node_or_null("Stats/StatsBar/Icon")
	if not icon_container or icon_container.get_child_count() == 0:
		return

	# Stop any existing effects first
	_stop_family_icon_effect(icon_container)

	# Get the unit's family and family count
	if Engine.is_editor_hint() or not GameState or "family_system" not in GameState or not GameState.family_system:
		return

	var family_system = GameState.family_system
	var unit_families = family_system.get_unit_families(stats.name)

	if unit_families.size() == 0:
		return

	# For combined units with multiple families, use the highest family count
	var family_counts = GameState.get_family_counts()
	var max_count = 0
	for family in unit_families:
		var count = family_counts.get(family, 0)
		if count > max_count:
			max_count = count

	# Apply visual effects based on highest count (matching family_tracker.gd logic)
	# Enemy units should always show full color regardless of family count
	if max_count >= 4:
		# 4/4 family - burning effect
		_start_family_icon_burn_effect(icon_container)
	elif max_count >= 2:
		# 2-3/4 family - glow effect
		_start_family_icon_glow_effect(icon_container)
	else:
		# 0-1/4 family - normal full color (no greying out for enemies)
		icon_container.modulate = Color(1.0, 1.0, 1.0, 1.0)

func _start_family_icon_glow_effect(icon_container: Control) -> void:
	"""Start a gentle glow effect for 2-3 family members"""
	if not icon_container:
		return

	# Create a tween for the modulate (color/brightness) effect
	var tween_modulate = create_tween()
	tween_modulate.set_loops()
	tween_modulate.set_trans(Tween.TRANS_SINE)
	tween_modulate.set_ease(Tween.EASE_IN_OUT)

	# Gentle cyan/blue glow
	tween_modulate.tween_property(icon_container, "modulate", Color(1.3, 1.3, 1.5, 1.0), 1.0)
	tween_modulate.tween_property(icon_container, "modulate", Color(1.0, 1.0, 1.0, 1.0), 1.0)

	# Store tween reference
	icon_container.set_meta("family_tween_modulate", tween_modulate)

func _start_family_icon_burn_effect(icon_container: Control) -> void:
	"""Start an intense burning effect for 4/4 family"""
	if not icon_container:
		return

	# Create a tween for the modulate (color/brightness) effect
	var tween_modulate = create_tween()
	tween_modulate.set_loops()
	tween_modulate.set_trans(Tween.TRANS_SINE)
	tween_modulate.set_ease(Tween.EASE_IN_OUT)

	# Intense orange/red burning glow
	tween_modulate.tween_property(icon_container, "modulate", Color(2.0, 1.5, 0.8, 1.0), 0.4)
	tween_modulate.tween_property(icon_container, "modulate", Color(1.5, 1.2, 0.9, 1.0), 0.4)

	# Create a second tween for scale effect
	var tween_scale = create_tween()
	tween_scale.set_loops()
	tween_scale.set_trans(Tween.TRANS_SINE)
	tween_scale.set_ease(Tween.EASE_IN_OUT)

	# Pulse the scale
	var original_scale = icon_container.scale
	tween_scale.tween_property(icon_container, "scale", original_scale * 1.08, 0.4)
	tween_scale.tween_property(icon_container, "scale", original_scale, 0.4)

	# Store tween references
	icon_container.set_meta("family_tween_modulate", tween_modulate)
	icon_container.set_meta("family_tween_scale", tween_scale)
	icon_container.set_meta("family_original_scale", original_scale)

func _stop_family_icon_effect(icon_container: Control) -> void:
	"""Stop family glow/burn effects"""
	if not icon_container:
		return

	# Stop modulate tween
	if icon_container.has_meta("family_tween_modulate"):
		var tween = icon_container.get_meta("family_tween_modulate")
		if tween:
			tween.kill()
		icon_container.remove_meta("family_tween_modulate")

	# Stop scale tween and restore original scale
	if icon_container.has_meta("family_tween_scale"):
		var tween = icon_container.get_meta("family_tween_scale")
		if tween:
			tween.kill()
		icon_container.remove_meta("family_tween_scale")

	# Restore original scale
	if icon_container.has_meta("family_original_scale"):
		icon_container.scale = icon_container.get_meta("family_original_scale")
		icon_container.remove_meta("family_original_scale")

	# Reset modulate to normal
	icon_container.modulate = Color(1.0, 1.0, 1.0, 1.0)

func _start_ability_icon_pulse() -> void:
	"""Start pulsing the icon to indicate an active ability/buff"""
	var icon_container = get_node_or_null("Stats/StatsBar/Icon")
	if not icon_container:
		return
	
	# Use the same pulsing effect as family bonuses
	_start_family_icon_burn_effect(icon_container)

func _create_shop_coin() -> void:
	"""Dynamically create the ShopCoin UI element if it doesn't exist"""
	# Create the MarginContainer with exact position from unit.tscn
	shop_coin = MarginContainer.new()
	shop_coin.name = "ShopCoin"
	shop_coin.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	shop_coin.offset_left = 124.0
	shop_coin.offset_top = -5.0
	shop_coin.offset_right = 164.0
	shop_coin.offset_bottom = 25.0
	shop_coin.scale = Vector2(1.5, 1.5)
	add_child(shop_coin)

	# Create the NinePatchRect background
	var nine_patch = NinePatchRect.new()
	nine_patch.texture = load("res://assets/ui/Mediavel.png")
	nine_patch.region_rect = Rect2(543, 212, 46, 39)
	nine_patch.patch_margin_left = 3
	nine_patch.patch_margin_top = 3
	nine_patch.patch_margin_right = 3
	nine_patch.patch_margin_bottom = 3
	nine_patch.size_flags_horizontal = Control.SIZE_FILL
	nine_patch.size_flags_vertical = Control.SIZE_FILL
	shop_coin.add_child(nine_patch)

	# Create the coin icon TextureRect with exact position from unit.tscn
	var texture_rect = TextureRect.new()
	texture_rect.texture = load("res://assets/miscellaneous/coin.png")
	texture_rect.offset_left = 16.0
	texture_rect.offset_top = 5.0
	texture_rect.offset_right = 56.0
	texture_rect.offset_bottom = 45.0
	texture_rect.scale = Vector2(0.5, 0.5)
	nine_patch.add_child(texture_rect)

	# Create the cost label with exact settings from unit.tscn
	var label_settings = LabelSettings.new()
	label_settings.font = load("res://assets/font/calamity.otf")
	label_settings.font_size = 30  # Match the LabelSettings_8477q in unit.tscn
	label_settings.font_color = Color(1, 1, 1)
	label_settings.outline_size = 5
	label_settings.outline_color = Color(0, 0, 0)

	var cost_label = Label.new()
	cost_label.name = "Gold"
	# Set to actual gold_cost from stats, or default to "1" if stats not loaded yet
	cost_label.text = str(stats.gold_cost) if stats else "1"
	cost_label.label_settings = label_settings
	cost_label.offset_left = -16.0
	cost_label.offset_top = 5.999998
	cost_label.offset_right = 24.0
	cost_label.offset_bottom = 38.0
	cost_label.scale = Vector2(1.2, 1.2)
	texture_rect.add_child(cost_label)

func _scale_stats_bar_to_fit():
	"""Automatically scale StatsBar contents to fit within 169px width"""
	if not is_node_ready():
		return

	# Get the StatsBar node
	var stats_bar = get_node_or_null("Stats/MarginContainer/StatsBar")
	if not stats_bar:
		return

	# Wait one frame for layout to calculate
	await get_tree().process_frame

	# Get the container's target width (169px)
	var target_width = 169.0

	# Get the actual content width
	var content_width = stats_bar.size.x

	# If content is wider than target, scale it down
	if content_width > target_width:
		var scale_factor = target_width / content_width
		stats_bar.scale = Vector2(scale_factor, scale_factor)

		# Adjust position to keep it centered (since scaling affects position)
		stats_bar.position.x = (target_width - (content_width * scale_factor)) / 2.0
	else:
		# Reset scale if content fits
		stats_bar.scale = Vector2(1.0, 1.0)
		stats_bar.position.x = 0.0

func _zoom_card() -> void:
	"""Zoom the card to the center of the screen - Slay the Spire style"""
	if is_zoomed or is_zooming or drag_and_drop.dragging:
		return
	
	is_zooming = true
	is_zoomed = true
	
	# Disable drag and drop while zoomed to prevent hover effects
	if drag_and_drop:
		drag_and_drop.enabled = false
	
	# Disable all input and mouse detection to prevent any interaction while zoomed
	input_pickable = false
	monitorable = false
	monitoring = false
	
	# Disable input on ALL other units in the scene to prevent hovering
	_disable_all_other_units()
	
	# Store original state
	original_parent = get_parent()
	original_position = global_position
	original_z_index = z_index
	
	# Create a CanvasLayer to block all input and show card on top
	zoom_layer = CanvasLayer.new()
	zoom_layer.name = "CardZoomLayer"
	zoom_layer.layer = 100  # Very high layer to be on top of everything
	
	# Create blocking ColorRect
	var blocker = ColorRect.new()
	blocker.name = "ZoomBlocker"
	blocker.color = Color(0, 0, 0, 0.5)  # Semi-transparent black background
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP  # Block all mouse input completely
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	
	# Connect right-click on blocker to unzoom
	blocker.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_unzoom_card()
	)
	
	zoom_layer.add_child(blocker)
	get_tree().get_root().add_child(zoom_layer)
	
	# Reparent the unit to the zoom layer
	var old_global_pos = global_position
	original_parent.remove_child(self)
	zoom_layer.add_child(self)
	global_position = old_global_pos
	
	# Animate to center of screen with larger scale
	var viewport_size = get_viewport().get_visible_rect().size
	var target_position = viewport_size / 2.0
	var target_scale = Vector2(2.5, 2.5)  # Make it 2.5x larger (like Slay the Spire)
	
	# Set very high z_index to ensure it's on top
	z_index = 1000
	
	var tween = create_tween()
	tween.set_parallel(true)
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_BACK)
	
	tween.tween_property(self, "global_position", target_position - Vector2(100, 152.5) * target_scale, 0.3)
	tween.tween_property(self, "scale", target_scale, 0.3)
	
	await tween.finished
	is_zooming = false

func _unzoom_card() -> void:
	"""Return the card to its original position and size"""
	if not is_zoomed or is_zooming:
		return
	
	is_zooming = true
	is_zoomed = false
	
	# Re-enable drag and drop
	if drag_and_drop:
		drag_and_drop.enabled = true
	
	# Re-enable all input and mouse detection
	input_pickable = true
	monitorable = true
	monitoring = true
	
	# Re-enable input on all other units
	_enable_all_other_units()
	
	# Safety check - if zoom layer is null, just reset state
	if not is_instance_valid(zoom_layer) or not is_instance_valid(original_parent):
		scale = Vector2(1.0, 1.0)
		z_index = 0
		is_zooming = false
		return
	
	# Animate back to original position and scale
	var tween = create_tween()
	tween.set_parallel(true)
	tween.set_ease(Tween.EASE_IN)
	tween.set_trans(Tween.TRANS_BACK)
	
	tween.tween_property(self, "global_position", original_position, 0.3)
	tween.tween_property(self, "scale", Vector2(1.0, 1.0), 0.3)
	
	await tween.finished
	
	# Reparent back to original parent (with safety checks)
	if is_instance_valid(zoom_layer) and is_instance_valid(original_parent):
		var current_global_pos = global_position
		zoom_layer.remove_child(self)
		original_parent.add_child(self)
		global_position = current_global_pos
		
		# Restore original z_index
		z_index = original_z_index
		
		# Clean up the zoom layer
		zoom_layer.queue_free()
		zoom_layer = null
	
	is_zooming = false

func _disable_all_other_units() -> void:
	"""Disable input on all other units in the scene to prevent hover effects while zoomed"""
	var all_units = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if unit != self and unit.has_method("set_input_enabled"):
			unit.set_input_enabled(false)
		elif unit != self and unit is Area2D:
			# Directly disable input properties if the method doesn't exist
			unit.input_pickable = false
			unit.monitorable = false
			unit.monitoring = false
			if unit.has_node("DragAndDrop"):
				var drag_component = unit.get_node("DragAndDrop")
				if drag_component and "enabled" in drag_component:
					drag_component.enabled = false

func _enable_all_other_units() -> void:
	"""Re-enable input on all other units in the scene after unzooming"""
	var all_units = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if unit != self and unit.has_method("set_input_enabled"):
			unit.set_input_enabled(true)
		elif unit != self and unit is Area2D:
			# Directly enable input properties if the method doesn't exist
			unit.input_pickable = true
			unit.monitorable = true
			unit.monitoring = true
			if unit.has_node("DragAndDrop"):
				var drag_component = unit.get_node("DragAndDrop")
				if drag_component and "enabled" in drag_component:
					drag_component.enabled = true

func _disable_all_unit_dragging(drag_states: Array) -> void:
	"""Disable dragging for ALL units during animations and store their states"""
	drag_states.clear()
	var all_units = get_tree().get_nodes_in_group("units")
	for unit in all_units:
		if unit is Area2D and unit.has_node("DragAndDrop"):
			var drag_component = unit.get_node("DragAndDrop")
			if drag_component and "enabled" in drag_component and "dragging" in drag_component:
				# Skip units that are currently being dragged to prevent breaking the drag operation
				if drag_component.dragging:
					continue
				# Store the current state
				drag_states.append({"unit": unit, "was_enabled": drag_component.enabled})
				# Disable dragging
				drag_component.enabled = false

func _restore_all_unit_dragging(drag_states: Array) -> void:
	"""Restore dragging for all units after animations using stored states"""
	for state in drag_states:
		if is_instance_valid(state.unit) and state.unit.has_node("DragAndDrop"):
			var drag_component = state.unit.get_node("DragAndDrop")
			if drag_component and "enabled" in drag_component:
				# Restore the original state
				drag_component.enabled = state.was_enabled
	drag_states.clear()
