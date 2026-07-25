class_name PawnPanel
extends PanelContainer
## Pawn sub-bar (M5): spawn/select tools, gait and follow toggles, live status.

signal tool_selected(tool: int)
signal run_default_toggled(on: bool)
signal follow_toggled(on: bool)
signal clear_all_pressed

var _tool_buttons: Dictionary = {}
var _run_check: CheckButton
var _follow_check: CheckBox
var _status_label: Label


func _ready() -> void:
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_top = ModeBar.BAR_HEIGHT
	grow_vertical = Control.GROW_DIRECTION_END

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)

	var group := ButtonGroup.new()
	var defs: Array = [
		[PawnMode.Tool.SPAWN, "Spawn", "Spawn a 1.8 m walker — LMB on the ground"],
		[PawnMode.Tool.SELECT, "Select / Move",
			"LMB a pawn to select it · LMB ground orders a walk · Shift: run"],
	]
	for def: Array in defs:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.text = def[1]
		button.tooltip_text = def[2]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: tool_selected.emit(def[0]))
		row.add_child(button)
		_tool_buttons[def[0]] = button

	row.add_child(VSeparator.new())
	_run_check = CheckButton.new()
	_run_check.text = "Run"
	_run_check.tooltip_text = "Default gait for orders (walk 1.5 / run 6.0 m/s) — Shift-click always runs"
	_run_check.focus_mode = Control.FOCUS_NONE
	_run_check.toggled.connect(func(on: bool) -> void: run_default_toggled.emit(on))
	row.add_child(_run_check)
	_follow_check = CheckBox.new()
	_follow_check.text = "Follow cam"
	_follow_check.tooltip_text = "Camera keeps its offset glued to the selected pawn while it walks"
	_follow_check.focus_mode = Control.FOCUS_NONE
	_follow_check.toggled.connect(func(on: bool) -> void: follow_toggled.emit(on))
	row.add_child(_follow_check)
	var clear := Button.new()
	clear.text = "Clear all"
	clear.tooltip_text = "Remove every pawn (they never save anyway)"
	clear.focus_mode = Control.FOCUS_NONE
	clear.pressed.connect(func() -> void: clear_all_pressed.emit())
	row.add_child(clear)

	row.add_child(VSeparator.new())
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	row.add_child(_status_label)
	set_status("no pawns — Spawn tool + LMB drops a 1.8 m walker")


func sync_tool(tool: int) -> void:
	var button: Button = _tool_buttons.get(tool)
	if button != null:
		button.set_pressed_no_signal(true)


func set_status(text: String) -> void:
	_status_label.text = text
