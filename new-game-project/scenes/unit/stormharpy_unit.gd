@tool
class_name StormHarpyUnit
extends Unit

var overkill_damage: int = 0  # Track overkill damage from this unit's attacks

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

	if multiplier > 1:
		unit_description.text = "Overkill: Excess damage chains to adjacent enemies."
	elif stats.description:
		unit_description.text = stats.description

# Called by forestboard when this unit attacks and kills an enemy with overkill damage
func apply_overkill_damage(killed_unit: Unit, overkill_amount: int, enemy_area: PlayArea) -> void:
	"""Chain overkill damage to a horizontally adjacent enemy"""
	if overkill_amount <= 0:
		return

	# Find killed unit's tile position
	var killed_tile: Vector2i = Vector2i(-1, -1)
	for tile in enemy_area.unit_grid.units.keys():
		if enemy_area.unit_grid.units[tile] == killed_unit:
			killed_tile = tile
			break

	if killed_tile == Vector2i(-1, -1):
		return

	# Find horizontally adjacent enemies (left and right only)
	var adjacent_tiles = [
		killed_tile + Vector2i(-1, 0),  # Left
		killed_tile + Vector2i(1, 0)    # Right
	]

	var valid_targets = []
	for adj_tile in adjacent_tiles:
		if enemy_area.unit_grid.units.has(adj_tile):
			var adj_unit = enemy_area.unit_grid.units[adj_tile]
			if adj_unit and adj_unit != killed_unit and adj_unit.stats and adj_unit.stats.health > 0:
				valid_targets.append(adj_unit)

	if valid_targets.size() == 0:
		return

	# Pick a random adjacent target if multiple exist
	var target = valid_targets[randi() % valid_targets.size()]

	# Show lightning animation on the target
	await _show_lightning_effect(target)

	# Apply overkill damage
	target.stats.health -= overkill_amount
	if target.stats.health < 0:
		target.stats.health = 0

	# Update the target's display
	target.set_stats(target.stats)

	# Show damage popup on the chained target
	_show_chain_damage_popup(target, overkill_amount)
	# Handle death if unit died
	if target.stats.health <= 0:
		var forest_board = get_tree().get_first_node_in_group("forestboard")
		if forest_board and forest_board.has_method("_handle_unit_death"):
			forest_board.call_deferred("_handle_unit_death", target, self)

func _show_lightning_effect(target: Unit) -> void:
	"""Show lightning animation on the target unit"""
	# Play lightning sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/units/attacks/rotshroud_effect.mp3")
	add_child(sound)
	sound.volume_db = -10
	sound.play()
	sound.finished.connect(func(): sound.queue_free())
	
	# Duplicate the lightning sprite
	var lightning = $lightning.duplicate()
	lightning.visible = true
	lightning.z_index = 150

	# Add it to the target unit
	target.add_child(lightning)

	# Position it at the center of the target card
	lightning.position = Vector2(100, 150)

	# Make it much larger
	lightning.scale = Vector2(8.0, 8.0)

	# Play the animation faster (speed up the frame rate)
	lightning.speed_scale = 4.0
	lightning.play("default")

	# Wait for animation to complete
	await get_tree().create_timer(0.5).timeout

	# Clean up
	lightning.queue_free()

func _show_chain_damage_popup(target: Unit, damage: int) -> void:
	"""Show a damage popup on the chained target"""
	# Find the forestboard to call its damage popup function
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if forest_board and forest_board.has_method("_show_damage_popup"):
		forest_board._show_damage_popup(target, damage)
