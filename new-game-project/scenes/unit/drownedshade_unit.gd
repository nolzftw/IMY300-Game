@tool
class_name DrownedShadeUnit
extends Unit

# Tidal Haunting: At the start of combat, reduce all enemy attacks (scales with slot), gain temporary attack for each enemy affected (scales with slot)
func on_combat_start(enemy_area: PlayArea, _player_area: PlayArea = null) -> void:
	# Get the slot multiplier for this Drowned Shade
	var multiplier = get_slot_multiplier()
	var attack_reduction = 1 * multiplier
	var attack_gain_per_enemy = 1 * multiplier

	var enemies_affected = 0
	# Find all enemy units and reduce their attack
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.health > 0:
			var original_attack = unit.stats.attack

			# Store original attack for display purposes (like Tide Serpent)
			if not unit.stats.has_meta("drownedshade_original_attack"):
				unit.stats.set_meta("drownedshade_original_attack", original_attack)

			# Reduce attack by multiplier amount (minimum 1)
			var new_attack = max(1, unit.stats.attack - attack_reduction)
			var actual_reduction = unit.stats.attack - new_attack
			unit.stats.attack = new_attack

			# Only count as "affected" if we actually reduced their attack
			if unit.stats.attack < original_attack:
				enemies_affected += 1
			unit.set_stats(unit.stats)

			# Show debuff effect for attack reduction
			if actual_reduction > 0 and unit.has_method("show_debuff_effect"):
				unit.show_debuff_effect(actual_reduction, 0)

			# Update display if the method exists
			if unit.has_method("_update_attack_display"):
				unit._update_attack_display()

	# Gain temporary attack for each enemy affected (scaled by multiplier) - only for this combat
	if enemies_affected > 0:
		var total_attack_gain = enemies_affected * attack_gain_per_enemy

		# Store the original attack if not already stored
		if not stats.has_meta("drownedshade_self_original_attack"):
			stats.set_meta("drownedshade_self_original_attack", stats.attack)

		# Apply temporary attack bonus
		stats.attack += total_attack_gain
		set_stats(stats)
		# Show attack buff effect
		show_buff_effect(total_attack_gain, 0)
		# Play haunting sound effect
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
	var reduction = 1 * multiplier
	var gain = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "Setup Phase: Reduce all enemy attacks by %d. Gain +%d attack per enemy." % [reduction, gain]
	elif stats.description:
		unit_description.text = stats.description

# Static function to reset Tidal Haunting effects after combat (like Tide Serpent)
static func reset_all_tidal_haunting(enemy_area: PlayArea, player_area: PlayArea = null):
	# Reset enemy attacks that were reduced
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats.has_meta("drownedshade_original_attack"):
			var original_attack = unit.stats.get_meta("drownedshade_original_attack")
			unit.stats.attack = original_attack
			unit.stats.remove_meta("drownedshade_original_attack")
			unit.set_stats(unit.stats)

	# Reset Drowned Shade's temporary attack bonus
	if player_area:
		for unit in player_area.unit_grid.units.values():
			if unit != null and unit is DrownedShadeUnit and unit.stats.has_meta("drownedshade_self_original_attack"):
				var original_attack = unit.stats.get_meta("drownedshade_self_original_attack")
				unit.stats.attack = original_attack
				unit.stats.remove_meta("drownedshade_self_original_attack")
				unit.set_stats(unit.stats)