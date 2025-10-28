@tool
class_name TideSerpentUnit
extends Unit

var crushed_units: Array = []  # Track which units we crushed

func _ready() -> void:
	$Gem.play("Gem")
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

	if multiplier > 1:
		unit_description.text = "Setup Phase: Crush the %d strongest enemies to 1 attack." % multiplier
	elif stats.description:
		unit_description.text = stats.description

# Crushing Depths: At the start of combat, set the strongest enemy's attack to 1
# Affected by slot multipliers - crushes multiple strongest enemies
func on_combat_start(enemy_area: PlayArea, _player_area: PlayArea = null) -> void:
	# Don't restore previous crush effects - they should persist through combat

	# Get the slot multiplier for this unit
	var multiplier = get_slot_multiplier()

	# Find all living enemy units
	var enemies: Array = []
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.health > 0:
			enemies.append(unit)

	if enemies.size() > 0:
		# Sort enemies by attack (highest first)
		enemies.sort_custom(func(a, b): return a.stats.attack > b.stats.attack)

		# Crush the top N strongest enemies (N = multiplier)
		var targets_to_crush = mini(multiplier, enemies.size())
		for i in range(targets_to_crush):
			var target = enemies[i]
			# Only crush if attack is higher than 1
			if target.stats.attack > 1:
				# Shoot tideserpent animation
				await _shoot_tideserpent(target)
				_crush_enemy_attack(target)

func _crush_enemy_attack(target: Unit) -> void:
	if not target or not target.stats or target.stats.health <= 0:
		return

	# Store the original attack and reference to the unit
	crushed_units.append(target)
	var original_attack = target.stats.attack
	
	# Subtract any Ashen Harpy buff from the original attack
	if target.stats.has_meta("ashen_harpy_attack_buff"):
		var harpy_buff = target.stats.get_meta("ashen_harpy_attack_buff")
		original_attack -= harpy_buff
	
	target.stats.set_meta("tideserpent_original_attack", original_attack)

	# Calculate how much attack is being reduced
	var attack_reduction = original_attack - 1

	# Set attack to 1
	target.stats.attack = 1
	target.set_stats(target.stats)

	# Show debuff effect for attack reduction
	if attack_reduction > 0 and target.has_method("show_debuff_effect"):
		target.show_debuff_effect(attack_reduction, 0)

func _restore_crushed_attack() -> void:
	"""Restore the attack of all previously crushed units"""
	for crushed_unit in crushed_units:
		if crushed_unit and is_instance_valid(crushed_unit):
			if crushed_unit.stats and crushed_unit.stats.has_meta("tideserpent_original_attack"):
				var original_attack = crushed_unit.stats.get_meta("tideserpent_original_attack")
				crushed_unit.stats.attack = original_attack
				crushed_unit.stats.remove_meta("tideserpent_original_attack")
				crushed_unit.set_stats(crushed_unit.stats)

	crushed_units.clear()

func _shoot_tideserpent(target: Unit) -> void:
	"""Animate a tideserpent shooting from this unit to the target"""
	if not target or not is_instance_valid(target):
		return

	# Play serpent sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/units/attacks/leviathan_shoot.mp3")
	add_child(sound)
	sound.play()
	sound.finished.connect(func(): sound.queue_free())

	# Create tideserpent animated sprite
	var tideserpent = AnimatedSprite2D.new()

	# Get the sprite frames from the existing tideserpent node in the scene
	if has_node("tideserpent"):
		tideserpent.sprite_frames = $tideserpent.sprite_frames

	tideserpent.centered = true
	tideserpent.scale = Vector2(4.0, 4.0)  # Much bigger tideserpent
	tideserpent.z_index = 150  # Above units

	# Play the tideserpent animation
	tideserpent.play("default")

	# Get starting position (from this unit's skin center)
	var start_pos = global_position
	if has_node("Skin"):
		start_pos = $Skin.global_position

	# Get target position (target unit's skin center)
	var target_pos = target.global_position
	if target.has_node("Skin"):
		target_pos = target.get_node("Skin").global_position

	# Add to scene at starting position
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if forest_board:
		forest_board.add_child(tideserpent)
		tideserpent.global_position = start_pos

		# Calculate angle to target
		var direction = (target_pos - start_pos).normalized()
		var angle = direction.angle()
		tideserpent.rotation = angle

		# Animate tideserpent flying to target
		var tween = create_tween()
		tween.tween_property(tideserpent, "global_position", target_pos, 0.3).set_trans(Tween.TRANS_LINEAR)

		# Wait for tideserpent to reach target
		await tween.finished

		# Remove tideserpent
		if is_instance_valid(tideserpent):
			tideserpent.queue_free()
