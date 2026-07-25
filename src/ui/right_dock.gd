class_name RightDock
extends MarginContainer
## Owns the right-side layout: palette on top, Material Manager below, in one
## column so they can never overlap (CLAUDE.md §2 no-modal-mazes: both always
## visible). Children are arranged by the scene; this just anchors the column.


func _ready() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -12.0
	offset_right = -12.0
	offset_top = 12.0
	offset_bottom = 12.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_END
