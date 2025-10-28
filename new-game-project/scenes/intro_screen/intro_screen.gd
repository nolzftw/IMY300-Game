extends Control

@onready var story_label: RichTextLabel = $StoryLabel
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var ambience: AudioStreamPlayer = $Ambience

var can_continue: bool = false
var clicked: bool = false

func _ready() -> void:
	# Listen for font changes
	GameState.font_changed.connect(_apply_fonts_to_scene)
	_apply_fonts_to_scene()
	
	# Play ambience music
	if ambience:
		ambience.play()

	# Play fade-in animation for the text
	if animation_player:
		animation_player.play("fade_in")

	# Start the intro sequence
	_run_intro_sequence()

func _input(event: InputEvent) -> void:
	# Allow clicking or pressing any key to continue
	if can_continue and not clicked:
		if event is InputEventMouseButton and event.pressed:
			clicked = true
			_continue_to_game()
		elif event is InputEventKey and event.pressed:
			clicked = true
			_continue_to_game()

func _run_intro_sequence() -> void:
	# Get target scene from GameState
	var target_scene_path = GameState.intro_target_scene

	if target_scene_path == "":
		push_error("No target scene set in GameState.intro_target_scene")
		return

	# Check the loading status - it should already be loading from main menu
	var status = ResourceLoader.load_threaded_get_status(target_scene_path)

	# If not loaded yet, start loading now
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(target_scene_path)

	# Wait for scene to finish loading in background
	while true:
		status = ResourceLoader.load_threaded_get_status(target_scene_path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			break
		elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			# Still loading, wait a frame
			await get_tree().process_frame
		else:
			push_error("Failed to load scene: " + target_scene_path + " Status: " + str(status))
			break

	# Scene is loaded, enable clicking to continue
	can_continue = true

func _continue_to_game() -> void:
	# Fade out music and text simultaneously
	var fade_duration = 1.0

	# Start fading out the music
	if ambience:
		var tween = create_tween()
		tween.tween_property(ambience, "volume_db", -80.0, fade_duration)

	# Fade out text
	if animation_player:
		animation_player.play("fade_out")
		await animation_player.animation_finished

	# Stop ambience
	if ambience:
		ambience.stop()

	# Get target scene from GameState
	var target_scene_path = GameState.intro_target_scene

	# Load the scene (it's already loaded in cache)
	get_tree().change_scene_to_file(target_scene_path)

func set_story_text(text: String) -> void:
	if story_label:
		story_label.text = text

func _apply_fonts_to_scene() -> void:
	"""Apply the current font to all labels and buttons in the scene"""
	var font = GameState.get_current_font()
	_apply_font_recursive(self, font)

func _apply_font_recursive(node: Node, font: Font) -> void:
	"""Recursively apply font to all Label and Button nodes"""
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
	
	# Recursively apply to children
	for child in node.get_children():
		_apply_font_recursive(child, font)
