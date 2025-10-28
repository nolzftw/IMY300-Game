class_name FamilyBonusDisplay
extends Control

@onready var family_container = $Panel/FamilyContainer
var family_labels = {}

func _ready():
	# Hide by default until there are active bonuses
	visible = false
	
	call_deferred("update_family_display")

func update_family_display():
	"""Update the display with current family bonuses"""
	# Try to get the family_container if it's null
	if not family_container and has_node("Panel/FamilyContainer"):
		family_container = $Panel/FamilyContainer
	
	if not family_container or not is_instance_valid(family_container):
		# Try to create the container structure dynamically
		if has_node("Panel"):
			var panel = $Panel
			if not panel.has_node("FamilyContainer"):
				var container = VBoxContainer.new()
				container.name = "FamilyContainer"
				panel.add_child(container)
				family_container = container
		return
		
	clear_display()
	
	var active_bonuses = GameState.get_active_family_bonuses()
	var family_counts = GameState.get_family_counts()
	
	# Show panel only if there are active bonuses
	if active_bonuses.size() > 0:
		visible = true
		
		for family_type in active_bonuses:
			var bonuses = active_bonuses[family_type]
			var count = family_counts.get(family_type, 0)
			
			# Create family header
			var family_label = Label.new()
			family_label.text = "%s (%d units)" % [_get_family_name(family_type), count]

			# Use pixel font if enabled
			if GameState.use_pixel_font:
				family_label.add_theme_font_override("font", GameState.get_current_font())

			family_label.add_theme_font_size_override("font_size", 16)
			family_label.add_theme_color_override("font_color", _get_family_color(family_type))
			family_container.add_child(family_label)

			# Add bonus descriptions
			for bonus in bonuses:
				var bonus_label = Label.new()
				bonus_label.text = "  • " + _get_bonus_description(bonus, family_type, count)

				# Use pixel font if enabled
				if GameState.use_pixel_font:
					bonus_label.add_theme_font_override("font", GameState.get_current_font())

				bonus_label.add_theme_font_size_override("font_size", 12)
				bonus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				family_container.add_child(bonus_label)
			
			# Add spacing
			var spacer = Control.new()
			spacer.custom_minimum_size.y = 5
			family_container.add_child(spacer)
	else:
		visible = false

func clear_display():
	"""Clear all family display labels"""
	if not family_container or not is_instance_valid(family_container):
		return
		
	for child in family_container.get_children():
		child.queue_free()

func refresh_display():
	"""Called when board state changes to refresh family bonuses"""
	call_deferred("update_family_display")

func _get_family_name(family_type) -> String:
	match family_type:
		0:  # RAT
			return "Rat Pack"
		1:  # GOLEM
			return "Golem Wall"
		2:  # IMP
			return "Imp Swarm"
		3:  # TROLL
			return "Troll Tribe"
		4:  # SPECTRE
			return "Spectre Host"
		5:  # LEVIATHAN
			return "Leviathan Depths"
		_:
			return "Unknown"

func _get_family_color(family_type) -> Color:
	match family_type:
		0:  # RAT
			return Color.BROWN
		1:  # GOLEM
			return Color.GRAY
		2:  # IMP
			return Color.RED
		3:  # TROLL
			return Color.GREEN
		4:  # SPECTRE
			return Color.PURPLE
		5:  # LEVIATHAN
			return Color.BLUE
		_:
			return Color.WHITE

func _get_bonus_description(bonus_text: String, _family_type, _count: int) -> String:
	# The bonus text is already formatted in family_system.gd, just return it directly
	return bonus_text
