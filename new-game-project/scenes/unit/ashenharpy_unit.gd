@tool
class_name AshenHarpyUnit
extends Unit

var input_blocker: CanvasLayer = null
var original_z_indices: Dictionary = {}
var message_banner: CanvasLayer = null

func _exit_tree() -> void:
	# Clean up if ashen harpy is removed while targeting is active
	_remove_input_blocker()
	_remove_message_banner()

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

	# Get multiplier for message
	var multiplier = get_slot_multiplier()

	# Create message banner
	_create_message_banner(multiplier)

	# Create full-screen input blocker
	_create_input_blocker()

	# Raise candidate z_index above the blocker
	for unit in candidates:
		if is_instance_valid(unit):
			original_z_indices[unit] = unit.z_index
			unit.z_index = 200  # Above the blocker
			unit.set_selectable(true)
			_start_pulsing_effect(unit)
			var callable = Callable(self, "_on_target_selected").bind(candidates)
			# Disconnect previous connections to avoid stacking
			if unit.is_connected("selected", callable):
				unit.disconnect("selected", callable)
			unit.connect("selected", callable, CONNECT_ONE_SHOT)

func _start_pulsing_effect(unit: Unit) -> void:
	"""Add a pulsing orange/red glow effect to the unit"""
	if not is_instance_valid(unit):
		return

	# Store original modulate to restore later
	unit.set_meta("original_modulate", unit.modulate)

	# Create pulsing glow tween (orange/red color)
	var tween = create_tween()
	tween.set_loops()
	tween.tween_property(unit, "modulate", Color(1.5, 0.8, 0.3, 1.0), 0.6).set_trans(Tween.TRANS_SINE)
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
	# Get the Ashen Harpy's slot multiplier
	var multiplier = get_slot_multiplier()

	# Calculate attack buff (multiply current attack by slot multiplier)
	# Slot 1x: Double attack (multiply by 1 = add current attack)
	# Slot 2x: Triple attack (multiply by 2 = add 2x current attack)
	# Slot 3x: Quadruple attack (multiply by 3 = add 3x current attack)
	var attack_buff = emitter.stats.attack * multiplier

	# Store the buff amount in metadata (so Tide Serpent doesn't include it in "original attack")
	emitter.stats.set_meta("ashen_harpy_attack_buff", attack_buff)
	
	emitter.stats.attack += attack_buff
	emitter.set_stats(emitter.stats)

	# Show buff effect
	if emitter.has_method("show_buff_effect"):
		emitter.show_buff_effect(attack_buff, 0)

	# Restore original z_indices and stop pulsing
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
	if has_node("Buff"):
		$Buff.play()

func _create_input_blocker() -> void:
	"""Create a full-screen blocker using CanvasLayer to block ALL input"""
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "AshenHarpyTargetingLayer"
	canvas_layer.layer = 98

	var blocker_rect = ColorRect.new()
	blocker_rect.name = "AshenHarpyBlocker"
	blocker_rect.color = Color(0, 0, 0, 0)  # Invisible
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

func _create_message_banner(multiplier: int) -> void:
	"""Create a message banner showing what buff the target will receive"""
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "MessageBannerLayer"
	canvas_layer.layer = 99

	var banner_control = Control.new()
	banner_control.name = "AshenHarpyMessageBanner"
	banner_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner_control.mouse_filter = Control.MOUSE_FILTER_IGNORE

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
	style_box.border_color = Color(1.0, 0.6, 0.2, 1.0)  # Orange border
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	panel.add_theme_stylebox_override("panel", style_box)

	var label = Label.new()
	var multiplier_text = ""
	match multiplier:
		1:
			multiplier_text = "Double"
		2:
			multiplier_text = "Triple"
		3:
			multiplier_text = "Quadruple"
		_:
			multiplier_text = "%dx" % (multiplier + 1)

	label.text = "Choose a unit to %s its attack" % multiplier_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.2, 1.0))  # Orange text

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
