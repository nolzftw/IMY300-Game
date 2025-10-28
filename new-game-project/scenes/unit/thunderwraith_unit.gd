@tool
class_name ThunderWraithUnit
extends Unit

# On death: Strike all enemies with lightning damage
func on_death(enemy_area: PlayArea) -> void:
	"""Trigger death storm - lightning strikes all enemies simultaneously"""
	var multiplier = get_slot_multiplier()
	var lightning_damage = 6 * multiplier

	# Get all enemy units
	var enemies = []
	for unit in enemy_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			enemies.append(unit)

	if enemies.size() == 0:
		return

	# Store all lightning animations to wait for them
	var lightning_tweens = []

	# Trigger all lightning strikes simultaneously
	for enemy in enemies:
		# Show lightning animation (don't await - fire them all at once)
		var tween = _show_lightning_effect(enemy)
		if tween:
			lightning_tweens.append(tween)

		# Apply damage immediately
		enemy.stats.health -= lightning_damage
		if enemy.stats.health < 0:
			enemy.stats.health = 0

		# Update enemy display
		if enemy.has_method("set_stats"):
			enemy.set_stats(enemy.stats)

		# Show damage popup
		_show_damage_popup(enemy, lightning_damage)
		
		# Handle death if unit died
		if enemy.stats.health <= 0:
			var forest_board = get_tree().get_first_node_in_group("forestboard")
			if forest_board and forest_board.has_method("_handle_unit_death"):
				forest_board.call_deferred("_handle_unit_death", enemy, self)

	# Wait for all lightning animations to complete before continuing
	# This ensures that if this kills all enemies, we wait for the visual effect
	if lightning_tweens.size() > 0:
		await get_tree().create_timer(0.5).timeout

func _show_lightning_effect(target: Unit) -> Tween:
	"""Show lightning animation on the target unit - returns tween for tracking"""
	# Play lightning sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/units/attacks/rotshroud_effect.mp3")
	add_child(sound)
	sound.volume_db = -10
	sound.play()
	sound.finished.connect(func():
		if is_instance_valid(sound):
			sound.queue_free()
	)
	
	# Duplicate the lightning sprite
	var lightning = $lightning.duplicate()
	lightning.visible = true
	lightning.z_index = 150

	# Add it to the target unit
	target.add_child(lightning)

	# Position it at the center of the target card
	lightning.position = Vector2(100, 150)

	# Make it much larger (8x scale)
	lightning.scale = Vector2(8.0, 8.0)

	# Play the animation faster (4x speed)
	lightning.speed_scale = 4.0
	lightning.play("default")

	# Create a dummy tween for timing consistency
	var tween = create_tween()
	tween.tween_interval(0.5)  # Match the total animation time

	# Clean up after animation - check if still valid before freeing
	tween.finished.connect(func():
		if is_instance_valid(lightning):
			lightning.queue_free()
	)

	return tween

func _show_damage_popup(target: Unit, damage: int) -> void:
	"""Show a damage popup on the target"""
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if forest_board and forest_board.has_method("_show_damage_popup"):
		forest_board._show_damage_popup(target, damage)
