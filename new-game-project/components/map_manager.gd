extends Node

## MapManager - Shows progress map after completing levels
## Automatically displays after boss fights or can be shown manually
## NOTE: This system is deprecated - map display is now handled in in_game_ui.gd

var current_map_instance = null

func show_map() -> void:
	"""DEPRECATED - Map display is now handled in in_game_ui.gd"""
	pass

func _on_map_closed() -> void:
	current_map_instance = null

func should_show_map_after_round(round: int) -> bool:
	"""Check if we should show map after this round (every 4 rounds = end of act)"""
	return round % 4 == 0 or round == 12  # Show after each boss fight

func auto_show_if_needed() -> void:
	"""Automatically show map if we just completed a boss"""
	if GameState.game_mode == GameState.GameMode.MAIN_GAME:
		var last_round = GameState.main_round - 1
		if should_show_map_after_round(last_round):
			show_map()
