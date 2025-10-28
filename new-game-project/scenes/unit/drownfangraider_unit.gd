@tool
class_name DrownfangRaiderUnit
extends Unit

var input_blocker: CanvasLayer = null
var original_z_indices: Dictionary = {}
var message_banner: CanvasLayer = null

# Depths Empowerment: Choose a friendly unit to give +1/+1 permanently and "Submerge" (first death becomes 1 HP instead)
func on_played(play_area: PlayArea) -> void:
	if stats.buff_used or UnitMover.is_selecting_target:
		return

	var candidates: Array = []
	for unit in play_area.unit_grid.units.values():
		if unit != null and unit != self:
			candidates.append(unit)

	if candidates.size() == 0:
		# Mark buff as used even if there are no targets
		stats.buff_used = true
		return

	self.set_selectable(false)
	UnitMover.is_selecting_target = true
	UnitMover.selecting_unit = self

	# Get bonus amount to show in message
	var multiplier = get_slot_multiplier()
	var buff_amount = 1 * multiplier

	# Create message banner
	_create_message_banner(buff_amount)

	# Create full-screen input blocker
	_create_input_blocker()

	for unit in candidates:
		if is_instance_valid(unit):
			original_z_indices[unit] = unit.z_index
			unit.z_index = 200
			unit.set_selectable(true)
			_start_pulsing_effect(unit)
			var callable = Callable(self, "_on_target_selected").bind(candidates)
			# Disconnect previous connections to avoid stacking
			if unit.is_connected("selected", callable):
				unit.disconnect("selected", callable)
			unit.connect("selected", callable, CONNECT_ONE_SHOT)

func _start_pulsing_effect(unit: Unit) -> void:
	"""Add a pulsing green glow effect to the unit"""
	if not is_instance_valid(unit):
		return

	# Store original modulate to restore later
	unit.set_meta("original_modulate", unit.modulate)

	# Create pulsing glow tween (green color with pulsing alpha)
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(unit, "modulate", Color(0.5, 1.0, 0.5, 1.0), 0.6).set_trans(Tween.TRANS_SINE)
	tween.tween_property(unit, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.6).set_trans(Tween.TRANS_SINE)

	# Store tween reference so we can stop it later
	unit.set_meta("pulse_tween", tween)

func _stop_pulsing_effect(unit: Unit) -> void:
	"""Stop the pulsing animation"""
	if not is_instance_valid(unit):
		return

	if unit.has_meta("pulse_tween"):
		var tween = unit.get_meta("pulse_tween")
		if tween:
			tween.kill()
		unit.remove_meta("pulse_tween")

	# Restore original modulate
	if unit.has_meta("original_modulate"):
		unit.modulate = unit.get_meta("original_modulate")
		unit.remove_meta("original_modulate")
	else:
		unit.modulate = Color(1.0, 1.0, 1.0, 1.0)

func _on_target_selected(emitter, candidates):
	# Double-check that we're still in a valid state (scene hasn't changed)
	if not is_instance_valid(self) or not is_instance_valid(emitter):
		return

	# Get the slot multiplier for this Drownfang Raider
	var multiplier = get_slot_multiplier()
	var buff_amount = 1 * multiplier

	# Apply the depths empowerment: +X/+X (scaled by slot)
	emitter.stats.attack += buff_amount
	emitter.stats.health += buff_amount

	# Grant Submerge ability - survive first death with 1 HP
	if not emitter.stats.has_meta("submerge_active"):
		emitter.stats.set_meta("submerge_active", true)
	# Update the target's display
	emitter.set_stats(emitter.stats)

	# Show buff effect for both attack and health gain
	if emitter.has_method("show_buff_effect"):
		emitter.show_buff_effect(buff_amount, buff_amount)
	
	# Clean up selection and effects
	for unit in candidates:
		if is_instance_valid(unit):
			unit.set_selectable(false)
			_stop_pulsing_effect(unit)
			# Restore original z_index
			if unit in original_z_indices:
				unit.z_index = original_z_indices[unit]

	original_z_indices.clear()

	# Remove input blocker and message banner
	_remove_input_blocker()
	_remove_message_banner()

	stats.buff_used = true
	UnitMover.is_selecting_target = false
	UnitMover.selecting_unit = null
	# Only play sound if we're still in the scene
	if has_node("Buff"):
		$Buff.play()

func _ready() -> void:
	super._ready()
	call_deferred("_update_description")

# Override set_stats to update description when placed
func set_stats(value: Resource) -> void:
	super.set_stats(value)
	if is_node_ready():
		call_deferred("_update_description")

func _update_description() -> void:
	if not stats or not unit_description or not is_instance_valid(unit_description):
		return

	var multiplier = get_slot_multiplier()
	var buff_amount = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "On Play: Give a unit +%d/+%d and Submerge." % [buff_amount, buff_amount]
	elif stats.description:
		unit_description.text = stats.description

func _exit_tree() -> void:
	_remove_input_blocker()
	_remove_message_banner()

func _create_input_blocker() -> void:
	"""Create a full-screen blocker using CanvasLayer to block ALL input"""
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "DrownfangTargetingLayer"
	canvas_layer.layer = 98

	var blocker_rect = ColorRect.new()
	blocker_rect.name = "DrownfangBlocker"
	blocker_rect.color = Color(0, 0, 0, 0)
	blocker_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	blocker_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker_rect.gui_input.connect(_on_blocker_clicked)

	canvas_layer.add_child(blocker_rect)
	get_tree().get_root().add_child(canvas_layer)
	input_blocker = canvas_layer

func _on_blocker_clicked(event: InputEvent) -> void:
	"""Handle clicks on the blocker - check if we clicked a candidate unit"""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var click_pos = get_global_mouse_position()
		for unit_key in original_z_indices.keys():
			var unit = unit_key as Unit
			if unit and is_instance_valid(unit):
				var unit_rect = Rect2(unit.global_position, Vector2(200, 300))
				if unit_rect.has_point(click_pos):
					unit.emit_signal("selected", unit)
					return

func _remove_input_blocker() -> void:
	"""Remove the input blocker"""
	if input_blocker and is_instance_valid(input_blocker):
		input_blocker.queue_free()
		input_blocker = null

func _create_message_banner(buff_amount: int) -> void:
	"""Create a message banner at the top"""
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "MessageBannerLayer"
	canvas_layer.layer = 99

	var banner_control = Control.new()
	banner_control.name = "DrownfangMessageBanner"
	banner_control.set_anchors_preset(Control.PRESET_FULL_RECT)  # Fill the entire screen
	banner_control.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block input to cards below

	var panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -300
	panel.offset_right = 300
	panel.offset_top = 20
	panel.offset_bottom = 100

	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.1, 0.1, 0.1, 0.85)
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.border_color = Color(0.5, 1.0, 0.5, 1.0)
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	panel.add_theme_stylebox_override("panel", style_box)

	var label = Label.new()
	label.text = "Choose a unit to give +%d/+%d and Submerge" % [buff_amount, buff_amount]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5, 1.0))

	panel.add_child(label)
	banner_control.add_child(panel)
	canvas_layer.add_child(banner_control)
	get_tree().get_root().add_child(canvas_layer)
	message_banner = canvas_layer

func _remove_message_banner() -> void:
	"""Remove the message banner"""
	if message_banner and is_instance_valid(message_banner):
		message_banner.queue_free()
		message_banner = null

# Static function to handle Submerge ability when units take lethal damage
static func handle_submerge_ability(unit: Unit) -> bool:
	if not unit or not unit.stats:
		return false
	
	# Check if this unit has Submerge and hasn't used it yet
	if unit.stats.has_meta("submerge_active"):
		# Remove the submerge ability (one-time use)
		unit.stats.remove_meta("submerge_active")
		# Set health to 1 instead of dying
		unit.stats.health = 1
		unit.set_stats(unit.stats)
		return true  # Indicate that death was prevented
	
	return false  # Unit dies normally