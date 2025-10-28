class_name CombatStatsTracker
extends Node

# Combat statistics tracking (similar to Risk of Rain 2)
var stats: Dictionary = {
	# Combat stats
	"total_damage_dealt": 0,
	"total_damage_taken": 0,
	"total_kills": 0,
	"total_deaths": 0,
	"highest_damage_unit": {"name": "", "damage": 0},
	"most_kills_unit": {"name": "", "kills": 0},
	
	# Round stats
	"rounds_won": 0,
	"rounds_lost": 0,
	"boss_kills": 0,
	"highest_round": 0,
	
	# Survival stats
	"hearts_lost": 0,
	"tokens_spent": 0,
	"units_bought": 0,
	"units_sold": 0,
	"rerolls_used": 0,
	
	# Combination stats
	"units_combined": 0,
	"combine_visits": 0,
	
	# Combat efficiency
	"total_attacks": 0,
	"overkill_damage": 0,  # Damage dealt beyond killing
	
	# Time tracking
	"total_time": 0.0,
	"combat_time": 0.0,
	
	# Per-unit tracking
	"unit_stats": {}  # Tracks individual unit performance
}

# Session tracking
var session_start_time: float = 0.0
var combat_start_time: float = 0.0
var is_tracking_combat: bool = false

# Per-combat session data
var current_combat_damage: Dictionary = {}
var current_combat_kills: Dictionary = {}

func _ready() -> void:
	session_start_time = Time.get_ticks_msec() / 1000.0

func reset_stats() -> void:
	stats = {
		"total_damage_dealt": 0,
		"total_damage_taken": 0,
		"total_kills": 0,
		"total_deaths": 0,
		"highest_damage_unit": {"name": "", "damage": 0},
		"most_kills_unit": {"name": "", "kills": 0},
		"rounds_won": 0,
		"rounds_lost": 0,
		"boss_kills": 0,
		"highest_round": 0,
		"hearts_lost": 0,
		"tokens_spent": 0,
		"units_bought": 0,
		"units_sold": 0,
		"rerolls_used": 0,
		"units_combined": 0,
		"combine_visits": 0,
		"total_attacks": 0,
		"overkill_damage": 0,
		"total_time": 0.0,
		"combat_time": 0.0,
		"unit_stats": {}
	}
	session_start_time = Time.get_ticks_msec() / 1000.0

func start_combat_tracking() -> void:
	is_tracking_combat = true
	combat_start_time = Time.get_ticks_msec() / 1000.0
	current_combat_damage.clear()
	current_combat_kills.clear()

func end_combat_tracking() -> void:
	if is_tracking_combat:
		var combat_duration = (Time.get_ticks_msec() / 1000.0) - combat_start_time
		stats.combat_time += combat_duration
		is_tracking_combat = false
		
		# Update highest damage and kill trackers
		_update_combat_leaders()

func _update_combat_leaders() -> void:
	# Check for highest damage dealer this combat
	for unit_name in current_combat_damage:
		var damage = current_combat_damage[unit_name]
		if damage > stats.highest_damage_unit.damage:
			stats.highest_damage_unit = {"name": unit_name, "damage": damage}
	
	# Check for most kills this combat
	for unit_name in current_combat_kills:
		var kills = current_combat_kills[unit_name]
		if kills > stats.most_kills_unit.kills:
			stats.most_kills_unit = {"name": unit_name, "kills": kills}

# Track damage dealt by a unit
func track_damage_dealt(unit_name: String, damage: int, target_remaining_health: int) -> void:
	stats.total_damage_dealt += damage
	stats.total_attacks += 1
	
	# Track per-unit damage
	if not stats.unit_stats.has(unit_name):
		stats.unit_stats[unit_name] = {
			"damage_dealt": 0,
			"damage_taken": 0,
			"kills": 0,
			"deaths": 0
		}
	stats.unit_stats[unit_name].damage_dealt += damage
	
	# Track current combat damage
	if not current_combat_damage.has(unit_name):
		current_combat_damage[unit_name] = 0
	current_combat_damage[unit_name] += damage
	
	# Track overkill
	if target_remaining_health < 0:
		stats.overkill_damage += abs(target_remaining_health)

# Track damage taken by a unit
func track_damage_taken(unit_name: String, damage: int) -> void:
	stats.total_damage_taken += damage
	
	# Track per-unit damage taken
	if not stats.unit_stats.has(unit_name):
		stats.unit_stats[unit_name] = {
			"damage_dealt": 0,
			"damage_taken": 0,
			"kills": 0,
			"deaths": 0
		}
	stats.unit_stats[unit_name].damage_taken += damage

# Track a kill
func track_kill(unit_name: String) -> void:
	stats.total_kills += 1
	
	# Track per-unit kills
	if not stats.unit_stats.has(unit_name):
		stats.unit_stats[unit_name] = {
			"damage_dealt": 0,
			"damage_taken": 0,
			"kills": 0,
			"deaths": 0
		}
	stats.unit_stats[unit_name].kills += 1
	
	# Track current combat kills
	if not current_combat_kills.has(unit_name):
		current_combat_kills[unit_name] = 0
	current_combat_kills[unit_name] += 1

# Track a death
func track_death(unit_name: String) -> void:
	stats.total_deaths += 1
	
	# Track per-unit deaths
	if not stats.unit_stats.has(unit_name):
		stats.unit_stats[unit_name] = {
			"damage_dealt": 0,
			"damage_taken": 0,
			"kills": 0,
			"deaths": 0
		}
	stats.unit_stats[unit_name].deaths += 1

# Track round result
func track_round_win(is_boss: bool, round_number: int) -> void:
	stats.rounds_won += 1
	if is_boss:
		stats.boss_kills += 1
	if round_number > stats.highest_round:
		stats.highest_round = round_number

func track_round_loss() -> void:
	stats.rounds_lost += 1

# Track shop actions
func track_token_spent(amount: int) -> void:
	stats.tokens_spent += amount

func track_unit_bought() -> void:
	stats.units_bought += 1

func track_unit_sold() -> void:
	stats.units_sold += 1

func track_reroll() -> void:
	stats.rerolls_used += 1

func track_heart_lost() -> void:
	stats.hearts_lost += 1

# Track combination actions
func track_unit_combined() -> void:
	stats.units_combined += 1

func track_combine_visit() -> void:
	stats.combine_visits += 1

# Get formatted stats for display
func get_stats_summary() -> Dictionary:
	var current_time = Time.get_ticks_msec() / 1000.0
	stats.total_time = current_time - session_start_time
	
	return stats.duplicate(true)

# Calculate derived stats
func get_damage_efficiency() -> float:
	if stats.total_attacks == 0:
		return 0.0
	return float(stats.total_damage_dealt) / float(stats.total_attacks)

func get_survival_rate() -> float:
	var total_rounds = stats.rounds_won + stats.rounds_lost
	if total_rounds == 0:
		return 0.0
	return (float(stats.rounds_won) / float(total_rounds)) * 100.0

func get_kill_death_ratio() -> float:
	if stats.total_deaths == 0:
		return float(stats.total_kills)
	return float(stats.total_kills) / float(stats.total_deaths)
