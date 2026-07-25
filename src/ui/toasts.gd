class_name Toasts
extends VBoxContainer
## Bottom-center transient notices (CLAUDE.md §5 ui/). Non-blocking by design —
## warnings surface here instead of dialogs (§2 no-modal-mazes).

const MAX_VISIBLE: int = 6
const HOLD_SECONDS: float = 3.2
const FADE_SECONDS: float = 0.6
const WARN_COLOR := Color(1.0, 0.85, 0.4)


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = -16.0
	offset_bottom = -16.0
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_theme_constant_override("separation", 4)
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_toast(message: String, warning: bool = false) -> void:
	if get_child_count() >= MAX_VISIBLE:
		get_child(0).queue_free()
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	# Toasts float over the 3D world — keep white-on-outline regardless of the
	# silver UI theme.
	label.add_theme_color_override("font_color", WARN_COLOR if warning else Color.WHITE)
	add_child(label)
	var tween: Tween = label.create_tween()
	tween.tween_interval(HOLD_SECONDS)
	tween.tween_property(label, "modulate:a", 0.0, FADE_SECONDS)
	tween.tween_callback(label.queue_free)
