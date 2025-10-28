@tool
class_name TempestSirenUnit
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

	if multiplier > 1:
		unit_description.text = "Setup Phase: Stun the enemy for %d turns." % multiplier
	elif stats.description:
		unit_description.text = stats.description

# Combat start: Stun the enemy for X turns based on slot
func on_combat_start(enemy_area: PlayArea, friendly_area: PlayArea) -> void:
	"""Throw trident at enemy portrait to stun them"""
	var multiplier = get_slot_multiplier()
	var stun_duration = multiplier  # 1, 2, or 3 turns based on slot

	# Show trident animation
	await _show_trident_animation(enemy_area)

	# Apply stun to opponent (via forestboard)
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if not forest_board:
		return

	var is_player_unit = false
	if friendly_area:
		is_player_unit = (friendly_area == forest_board.player_area)
	else:
		if forest_board.player_area and self in forest_board.player_area.unit_grid.units.values():
			is_player_unit = true

	if is_player_unit:
		if forest_board.has_method("apply_enemy_stun"):
			forest_board.apply_enemy_stun(stun_duration)
	else:
		if forest_board.has_method("apply_player_stun"):
			forest_board.apply_player_stun(stun_duration)
		elif forest_board.has_method("apply_enemy_stun"):
			forest_board.apply_enemy_stun(stun_duration)

func _show_trident_animation(target_area: PlayArea) -> void:
	"""Show spear throwing animation - rapid fire at all enemy units"""
	# Play harpy spear sound effect
	var sound = AudioStreamPlayer.new()
	sound.stream = load("res://assets/sfx/harpy_spear.mp3")
	add_child(sound)
	sound.play()
	
	# Get all enemy units
	var forest_board = get_tree().get_first_node_in_group("forestboard")
	if not forest_board:
		await get_tree().create_timer(1.0).timeout
		if is_instance_valid(sound):
			sound.queue_free()
		return
	
	if not target_area or not target_area.unit_grid:
		await get_tree().create_timer(1.0).timeout
		if is_instance_valid(sound):
			sound.queue_free()
		return
	
	# Collect all enemy units
	var enemies = []
	for unit in target_area.unit_grid.units.values():
		if unit and unit.stats and unit.stats.health > 0:
			enemies.append(unit)
	
	# Rapid fire spears at each enemy (machine gun style)
	for enemy in enemies:
		_shoot_spear_at_target(enemy)
		await get_tree().create_timer(0.1).timeout  # Short delay between shots for machine gun effect
	
	# Wait for last spear to finish
	await get_tree().create_timer(0.3).timeout
	
	# Clean up sound
	if is_instance_valid(sound):
		sound.queue_free()

func _shoot_spear_at_target(target: Unit) -> void:
	"""Shoot a single spear at the target"""
	if not target or not is_instance_valid(target):
		return
	
	# Create spear sprite
	var spear = Sprite2D.new()
	spear.texture = load("res://assets/animations/spear.png")
	spear.centered = true
	spear.scale = Vector2(6.0, 6.0)  # Bigger spear
	spear.z_index = 150  # Above units
	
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
		forest_board.add_child(spear)
		spear.global_position = start_pos
		
		# Calculate angle to target and rotate spear
		# The spear PNG is facing 45 degrees left, so we need to rotate it 90 degrees (45 right from upright)
		var direction = (target_pos - start_pos).normalized()
		var angle = direction.angle()
		spear.rotation = angle + deg_to_rad(90)  # Rotate 90 degrees to compensate for initial -45 degree angle
		
		# Animate spear flying to target
		var tween = create_tween()
		tween.tween_property(spear, "global_position", target_pos, 0.25).set_trans(Tween.TRANS_LINEAR)
		
		# Wait for spear to reach target
		await tween.finished
		
		# Remove spear
		if is_instance_valid(spear):
			spear.queue_free()
