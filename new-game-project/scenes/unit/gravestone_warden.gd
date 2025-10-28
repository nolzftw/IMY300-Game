@tool
class_name GravestoneWardenUnit
extends Unit

# Guardian's Vigil: Adjacent allies take less damage from all sources (minimum 1) - scales with slot multiplier
func on_played(play_area: PlayArea) -> void:
	_update_vigil_aura(play_area)

func _update_vigil_aura(play_area: PlayArea) -> void:
	# Get the slot multiplier for this Warden
	var multiplier = get_slot_multiplier()
	var reduction_amount = 1 * multiplier

	# Find this Warden's tile
	var my_tile: Vector2i = Vector2i(-1, -1)
	for tile in play_area.unit_grid.units.keys():
		if play_area.unit_grid.units[tile] == self:
			my_tile = tile
			break

	if my_tile == Vector2i(-1, -1):
		return

	# Mark adjacent units as protected by this warden
	var offsets = [Vector2i(-1, 0), Vector2i(1, 0)]
	for offset in offsets:
		var adj_tile = my_tile + offset
		if play_area.unit_grid.units.has(adj_tile):
			var adj_unit = play_area.unit_grid.units[adj_tile]
			if adj_unit != null and adj_unit != self:
				# Add damage reduction metadata (scaled by slot)
				if not adj_unit.has_meta("damage_reduction"):
					adj_unit.set_meta("damage_reduction", 0)
				adj_unit.set_meta("damage_reduction", adj_unit.get_meta("damage_reduction") + reduction_amount)

				# Track which warden is protecting this unit and how much reduction it provides
				if not adj_unit.has_meta("protected_by_wardens"):
					adj_unit.set_meta("protected_by_wardens", {})
				adj_unit.get_meta("protected_by_wardens")[self] = reduction_amount
func on_removed_from_board(play_area: PlayArea) -> void:
	_remove_vigil_aura(play_area)

func _remove_vigil_aura(play_area: PlayArea) -> void:
	# Remove damage reduction from all units protected by this warden
	for tile in play_area.unit_grid.units.keys():
		var unit = play_area.unit_grid.units[tile]
		if unit != null and unit.has_meta("protected_by_wardens"):
			var wardens_dict = unit.get_meta("protected_by_wardens")
			if self in wardens_dict:
				# Get the reduction amount this warden was providing
				var reduction_amount = wardens_dict[self]
				wardens_dict.erase(self)

				# Reduce damage reduction by the amount this warden was providing
				var current_reduction = unit.get_meta("damage_reduction", 0)
				unit.set_meta("damage_reduction", max(0, current_reduction - reduction_amount))

				if wardens_dict.size() == 0:
					unit.remove_meta("protected_by_wardens")
				if unit.get_meta("damage_reduction", 0) <= 0:
					unit.remove_meta("damage_reduction")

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

	if multiplier > 1:
		unit_description.text = "Aura: Adjacent allies take %d less damage (min 1)." % reduction
	elif stats.description:
		unit_description.text = stats.description
