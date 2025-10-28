extends MarginContainer

signal bag_opened  # Emitted when the bag is opened

const HAND_AREA_VISIBLE_POS = Vector2(337, 224)
const HAND_AREA_HIDDEN_POS = Vector2(-1000, -1000)
const SHOP_AREA_VISIBLE_POS = Vector2(337, 221)
const SHOP_AREA_HIDDEN_POS = Vector2(-1000, -1000)
const SLOT_ONE_VISIBLE_POS = Vector2(710, 82)
const SLOT_TWO_VISIBLE_POS = Vector2(1012, 82)
const SLOTS_HIDDEN_POS = Vector2(-1000, -1000)

var _bag_button: Control = null
var _bag_full_badge: Label = null
var _bag_glow_effect: Node2D = null

func _ready() -> void:
	# Try to find the bag button anywhere under this UI branch
	_bag_button = get_parent().find_child("bagButton", true, false)
	if _bag_button:
		_ensure_bag_full_badge()

	# Connect to UnitSpawner to react to bag full changes
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		var spawner = root_scene.find_child("UnitSpawner", true, false)
		if spawner and spawner.has_signal("hand_full_changed"):
			spawner.hand_full_changed.connect(_on_hand_full_changed)
			# Initialize badge state on scene load (deferred to avoid initialization crashes)
			if spawner.hand_area and spawner.hand_area.unit_grid:
				call_deferred("_initialize_bag_state", spawner)

func _initialize_bag_state(spawner) -> void:
	"""Initialize bag state after scene is fully loaded"""
	if spawner and spawner.hand_area and spawner.hand_area.unit_grid:
		var is_full = spawner.hand_area.unit_grid.is_grid_full()
		_on_hand_full_changed(is_full)

func _exit_tree() -> void:
	# Clean up glow effect when this node is removed
	_remove_bag_glow_effect()

func _ensure_bag_full_badge() -> void:
	if not _bag_button:
		return
	if _bag_full_badge and is_instance_valid(_bag_full_badge):
		return
	_bag_full_badge = Label.new()
	_bag_full_badge.name = "BagFullBadge"
	_bag_full_badge.text = "0/6"
	_bag_full_badge.visible = false
	_bag_full_badge.add_theme_font_size_override("font_size", 14)
	_bag_full_badge.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	# Simple background using a Panel style override
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.75, 0.1, 0.1, 0.95)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	_bag_full_badge.add_theme_stylebox_override("normal", style)
	_bag_full_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_full_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bag_full_badge.custom_minimum_size = Vector2(38, 22)
	
	# Attach to the bag button and position near the top-right corner
	_bag_button.add_child(_bag_full_badge)
	if _bag_full_badge is Control and _bag_button is Control:
		_bag_full_badge.position = Vector2((_bag_button as Control).size.x - 30, -8)

func _on_hand_full_changed(is_full: bool) -> void:
	if not _bag_button or not is_instance_valid(_bag_button):
		return

	if not is_inside_tree():
		return

	_ensure_bag_full_badge()
	# Compute current count safely and update text
	var current_count := 0
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		var spawner = root_scene.find_child("UnitSpawner", true, false)
		if spawner and spawner.hand_area and spawner.hand_area.unit_grid:
			for u in spawner.hand_area.unit_grid.units.values():
				if u:
					current_count += 1
	if _bag_full_badge:
		_bag_full_badge.text = str(current_count) + "/6"
		_bag_full_badge.visible = current_count > 0

	# Pulse the bag icon specifically when it becomes full
	if is_full and is_inside_tree():
		var tween = create_tween()
		if tween:
			tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			if _bag_button is CanvasItem:
				var ci := _bag_button as CanvasItem
				var orig_scale: Vector2 = ci.scale
				tween.tween_property(ci, "scale", orig_scale * 1.15, 0.12)
				tween.tween_property(ci, "scale", orig_scale, 0.12)

	# Add red glow effect when bag is full (except in combat) - deferred to ensure scene is ready
	if is_inside_tree():
		call_deferred("_update_bag_glow_effect", is_full)

# --- Helper methods to deterministically open/close the bag ---
func open_bag() -> void:
	# Toggle UI pieces into the open state
	if get_node_or_null("../bagMenu"):
		$"../bagMenu".visible = true
	# Move HandArea on-screen
	var hand_area = get_node_or_null("../../HandArea")
	if hand_area:
		hand_area.position = HAND_AREA_VISIBLE_POS
		# Emit that the bag was opened
		bag_opened.emit()
		# Tutorial hook: show popup on first open in STEP_1_2
		if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.STEP_1_2:
			var board = get_tree().get_current_scene()
			if board and board.has_method("_show_step_popup"):
				board.call_deferred("_show_step_popup")

	# Move ShopArea off-screen when bag opens
	var shop_area = get_node_or_null("../../ShopArea")
	if shop_area:
		shop_area.position = SHOP_AREA_HIDDEN_POS
	# Hide slots while bag is open
	var slot_one = get_node_or_null("../../SlotOne")
	var slot_two = get_node_or_null("../../SlotTwo")
	if slot_one and slot_two:
		slot_one.position = SLOTS_HIDDEN_POS
		slot_two.position = SLOTS_HIDDEN_POS

	# Disable sell portal when bag is opened
	var sell_portal = get_node_or_null("../../SellPortal")
	if sell_portal and sell_portal.has_method("set_enabled"):
		sell_portal.set_enabled(false)

	# Hide glow effect when bag is opened (player is using it)
	_remove_bag_glow_effect()

func close_bag() -> void:
	# Toggle UI pieces into the closed state
	if get_node_or_null("../bagMenu"):
		$"../bagMenu".visible = false
	# Move HandArea off-screen to the hidden position
	var hand_area = get_node_or_null("../../HandArea")
	if hand_area:
		hand_area.position = HAND_AREA_HIDDEN_POS

	# Move ShopArea back on-screen when bag closes
	var shop_area = get_node_or_null("../../ShopArea")
	if shop_area:
		shop_area.position = SHOP_AREA_VISIBLE_POS

	# Restore slots to visible positions
	var slot_one = get_node_or_null("../../SlotOne")
	var slot_two = get_node_or_null("../../SlotTwo")
	if slot_one and slot_two:
		slot_one.position = SLOT_ONE_VISIBLE_POS
		slot_two.position = SLOT_TWO_VISIBLE_POS

	# Re-enable sell portal when bag is closed
	var sell_portal = get_node_or_null("../../SellPortal")
	if sell_portal and sell_portal.has_method("set_enabled"):
		sell_portal.set_enabled(true)

	# Restore glow effect if bag is still full
	var root_scene = get_tree().get_current_scene()
	if root_scene:
		var spawner = root_scene.find_child("UnitSpawner", true, false)
		if spawner and spawner.hand_area and spawner.hand_area.unit_grid:
			var is_full = spawner.hand_area.unit_grid.is_grid_full()
			_update_bag_glow_effect(is_full)

func _on_bag_button_pressed() -> void:
	# Prevent closing bag during STEP_1_2 (wait for unit to be moved)
	if GameState.game_mode == GameState.GameMode.TUTORIAL and GameState.current_step == GameState.GameStep.STEP_1_2:
		# Only allow opening, not closing
		if $"../bagMenu".visible == true:
			return  # Don't allow closing
	
	# Toggle bagMenu visibility
	if $"../bagMenu".visible == true:
		close_bag()
	else:
		open_bag()


func _on_pause_button_pressed() -> void:
	if $"../PauseMenu".visible == true:
		$"../PauseMenu".visible = false
	else:
		$"../PauseMenu".visible = true


func _on_map_button_pressed() -> void:
	if $"../mapMenu".visible == true:
		$"../mapMenu".visible = false
	else:
		$"../mapMenu".visible = true

func _update_bag_glow_effect(is_full: bool) -> void:
	"""Update the red glow effect on the bag button based on fullness and game state"""
	# Safety checks
	if not is_inside_tree():
		return

	if not _bag_button or not is_instance_valid(_bag_button):
		return

	# Check if we're in combat (ForestBoard scene)
	var root_scene = get_tree().get_current_scene()
	if not root_scene or not is_instance_valid(root_scene):
		return

	# Check if we're in combat by checking the scene filename
	var scene_file = root_scene.scene_file_path if root_scene.scene_file_path else ""
	var is_in_combat = "forestboard" in scene_file.to_lower()

	# Show glow only if bag is full AND not in combat
	var should_show_glow = is_full and not is_in_combat

	if should_show_glow:
		if not _bag_glow_effect or not is_instance_valid(_bag_glow_effect):
			_create_bag_glow_effect()
	else:
		_remove_bag_glow_effect()

func _create_bag_glow_effect() -> void:
	"""Create a red pulsing glow effect around the bag button"""
	if not is_inside_tree():
		return

	if not _bag_button or not is_instance_valid(_bag_button):
		return

	# Make sure we have a valid scene tree
	var root_scene = get_tree().get_current_scene()
	if not root_scene or not is_instance_valid(root_scene):
		return

	# Remove existing glow if any
	_remove_bag_glow_effect()

	# Create glow container
	var glow_container = Node2D.new()
	glow_container.name = "BagFullGlow"
	glow_container.z_index = -1  # Behind the button

	# Get button size
	var button_size = _bag_button.size
	if button_size.x <= 0 or button_size.y <= 0:
		# Button doesn't have a valid size yet, skip creating glow
		glow_container.queue_free()
		return

	# Create the glow using a ColorRect
	var glow_rect = ColorRect.new()
	glow_rect.color = Color(1.0, 0.2, 0.2, 0.4)  # Red glow - slightly more visible
	glow_rect.size = button_size + Vector2(16, 16)  # Slightly larger than button
	glow_rect.position = -Vector2(8, 8)  # Offset to center
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Create border outline with StyleBox
	var border_panel = Panel.new()
	var style_box = StyleBoxFlat.new()
	style_box.bg_color = Color.TRANSPARENT
	style_box.border_color = Color(1.0, 0.2, 0.2, 0.9)  # Red border - more opaque
	style_box.border_width_left = 4
	style_box.border_width_right = 4
	style_box.border_width_top = 4
	style_box.border_width_bottom = 4
	style_box.corner_radius_top_left = 8
	style_box.corner_radius_top_right = 8
	style_box.corner_radius_bottom_left = 8
	style_box.corner_radius_bottom_right = 8
	border_panel.add_theme_stylebox_override("panel", style_box)
	border_panel.size = button_size + Vector2(16, 16)
	border_panel.position = -Vector2(8, 8)
	border_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	glow_container.add_child(glow_rect)
	glow_container.add_child(border_panel)

	# Position the glow at the button center
	glow_container.global_position = _bag_button.get_global_rect().get_center()

	# Store reference before adding to tree
	_bag_glow_effect = glow_container

	# Add to the UI root (parent of button_menu) using call_deferred to avoid "busy setting up children" error
	root_scene.add_child.call_deferred(glow_container)

	# Static glow - no animation to avoid crashes

# Old animation functions removed to simplify and avoid crashes

func _remove_bag_glow_effect() -> void:
	"""Remove the glow effect from the bag button"""
	if _bag_glow_effect and is_instance_valid(_bag_glow_effect):
		_bag_glow_effect.queue_free()
		_bag_glow_effect = null
