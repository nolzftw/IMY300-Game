@tool
class_name SpectreUnit
extends Unit

# Soul Drain: When this unit kills an enemy, gain +1/+1 permanently
# Multiplied by slot multiplier
func on_kill(_killed_unit: Unit) -> void:
	# Get the slot multiplier for this unit
	var multiplier = get_slot_multiplier()

	# Gain +1/+1 per kill, multiplied by slot
	var bonus = 1 * multiplier
	stats.attack += bonus
	stats.health += bonus

	# Show buff effect for both attack and health gain
	show_buff_effect(bonus, bonus)

	# Update max_health_reached to include the new health bonus
	if stats.health > max_health_reached:
		max_health_reached = stats.health
	
	# Store the soul count in a custom property to persist through save/load
	if not stats.has_meta("souls_drained"):
		stats.set_meta("souls_drained", 0)
	var souls = stats.get_meta("souls_drained") + 1
	stats.set_meta("souls_drained", souls)
	

	
	# Mark the resource as changed to ensure it saves properly
	stats.changed.emit()
	
	# Don't call set_stats() to avoid potential conflicts
	# Just update the display directly
	if unit_atk and unit_hp:
		update_stat_display_attack(unit_atk, stats.attack, base_attack)
		update_stat_display_health(unit_hp, stats.health, base_health, stats.health)
	


func _ready() -> void:
	$Gem.play("Gem")
	super._ready()
	call_deferred("_update_description")
	if stats:
		# Restore soul drain bonuses when spawned
		if stats.has_meta("souls_drained"):
			var _souls = stats.get_meta("souls_drained")
			# The stats should already have the bonuses from previous soul drains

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
		unit_description.text = "On Kill: Gain +%d/+%d permanently." % [bonus, bonus]
	elif stats.description:
		unit_description.text = stats.description
