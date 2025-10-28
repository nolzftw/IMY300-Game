@tool
class_name FlameImpUnit
extends Unit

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
	var damage = 1 * multiplier

	if multiplier > 1:
		unit_description.text = "Setup Phase: Deal %d damage to a random enemy." % damage
	elif stats.description:
		unit_description.text = stats.description

# Flame Burst: At the start of combat, deal 1 damage to a random enemy
# Affected by slot multipliers - damage is multiplied by slot multiplier
func on_combat_start(enemy_area: PlayArea, _player_area: PlayArea = null) -> void:
	# Get the slot multiplier for this unit
	var multiplier = get_slot_multiplier()
	var damage = 1 * multiplier

	# Find all living enemy units
	var enemies: Array = []
	for unit in enemy_area.unit_grid.units.values():
		if unit != null and unit.stats and unit.stats.health > 0:
			enemies.append(unit)

	if enemies.size() > 0:
		# Pick a random enemy
		var target = enemies[randi() % enemies.size()]

		# Shoot fireball animation
		await _shoot_fireball(target)

		# Deal damage (multiplied by slot)
		_deal_damage_to_unit(target, damage)

func _deal_damage_to_unit(target: Unit, damage: int) -> void:
	if not target or not target.stats or target.stats.health <= 0:
		return
	
	# Check if target is a berserk boss (invulnerable to all damage)
	if target.stats.has_meta("is_berserk_boss") and target.stats.get_meta("is_berserk_boss"):
		return  # Boss is invulnerable, don't deal damage
	
	# Check for Coral Colossus immunity before applying damage
	damage = _apply_coral_aegis_immunity(target, damage)
	
	# Apply damage
	target.stats.health -= damage
	target.set_stats(target.stats)
	
	# Show damage popup
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if forest_board and forest_board.has_method("_show_damage_popup") and damage > 0:
		forest_board._show_damage_popup(target, damage)
	
	# Update display if the method exists
	if target.has_method("_update_health_display"):
		target._update_health_display()
	
	# If unit died, queue death handling for next frame to avoid conflicts
	if target.stats.health <= 0:
		call_deferred("_handle_unit_death_safely", target)

func _handle_unit_death_safely(dead_unit: Unit) -> void:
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

func _shoot_fireball(target: Unit) -> void:
	"""Animate a fireball shooting from this unit to the target"""
	if not target or not is_instance_valid(target):
		return

	# Play fireball sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/units/attacks/imp_shoot.mp3")
	add_child(sound)
	sound.volume_db = -20.0
	sound.play()
	sound.finished.connect(func(): sound.queue_free())

	# Create fireball animated sprite
	var fireball = AnimatedSprite2D.new()

	# Get the sprite frames from the existing fireball node in the scene
	if has_node("fireball"):
		fireball.sprite_frames = $fireball.sprite_frames

	fireball.centered = true
	fireball.scale = Vector2(4.0, 4.0)  # Much bigger fireball
	fireball.z_index = 150  # Above units

	# Play the fireball animation
	fireball.play("default")

	# Get starting position (from this unit's skin center)
	var start_pos = global_position
	if has_node("Skin"):
		start_pos = $Skin.global_position

	# Get target position (target unit's skin center)
	var target_pos = target.global_position
	if target.has_node("Skin"):
		target_pos = target.get_node("Skin").global_position

	# Add to scene at starting position
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if forest_board:
		forest_board.add_child(fireball)
		fireball.global_position = start_pos

		# Calculate angle to target
		var direction = (target_pos - start_pos).normalized()
		var angle = direction.angle()
		fireball.rotation = angle

		# Animate fireball flying to target
		var tween = create_tween()
		tween.tween_property(fireball, "global_position", target_pos, 0.3).set_trans(Tween.TRANS_LINEAR)

		# Wait for fireball to reach target
		await tween.finished

		# Remove fireball
		if is_instance_valid(fireball):
			fireball.queue_free()
