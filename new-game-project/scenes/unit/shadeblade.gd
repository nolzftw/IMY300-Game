@tool
class_name ShadebladeUnit
extends Unit

# Shadow Resurrection: First ally death each combat gets revived with 1 HP (if space is available)
func _ready() -> void:
	super._ready()
	# Mark that this unit provides shadow resurrection
	if stats:
		stats.set_meta("provides_shadow_resurrection", true)
	else:
		call_deferred("_check_stats_later")

func _check_stats_later():
	if stats:
		stats.set_meta("provides_shadow_resurrection", true)
