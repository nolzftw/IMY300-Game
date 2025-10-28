@tool
class_name UnitStats
extends Resource

@export var name: String
@export var unit_scene: PackedScene

@export_category("Data")
@export var combined := true
@export var gold_cost := 1
@export var attack := 2
@export var health := 1
@export var pool_count := 5
@export var tier: int = 1

@export_category("Visuals")
@export var skin: Texture2D
@export var description: String = ""

@export var buff_used := false

@export var base_attack: int = 0
@export var base_health: int = 0

func _to_string() -> String:
	return name

func initialize_base_stats():
	if base_attack == 0:
		base_attack = attack
	if base_health == 0:
		base_health = health

# Custom duplicate that preserves metadata (especially for combined units)
func duplicate_with_metadata(deep: bool = false) -> Resource:
	var dup = duplicate(deep)
	
	# Preserve combination metadata
	if has_meta("slot1_base"):
		dup.set_meta("slot1_base", get_meta("slot1_base"))
	if has_meta("slot2_base"):
		dup.set_meta("slot2_base", get_meta("slot2_base"))
	
	# Preserve any other metadata that might exist
	var meta_list = get_meta_list()
	for meta_name in meta_list:
		if meta_name != "slot1_base" and meta_name != "slot2_base":
			dup.set_meta(meta_name, get_meta(meta_name))
	
	return dup
