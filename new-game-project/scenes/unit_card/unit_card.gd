class_name UnitCard
extends Button

signal unit_bought(unit: UnitStats)

@export var player_stats: PlayerStats
@export var unit_stats: UnitStats : set = _set_unit_stats

@onready var unit_image: TextureRect = %UnitImage
@onready var placeholder: Panel = %Placeholder
@onready var unit_atk: Label = $Stats/StatsBar/AttackContainer/AttackStat
@onready var unit_hp: Label = $Stats/StatsBar/HealthContainer/HealthStat
@onready var unit_name: Label = $Stats/TextContent/VBoxContainer/Name
@onready var unit_description: Label = $Stats/TextContent/VBoxContainer/Description
@onready var separator: Control = $Stats/StatsBar/Icon

var bought := false
var hand_full: bool = false:
	set = set_hand_full
var buy_enabled := true

# Hover effect variables
var hover_tween: Tween = null
var base_scale: Vector2 = Vector2.ONE
var is_hovering: bool = false


func _ready() -> void:
	player_stats.changed.connect(_on_player_stats_changed)
	self.pressed.connect(_on_pressed)
	_on_player_stats_changed()
	$Gem.play("Gem")

	# Store base scale and connect hover signals
	base_scale = scale
	mouse_entered.connect(_on_hover_start)
	mouse_exited.connect(_on_hover_end)

func _can_be_bought() -> bool:
	return unit_stats != null and player_stats.tokens >= unit_stats.gold_cost and not bought and not hand_full and buy_enabled

func set_hand_full(value: bool) -> void:
	hand_full = value
	_on_player_stats_changed()

func _set_unit_stats(value: UnitStats) -> void:
	unit_stats = value
	
	if not is_node_ready():
		await ready
	
	if not unit_stats:
		placeholder.show()
		disabled = true
		# Don't set bought = true here - this makes it appear as a bought card
		# bought = true  # REMOVE THIS LINE
		return
	
	# Hide placeholder when we have valid unit stats
	placeholder.hide()
	disabled = false
	bought = false  # Reset bought state
	
	unit_image.texture = unit_stats.skin
	unit_name.text = unit_stats.name
	unit_atk.text = str(unit_stats.attack)
	unit_hp.text = str(unit_stats.health)
	unit_description.text = unit_stats.description
	$MarginContainer/NinePatchRect/TextureRect/Coin.text = str(unit_stats.gold_cost)

	# Update family icon
	_update_family_icon()

func _on_player_stats_changed() -> void:
	if not unit_stats:
		return
	
	var has_enough_tokens := player_stats.tokens >= unit_stats.gold_cost
	
	# Dim the card if:
	# 1. It's already bought, OR
	# 2. Player doesn't have enough tokens, OR  
	# 3. Hand is full, OR
	# 4. Buying is disabled (tutorial)
	if bought or not has_enough_tokens or hand_full or not buy_enabled:
		disabled = true
		modulate = Color(Color.WHITE, 0.5)
	else:
		disabled = false
		modulate = Color(Color.WHITE, 1.0)


func _on_pressed() -> void:
	# Old clicking system - now disabled in favor of drag-and-drop
	# The buy sound is now played in unit_mover.gd when units are dragged from shop
	pass

	# print("DEBUG: _on_pressed called, bought: ", bought, " disabled: ", disabled, " can_buy: ", _can_be_bought(), " buy_enabled: ", buy_enabled)
	# if bought or disabled or not _can_be_bought() or not buy_enabled:
	# 	print("DEBUG: Early return - cannot buy")
	# 	return

	# # Don't deduct gold here - let shop_container handle it
	# bought = true
	# placeholder.show()
	# unit_bought.emit(unit_stats)

	# # Play buy sound
	# if has_node("Buy"):
	# 	var buy_sound = get_node("Buy")
	# 	if buy_sound and buy_sound.stream:
	# 		print("DEBUG: Playing buy sound, volume: ", buy_sound.volume_db)
	# 		buy_sound.play()
	# 	else:
	# 		print("DEBUG: Buy node exists but stream is null")
	# else:
	# 	print("DEBUG: Buy node not found")

func set_buy_enabled(enabled: bool) -> void:
	buy_enabled = enabled

	# Visual feedback - make it semi-transparent when disabled
	if enabled:
		modulate = Color(1, 1, 1, 1)  # Fully opaque
	else:
		modulate = Color(1, 1, 1, 0.5)  # Semi-transparent

	# Update the disabled state
	_on_player_stats_changed()

func _on_hover_start() -> void:
	# Don't animate if card is bought, disabled, or can't be bought
	if bought or disabled or not _can_be_bought():
		return

	is_hovering = true

	# Kill existing tween to prevent conflicts
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()

	# Reset to base scale first to ensure consistent starting point
	scale = base_scale

	# Animate to hover scale (1.05x larger)
	hover_tween = create_tween()
	hover_tween.set_trans(Tween.TRANS_BACK)
	hover_tween.set_ease(Tween.EASE_OUT)
	hover_tween.tween_property(self, "scale", base_scale * 1.05, 0.15)

func _on_hover_end() -> void:
	is_hovering = false

	# Kill existing tween to prevent conflicts
	if hover_tween and hover_tween.is_running():
		hover_tween.kill()

	# Immediately reset to base scale
	scale = base_scale

# Update family icon display for shop cards
func _update_family_icon() -> void:
	"""Show family icon between attack and health for units in shop"""
	if not unit_stats or not is_node_ready():
		return

	if not separator:
		return

	# Clear any existing family icon
	for child in separator.get_children():
		child.queue_free()

	# Check if GameState and family_system are available
	if not Engine.is_editor_hint() and GameState and "family_system" in GameState and GameState.family_system:
		var family_system = GameState.family_system
		var unit_families = family_system.get_unit_families(unit_stats.name)

		if unit_families.size() >= 1:  # Show icon for units with families
			var my_family = unit_families[0]  # Use first family for the icon

			# Map family enum to icon name
			var family_to_icon = {
				FamilySystem.FamilyType.RAT: "rat",
				FamilySystem.FamilyType.GOLEM: "golem",
				FamilySystem.FamilyType.IMP: "imp",
				FamilySystem.FamilyType.TROLL: "troll",
				FamilySystem.FamilyType.SPECTRE: "spectre",
				FamilySystem.FamilyType.LEVIATHAN: "leviathan",
				FamilySystem.FamilyType.HARPY: "harpy"
			}

			var my_icon = family_to_icon.get(my_family, "")
			if my_icon != "":
				var icon_path = "res://assets/icons/icon_%s.png" % my_icon

				# Check if icon file exists and load it
				if ResourceLoader.exists(icon_path):
					var icon = TextureRect.new()
					icon.texture = load(icon_path)
					icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
					icon.custom_minimum_size = Vector2(32, 32)
					icon.position = Vector2(0, -8)  # Align with board unit icons

					separator.add_child(icon)
