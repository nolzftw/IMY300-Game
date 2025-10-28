@tool
class_name RatUnit
extends Unit

var input_blocker: CanvasLayer = null
var original_z_indices: Dictionary = {}  # Store original z_indices to restore later
var message_banner: CanvasLayer = null

func _ready() -> void:
	$Gem.play("Gem")

func _exit_tree() -> void:
	# Clean up if rat is removed while targeting is active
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

	# Get bonus amount to show in message
	var multiplier = get_slot_multiplier()
	var bonus = 1 * multiplier

	# Create message banner
	_create_message_banner(bonus)

	# Create full-screen input blocker
	_create_input_blocker()

	# Raise candidate z_index above the blocker
	for unit in candidates:
		if is_instance_valid(unit):
			original_z_indices[unit] = unit.z_index
			unit.z_index = 200  # Above the blocker (which is at 100)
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
	# Get the Rat's slot multiplier
	var multiplier = get_slot_multiplier()
	var bonus = 1 * multiplier

	emitter.stats.attack += bonus
	emitter.stats.health += bonus
	emitter.set_stats(emitter.stats)
	# Show buff effect for both attack and health gain
	if emitter.has_method("show_buff_effect"):
		emitter.show_buff_effect(bonus, bonus)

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

	stats.buff_used = true # <-- Mark as used on the stats resource
	UnitMover.is_selecting_target = false
	UnitMover.selecting_unit = null
	if has_node("Buff"):
		$Buff.play()

func _create_input_blocker() -> void:
	"""Create a full-screen blocker using CanvasLayer to block ALL input"""
	# Create a CanvasLayer at high layer (below pause menu which is at 9999)
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "RatTargetingLayer"
	canvas_layer.layer = 98  # High enough to be above game UI

	# Create blocking ColorRect
	var blocker_rect = ColorRect.new()
	blocker_rect.name = "RatBlocker"
	blocker_rect.color = Color(0, 0, 0, 0)  # Invisible
	blocker_rect.mouse_filter = Control.MOUSE_FILTER_STOP  # Block all input
	blocker_rect.set_anchors_preset(Control.PRESET_FULL_RECT)

	# Connect to handle clicks and forward them to candidate units
	blocker_rect.gui_input.connect(_on_blocker_clicked)

	canvas_layer.add_child(blocker_rect)
	get_tree().get_root().add_child(canvas_layer)

	input_blocker = canvas_layer

func _on_blocker_clicked(event: InputEvent) -> void:
	"""Handle clicks on the blocker - check if we clicked a candidate unit"""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Get the click position in world space
		var click_pos = get_global_mouse_position()

		# Check if we clicked on any candidate unit
		for unit_key in original_z_indices.keys():
			var unit = unit_key as Unit
			if unit and is_instance_valid(unit):
				# Check if click is within unit's bounds
				var unit_rect = Rect2(unit.global_position, Vector2(200, 300))  # Approximate unit size
				if unit_rect.has_point(click_pos):
					# Trigger selection on this unit
					unit.emit_signal("selected", unit)
					return

func _remove_input_blocker() -> void:
	"""Remove the input blocker"""
	if input_blocker and is_instance_valid(input_blocker):
		input_blocker.queue_free()
		input_blocker = null

func _create_message_banner(bonus: int) -> void:
	"""Create a message banner at the top showing what buff the target will receive"""
	# Create a CanvasLayer for the banner
	var canvas_layer = CanvasLayer.new()
	canvas_layer.name = "MessageBannerLayer"
	canvas_layer.layer = 99  # Above blocker

	# Create a Control node for the banner
	var banner_control = Control.new()
	banner_control.name = "RatMessageBanner"
	banner_control.set_anchors_preset(Control.PRESET_FULL_RECT)  # Fill the entire screen
	banner_control.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block input to cards below

	# Create a panel container for the background
	var panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -300  # Half of width (600/2)
	panel.offset_right = 300   # Half of width
	panel.offset_top = 20
	panel.offset_bottom = 100

	# Create background style
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color(0.1, 0.1, 0.1, 0.85)
	style_box.border_width_left = 2
	style_box.border_width_top = 2
	style_box.border_width_right = 2
	style_box.border_width_bottom = 2
	style_box.border_color = Color(0.5, 1.0, 0.5, 1.0)  # Green border
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	panel.add_theme_stylebox_override("panel", style_box)

	# Create the label
	var label = Label.new()
	label.text = "Choose a unit to give +%d/+%d" % [bonus, bonus]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	# Apply font
	GameState.apply_font_to_label(label)
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5, 1.0))  # Green text

	panel.add_child(label)
	banner_control.add_child(panel)
	canvas_layer.add_child(banner_control)
	get_tree().get_root().add_child(canvas_layer)

	# Store reference to the canvas layer
	message_banner = canvas_layer

func _remove_message_banner() -> void:
	"""Remove the message banner"""
	if message_banner and is_instance_valid(message_banner):
		message_banner.queue_free()
		message_banner = null
