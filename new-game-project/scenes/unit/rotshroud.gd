@tool
class_name RotshroudUnit
extends Unit

# Decay Aura: At start of combat, all enemy units lose health (scales with slot multiplier)
func on_combat_start(enemy_area: PlayArea, _player_area: PlayArea = null) -> void:
	# Play rotshroud decay sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/units/attacks/rotshroud_effect.mp3")
	add_child(sound)
	sound.play()
	sound.finished.connect(func(): sound.queue_free())

	# Get the slot multiplier for this Rotshroud
	var multiplier = get_slot_multiplier()
	var base_damage = 1 * multiplier

	var enemies_affected = 0
	var target_units = []

	# Find the ForestBoard for showing damage popups
	var forest_board = get_tree().get_first_node_in_group("forestboard")

	# Collect all target units first
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.health > 0:
			# Check if unit is a berserk boss (invulnerable to all damage)
			if unit.stats.has_meta("is_berserk_boss") and unit.stats.get_meta("is_berserk_boss"):
				continue  # Skip berserk boss, they're invulnerable

			target_units.append(unit)

	# Trigger decay animation on all targets simultaneously (mirrors ThunderWraith style)
	var effect_tweens: Array = []
	for unit in target_units:
		var tween = _show_decay_effect(unit)
		if tween:
			effect_tweens.append(tween)

	# Allow the decay animation to play briefly before applying damage
	if effect_tweens.size() > 0:
		await get_tree().create_timer(0.35).timeout

	# Find all enemy units and reduce their health
	for unit in target_units:
		if not is_instance_valid(unit) or not unit.stats:
			continue

		# Check for Coral Colossus immunity before applying damage
		var damage = _apply_coral_aegis_immunity(unit, base_damage)

		# Reduce enemy health by damage amount
		unit.stats.health -= damage

		# Allow units to die (no minimum health restriction)
		unit.set_stats(unit.stats)

		# Show damage popup if damage was dealt
		if damage > 0 and forest_board and forest_board.has_method("_show_damage_popup"):
			forest_board._show_damage_popup(unit, damage)

		# Handle death if unit died from decay
		if unit.stats.health <= 0:
			if forest_board and forest_board.has_method("_handle_unit_death"):
				forest_board.call_deferred("_handle_unit_death", unit, self)

		enemies_affected += 1

	if enemies_affected > 0:
		# Play decay sound effect (with null check)
		if has_node("Buff"):
			$Buff.play()

func _show_decay_effect(target: Unit) -> Tween:
	"""Show rot decay animation on the target unit (ThunderWraith-style delivery)"""
	if not is_instance_valid(target) or not has_node("vine"):
		return null

	var vine_sprite: AnimatedSprite2D = $vine
	if not vine_sprite or not vine_sprite.sprite_frames:
		return null

	# Duplicate the vine animation and attach it to the target
	var decay = vine_sprite.duplicate()
	decay.visible = true
	decay.z_index = 140
	decay.scale = Vector2(6.0, 6.0)
	decay.speed_scale = 2.0
	decay.play("default")

	# Ensure animation cleans up even if target dies mid-animation
	if is_instance_valid(target):
		target.add_child(decay)
		decay.position = Vector2(100, 150)
	else:
		add_child(decay)
		decay.global_position = global_position

	var tween = create_tween()
	tween.tween_interval(0.35)
	tween.finished.connect(func():
		if is_instance_valid(decay):
			decay.queue_free()
	)

	return tween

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
	var damage = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "Setup Phase: Hit all enemies for %d damage." % damage
	elif stats.description:
		unit_description.text = stats.description

# Apply Coral Colossus immunity to damage calculation
func _apply_coral_aegis_immunity(unit: Unit, damage: int) -> int:
	if not unit or not unit.stats:
		return damage
	
	# Check if this unit has first damage immunity and hasn't used it yet
	if unit.stats.has_meta("coral_first_damage_immunity"):
		unit.stats.remove_meta("coral_first_damage_immunity")
		if unit.has_method("show_shield_effect"):
			unit.show_shield_effect()
		return 0
	
	# Normal damage
	return damage
