@tool
class_name FamilySystem
extends Node

# Define all family types
enum FamilyType {
	RAT,
	GOLEM,
	IMP,
	TROLL,
	SPECTRE,
	LEVIATHAN,
	HARPY
}

# Family bonus definitions
var family_bonuses = {
	FamilyType.RAT: {
		"name": "Swarm Tactics",
		"2": "Setup Phase: All Rats gain +1 Attack",
		"3": "Setup Phase: All Rats gain +1 Health",
		"4": "Pack Hunter: +1 damage per other Rat"
	},
	FamilyType.GOLEM: {
		"name": "Stone Bulwark",
		"2": "Setup Phase: All units gain +1 Health",
		"3": "Golems gain Armor (reduce damage by 1)",
		"4": "Golems gain Fortress (reduce damage by 2)"
	},
	FamilyType.IMP: {
		"name": "Infernal Fury",
		"2": "Setup Phase: All Imps gain +1 Attack",
		"3": "Killer takes 2 damage when Imp dies",
		"4": "Dead Imps give +1/+1 to living Imps for this combat"
	},
	FamilyType.TROLL: {
		"name": "Berserker Rage",
		"2": "Setup Phase: All Trolls gain +2 Health",
		"3": "Trolls gain +1 Attack after surviving each attack",
		"4": "Trolls gain +1/+1 after surviving each attack"
	},
	FamilyType.SPECTRE: {
		"name": "Ethereal Presence",
		"2": "Setup Phase: All Spectres gain +1 Attack",
		"3": "When a Spectre dies, reduce all enemy attack by 1",
		"4": "25% chance for attacks on Spectres to miss"
	},
	FamilyType.LEVIATHAN: {
		"name": "Deep Sea Mastery",
		"2": "Setup Phase: All Leviathans gain +2 Health",
		"3": "Leviathans deal 1 splash damage to a random enemy after attacking",
		"4": "Leviathans deal 2 splash damage to ALL other enemies after attacking"
	},
	FamilyType.HARPY: {
		"name": "Storm Fury",
		"2": "Setup Phase: All Harpies gain +1 Attack",
		"3": "Setup Phase: All Harpies gain +1 Attack",
		"4": "Setup Phase: All Harpies gain +2 Attack"
	}
}

# Track current family counts
var family_counts = {}

# Reset family counts - call this when starting a new game or returning to main menu
func reset_family_counts() -> void:
	family_counts.clear()
	for family in FamilyType.values():
		family_counts[family] = 0

# Get family types for a unit based on its name and base components
func get_unit_families(unit_name: String) -> Array[FamilyType]:
	var families: Array[FamilyType] = []
	
	# Base units - single family
	match unit_name:
		"Rat":
			families.append(FamilyType.RAT)
		"Golem":
			families.append(FamilyType.GOLEM)
		"Flame Imp":
			families.append(FamilyType.IMP)
		"Moss Troll":
			families.append(FamilyType.TROLL)
		"Spectre":
			families.append(FamilyType.SPECTRE)
		"Tide Serpent":
			families.append(FamilyType.LEVIATHAN)
		"Storm Harpy":
			families.append(FamilyType.HARPY)

		# Combined units - inherit both parent families
		"Thunder Colossus": # Storm Harpy + Golem
			families.append_array([FamilyType.HARPY, FamilyType.GOLEM])
		"Ashen Harpy": # Storm Harpy + Flame Imp
			families.append_array([FamilyType.HARPY, FamilyType.IMP])
		"Thunder Wraith": # Storm Harpy + Spectre
			families.append_array([FamilyType.HARPY, FamilyType.SPECTRE])
		"Ashfang Scoundrel": # Flame Imp + Rat
			families.append_array([FamilyType.IMP, FamilyType.RAT])
		"Magma Sentinel": # Flame Imp + Golem
			families.append_array([FamilyType.IMP, FamilyType.GOLEM])
		"Bogbound Colossus": # Golem + Moss Troll
			families.append_array([FamilyType.GOLEM, FamilyType.TROLL])
		"Gravestone Warden": # Golem + Spectre
			families.append_array([FamilyType.GOLEM, FamilyType.SPECTRE])
		"Blightflame Shaman": # Flame Imp + Moss Troll
			families.append_array([FamilyType.IMP, FamilyType.TROLL])
		"Ashwraith": # Flame Imp + Spectre
			families.append_array([FamilyType.IMP, FamilyType.SPECTRE])
		"Rotshroud": # Moss Troll + Spectre
			families.append_array([FamilyType.TROLL, FamilyType.SPECTRE])
		"Shadeblade": # Rat + Spectre
			families.append_array([FamilyType.RAT, FamilyType.SPECTRE])
		"Rootsnare Bandit": # Moss Troll + Rat
			families.append_array([FamilyType.TROLL, FamilyType.RAT])
		"Bog Leviathan": # Moss Troll + Tide Serpent
			families.append_array([FamilyType.TROLL, FamilyType.LEVIATHAN])
		"Coral Colossus": # Golem + Tide Serpent
			families.append_array([FamilyType.GOLEM, FamilyType.LEVIATHAN])
		"Drowned Shade": # Spectre + Tide Serpent
			families.append_array([FamilyType.SPECTRE, FamilyType.LEVIATHAN])
		"Drownfang Raider": # Rat + Tide Serpent
			families.append_array([FamilyType.RAT, FamilyType.LEVIATHAN])
		"Steam Djinn": # Flame Imp + Tide Serpent
			families.append_array([FamilyType.IMP, FamilyType.LEVIATHAN])
		"Rolet": # Golem + Rat
			families.append_array([FamilyType.GOLEM, FamilyType.RAT])
		"Tempest Siren": # Storm Harpy + Tide Serpent
			families.append_array([FamilyType.HARPY, FamilyType.LEVIATHAN])
		"Stormwood Shaman": # Storm Harpy + Moss Troll
			families.append_array([FamilyType.HARPY, FamilyType.TROLL])
		"Stormclaw Stalker": # Storm Harpy + Rat
			families.append_array([FamilyType.HARPY, FamilyType.RAT])

		# Add other combinations as needed...
		_:
			pass
	return families

# Count families on the board
func update_family_counts(board_units: Array) -> void:
	# Reset counts
	family_counts.clear()
	for family in FamilyType.values():
		family_counts[family] = 0
	
	# Count each unit's families
	for unit in board_units:
		if unit and unit.stats:
			var unit_families = get_unit_families(unit.stats.name)
			for family in unit_families:
				family_counts[family] += 1
	
# Update family auras (metadata only, no stat changes)
func update_family_auras(board_units: Array) -> void:
	update_family_counts(board_units)
	
	# Update family aura metadata for each unit
	for unit in board_units:
		if unit and unit.stats:
			# Clear old family metadata
			_clear_family_metadata(unit)
			
			# Set family aura metadata based on current counts
			var unit_families = get_unit_families(unit.stats.name)
			for family in unit_families:
				var count = family_counts[family]
				_set_family_aura_metadata(unit, family, count)
			
			# Refresh unit stat display to show family bonuses
			# NOTE: This only updates the display, does NOT apply stat changes
			# Actual stat changes happen at combat start in forestboard.gd
			if unit.has_method("refresh_stats_display"):
				unit.refresh_stats_display()

# Clear family metadata without modifying stats
func _clear_family_metadata(unit: Unit) -> void:
	if unit and unit.stats:
		var family_bonus_keys = [
			"family_rat_attack", "family_rat_health", "family_pack_hunter",
			"family_golem_health", "family_golem_armor", "family_golem_fortress",
			"family_imp_attack", "family_imp_chains", "family_imp_sacrifice",
			"family_troll_combat_health", "family_troll_battle_rage", "family_troll_unstoppable",
			"family_spectre_attack", "family_spectre_death_curse", "family_spectre_dodge",
			"family_leviathan_health", "family_leviathan_tidal_surge", "family_leviathan_tsunami",
			"family_harpy_attack", "family_harpy_attack_bonus"
		]
		
		for key in family_bonus_keys:
			if unit.stats.has_meta(key):
				unit.stats.remove_meta(key)

# Set family aura metadata based on counts (no stat modifications)
func _set_family_aura_metadata(unit: Unit, family: FamilyType, count: int) -> void:
	if count < 2:
		return  # Need at least 2 for bonuses
	
	match family:
		FamilyType.RAT:
			_set_rat_aura_metadata(unit, count)
		FamilyType.GOLEM:
			_set_golem_aura_metadata(unit, count)
		FamilyType.IMP:
			_set_imp_aura_metadata(unit, count) 
		FamilyType.TROLL:
			_set_troll_aura_metadata(unit, count)
		FamilyType.SPECTRE:
			_set_spectre_aura_metadata(unit, count)
		FamilyType.LEVIATHAN:
			_set_leviathan_aura_metadata(unit, count)
		FamilyType.HARPY:
			_set_harpy_aura_metadata(unit, count)

# Aura metadata functions (no stat modifications)
func _set_rat_aura_metadata(unit: Unit, count: int) -> void:
	if count >= 2:
		unit.stats.set_meta("family_rat_attack", true)
	if count >= 3:
		unit.stats.set_meta("family_rat_health", true)
	if count >= 4:
		unit.stats.set_meta("family_pack_hunter", count - 1) # +damage per other rat

func _set_golem_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Golem family
	var unit_families = get_unit_families(unit.stats.name)
	var is_golem_family = FamilyType.GOLEM in unit_families
	
	if count >= 2:
		# This affects ALL units, not just golems
		unit.stats.set_meta("family_golem_health", true)
	if count >= 3 and is_golem_family:
		unit.stats.set_meta("family_golem_armor", true)
	if count >= 4 and is_golem_family:
		unit.stats.set_meta("family_golem_fortress", true)

func _set_imp_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Imp family (not just name containing "Imp")
	var unit_families = get_unit_families(unit.stats.name)
	var is_imp_family = FamilyType.IMP in unit_families

	if count >= 2 and is_imp_family:
		unit.stats.set_meta("family_imp_attack", true)
	if count >= 3 and is_imp_family:
		unit.stats.set_meta("family_imp_chains", true)
	if count >= 4 and is_imp_family:
		unit.stats.set_meta("family_imp_sacrifice", true)

func _set_troll_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Troll family
	var unit_families = get_unit_families(unit.stats.name)
	var is_troll_family = FamilyType.TROLL in unit_families

	if count >= 2 and is_troll_family:
		# Combat start +2 health bonus for Trolls
		unit.stats.set_meta("family_troll_combat_health", true)
	if count >= 3 and is_troll_family:
		# Battle Rage: +1 attack after surviving combat rounds
		unit.stats.set_meta("family_troll_battle_rage", true)
	if count >= 4 and is_troll_family:
		# Unstoppable: +1/+1 after surviving combat rounds (replaces Battle Rage)
		unit.stats.set_meta("family_troll_unstoppable", true)

func _set_spectre_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Spectre family
	var unit_families = get_unit_families(unit.stats.name)
	var is_spectre_family = FamilyType.SPECTRE in unit_families

	if count >= 2 and is_spectre_family:
		# Tier 2: +1 attack at combat start
		unit.stats.set_meta("family_spectre_attack", true)
	if count >= 3 and is_spectre_family:
		# Tier 3: Death Curse - reduce enemy attack when spectre dies
		unit.stats.set_meta("family_spectre_death_curse", true)
	if count >= 4 and is_spectre_family:
		# Tier 4: 25% dodge chance
		unit.stats.set_meta("family_spectre_dodge", true)

func _set_leviathan_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Leviathan family
	var unit_families = get_unit_families(unit.stats.name)
	var is_leviathan_family = FamilyType.LEVIATHAN in unit_families

	if count >= 2 and is_leviathan_family:
		# Tier 2: +2 health at combat start
		unit.stats.set_meta("family_leviathan_health", true)
	if count >= 3 and is_leviathan_family:
		# Tier 3: Tidal Surge - 1 splash damage to random enemy after attacking
		unit.stats.set_meta("family_leviathan_tidal_surge", true)
	if count >= 4 and is_leviathan_family:
		# Tier 4: Tsunami - 2 splash damage to ALL other enemies after attacking
		unit.stats.set_meta("family_leviathan_tsunami", true)

func _set_harpy_aura_metadata(unit: Unit, count: int) -> void:
	# Check if this unit belongs to the Harpy family
	var unit_families = get_unit_families(unit.stats.name)
	var is_harpy_family = FamilyType.HARPY in unit_families

	if count >= 2 and is_harpy_family:
		# Tier 2: +1 attack at combat start
		unit.stats.set_meta("family_harpy_attack", true)
	if count >= 3 and is_harpy_family:
		# Tier 3: +1 attack at combat start (cumulative with tier 2)
		unit.stats.set_meta("family_harpy_attack", true)
	if count >= 4 and is_harpy_family:
		# Tier 4: +2 attack at combat start (replaces previous bonuses)
		unit.stats.set_meta("family_harpy_attack_bonus", 2)

# Calculate dynamic family bonus for attack (used in combat)
func get_family_attack_bonus(unit: Unit) -> int:
	var bonus = 0
	
	if unit.stats.has_meta("family_rat_attack"):
		bonus += 1
	if unit.stats.has_meta("family_imp_attack"):
		bonus += 1
	if unit.stats.has_meta("family_spectre_attack"):
		bonus += 1
	if unit.stats.has_meta("family_pack_hunter"):
		bonus += unit.stats.get_meta("family_pack_hunter")
	if unit.stats.has_meta("family_harpy_attack_bonus"):
		bonus += unit.stats.get_meta("family_harpy_attack_bonus")
	elif unit.stats.has_meta("family_harpy_attack"):
		bonus += 1
	
	return bonus

# Calculate dynamic family bonus for health (used in combat)
func get_family_health_bonus(unit: Unit) -> int:
	var bonus = 0
	
	if unit.stats.has_meta("family_rat_health"):
		bonus += 1
	if unit.stats.has_meta("family_golem_health"):
		bonus += 1
	if unit.stats.has_meta("family_troll_health"):
		bonus += 1
	if unit.stats.has_meta("family_leviathan_health"):
		bonus += 2
	
	return bonus

# Get effective attack with all family bonuses (for display/tooltips)
func get_effective_attack(unit: Unit) -> int:
	return unit.stats.attack + get_family_attack_bonus(unit)

# Get effective health with all family bonuses (for display/tooltips)  
func get_effective_health(unit: Unit) -> int:
	return unit.stats.health + get_family_health_bonus(unit)

# Get active family bonuses for UI display
func get_active_bonuses() -> Dictionary:
	var active_bonuses = {}
	
	for family in family_counts:
		var count = family_counts[family]
		if count >= 2:
			active_bonuses[family] = {
				"name": family_bonuses[family]["name"],
				"count": count,
				"bonuses": []
			}
			
			if count >= 2:
				active_bonuses[family]["bonuses"].append(family_bonuses[family]["2"])
			if count >= 3:
				active_bonuses[family]["bonuses"].append(family_bonuses[family]["3"])
			if count >= 4:
				active_bonuses[family]["bonuses"].append(family_bonuses[family]["4"])
	
	return active_bonuses

func get_family_counts() -> Dictionary:
	return family_counts
