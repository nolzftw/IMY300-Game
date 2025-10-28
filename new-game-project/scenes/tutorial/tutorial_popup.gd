extends Control

@onready var panel = $Panel
@onready var text_label = $Panel/Text

func _ready():
	# Connect to any label that might be added as a child of TutorialPopup
	child_entered_tree.connect(_on_child_added)
	
	# If there's already a TutorialLabel, set it up
	var tutorial_label = get_node_or_null("TutorialLabel")
	if tutorial_label:
		_setup_label(tutorial_label)

func _on_child_added(node):
	if node.name == "TutorialLabel":
		_setup_label(node)

func _setup_label(label: Label):
	# Wait for the label to be ready and have text
	if not label.is_node_ready():
		await label.ready
	
	# Set a proper width for the label so autowrap works
	label.custom_minimum_size.x = 600
	
	# Do initial resize
	call_deferred("_resize_panel", label)

func _resize_panel(label: Label):
	if not label or not panel:
		return
	
	# Wait a frame for the label to calculate its size
	await get_tree().process_frame
	
	# Get the actual size the label is using after wrapping
	var label_size = label.size
	
	# Add padding (100 pixels on each side horizontally, 150 vertically)
	var padding_horizontal = 200
	var padding_vertical = 300
	
	var panel_width = max(480, label_size.x + padding_horizontal)
	var panel_height = max(480, label_size.y + padding_vertical)
	
	# Update panel size
	panel.offset_left = -panel_width / 2
	panel.offset_right = panel_width / 2
	panel.offset_top = -panel_height / 2
	panel.offset_bottom = panel_height / 2
