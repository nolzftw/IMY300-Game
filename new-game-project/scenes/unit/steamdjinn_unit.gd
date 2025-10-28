@tool
class_name SteamDjinnUnit
extends Unit

# Steam Cleave: When attacking, also deal damage to additional adjacent enemies (scales with slot multiplier)

var _setup_attempts: int = 0
const MAX_SETUP_ATTEMPTS: int = 10

func _ready() -> void:
	super._ready()
	call_deferred("_update_description")
	# Mark this unit as having steam cleave ability
	call_deferred("_setup_cleave_metadata")

func _setup_cleave_metadata():
	# Wait for stats to be properly set, then add metadata
	if stats:
		stats.set_meta("has_steam_cleave", true)
		_setup_attempts = 0
	elif _setup_attempts < MAX_SETUP_ATTEMPTS:
		# Try again next frame if stats aren't ready (with limit to prevent infinite loop)
		_setup_attempts += 1
		call_deferred("_setup_cleave_metadata")

func _check_stats_later():
	if stats:
		stats.set_meta("has_steam_cleave", true)

# Override set_stats to ensure metadata persists
func set_stats(new_stats: Resource) -> void:
	super.set_stats(new_stats)
	# Re-apply the steam cleave metadata after stats are set
	if stats:
		stats.set_meta("has_steam_cleave", true)
	if is_node_ready():
		call_deferred("_update_description")

func _update_description() -> void:
	if not stats:
		return

	# Safely get unit_description node (might not be ready in editor)
	if not stats or not unit_description or not is_instance_valid(unit_description):
		return

	var multiplier = get_slot_multiplier()

	if multiplier > 1:
		unit_description.text = "When attacking: Cleave %d adjacent enemies." % multiplier
	elif stats.description:
		unit_description.text = stats.description

# Apply cleave damage to adjacent enemies after primary combat
func apply_cleave_damage(primary_target: Unit, target_play_area: PlayArea) -> void:
	if not primary_target or not primary_target.stats or not target_play_area:
		return

	# Get the slot multiplier for this Steam Djinn
	var multiplier = get_slot_multiplier()
	var num_targets = multiplier

	# Find adjacent enemies to the primary target for cleave damage
	var cleave_targets = _find_adjacent_enemies(primary_target, target_play_area)

	if cleave_targets.size() > 0:
		# Shuffle to get random targets
		cleave_targets.shuffle()

		# Cleave up to 'multiplier' adjacent enemies
		var targets_to_hit = mini(num_targets, cleave_targets.size())
		for i in range(targets_to_hit):
			var cleave_target = cleave_targets[i]
			# Deal cleave damage (same as this unit's attack)
			_deal_cleave_damage(cleave_target, stats.attack)

func _find_adjacent_enemies(primary_target: Unit, play_area: PlayArea) -> Array:
	var adjacent_enemies: Array = []
	
	if not play_area or not play_area.unit_grid:
		return adjacent_enemies
	
	# Find the primary target's position
	var target_position = Vector2i(-1, -1)
	for pos in play_area.unit_grid.units:
		if play_area.unit_grid.units[pos] == primary_target:
			target_position = pos
			break
	
	if target_position == Vector2i(-1, -1):
		return adjacent_enemies
	# Check adjacent positions (8 directions)
	var adjacent_positions = [
		Vector2i(target_position.x - 1, target_position.y - 1),
		Vector2i(target_position.x, target_position.y - 1),
		Vector2i(target_position.x + 1, target_position.y - 1),
		Vector2i(target_position.x - 1, target_position.y),
		Vector2i(target_position.x + 1, target_position.y),
		Vector2i(target_position.x - 1, target_position.y + 1),
		Vector2i(target_position.x, target_position.y + 1),
		Vector2i(target_position.x + 1, target_position.y + 1)
	]
	
	for pos in adjacent_positions:
		if play_area.unit_grid.units.has(pos):
			var unit = play_area.unit_grid.units[pos]
			if unit and unit != primary_target and unit.stats and unit.stats.health > 0:
				adjacent_enemies.append(unit)
	return adjacent_enemies

func _deal_cleave_damage(target: Unit, damage: int) -> void:
	if not target or not target.stats or target.stats.health <= 0:
		return

	# Check if target is a berserk boss (invulnerable to all damage)
	if target.stats.has_meta("is_berserk_boss") and target.stats.get_meta("is_berserk_boss"):
		return

	# Check for Coral Colossus immunity before applying cleave damage
	damage = _apply_coral_aegis_immunity(target, damage)

	# Apply cleave damage if not negated by immunity
	if damage > 0:
		target.stats.health -= damage
		target.set_stats(target.stats)

		# Show damage popup
		var forest_board = get_tree().get_first_node_in_group("forestboard")
		if forest_board and forest_board.has_method("_show_damage_popup"):
			forest_board._show_damage_popup(target, damage)

		# Update display if the method exists
		if target.has_method("_update_health_display"):
			target._update_health_display()
		# If unit died from cleave, queue death handling for next frame
		if target.stats.health <= 0:
			forest_board = get_tree().get_first_node_in_group("forestboard")
			if forest_board and forest_board.has_method("_handle_unit_death"):
				forest_board.call_deferred("_handle_unit_death", target, self)

func _handle_cleave_death_safely(dead_unit: Unit) -> void:
	if not dead_unit or not is_instance_valid(dead_unit):
		return
	# Find the ForestBoard to handle unit death properly
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if not forest_board:
		# Fallback: try to find it by type
		forest_board = get_node("/root").find_children("*", "ForestBoard", true, false)
		if forest_board.size() > 0:
			forest_board = forest_board[0]
		else:
			forest_board = null
	
	if forest_board and forest_board.has_method("_handle_unit_death"):
		forest_board._handle_unit_death(dead_unit, self)

# Apply Coral Colossus immunity to damage calculation
func _apply_coral_aegis_immunity(unit: Unit, damage: int) -> int:
	if not unit or not unit.stats:
		return damage
	
	# Check if this unit has first damage immunity and hasn't used it yet
	if unit.stats.has_meta("coral_first_damage_immunity"):
		unit.stats.remove_meta("coral_first_damage_immunity")
		if unit.has_method("show_shield_effect"):
			unit.show_shield_effect()
		return 0
	
	# Normal damage
	return damage
