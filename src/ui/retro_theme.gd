class_name RetroTheme
extends RefCounted
## The Windows-XP-flavored look (Alex, 2026-07-25): silver panels, chunky
## raised bevels that press IN, blue selection. Built entirely in code —
## bevels are generated 3-slice StyleBoxTextures so the two-tone edge
## (light top-left, shadow bottom-right) is pixel-exact, like the era demanded.

const SILVER := Color("ece9d8")
const SILVER_HOVER := Color("f4f2e8")
const PRESSED_FILL := Color("d5e4f3")
const BEVEL_LIGHT := Color("ffffff")
const BEVEL_MID := Color("f1efe2")
const BEVEL_SHADOW := Color("716f64")
const BEVEL_DARK := Color("504e46")
const TEXT := Color("1c1c1c")
const FIELD_FILL := Color("ffffff")
const BLUE := Color("316ac5")

static var _theme: Theme = null


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var theme := Theme.new()

	var raised: StyleBoxTexture = _bevel(SILVER, true)
	var raised_hover: StyleBoxTexture = _bevel(SILVER_HOVER, true)
	var sunken: StyleBoxTexture = _bevel(PRESSED_FILL, false)
	var sunken_field: StyleBoxTexture = _bevel(FIELD_FILL, false)
	var panel: StyleBoxTexture = _bevel(SILVER, true)

	for cls: String in ["Button", "OptionButton", "CheckBox", "ColorPickerButton", "SpinBox"]:
		theme.set_stylebox("normal", cls, raised)
		theme.set_stylebox("hover", cls, raised_hover)
		theme.set_stylebox("pressed", cls, sunken)
		theme.set_stylebox("focus", cls, raised)
		theme.set_stylebox("disabled", cls, raised)
		theme.set_color("font_color", cls, TEXT)
		theme.set_color("font_hover_color", cls, TEXT)
		theme.set_color("font_pressed_color", cls, TEXT)
		theme.set_color("font_focus_color", cls, TEXT)
		theme.set_color("font_disabled_color", cls, Color(TEXT, 0.4))
	# Toggled-on buttons read as pressed-in (mode buttons, tool buttons).
	theme.set_stylebox("hover_pressed", "Button", sunken)

	theme.set_stylebox("panel", "PanelContainer", panel)
	theme.set_stylebox("panel", "Panel", panel)
	theme.set_color("font_color", "Label", TEXT)
	theme.set_stylebox("normal", "LineEdit", sunken_field)
	theme.set_stylebox("focus", "LineEdit", sunken_field)
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("caret_color", "LineEdit", TEXT)

	theme.set_stylebox("grabber_area", "HSlider", _flat(BLUE))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _flat(BLUE))
	theme.set_stylebox("slider", "HSlider", _bevel(Color("d8d5c4"), false))

	theme.set_default_font_size(13)
	_theme = theme
	return theme


## Apply to a top-level control (children inherit).
static func apply(control: Control) -> void:
	control.theme = get_theme()


## 8x8 3-slice bevel texture: raised = light top-left / shadow bottom-right,
## sunken = inverted. Margins 2px, center stretches.
static func _bevel(fill: Color, raised: bool) -> StyleBoxTexture:
	var img: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	var tl: Color = BEVEL_LIGHT if raised else BEVEL_DARK
	var tl2: Color = BEVEL_MID if raised else BEVEL_SHADOW
	var br: Color = BEVEL_DARK if raised else BEVEL_LIGHT
	var br2: Color = BEVEL_SHADOW if raised else BEVEL_MID
	for i: int in 8:
		img.set_pixel(i, 0, tl)
		img.set_pixel(0, i, tl)
		img.set_pixel(i, 7, br)
		img.set_pixel(7, i, br)
	for i: int in range(1, 7):
		img.set_pixel(i, 1, tl2)
		img.set_pixel(1, i, tl2)
		img.set_pixel(i, 6, br2)
		img.set_pixel(6, i, br2)
	img.set_pixel(7, 0, tl2)
	img.set_pixel(0, 7, tl2)
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(img)
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, 2.0)
		box.set_content_margin(side, 6.0)
	return box


static func _flat(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	return box
