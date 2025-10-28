@tool
class_name GolemUnit
extends Unit

var buffed_units: Array = []
var is_applying_aura: bool = false  # Guard to prevent recursive aura application


func _ready() -> void:
	$Gem.play("Gem")

	super._ready()
	call_deferred("_update_description")
	# Clean up when this node exits the scene tree
	tree_exiting.connect(_cleanup_on_exit)

# Override set_stats to update description and auto-apply aura when placed
func set_stats(value: Resource) -> void:
	super.set_stats(value)
	if is_node_ready():
		call_deferred("_update_description")

	# Auto-apply aura when stats are set (during loading or updates)
	# Only if we're not already in the middle of applying aura (prevent infinite loop)
	if not is_applying_aura:
		call_deferred("_try_auto_apply_aura")

func _update_description() -> void:
	if not stats or not unit_description or not is_instance_valid(unit_description):
		return

	var multiplier = get_slot_multiplier()
	var bonus = 2 * multiplier

	if multiplier > 1:
		unit_description.text = "Aura: Adjacent allies get +%d/+%d." % [bonus, bonus]
	elif stats.description:
		unit_description.text = stats.description

func _cleanup_on_exit():
	"""Clean up all aura effects when this Golem is removed from the scene"""
	_remove_aura()

func _try_auto_apply_aura():
	"""Try to auto-apply aura if conditions are right"""
	if not stats:
		return
	
	# Try to find the play area by walking up the parent tree
	var current_parent = get_parent()
	var play_area = null
	
	# Look for a PlayArea in the parent hierarchy
	while current_parent != null:
		if current_parent.has_method("get_tile_from_global") and current_parent.has_method("is_tile_in_bounds"):
			play_area = current_parent
			break
		current_parent = current_parent.get_parent()
	
	if play_area:
		# Check if this is a board area (not hand area or shop area)
		var is_board_area = true
		if play_area.has_method("get") and play_area.get("area_type") == "hand":
			is_board_area = false
		elif play_area.name.to_lower().contains("hand"):
			is_board_area = false
		elif play_area.name.to_lower().contains("shop"):
			is_board_area = false
		# Also check if the parent is a ShopContainer
		elif play_area.get_parent() and play_area.get_parent().name.to_lower().contains("shop"):
			is_board_area = false

		if is_board_area:
			update_aura(play_area)

func update_aura(play_area: PlayArea, show_animation: bool = false) -> void:
	# Set guard to prevent recursive calls
	is_applying_aura = true

	# Always remove existing aura first to prevent double-buffing
	_remove_aura()

	# Find this Golem's tile
	var my_tile: Vector2i = Vector2i(-1, -1)
	for tile in play_area.unit_grid.units.keys():
		if play_area.unit_grid.units[tile] == self:
			my_tile = tile
			break
	if my_tile == Vector2i(-1, -1):
		is_applying_aura = false
		return

	# Buff only adjacent units (not self)
	var offsets = [
		Vector2i(-1, 0), Vector2i(1, 0)
	]
	for offset in offsets:
		var adj_tile = my_tile + offset
		if play_area.unit_grid.units.has(adj_tile):
			var adj_unit = play_area.unit_grid.units[adj_tile]
			if adj_unit != null and adj_unit != self:
				# Apply temporary aura buff that won't persist
				_apply_aura_buff(adj_unit, show_animation)
				buffed_units.append(adj_unit)

	# Release guard after aura application is complete
	is_applying_aura = false

func _apply_aura_buff(unit, show_animation: bool = false) -> void:
	"""Apply aura buff using additive approach to preserve permanent buffs"""
	# If aura is already active, don't reapply
	if unit.stats.has_meta("golem_aura_active"):
		return

	# Get the slot multiplier for this Golem
	var multiplier = get_slot_multiplier()
	var buff_amount = 2 * multiplier  # Base +2/+2, multiplied by slot

	# Apply the aura buff (additive, doesn't store "original")
	unit.stats.attack += buff_amount
	unit.stats.health += buff_amount
	
	# Mark this unit as having golem aura active and store the buff amount
	unit.stats.set_meta("golem_aura_active", true)
	unit.stats.set_meta("golem_aura_amount", buff_amount)
	
	# Update the unit's display WITHOUT triggering set_stats callbacks
	# This prevents infinite loops when golems are adjacent to each other
	if unit.has_method("_update_display"):
		unit._update_display()
	
	# Only show buff effect if explicitly requested (during on_played)
	if show_animation and unit.has_method("show_buff_effect"):
		unit.show_buff_effect(buff_amount, buff_amount)
	# ...existing code...

func _is_unit_already_buffed(unit) -> bool:
	# Check if this unit already has golem aura active
	return unit.stats.has_meta("golem_aura_active")

func _remove_aura() -> void:
	# ...existing code...
	for unit in buffed_units:
		if unit and is_instance_valid(unit):
			if unit.stats.has_meta("golem_aura_active"):
				# ...existing code...

				# Get the buff amount that was applied
				var buff_amount = unit.stats.get_meta("golem_aura_amount", 2)  # Default to 2 if not found

				# Remove the aura buff (subtractive to preserve permanent buffs)
				unit.stats.attack -= buff_amount
				unit.stats.health -= buff_amount

				# Make sure health doesn't go below 1
				if unit.stats.health < 1:
					unit.stats.health = 1

				# Clean up metadata
				unit.stats.remove_meta("golem_aura_active")
				unit.stats.remove_meta("golem_aura_amount")

				# Update display WITHOUT triggering set_stats callbacks
				if unit.has_method("_update_display"):
					unit._update_display()
				# ...existing code...

	buffed_units.clear()
	# ...existing code...

func on_played(play_area: PlayArea) -> void:
	update_aura(play_area, true)  # Show animation when initially played

func on_removed_from_board(_play_area: PlayArea) -> void:
	_remove_aura()

# Note: Cleanup of persistent aura effects now happens during unit spawning
# in _spawn_units functions to prevent visual glitches
