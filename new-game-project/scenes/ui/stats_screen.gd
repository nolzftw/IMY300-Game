extends Control

@onready var title = $Panel/Title
@onready var total_damage = $Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats/TotalDamage
@onready var total_kills = $Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats/TotalKills
@onready var damage_per_attack = $Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats/DamagePerAttack
@onready var highest_damage = $Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats/HighestDamage
@onready var most_kills = $Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats/MostKills

@onready var rounds_won = $Panel/VBoxContainer/ScrollContainer/StatsContent/ProgressStats/RoundsWon
@onready var boss_kills = $Panel/VBoxContainer/ScrollContainer/StatsContent/ProgressStats/BossKills
@onready var highest_round = $Panel/VBoxContainer/ScrollContainer/StatsContent/ProgressStats/HighestRound
@onready var survival_rate = $Panel/VBoxContainer/ScrollContainer/StatsContent/ProgressStats/SurvivalRate

@onready var tokens_spent = $Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats/TokensSpent
@onready var units_bought = $Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats/UnitsBought
@onready var rerolls_used = $Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats/RerollsUsed
@onready var units_combined = $Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats/UnitsCombined
@onready var combine_visits = $Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats/CombineVisits

@onready var total_time = $Panel/VBoxContainer/ScrollContainer/StatsContent/TimeStats/TotalTime
@onready var combat_time = $Panel/VBoxContainer/ScrollContainer/StatsContent/TimeStats/CombatTime

@onready var main_menu_button = $Panel/ButtonContainer/MainMenuButton

var is_victory: bool = true
var is_game_over: bool = false

signal continue_pressed
signal main_menu_pressed

func _ready() -> void:
	# Apply the current font setting and listen for changes
	_apply_current_font()
	GameState.font_changed.connect(_apply_current_font)

	# Connect button signals safely
	if main_menu_button:
		main_menu_button.pressed.connect(_on_main_menu_pressed)

	# Animate entrance
	modulate.a = 0.0
	var tween = create_tween()
	tween.tween_property(self, "modulate:a", 1.0, 0.5)

func _apply_current_font() -> void:
	var font = GameState.get_current_font()
	_apply_font_recursive(self, font)

func _apply_font_recursive(node: Node, font: Font) -> void:
	if node is Label:
		# If the label has label_settings, modify it directly
		if node.label_settings:
			node.label_settings.font = font
		else:
			# Otherwise use theme override
			node.add_theme_font_override("font", font)
	elif node is Button:
		node.add_theme_font_override("font", font)
	elif node is RichTextLabel:
		node.add_theme_font_override("normal_font", font)
		node.add_theme_font_override("bold_font", font)
		node.add_theme_font_override("italics_font", font)

	for child in node.get_children():
		_apply_font_recursive(child, font)

func display_stats(stats: Dictionary, victory: bool, game_over: bool = false) -> void:
	is_victory = victory
	is_game_over = game_over
	
	# Update main title based on result
	if victory:
		title.text = "VICTORY!"
		title.add_theme_color_override("font_color", Color.GREEN)
	else:
		title.text = "DEFEAT"
		title.add_theme_color_override("font_color", Color.RED)
	
	# Combat stats
	total_damage.text = "Total Damage Dealt: " + str(stats.total_damage_dealt)
	total_kills.text = "Total Kills: " + str(stats.total_kills)
	
	var dmg_efficiency = 0.0
	if stats.total_attacks > 0:
		dmg_efficiency = float(stats.total_damage_dealt) / float(stats.total_attacks)
	damage_per_attack.text = "Damage Per Attack: %.1f" % dmg_efficiency
	
	if stats.highest_damage_unit.name != "":
		highest_damage.text = "MVP (Damage): %s (%d damage)" % [stats.highest_damage_unit.name, stats.highest_damage_unit.damage]
	else:
		highest_damage.text = "MVP (Damage): None"
	
	if stats.most_kills_unit.name != "":
		most_kills.text = "MVP (Kills): %s (%d kills)" % [stats.most_kills_unit.name, stats.most_kills_unit.kills]
	else:
		most_kills.text = "MVP (Kills): None"
	
	# Progress stats
	rounds_won.text = "Rounds Won: " + str(stats.rounds_won)
	boss_kills.text = "Bosses Defeated: " + str(stats.boss_kills)
	highest_round.text = "Highest Round: " + str(stats.highest_round)
	
	var survival_pct = 0.0
	var total_rounds = stats.rounds_won + stats.rounds_lost
	if total_rounds > 0:
		survival_pct = (float(stats.rounds_won) / float(total_rounds)) * 100.0
	survival_rate.text = "Win Rate: %.1f%%" % survival_pct
	
	# Shop stats
	tokens_spent.text = "Tokens Spent: " + str(stats.tokens_spent)
	units_bought.text = "Units Bought: " + str(stats.units_bought)
	rerolls_used.text = "Rerolls Used: " + str(stats.rerolls_used)
	units_combined.text = "Units Combined: " + str(stats.units_combined)
	combine_visits.text = "Combine Visits: " + str(stats.combine_visits)
	
	# Time stats
	total_time.text = "Total Time: " + _format_time(stats.total_time)
	combat_time.text = "Combat Time: " + _format_time(stats.combat_time)
	
	# Animate stats with staggered fade-in
	_animate_stats()

func _format_time(seconds: float) -> String:
	var total_secs = int(seconds)
	var minutes = total_secs / 60
	var secs = total_secs % 60
	return "%d:%02d" % [minutes, secs]

func _animate_stats() -> void:
	# Get all stat labels
	var stats_sections = [
		$Panel/VBoxContainer/ScrollContainer/StatsContent/CombatStats,
		$Panel/VBoxContainer/ScrollContainer/StatsContent/ProgressStats,
		$Panel/VBoxContainer/ScrollContainer/StatsContent/ShopStats,
		$Panel/VBoxContainer/ScrollContainer/StatsContent/TimeStats
	]
	
	var delay = 0.0
	for section in stats_sections:
		section.modulate.a = 0.0
		var tween = create_tween()
		tween.tween_interval(delay)
		tween.tween_property(section, "modulate:a", 1.0, 0.3)
		delay += 0.15

func _on_continue_pressed() -> void:
	continue_pressed.emit()
	queue_free()

func _on_main_menu_pressed() -> void:
	main_menu_pressed.emit()
	queue_free()
