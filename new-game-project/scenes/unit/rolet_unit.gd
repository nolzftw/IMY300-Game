@tool
class_name RoletUnit
extends Unit

# Stone Inheritance: On death, give current health to a random friendly unit for this combat only (scales with slot multiplier)
func on_death(_killer_unit: Unit = null) -> void:
	# Find a random friendly unit to inherit the health
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if not forest_board:
		return

	var player_area = forest_board.get_node_or_null("PlayArea")
	if not player_area or not player_area.unit_grid:
		return

	# Find all living friendly units (excluding self)
	var friendly_units: Array = []
	for unit in player_area.unit_grid.units.values():
		if unit != null and unit != self and unit.stats and unit.stats.health > 0:
			friendly_units.append(unit)

	if friendly_units.size() == 0:
		return

	# Pick a random friendly unit
	var target = friendly_units[randi() % friendly_units.size()]

	# Get the slot multiplier for this Rolet
	var multiplier = get_slot_multiplier()

	# Calculate health to give (current health * multiplier)
	var health_to_give = stats.health * multiplier

	# Store original health if not already stored (for restoration after combat)
	if not target.stats.has_meta("rolet_original_health"):
		target.stats.set_meta("rolet_original_health", target.stats.health)

	# Give health temporarily
	target.stats.health += health_to_give
	target.set_stats(target.stats)

	# Show heal effect
	if target.has_method("show_heal_effect"):
		target.show_heal_effect(health_to_give)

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

	if multiplier > 1:
		unit_description.text = "On Death: Give %dx current health to a random ally." % multiplier
	elif stats.description:
		unit_description.text = stats.description

# Static function to reset Stone Inheritance effects after combat
static func reset_all_stone_inheritance(player_area: PlayArea):
	if not player_area:
		return

	for unit in player_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.has_meta("rolet_original_health"):
			var original_health = unit.stats.get_meta("rolet_original_health")
			unit.stats.health = original_health
			unit.stats.remove_meta("rolet_original_health")
			unit.set_stats(unit.stats)
