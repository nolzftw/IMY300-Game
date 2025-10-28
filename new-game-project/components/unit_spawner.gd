class_name UnitSpawner
extends Node

signal unit_spawned(unit: Unit)

const UNIT = preload("res://scenes/unit/unit.tscn")

@export var hand_area: PlayArea
@export var board_area: PlayArea  # Add board area for combined units
@export var spawn_combined_to_board: bool = false  # Flag to control spawn location


signal hand_full_changed(is_full: bool)

func _ready() -> void:
	if hand_area and hand_area.unit_grid:
		hand_area.unit_grid.unit_grid_changed.connect(_on_hand_grid_changed)
		_on_hand_grid_changed() # Initial check

func _on_hand_grid_changed() -> void:
	if not hand_area or not hand_area.unit_grid:
		return
	var full = hand_area.unit_grid.is_grid_full()
	hand_full_changed.emit(full)

func _get_first_available_area() -> PlayArea:
	# If spawning combined units to board, check board first
	if spawn_combined_to_board and board_area and board_area.unit_grid and not board_area.unit_grid.is_grid_full():
		return board_area
	
	# Otherwise use hand area
	if hand_area and hand_area.unit_grid and not hand_area.unit_grid.is_grid_full():
		return hand_area
	
	return null

func spawn_unit(unit: UnitStats, force_board: bool = false) -> Unit:
	var area: PlayArea = null
	
	# If force_board is true, try to spawn on board first
	if force_board and board_area and board_area.unit_grid and not board_area.unit_grid.is_grid_full():
		area = board_area
	else:
		area = _get_first_available_area()
	
	if area == null:
		push_warning("UnitSpawner: No available area to spawn unit "+ (unit.name if unit else "<nil>"))
		return null
	
	var unit_scene := unit.unit_scene if unit.unit_scene else UNIT
	var new_unit := unit_scene.instantiate()
	
	if new_unit == null:
		push_error("UnitSpawner: Failed to instantiate unit scene for " + (unit.name if unit else "<nil>"))
		return null
	
	var tile := area.unit_grid.get_first_empty_tile()
	new_unit.add_to_group("units")
	area.unit_grid.add_child(new_unit)
	area.unit_grid.add_unit(tile, new_unit)
	new_unit.global_position = area.get_global_from_tile(tile)
	# ...existing code...
	
	# Ensure base stats are initialized before duplicating
	unit.initialize_base_stats()

	# Duplicate the stats preserving metadata (for combined units)
	var duplicated_stats = unit.duplicate_with_metadata() if unit.has_method("duplicate_with_metadata") else unit.duplicate()

	# Ensure duplicated stats are valid
	if duplicated_stats.attack == null:
		duplicated_stats.attack = unit.attack
	if duplicated_stats.health == null:
		duplicated_stats.health = unit.health

	# Reset buff_used flag for freshly spawned units
	# This ensures rats and other on-played abilities work every time you buy them
	duplicated_stats.buff_used = false

	new_unit.stats = duplicated_stats
	unit_spawned.emit(new_unit)
	return new_unit
