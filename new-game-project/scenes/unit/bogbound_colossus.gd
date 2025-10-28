@tool
class_name BogboundColossusUnit
extends Unit

# Swamp Fortification: On played, gain +2 health for each adjacent ally.
# Then give all allies +1/+1 permanently. (Both effects scale with slot multiplier)
func on_played(player_area: PlayArea) -> void:
	if not player_area:
		return
	
	# Check if ability has already been used (stored in stats metadata for persistence)
	if stats and stats.has_meta("bogbound_ability_used"):
		return
	
	# Mark ability as used in stats metadata (persists across scene changes)
	if stats:
		stats.set_meta("bogbound_ability_used", true)

	# Get the slot multiplier for this Colossus
	var multiplier = get_slot_multiplier()

	# Phase 1: Count adjacent allies and gain health (scaled by slot)
	var adjacent_allies = _count_adjacent_allies(player_area)
	if adjacent_allies > 0:
		var health_bonus = adjacent_allies * 2 * multiplier
		stats.health += health_bonus
		set_stats(stats)
		# Show heal effect for health gain
		show_heal_effect(health_bonus)

	# Phase 2: Give all allies +1/+1 (scaled by slot)
	var buff_amount = 1 * multiplier
	var allies_buffed = 0
	if player_area and "unit_grid" in player_area:
		var unit_grid = player_area.unit_grid
		if unit_grid and "units" in unit_grid:
			for unit in unit_grid.units.values():
				if unit != null and unit != self and unit.stats and unit.stats.health > 0:
					# Give buff (scaled by slot)
					unit.stats.attack += buff_amount
					unit.stats.health += buff_amount
					unit.set_stats(unit.stats)
					# Show buff effect for both attack and health gain
					if unit.has_method("show_buff_effect"):
						unit.show_buff_effect(buff_amount, buff_amount)
					allies_buffed += 1
	
	if allies_buffed > 0:
		# Play buff sound effect
		if has_node("Buff"):
			$Buff.play()

func _count_adjacent_allies(player_area: PlayArea) -> int:
	# Find this Colossus's position
	var my_tile: Vector2i = Vector2i(-1, -1)
	if player_area and "unit_grid" in player_area:
		var unit_grid = player_area.unit_grid
		if unit_grid and "units" in unit_grid:
			for tile in unit_grid.units.keys():
				if unit_grid.units[tile] == self:
					my_tile = tile
					break
	
	if my_tile == Vector2i(-1, -1):
		return 0
	
	# Count adjacent allies (left and right)
	var adjacent_count = 0
	var offsets = [Vector2i(-1, 0), Vector2i(1, 0)]
	
	if player_area and "unit_grid" in player_area:
		var unit_grid = player_area.unit_grid
		if unit_grid and "units" in unit_grid:
			for offset in offsets:
				var adj_tile = my_tile + offset
				if unit_grid.units.has(adj_tile):
					var adj_unit = unit_grid.units[adj_tile]
					if adj_unit != null and adj_unit != self and adj_unit.stats and adj_unit.stats.health > 0:
						adjacent_count += 1
	
	return adjacent_count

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
	var health_per_adj = 2 * multiplier
	var ally_bonus = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "On Play: Gain +%d HP per adjacent ally. Give all allies +%d/+%d." % [health_per_adj, ally_bonus, ally_bonus]
	elif stats.description:
		unit_description.text = stats.description
