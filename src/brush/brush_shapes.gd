class_name BrushShapes
extends RefCounted
## Procedurally generated brush shape images for Terrain3DEditor. Shapes are
## generated (never loaded from res://) so they work identically in the editor
## run and the exported binary. Format follows the addon's own brush loader:
## FORMAT_RF Image + an ImageTexture of it, passed as brush_data["brush"].

const CIRCLE_SIZE: int = 256
const MOUNTAIN_SIZE: int = 256
const MOUNTAIN_VARIANT_COUNT: int = 4
const MOUNTAIN_SEED: int = 71394


## Soft radial falloff disc; Terrain3DEditor's "gamma" shapes it further.
static func make_circle() -> Array:
	var img: Image = Image.create_empty(CIRCLE_SIZE, CIRCLE_SIZE, false, Image.FORMAT_RF)
	var half: float = CIRCLE_SIZE * 0.5
	for y: int in CIRCLE_SIZE:
		for x: int in CIRCLE_SIZE:
			var d: float = Vector2(x - half + 0.5, y - half + 0.5).length() / half
			var v: float = clampf(1.0 - d, 0.0, 1.0)
			v = v * v * (3.0 - 2.0 * v)
			img.set_pixel(x, y, Color(v, 0.0, 0.0, 1.0))
	return _pack(img)


## Ridged-FBM mountain stamps: N variants cycled per stroke so ranges don't
## visibly repeat. Noise itself is sampled by FastNoiseLite in C++ speed;
## only the ridge/mask pass runs in GDScript.
static func make_mountain_variants() -> Array:
	var variants: Array = []
	for i: int in MOUNTAIN_VARIANT_COUNT:
		var noise := FastNoiseLite.new()
		noise.seed = MOUNTAIN_SEED + i * 13
		noise.frequency = 4.0 / float(MOUNTAIN_SIZE)
		noise.fractal_octaves = 4
		var noise_img: Image = noise.get_image(MOUNTAIN_SIZE, MOUNTAIN_SIZE)
		var img: Image = Image.create_empty(MOUNTAIN_SIZE, MOUNTAIN_SIZE, false, Image.FORMAT_RF)
		var half: float = MOUNTAIN_SIZE * 0.5
		for y: int in MOUNTAIN_SIZE:
			for x: int in MOUNTAIN_SIZE:
				var n: float = noise_img.get_pixel(x, y).r
				var ridged: float = 1.0 - absf(2.0 * n - 1.0)
				ridged = pow(ridged, 1.6)
				var d: float = Vector2(x - half + 0.5, y - half + 0.5).length() / half
				var mask: float = clampf((1.0 - d) / 0.45, 0.0, 1.0)
				mask = mask * mask * (3.0 - 2.0 * mask)
				img.set_pixel(x, y, Color(ridged * mask, 0.0, 0.0, 1.0))
		variants.append(_pack(img))
	return variants


static func _pack(img: Image) -> Array:
	return [img, ImageTexture.create_from_image(img)]
