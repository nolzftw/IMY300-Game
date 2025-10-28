@tool
class_name ThunderColossusUnit
extends Unit

# Grant adjacent allies a shield at combat start
func on_combat_start(target_area: PlayArea, friendly_area: PlayArea) -> void:
	"""Grant adjacent allies a shield that absorbs damage"""
	var multiplier = get_slot_multiplier()
	var shield_amount = 2 * multiplier

	# Find this unit's position in friendly_area
	var my_tile: Vector2i = Vector2i(-1, -1)
	for tile in friendly_area.unit_grid.units.keys():
		if friendly_area.unit_grid.units[tile] == self:
			my_tile = tile
			break

	if my_tile == Vector2i(-1, -1):
		return

	# Check horizontally adjacent tiles (left, right)
	var adjacent_offsets = [
		Vector2i(-1, 0),  # Left
		Vector2i(1, 0)    # Right
	]

	for offset in adjacent_offsets:
		var adj_tile = my_tile + offset
		if friendly_area.unit_grid.units.has(adj_tile):
			var adj_unit = friendly_area.unit_grid.units[adj_tile]
			if adj_unit and adj_unit != self and adj_unit.stats:
				# Grant shield to adjacent ally
				adj_unit.set_meta("thunder_shield", shield_amount)
				
				# Start pulsing the icon to show active shield
				adj_unit.call("_start_ability_icon_pulse")
				
				# Show shield effect using the base method (same as Magma Sentinel)
				if adj_unit.has_method("show_shield_effect"):
					adj_unit.show_shield_effect()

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
	var shield_amount = 2 * multiplier

	if multiplier > 1:
		unit_description.text = "Setup Phase: Grant adjacent allies a shield that absorbs %d damage." % shield_amount
	elif stats.description:
		unit_description.text = stats.description
