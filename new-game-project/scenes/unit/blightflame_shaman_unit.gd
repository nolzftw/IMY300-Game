@tool
class_name BlightflameShaman
extends Unit

# Toxic Touch: This unit kills any enemy unit it attacks or that attacks it (mutual destruction)
# Since it's a weak 1/1 unit, this makes it high-risk, high-reward
# The toxic touch mechanic is handled in ForestBoard's _attack function via the "has_toxic_touch" metadata

func _ready() -> void:
	super._ready()
	# Mark this unit as having the toxic touch ability
	if stats:
		stats.set_meta("has_toxic_touch", true)
	else:
		call_deferred("_check_stats_later")

func _check_stats_later():
	if stats:
		stats.set_meta("has_toxic_touch", true)
