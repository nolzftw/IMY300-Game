@tool
class_name MossTrollUnit
extends Unit

# Nature's Resilience: Start of combat - Gain +1 health for each other friendly unit (ONE TIME ONLY)
func on_combat_start(_enemy_area: PlayArea, _player_area: PlayArea = null) -> void:
	# Check if ability has already been used (stored in stats to persist across respawns)
	if stats and stats.has_meta("moss_troll_ability_used"):
		return
	
	# Count all friendly units (including self)
	var friendly_count = 0

	if _player_area:
		# Try to find unit_grid as a property
		if "unit_grid" in _player_area:
			var unit_grid = _player_area.unit_grid
			if unit_grid:
				for unit in unit_grid.units.values():
					if unit != null and unit.stats and unit.stats.health > 0:
						friendly_count += 1
		elif _player_area.has_node("UnitGrid"):
			var unit_grid = _player_area.get_node("UnitGrid")
			if unit_grid and "units" in unit_grid:
				for unit in unit_grid.units.values():
					if unit != null and unit.stats and unit.stats.health > 0:
						friendly_count += 1
	
	if friendly_count > 0:
		# Mark ability as used (stored in stats so it persists)
		stats.set_meta("moss_troll_ability_used", true)

		# Get the slot multiplier for this unit
		var multiplier = get_slot_multiplier()

		# Gain +1 health for each other friendly unit, multiplied by slot
		var health_bonus = friendly_count * multiplier
		stats.health += health_bonus

		# Update max health tracking to ensure it shows up correctly
		if stats.health > max_health_reached:
			max_health_reached = stats.health

		# Force update display
		set_stats(stats)

		# Show heal effect with heart icon and +number
		show_heal_effect(health_bonus)

		# Play buff sound effect
		if has_node("Buff"):
			$Buff.play()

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
	var health_per_ally = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "Setup Phase: Gain +%d health per unit (including self)." % health_per_ally
	elif stats.description:
		unit_description.text = stats.description
