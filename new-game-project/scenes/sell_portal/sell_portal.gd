class_name SellPortal
extends Area2D

@export var unit_pool: UnitPool
@export var player_stats: PlayerStats

@onready var gold: HBoxContainer = %Gold
@onready var gold_label: Label = %GoldLabel

var current_unit: Unit
var enabled = true

func _ready() -> void:
	# Only setup if we're actually in the tree
	if is_inside_tree():
		call_deferred("_setup_existing_units")
	
	# Connect to new units that might be spawned
	var tree = get_tree()
	if tree and is_inside_tree():
		tree.node_added.connect(_on_node_added)

func set_enabled(is_enabled: bool) -> void:
	enabled = is_enabled

func _setup_existing_units() -> void:
	# Double check we're still in the tree and valid
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	var tree = get_tree()
	if not tree or not is_instance_valid(tree):
		return
	
	# Safely get units with null check
	var units = tree.get_nodes_in_group("units")
	if units == null or units.size() == 0:
		return
	
	for unit: Unit in units:
		if unit and is_instance_valid(unit):
			call_deferred("setup_unit", unit)

func _on_node_added(node: Node) -> void:
	# Auto-setup new units that are added to the scene
	if node.is_in_group("units") and node is Unit:
		call_deferred("setup_unit", node as Unit)

func setup_unit(unit: Unit) -> void:
	# Safety checks - make sure everything is still valid
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not unit or not is_instance_valid(unit):
		return
	if not unit.drag_and_drop or not is_instance_valid(unit.drag_and_drop):
		return
	
	# Disconnect first to avoid duplicate connections
	if unit.drag_and_drop.dropped.is_connected(_on_unit_dropped):
		unit.drag_and_drop.dropped.disconnect(_on_unit_dropped)
	
	# Connect the signal with the unit bound
	unit.drag_and_drop.dropped.connect(_on_unit_dropped.bind(unit))

signal unit_sold(unit: Unit)

func _sell_unit(unit: Unit) -> void:
	$Sell.play()
	if not enabled:
		return

	# Check if unit was on the board before selling
	var was_on_board = false
	if unit.get_parent() and unit.get_parent().has_method("remove_unit"):
		var grid = unit.get_parent()
		# Check if this grid is part of a PlayArea with area_type "board"
		if grid.get_parent() and grid.get_parent() is PlayArea:
			var play_area = grid.get_parent() as PlayArea
			if play_area.area_type == "board":
				was_on_board = true

	# Check tokens before selling
	var tokens_before = player_stats.tokens

	var sale_amount: int = max(1, unit.stats.gold_cost - 1)
	player_stats.tokens += sale_amount
	player_stats.changed.emit() # Notify listeners about the token change

	# Check if we went from 0 to 1+ tokens and trigger auto-reroll
	if tokens_before == 0 and player_stats.tokens >= 1:
		# Find shop container and trigger auto-reroll
		var root_scene = get_tree().get_current_scene()
		if root_scene:
			var shop_container = root_scene.find_child("ShopContainer", true, false)
			if shop_container and shop_container.has_method("_check_and_auto_reroll"):
				# Wait for unit to be removed, then auto-reroll
				await get_tree().create_timer(0.1).timeout
				shop_container._check_and_auto_reroll()

	var restored_stats = _build_restored_stats(unit.stats)
	if restored_stats:
		unit_pool.add_unit(restored_stats)

	# Remove unit from grid if it's in one
	if unit.get_parent() and unit.get_parent().has_method("remove_unit"):
		var grid = unit.get_parent()
		for tile in grid.units.keys():
			if grid.units[tile] == unit:
				grid.remove_unit(tile)
				break

	# Emit signal for tutorial advancement
	unit_sold.emit(unit)

	unit.queue_free()

	# Update family display if unit was sold from the board
	if was_on_board:
		_update_board_family_display()

func _on_unit_dropped(_starting_position: Vector2, unit: Unit) -> void:
	if not enabled:
		return

	# Prevent selling units that haven't been purchased yet (still in shop)
	if unit and unit.has_meta("is_shop_unit") and unit.get_meta("is_shop_unit") == true:
		return  # Can't sell shop units before buying them

	if unit and _is_unit_over_portal(unit):
		_sell_unit(unit)

func _is_unit_over_portal(unit: Unit) -> bool:
	"""Check if a unit is physically over the sell portal"""
	if not unit or not is_instance_valid(unit):
		return false
	
	# Check if unit's position overlaps with this Area2D
	var overlapping_areas = get_overlapping_areas()
	if unit in overlapping_areas:
		return true
	
	# Fallback: check if unit's global position is within portal bounds
	var portal_rect = Rect2(global_position - Vector2(50, 50), Vector2(100, 100))
	return portal_rect.has_point(unit.global_position)

func _on_area_entered(unit: Unit) -> void:
	if not enabled:
		return

	current_unit = unit
	
	# Trigger gold pulse if player has less than 4 gold
	if unit and unit.stats and player_stats.tokens < 4:
		var sale_amount: int = max(1, unit.stats.gold_cost - 1)
		_trigger_gold_pulse(sale_amount)
	
	# Don't show gold value popup
	# if unit and unit.stats:
	# 	gold_label.text = str(unit.stats.gold_cost)
	# 	gold.show()

func _on_area_exited(unit: Unit) -> void:
	if unit and unit == current_unit:
		current_unit = null
		
	# Stop gold pulse when unit leaves sell portal
	_stop_gold_pulse()

	# gold.hide()

func _trigger_gold_pulse(amount: int) -> void:
	"""Find the GoldDisplay and trigger pulse animation"""
	var root_scene = get_tree().get_current_scene()
	if not root_scene:
		return
	
	# Find the GoldDisplay (it's under ShopContainer)
	var gold_display = root_scene.find_child("GoldDisplay", true, false)
	if gold_display and gold_display.has_method("start_gold_pulse"):
		gold_display.start_gold_pulse(amount)

func _stop_gold_pulse() -> void:
	"""Find the GoldDisplay and stop pulse animation"""
	var root_scene = get_tree().get_current_scene()
	if not root_scene:
		return
	
	# Find the GoldDisplay (it's under ShopContainer)
	var gold_display = root_scene.find_child("GoldDisplay", true, false)
	if gold_display and gold_display.has_method("stop_gold_pulse"):
		gold_display.stop_gold_pulse()

func _update_board_family_display() -> void:
	"""Update family display for remaining board units after selling"""
	var root_scene = get_tree().get_current_scene()
	if not root_scene:
		return

	# Find the board area
	var board_area = root_scene.find_child("PlayArea", true, false)
	if not board_area or not board_area is PlayArea:
		return

	if board_area.area_type != "board":
		return

	# Collect remaining living units on the board
	var board_units = []
	if board_area.unit_grid:
		for unit in board_area.unit_grid.units.values():
			if unit and unit.stats and unit.stats.health > 0:
				board_units.append(unit)

	# Update family bonuses
	GameState.apply_family_bonuses_to_board(board_units)

func _build_restored_stats(stats: UnitStats) -> UnitStats:
	if not stats:
		return null
	
	var template: UnitStats = null
	var unit_pool: UnitPool = GameState.get_unit_pool()
	if unit_pool:
		for available in unit_pool.available_units:
			if available and available.name == stats.name:
				template = available
				break

	var clean_stats: UnitStats = (template if template else stats).duplicate()

	if clean_stats.has_method("initialize_base_stats"):
		clean_stats.initialize_base_stats()

	if "base_attack" in clean_stats:
		clean_stats.attack = clean_stats.base_attack
	if "base_health" in clean_stats:
		clean_stats.health = clean_stats.base_health

	if "buff_used" in clean_stats:
		clean_stats.buff_used = false

	var meta_whitelist := PackedStringArray(["slot1_base", "slot2_base"])
	for meta_key in clean_stats.get_meta_list():
		if meta_key not in meta_whitelist:
			clean_stats.remove_meta(meta_key)

	return clean_stats
