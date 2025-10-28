class_name GoldDisplay
extends Control


@export var player_stats: PlayerStats

@onready var label: Label = $Gold
@onready var gold_sprites = [$Gold1, $Gold2, $Gold3, $Gold4]

var previous_gold: int = 0
var pulse_tweens: Array[Tween] = []  # Track active pulse animations

func _ready() -> void:
	player_stats.changed.connect(_on_player_stats_changed)
	previous_gold = player_stats.tokens
	_on_player_stats_changed()

func _on_player_stats_changed() -> void:
	var current_gold = player_stats.tokens
	var difference = current_gold - previous_gold

	# Show floating text when gold changes
	#if difference != 0:
		#_spawn_floating_text(str(difference) if difference < 0 else "+" + str(difference))

	previous_gold = current_gold

	# Update label to show X/4 format
	label.text = "%d/4" % min(current_gold, 999)  # Cap display at 999 for sanity

	# Update gold sprite visuals based on token count (but skip animated ones)
	for i in range(gold_sprites.size()):
		var sprite = gold_sprites[i]
		if sprite:
			# Check if this sprite is in the range being animated
			var is_being_animated = false
			if difference < 0 and i >= current_gold and i < previous_gold:
				is_being_animated = true
			elif difference > 0 and i >= previous_gold and i < current_gold:
				is_being_animated = true

			# Only update non-animated sprites immediately
			if not is_being_animated:
				if current_gold > i:
					sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)  # Normal/full color
					sprite.scale = Vector2(4.0, 4.0)
					sprite.rotation = 0.0
				else:
					sprite.modulate = Color(0.3, 0.3, 0.3, 0.5)  # Greyed out
					sprite.scale = Vector2(4.0, 4.0)
					sprite.rotation = 0.0

	# Animate coins when spending or gaining (after updating others)
	if difference < 0:
		# Coins spent - animate the coins that are disappearing
		for i in range(current_gold, min(previous_gold, gold_sprites.size())):
			_animate_coin_spent(gold_sprites[i])
	elif difference > 0:
		# Coins gained - animate the coins that are appearing
		for i in range(previous_gold, min(current_gold, gold_sprites.size())):
			_animate_coin_gained(gold_sprites[i])

#func _spawn_floating_text(text: String) -> void:
	## Create a new label for the floating text
	#var floating_label = Label.new()
	#floating_label.text = text
#
	## Copy the label settings from the main label
	#if label.label_settings:
		#floating_label.label_settings = label.label_settings.duplicate()
		## Make it bigger and more visible
		#floating_label.label_settings.font_size = 64
		#floating_label.label_settings.outline_size = 8
		#floating_label.label_settings.outline_color = Color.BLACK
#
	## Set color based on positive or negative
	#if floating_label.label_settings:
		#if text.begins_with("-"):
			#floating_label.label_settings.font_color = Color.RED
		#else:
			#floating_label.label_settings.font_color = Color.GREEN
#
	## Position it to the right of the gold display
	#floating_label.position = Vector2(size.x + 20, 0)
	#floating_label.z_index = 50  # Lower than bag UI (100+)
	#add_child(floating_label)
#
	## Animate it floating up and fading out (bigger movement)
	#var tween = create_tween()
	#tween.set_parallel(true)
	#tween.tween_property(floating_label, "position:y", -100, 1.2)
	#tween.tween_property(floating_label, "modulate:a", 0.0, 1.2)
#
	## Remove the label after animation completes
	#tween.finished.connect(func(): floating_label.queue_free())

func _animate_coin_spent(sprite: Sprite2D) -> void:
	if not sprite:
		return

	# Create animation for coin being spent
	var tween = create_tween()
	tween.set_parallel(true)

	# Scale down and rotate
	tween.tween_property(sprite, "scale", Vector2(0.0, 0.0), 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
	tween.tween_property(sprite, "rotation", PI * 2, 0.3)

	# Fade out (but keep the greyed out state after)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.3)

	# Reset scale and rotation after animation, fade back in greyed out
	tween.finished.connect(func():
		sprite.scale = Vector2(4.0, 4.0)
		sprite.rotation = 0.0
		sprite.modulate = Color(0.3, 0.3, 0.3, 0.5)  # Greyed out state
	)

func _animate_coin_gained(sprite: Sprite2D) -> void:
	if not sprite:
		return

	# Start from small scale
	sprite.scale = Vector2(0.0, 0.0)
	sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)  # Start transparent

	# Create pop-in animation
	var tween = create_tween()
	tween.set_parallel(true)

	# Pop in with bounce effect (4.8 = 1.2 * 4.0)
	tween.tween_property(sprite, "scale", Vector2(4.8, 4.8), 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tween.tween_property(sprite, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.2)

	# Settle back to normal scale
	tween.chain().tween_property(sprite, "scale", Vector2(4.0, 4.0), 0.15).set_ease(Tween.EASE_IN_OUT)

func start_gold_pulse(amount_to_gain: int) -> void:
	"""Pulse the gold icons that will be gained from selling"""
	# Stop any existing pulse animations first
	stop_gold_pulse()
	
	var current_gold = player_stats.tokens
	
	# Only pulse if player has less than 4 gold
	if current_gold >= 4:
		return
	
	# Calculate how many icons to pulse (up to the amount to gain, but not exceeding 4 total)
	var icons_to_pulse = min(amount_to_gain, 4 - current_gold)
	
	# Pulse each icon that will be gained
	for i in range(icons_to_pulse):
		var sprite_index = current_gold + i
		if sprite_index < gold_sprites.size():
			var sprite = gold_sprites[sprite_index]
			if sprite:
				_pulse_sprite(sprite)

func stop_gold_pulse() -> void:
	"""Stop all pulsing animations and reset sprites to their normal state"""
	# Kill all active pulse tweens
	for tween in pulse_tweens:
		if tween and tween.is_valid():
			tween.kill()
	pulse_tweens.clear()
	
	# Reset sprites to their normal state based on current gold
	var current_gold = player_stats.tokens
	for i in range(gold_sprites.size()):
		var sprite = gold_sprites[i]
		if sprite:
			if current_gold > i:
				sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)  # Normal/full color
				sprite.scale = Vector2(4.0, 4.0)
			else:
				sprite.modulate = Color(0.3, 0.3, 0.3, 0.5)  # Greyed out
				sprite.scale = Vector2(4.0, 4.0)

func _pulse_sprite(sprite: Sprite2D) -> void:
	"""Create a pulsing animation for a single sprite"""
	if not sprite:
		return
	
	# Create a looping pulse animation
	var tween = create_tween()
	tween.set_loops()  # Loop indefinitely
	tween.set_parallel(true)
	
	# Pulse scale between 4.0 and 5.2
	tween.tween_property(sprite, "scale", Vector2(5.2, 5.2), 0.5).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tween.chain().tween_property(sprite, "scale", Vector2(4.0, 4.0), 0.5).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	
	# Pulse opacity between 0.5 and 1.0 (keep greyed out base)
	tween.tween_property(sprite, "modulate:a", 1.0, 0.5).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tween.chain().tween_property(sprite, "modulate:a", 0.5, 0.5).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	
	# Track this tween so we can stop it later
	pulse_tweens.append(tween)
