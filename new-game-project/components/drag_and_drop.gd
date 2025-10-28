class_name DragAndDrop
extends Node

signal drag_canceled(starting_position: Vector2)
signal drag_started
signal dropped(starting_position: Vector2)

@export var enabled: bool = true
@export var target: Area2D
@export var smooth_speed: float = 35.0  # Higher = faster following
@export var rotation_strength: float = 0.12  # How much cards rotate when moving
@export var hover_lift: float = 20.0  # How much cards lift up on hover
@export var hover_scale: float = 1.1  # Scale multiplier on hover

# Global tracking of currently hovered card to prevent stuck hover states
static var currently_hovered_component: DragAndDrop = null

var starting_position: Vector2
var offset := Vector2.ZERO
var dragging := false
var previous_position: Vector2 = Vector2.ZERO
var target_rotation: float = 0.0
var starting_rotation: float = 0.0
var hovering := false
var starting_scale: Vector2 = Vector2.ONE
var starting_y: float = 0.0
var hover_tween: Tween = null
var drop_tween: Tween = null

func _ready() -> void:
	# Ensure target is set; default to parent if missing to avoid hard crash
	if not target:
		push_warning("DragAndDrop: No target set; defaulting to parent node.")
		var parent_node = get_parent()
		if parent_node:
			target = parent_node
		else:
			push_error("DragAndDrop: Unable to assign default target (no parent). Component disabled.")
			return

	# Store initial scale, position, and rotation
	if target:
		starting_scale = target.scale
		starting_y = target.position.y
		starting_rotation = target.rotation

	# Connect to input events safely
	if not target.input_event.is_connected(_on_target_input_event):
		target.input_event.connect(_on_target_input_event.unbind(1))

	# Connect to mouse enter/exit for hover effects
	if not target.mouse_entered.is_connected(_on_mouse_entered):
		target.mouse_entered.connect(_on_mouse_entered)
	if not target.mouse_exited.is_connected(_on_mouse_exited):
		target.mouse_exited.connect(_on_mouse_exited)

func _process(delta: float) -> void:
	if dragging and target:
		# Calculate target position
		var target_position = target.get_global_mouse_position() + offset

		# Smooth interpolation toward mouse position (Balatro-style)
		# Snap directly to the mouse position to avoid "flying" animations
		# (previously used a lerp which caused smooth/floating movement)
		target.global_position = target_position

		# Calculate movement direction for rotation
		var movement = target.global_position - previous_position

		# Apply rotation based on horizontal movement
		if movement.length() > 0.1:  # Only rotate if actually moving
			target_rotation = clamp(movement.x * rotation_strength, -0.3, 0.3)
		else:
			target_rotation = 0.0

		# Smoothly interpolate rotation
		target.rotation = lerp(target.rotation, target_rotation, 10.0 * delta)

		# Store current position for next frame
		previous_position = target.global_position

	# Fallback check: if hovering but mouse is no longer over the card, reset it
	# This handles cases where mouse_exited doesn't fire (e.g., moving to parent container)
	elif hovering and target:
		var mouse_pos = target.get_global_mouse_position()
		var local_mouse_pos = target.to_local(mouse_pos)

		# Check collision shape bounds with a margin buffer to prevent flickering
		var is_mouse_inside = false
		var margin = 20.0  # Add margin to prevent false negatives during hover
		for child in target.get_children():
			if child is CollisionShape2D:
				var shape = child.shape
				if shape is RectangleShape2D:
					var rect_shape = shape as RectangleShape2D
					var half_size = rect_shape.size / 2.0
					var shape_pos = child.position
					# Expand the rect by margin on all sides
					var rect = Rect2(shape_pos - half_size - Vector2(margin, margin), rect_shape.size + Vector2(margin * 2, margin * 2))
					if rect.has_point(local_mouse_pos):
						is_mouse_inside = true
						break

		if not is_mouse_inside:
			# Mouse is no longer over the card, force reset
			_on_mouse_exited()

func _input(event: InputEvent) -> void:
	if dragging and event.is_action_pressed("cancel_drag"):
		_cancel_dragging()
	elif dragging and event.is_action_released("select"):
		_drop()

func _end_dragging() -> void:
	dragging = false
	target.remove_from_group("dragging")
	target.z_index = 0

	# Kill any hover tweens
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()

	# Immediately reset rotation to prevent diagonal placement
	# Animate scale smoothly
	# NOTE: Position is handled by unit_mover's reset_after_dragging() to avoid conflicts
	if target:
		target.rotation = starting_rotation
		drop_tween = create_tween()
		drop_tween.tween_property(target, "scale", starting_scale, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

func _cancel_dragging() -> void:
	_end_dragging()
	drag_canceled.emit(starting_position)

func _start_dragging() -> void:
	if target == null:
		push_error("DragAndDrop: Cannot start dragging, target is null")
		return

	# Kill any hover tweens and drop tweens to ensure scale is in a known good state
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()
	if drop_tween and drop_tween.is_running():
		drop_tween.kill()

	# Always ensure scale is correct when starting drag, regardless of tween state
	# If currently hovering, use hover scale; otherwise use base scale
	if target:
		if hovering:
			target.scale = starting_scale * hover_scale
		else:
			target.scale = starting_scale

	# Store the base position before changing state
	# Calculate offset from base position (will be -hover_lift if hovering, 0 otherwise)
	var y_offset = target.position.y - starting_y
	var base_global_pos = target.global_position
	base_global_pos.y = target.global_position.y - y_offset
	starting_position = base_global_pos

	dragging = true
	hovering = false  # Cancel hover state when dragging starts

	# Clear global hover tracking if this was the hovered card
	if currently_hovered_component == self:
		currently_hovered_component = null

	previous_position = target.global_position
	target.add_to_group("dragging")
	target.z_index = 99

	# Anchor card at pickup point (keep relative position to cursor)
	offset = target.global_position - target.get_global_mouse_position()

	drag_started.emit()
	# ...existing code...

func _drop() -> void:
	_end_dragging()
	dropped.emit(starting_position)
	# ...existing code...

func _on_mouse_entered() -> void:
	if not enabled or dragging:
		return

	# Force-exit any previously hovered card to prevent stuck hover states
	if currently_hovered_component and currently_hovered_component != self:
		currently_hovered_component._force_hover_exit()

	# Mark this as the currently hovered card
	currently_hovered_component = self
	hovering = true

	# Kill existing tweens to prevent conflicts
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()
	if drop_tween and drop_tween.is_running():
		drop_tween.kill()

	# ALWAYS ensure THIS card starts from base state before animating
	# This prevents stuck hover states when mouse moves very fast
	if target:
		target.position.y = starting_y
		target.scale = starting_scale

		# Now animate to hover state from the known good base state
		hover_tween = create_tween()
		hover_tween.set_parallel(true)
		hover_tween.tween_property(target, "position:y", starting_y - hover_lift, 0.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		hover_tween.tween_property(target, "scale", starting_scale * hover_scale, 0.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

func _on_mouse_exited() -> void:
	if not enabled or dragging:
		return

	# Clear global tracking if this is the currently hovered card
	if currently_hovered_component == self:
		currently_hovered_component = null

	hovering = false

	# Kill existing tweens to prevent conflicts
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()
	if drop_tween and drop_tween.is_running():
		drop_tween.kill()

	# ALWAYS immediately reset to base state when mouse leaves, no matter what
	if target:
		target.position.y = starting_y
		target.scale = starting_scale

func _force_hover_exit() -> void:
	"""Force this card to exit hover state immediately (used when mouse moves to another card quickly)"""
	if not target:
		return

	hovering = false

	# Kill any running tweens
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()
	if drop_tween and drop_tween.is_running():
		drop_tween.kill()

	# IMMEDIATELY reset to normal state (no animation) to prevent stuck hover states
	target.position.y = starting_y
	target.scale = starting_scale

func _on_target_input_event(_viewport: Node, event: InputEvent) -> void:
	if not enabled:
		return
	
	# NEVER drag on right-click - that's reserved for card zoom
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		return  # Let the event pass through to Unit's _input_event

	var dragging_object := get_tree().get_first_node_in_group("dragging")

	if not dragging and dragging_object:
		return

	if not dragging and event.is_action_pressed("select"):
		_start_dragging()
