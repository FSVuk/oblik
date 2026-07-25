class_name IconFactory
extends RefCounted
## Procedural 24px pixel-art icons for the mode bar — generated like every
## other asset in Zemljar, nearest-filtered, chunky outlines. No icon files.

const SIZE: int = 24
const OUTLINE := Color("1c1c1c")

static var _cache: Dictionary = {}


static func get_icon(icon_name: String) -> ImageTexture:
	if _cache.has(icon_name):
		return _cache[icon_name]
	var img: Image = Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	match icon_name:
		"sculpt":
			_mountain(img)
		"paint":
			_brush(img)
		"layout":
			_house(img)
		"topdown":
			_grid(img)
		"looklab":
			_eye(img)
		"save":
			_floppy(img)
		"export":
			_crate(img)
		"materials":
			_palette(img)
		"map":
			_map(img)
		"pawn":
			_pawn(img)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[icon_name] = tex
	return tex


static func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for py: int in range(y, y + h):
		for px: int in range(x, x + w):
			if px >= 0 and px < SIZE and py >= 0 and py < SIZE:
				img.set_pixel(px, py, c)


static func _mountain(img: Image) -> void:
	var rock := Color("8a8578")
	var grass := Color("6b7f3f")
	# Two peaks: rising triangles built from rows.
	for row: int in 12:
		var y: int = 20 - row
		var half: int = 11 - row
		_rect(img, 8 - half / 2 + row / 3, y, maxi(half, 1), 1, rock)
	for row: int in 8:
		var y: int = 20 - row
		var half: int = 9 - row
		_rect(img, 15 - half / 2, y, maxi(half, 1), 1, grass)
	_rect(img, 2, 20, 20, 2, grass)
	_rect(img, 6, 8, 3, 2, Color.WHITE)  # snowcap
	_rect(img, 2, 22, 20, 1, OUTLINE)


static func _brush(img: Image) -> void:
	var handle := Color("b5651d")
	var metal := Color("9a9a9a")
	var tip := Color("cc5940")
	for i: int in 9:
		_rect(img, 16 - i, 3 + i, 3, 2, handle)
	_rect(img, 7, 12, 4, 3, metal)
	_rect(img, 4, 14, 5, 5, tip)
	_rect(img, 3, 17, 3, 3, tip)
	_rect(img, 2, 20, 2, 2, tip.darkened(0.2))


static func _house(img: Image) -> void:
	var wall := Color("d8d0b8")
	var roof := Color("a04a38")
	for row: int in 7:
		_rect(img, 4 + 8 - row, 4 + row, (row * 2) + 2, 1, roof)
	_rect(img, 5, 11, 14, 9, wall)
	_rect(img, 5, 11, 14, 1, OUTLINE)
	_rect(img, 10, 14, 4, 6, Color("6b5030"))  # door
	_rect(img, 4, 20, 16, 2, OUTLINE)


static func _grid(img: Image) -> void:
	var line := Color("4a72b0")
	for i: int in 4:
		_rect(img, 3, 3 + i * 6, 18, 2, line)
		_rect(img, 3 + i * 6, 3, 2, 18, line)


static func _eye(img: Image) -> void:
	var white := Color("f8f8f8")
	var halves: Array = [3, 7, 9, 10, 9, 7, 3]
	for row: int in halves.size():
		var half: int = halves[row]
		_rect(img, 12 - half, 5 + row * 2, half * 2, 2, white)
	_rect(img, 8, 8, 8, 8, Color("316ac5"))
	_rect(img, 10, 10, 4, 4, OUTLINE)
	_rect(img, 10, 10, 2, 2, white)


static func _floppy(img: Image) -> void:
	var body := Color("2456a8")
	var label := Color("f4f2e8")
	var shutter := Color("c9c9c9")
	_rect(img, 3, 3, 18, 18, body)
	_rect(img, 18, 3, 3, 3, Color.TRANSPARENT)  # clipped corner
	_rect(img, 8, 3, 8, 7, shutter)
	_rect(img, 12, 4, 3, 5, body)
	_rect(img, 6, 13, 12, 8, label)
	_rect(img, 8, 15, 8, 1, Color("9a9a9a"))
	_rect(img, 8, 17, 8, 1, Color("9a9a9a"))


static func _pawn(img: Image) -> void:
	var body := Color("9e9aa2")
	_rect(img, 9, 3, 6, 5, body)          # head
	_rect(img, 8, 9, 8, 8, body)          # torso
	_rect(img, 9, 17, 3, 5, body.darkened(0.15))   # legs
	_rect(img, 13, 17, 3, 5, body.darkened(0.15))
	_rect(img, 5, 10, 3, 6, body.darkened(0.1))    # arms
	_rect(img, 16, 10, 3, 6, body.darkened(0.1))
	# Motion chevrons
	_rect(img, 2, 12, 2, 2, Color("2e7d32"))
	_rect(img, 20, 12, 2, 2, Color("2e7d32"))


static func _palette(img: Image) -> void:
	var board := Color("c9a06a")
	_rect(img, 4, 5, 16, 14, board)
	_rect(img, 4, 5, 16, 1, OUTLINE)
	_rect(img, 4, 18, 16, 1, OUTLINE)
	_rect(img, 6, 8, 4, 4, Color("6b7f3f"))
	_rect(img, 12, 8, 4, 4, Color("a04a38"))
	_rect(img, 6, 13, 4, 4, Color("316ac5"))
	_rect(img, 12, 13, 4, 4, Color("cbb78a"))


static func _map(img: Image) -> void:
	var paper := Color("f1efe2")
	var land := Color("9db06a")
	_rect(img, 3, 4, 18, 16, paper)
	_rect(img, 3, 4, 18, 1, OUTLINE)
	_rect(img, 3, 19, 18, 1, OUTLINE)
	_rect(img, 5, 7, 7, 6, land)
	_rect(img, 13, 12, 6, 5, land)
	_rect(img, 10, 9, 3, 3, Color("d8b13c"))  # marker


static func _crate(img: Image) -> void:
	var wood := Color("b08d57")
	var arrow := Color("2e7d32")
	_rect(img, 3, 10, 12, 11, wood)
	_rect(img, 3, 10, 12, 2, wood.darkened(0.25))
	_rect(img, 3, 15, 12, 1, wood.darkened(0.25))
	_rect(img, 8, 10, 2, 11, wood.darkened(0.25))
	# Arrow out, up-right.
	_rect(img, 13, 6, 6, 2, arrow)
	_rect(img, 17, 4, 2, 6, arrow)
	_rect(img, 15, 8, 2, 2, arrow)
	_rect(img, 13, 2, 6, 2, arrow)
	_rect(img, 19, 2, 2, 8, arrow)
