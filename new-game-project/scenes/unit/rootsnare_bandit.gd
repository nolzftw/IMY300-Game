@tool
class_name RootsnareBanditUnit
extends Unit

# Growing Snare: When played, all other allied units gain health permanently (scales with slot multiplier)
func on_played(play_area: PlayArea) -> void:
	if stats.buff_used:
		return

	# Get the slot multiplier for this Bandit
	var multiplier = get_slot_multiplier()
	var health_bonus = 1 * multiplier

	var allies_buffed = 0

	# Find all other allied units and buff their health
	for unit in play_area.unit_grid.units.values():
		if unit != null and unit != self and unit.stats:
			# Give health (scaled by slot)
			unit.stats.health += health_bonus
			unit.set_stats(unit.stats)
			# Show heal effect for health gain
			if unit.has_method("show_heal_effect"):
				unit.show_heal_effect(health_bonus)
			allies_buffed += 1

	if allies_buffed > 0:
		stats.buff_used = true

		# Play buff sound effect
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
	var health_bonus = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "On Play: All other allies gain +%d health permanently." % health_bonus
	elif stats.description:
		unit_description.text = stats.description
