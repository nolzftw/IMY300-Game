@tool
class_name StormclawStalkerUnit
extends Unit

func _ready() -> void:
	super._ready()
	# Mark this unit as having double attack
	if stats:
		stats.set_meta("has_double_attack", true)

# Override set_stats to ensure metadata persists
func set_stats(new_stats: Resource) -> void:
	super.set_stats(new_stats)
	# Re-apply the double attack metadata after stats are set
	if stats:
		stats.set_meta("has_double_attack", true)
