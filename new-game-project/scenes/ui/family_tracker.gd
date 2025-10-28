extends Control

# References to family icon nodes
@onready var rat_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/rat"
@onready var golem_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/golem"
@onready var imp_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/imp"
@onready var troll_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/troll"
@onready var spectre_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/spetre"
@onready var leviathan_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/leviathan"
@onready var harpy_icon = $"../statsMenu/baseMenu/NinePatchRect/MarginContainer/MarginContainer/VBoxContainer/harpy"

# Tooltip panel
var tooltip_panel: Panel
var tooltip_label: RichTextLabel
var current_hovered_family = null

# Family icon references array
var family_icons = []
var family_labels = {}

# Family bonus thresholds (for displaying X/4 style counts)
const BONUS_THRESHOLDS = [2, 3, 4]

# Family data matching FamilySystem enum
const FAMILIES = {
	0: {"name": "Rats - Swarm Tactics", "icon_node": "rat"},  # RAT
	1: {"name": "Golems - Stone Bulwark", "icon_node": "golem"},  # GOLEM
	2: {"name": "Imps - Infernal Fury", "icon_node": "imp"},  # IMP
	3: {"name": "Trolls - Berserker Rage", "icon_node": "troll"},  # TROLL
	4: {"name": "Spectre - Ethereal Presence", "icon_node": "spetre"},  # SPECTRE
	5: {"name": "Leviathan - Deep Sea Mastery", "icon_node": "leviathan"},  # LEVIATHAN
	6: {"name": "Harpies - Storm Fury", "icon_node": "harpy"}  # HARPY
}

func _ready():
	_setup_tooltip()
	_setup_family_icons()
	_create_count_labels()
	update_family_display()
	
	# Update display periodically to catch changes
	var timer = Timer.new()
	timer.wait_time = 0.5
	timer.timeout.connect(update_family_display)
	timer.autostart = true
	add_child(timer)

func _setup_tooltip():
	# Create tooltip panel
	tooltip_panel = Panel.new()
	tooltip_panel.visible = false
	tooltip_panel.z_index = 2000
	tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Style the panel
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.1, 0.95)
	style.border_color = Color(0.8, 0.6, 0.2, 1.0)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	tooltip_panel.add_theme_stylebox_override("panel", style)
	
	# Create label for tooltip text
	tooltip_label = RichTextLabel.new()
	tooltip_label.bbcode_enabled = true
	tooltip_label.fit_content = true
	tooltip_label.scroll_active = false
	tooltip_label.custom_minimum_size = Vector2(250, 0)

	# Use pixel font if enabled
	if GameState.use_pixel_font:
		tooltip_label.add_theme_font_override("normal_font", GameState.get_current_font())
		tooltip_label.add_theme_font_override("bold_font", GameState.get_current_font())
	
	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.add_child(tooltip_label)
	
	tooltip_panel.add_child(margin)
	get_tree().root.add_child(tooltip_panel)

func _setup_family_icons():
	# Store references and setup hover detection
	family_icons = [rat_icon, golem_icon, imp_icon, troll_icon, spectre_icon, leviathan_icon, harpy_icon]

	# Track which icons we've already connected signals to (to avoid duplicates)
	var connected_icons = []

	for i in range(family_icons.size()):
		var icon = family_icons[i]
		if icon and not icon in connected_icons:
			icon.mouse_filter = Control.MOUSE_FILTER_PASS
			icon.mouse_entered.connect(_on_family_icon_hovered.bind(i))
			icon.mouse_exited.connect(_on_family_icon_exited.bind(i))
			connected_icons.append(icon)

func _create_count_labels():
	# Create count labels for each family icon
	for i in range(family_icons.size()):
		var icon = family_icons[i]
		if icon:
			var label = Label.new()
			label.name = "CountLabel"
			label.text = "0/4"
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

			# Use pixel font if enabled
			if GameState.use_pixel_font:
				label.add_theme_font_override("font", GameState.get_current_font())

			label.add_theme_font_size_override("font_size", 14)
			label.add_theme_color_override("font_color", Color.WHITE)
			label.add_theme_color_override("font_outline_color", Color.BLACK)
			label.add_theme_constant_override("outline_size", 2)

			# Position at bottom of icon
			label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			label.offset_top = -20
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE

			icon.add_child(label)
			family_labels[i] = label

func update_family_display():
	# Get current family counts from GameState
	var family_counts = GameState.get_family_counts()

	for family_type in range(FAMILIES.size()):
		var count = family_counts.get(family_type, 0)
		var icon = family_icons[family_type]
		var label = family_labels.get(family_type)

		if icon and label:
			# Update count label
			label.text = "%d/4" % count

			# Stop any existing effects first
			_stop_family_effect(icon)

			# Apply visual effects based on count
			if count == 0:
				icon.modulate = Color(0.4, 0.4, 0.4, 0.6)  # Greyed out
			elif count >= 4:
				# 4/4 family - burning effect
				_start_family_burn_effect(icon)
			elif count >= 2:
				# 2-3/4 family - glow effect
				_start_family_glow_effect(icon)

func _on_family_icon_hovered(family_type: int):
	current_hovered_family = family_type
	_show_tooltip(family_type)

func _on_family_icon_exited(family_type: int):
	if current_hovered_family == family_type:
		current_hovered_family = null
		tooltip_panel.visible = false

func _show_tooltip(family_type: int):
	var family_system = FamilySystem.new()
	var bonuses = family_system.family_bonuses.get(family_type, {})
	var family_name = FAMILIES[family_type]["name"]
	var count = GameState.get_family_counts().get(family_type, 0)
	
	# Build tooltip text
	var text = "[b][color=gold]%s[/color][/b]\n" % family_name
	text += "[color=gray]Units: %d[/color]\n\n" % count
	
	# Add bonus descriptions
	for threshold in BONUS_THRESHOLDS:
		var threshold_key = str(threshold)
		if bonuses.has(threshold_key):
			var bonus_text = bonuses[threshold_key]
			var is_active = count >= threshold
			
			if is_active:
				text += "[color=lime]✓ (%d) %s[/color]\n" % [threshold, bonus_text]
			else:
				text += "[color=gray]○ (%d) %s[/color]\n" % [threshold, bonus_text]
	
	tooltip_label.text = text
	
	# Position tooltip to the right of cursor
	var mouse_pos = get_viewport().get_mouse_position()
	tooltip_panel.position = mouse_pos + Vector2(20, -50)
	
	# Adjust size to content
	await get_tree().process_frame
	tooltip_panel.size = Vector2(280, tooltip_label.get_content_height() + 20)
	
	tooltip_panel.visible = true

func _process(_delta):
	# Update tooltip position if hovering
	if current_hovered_family != null and tooltip_panel.visible:
		var mouse_pos = get_viewport().get_mouse_position()
		tooltip_panel.position = mouse_pos + Vector2(20, -50)

## Family Visual Effects ##

func _start_family_glow_effect(icon: Control) -> void:
	"""Start a gentle glow effect for 2-3 family members"""
	if not icon:
		return

	# Create a tween for the modulate (color/brightness) effect
	var tween_modulate = create_tween()
	tween_modulate.set_loops()
	tween_modulate.set_trans(Tween.TRANS_SINE)
	tween_modulate.set_ease(Tween.EASE_IN_OUT)

	# Gentle cyan/blue glow
	tween_modulate.tween_property(icon, "modulate", Color(1.3, 1.3, 1.5, 1.0), 1.0)
	tween_modulate.tween_property(icon, "modulate", Color(1.0, 1.0, 1.0, 1.0), 1.0)

	# Store tween reference
	icon.set_meta("family_tween_modulate", tween_modulate)

func _start_family_burn_effect(icon: Control) -> void:
	"""Start an intense burning effect for 4/4 family"""
	if not icon:
		return

	# Create a tween for the modulate (color/brightness) effect
	var tween_modulate = create_tween()
	tween_modulate.set_loops()
	tween_modulate.set_trans(Tween.TRANS_SINE)
	tween_modulate.set_ease(Tween.EASE_IN_OUT)

	# Intense orange/red burning glow
	tween_modulate.tween_property(icon, "modulate", Color(2.0, 1.5, 0.8, 1.0), 0.4)
	tween_modulate.tween_property(icon, "modulate", Color(1.5, 1.2, 0.9, 1.0), 0.4)

	# Create a second tween for scale effect
	var tween_scale = create_tween()
	tween_scale.set_loops()
	tween_scale.set_trans(Tween.TRANS_SINE)
	tween_scale.set_ease(Tween.EASE_IN_OUT)

	# Pulse the scale
	var original_scale = icon.scale
	tween_scale.tween_property(icon, "scale", original_scale * 1.08, 0.4)
	tween_scale.tween_property(icon, "scale", original_scale, 0.4)

	# Store tween references
	icon.set_meta("family_tween_modulate", tween_modulate)
	icon.set_meta("family_tween_scale", tween_scale)
	icon.set_meta("family_original_scale", original_scale)

func _stop_family_effect(icon: Control) -> void:
	"""Stop family glow/burn effects"""
	if not icon:
		return

	# Stop modulate tween
	if icon.has_meta("family_tween_modulate"):
		var tween = icon.get_meta("family_tween_modulate")
		if tween:
			tween.kill()
		icon.remove_meta("family_tween_modulate")

	# Stop scale tween and restore original scale
	if icon.has_meta("family_tween_scale"):
		var tween = icon.get_meta("family_tween_scale")
		if tween:
			tween.kill()
		icon.remove_meta("family_tween_scale")

	# Restore original scale
	if icon.has_meta("family_original_scale"):
		icon.scale = icon.get_meta("family_original_scale")
		icon.remove_meta("family_original_scale")

	# Reset modulate to normal (will be overridden if needed)
	icon.modulate = Color(1.0, 1.0, 1.0, 1.0)
