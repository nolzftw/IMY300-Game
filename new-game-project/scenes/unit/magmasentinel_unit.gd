@tool
class_name MagmaSentinelUnit
extends Unit

# Molten Taunt: Forces all enemies to attack this unit when it's alive
var _taunt_initialized := false

func _ready() -> void:
	super._ready()
	# Don't run in editor
	if Engine.is_editor_hint():
		return
	# Wait a frame to ensure stats are fully initialized
	call_deferred("_setup_taunt")

func on_played(_play_area: PlayArea) -> void:
	# Ensure taunt is set when played
	_setup_taunt()

func on_combat_start(_target_area: PlayArea, _friendly_area: PlayArea) -> void:
	"""Show shield effect at the start of combat to indicate taunt is active"""
	# Show shield effect to indicate this unit has taunt
	if has_method("show_shield_effect"):
		show_shield_effect()

func _setup_taunt() -> void:
	# Don't run in editor
	if Engine.is_editor_hint():
		return
	if _taunt_initialized:
		return
	if stats:
		# Only set up taunt if it's not already set
		if not stats.get_meta("has_taunt", false):
			stats.set_meta("has_taunt", true)
		_taunt_initialized = true
		return
	# Try again next frame if stats aren't ready
	call_deferred("_setup_taunt")

# Override set_stats to ensure taunt persists when stats are updated
func set_stats(new_stats: Resource) -> void:
	super.set_stats(new_stats)
	# Reapply taunt after stats change
	_taunt_initialized = false
	_setup_taunt()
