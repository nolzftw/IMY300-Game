@tool
class_name AshwraithUnit
extends Unit

# Infernal Harvest: Each time any unit dies this combat, gain attack permanently (scales with slot multiplier)
func on_played(_play_area: PlayArea) -> void:
	if stats.buff_used:
		return


# Called whenever a friendly unit dies - this is where the harvest happens
func on_friendly_unit_death():
	if stats and stats.has_meta("infernal_harvest_active"):
		# Get the slot multiplier for this Ashwraith
		var multiplier = get_slot_multiplier()
		var attack_bonus = 1 * multiplier

		stats.attack += attack_bonus
		set_stats(stats)
		# Show attack buff effect
		show_buff_effect(attack_bonus, 0)

		# Play harvest sound effect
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
	var bonus = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "Gain +%d attack when friendly units die this combat." % bonus
	elif stats.description:
		unit_description.text = stats.description

# Static function to reset Infernal Harvest after combat
static func reset_all_infernal_harvest(play_area: PlayArea):
	for unit in play_area.unit_grid.units.values():
		if unit != null and unit.stats.has_meta("infernal_harvest_active"):
			unit.stats.remove_meta("infernal_harvest_active")
