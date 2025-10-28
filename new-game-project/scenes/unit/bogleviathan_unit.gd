@tool
class_name BogLeviathanUnit
extends Unit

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
	var damage = 4 * multiplier

	if multiplier > 1:
		unit_description.text = "On Death: Deal %d damage to all enemies." % damage
	elif stats.description:
		unit_description.text = stats.description

# Swamp Vengeance: When this dies, deal damage to all enemy units (scales with slot multiplier)
func on_death(_killer_unit: Unit = null) -> void:
	# Get the slot multiplier for this Leviathan
	var multiplier = get_slot_multiplier()
	var damage = 4 * multiplier

	# Find the ForestBoard to handle damage
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if not forest_board:
		# Fallback: try to find it by type
		forest_board = get_node("/root").find_children("*", "ForestBoard", true, false)
		if forest_board.size() > 0:
			forest_board = forest_board[0]
		else:
			forest_board = null

	if not forest_board:
		return

	# Get enemy area
	var enemy_area = null
	if forest_board.has_method("get_enemy_area"):
		enemy_area = forest_board.get_enemy_area()
	else:
		# Try to find enemy area
		enemy_area = get_tree().get_first_node_in_group("enemy_area")
		if not enemy_area:
			var play_areas = get_tree().get_nodes_in_group("play_areas")
			for area in play_areas:
				if area.name.to_lower().contains("enemy"):
					enemy_area = area
					break

	if not enemy_area:
		return

	# Deal damage to all enemies
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.health > 0:
			# Check if target is a berserk boss (invulnerable to all damage)
			if unit.stats.has_meta("is_berserk_boss") and unit.stats.get_meta("is_berserk_boss"):
				continue  # Boss is invulnerable, skip

			# Apply damage directly
			unit.stats.health -= damage

			# Check for Submerge ability (Drownfang Raider buff)
			if unit.stats.health <= 0 and unit.stats.has_meta("submerge_active"):
				# Submerge saves the unit at 1 HP (one-time use)
				unit.stats.remove_meta("submerge_active")
				unit.stats.health = 1

				# Show Drownfang icon animation
				if unit.has_method("show_submerge_effect"):
					unit.show_submerge_effect()

			unit.set_stats(unit.stats)

			# If unit died, handle death properly
			if unit.stats.health <= 0:
				if forest_board.has_method("_handle_unit_death"):
					forest_board._handle_unit_death(unit, null)
