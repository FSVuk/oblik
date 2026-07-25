class_name ImageBrushOps
extends RefCounted
## Image-space height operations (post-M5 brushes): Terrace and Sharpen
## brushes plus the seam Feather op — effects Terrain3DEditor has no operation
## for. Edits region height Images directly using the §6-verified commit
## pattern (set via region maps, region.modified = true, then
## data.update_maps). Undo capture is the CALLER's job (StrokeHistory), exactly
## like engine strokes.

enum Kind { TERRACE, SHARPEN }

## Per-tick intensity so held strokes build up like engine brushes do.
const TICK_INTENSITY: float = 0.35


## Apply one brush tick of an image-space tool at `center` with `radius` (m).
## Returns the largest height change of the tick — 0 means the terrain already
## satisfies the tool (flat ground has nothing to terrace or sharpen).
static func apply_brush(terrain: Terrain3D, kind: int, center: Vector3,
		radius: float, strength: float, gamma: float, step_height: float) -> float:
	var span: float = float(terrain.region_size) * terrain.vertex_spacing
	var spacing: float = terrain.vertex_spacing
	var touched: bool = false
	var max_delta: float = 0.0
	var min_loc := Vector2i(
		floori((center.x - radius) / span), floori((center.z - radius) / span))
	var max_loc := Vector2i(
		floori((center.x + radius) / span), floori((center.z + radius) / span))
	for ry: int in range(min_loc.y, max_loc.y + 1):
		for rx: int in range(min_loc.x, max_loc.x + 1):
			var loc := Vector2i(rx, ry)
			if not terrain.data.has_region(loc):
				continue
			var region: Terrain3DRegion = terrain.data.get_region(loc)
			var img: Image = region.height_map
			# Sharpen must sample neighborhoods from a pre-tick snapshot —
			# reading the image while mutating it self-damps the unsharp mask.
			var src: Image = img.duplicate() if kind == Kind.SHARPEN else img
			# Kernel scale follows the brush: metre-scale kernels see no
			# curvature on 20 m landforms.
			var sharpen_r: int = clampi(int((radius / spacing) * 0.25), 2, 24)
			var size: int = img.get_width()
			var origin := Vector2(loc.x * span, loc.y * span)
			# Texel window of the brush footprint inside this region.
			var x0: int = maxi(0, int((center.x - radius - origin.x) / spacing))
			var x1: int = mini(size - 1, int((center.x + radius - origin.x) / spacing))
			var y0: int = maxi(0, int((center.z - radius - origin.y) / spacing))
			var y1: int = mini(size - 1, int((center.z + radius - origin.y) / spacing))
			if x1 < x0 or y1 < y0:
				continue
			for ty: int in range(y0, y1 + 1):
				var wz: float = origin.y + (float(ty) + 0.5) * spacing
				for tx: int in range(x0, x1 + 1):
					var wx: float = origin.x + (float(tx) + 0.5) * spacing
					var d: float = Vector2(wx - center.x, wz - center.z).length() / radius
					if d > 1.0:
						continue
					var w: float = pow(clampf(1.0 - d, 0.0, 1.0), maxf(gamma, 0.05)) \
						* strength * TICK_INTENSITY
					if w <= 0.0:
						continue
					var h: float = img.get_pixel(tx, ty).r
					var target: float
					match kind:
						Kind.TERRACE:
							target = roundf(h / maxf(step_height, 0.1)) * maxf(step_height, 0.1)
						Kind.SHARPEN:
							target = h + (h - _ring_mean(src, tx, ty, size, sharpen_r))
						_:
							target = h
					var new_h: float = lerpf(h, target, minf(w, 1.0))
					max_delta = maxf(max_delta, absf(new_h - h))
					img.set_pixel(tx, ty, Color(new_h, 0, 0, 1))
			region.modified = true
			touched = true
	if touched:
		terrain.data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)
	return max_delta


## Mean of 8 samples on a ring of radius r texels — the unsharp base.
static func _ring_mean(img: Image, x: int, y: int, size: int, r: int) -> float:
	var total: float = 0.0
	for i: int in 8:
		var angle: float = TAU * float(i) / 8.0
		var sx: int = clampi(x + int(roundf(cos(angle) * r)), 0, size - 1)
		var sy: int = clampi(y + int(roundf(sin(angle) * r)), 0, size - 1)
		total += img.get_pixel(sx, sy).r
	return total / 8.0


## Feather every existing seam of region `loc` against its 4-neighbors:
## reshape a strip of width_m on each side so heights interpolate smoothly
## between the strip's outer anchors (L3DT-style blend depth). Returns the
## count of feathered edges. Caller captures undo for loc + neighbors first.
static func feather_seam(terrain: Terrain3D, loc: Vector2i, width_m: float) -> int:
	if not terrain.data.has_region(loc):
		return 0
	var spacing: float = terrain.vertex_spacing
	var size: int = terrain.region_size
	var w_tex: int = clampi(int(width_m / spacing), 4, size / 2 - 2)
	var region: Terrain3DRegion = terrain.data.get_region(loc)
	var feathered: int = 0
	var neighbor_dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for dir: Vector2i in neighbor_dirs:
		var nloc: Vector2i = loc + dir
		if not terrain.data.has_region(nloc):
			continue
		var neighbor: Terrain3DRegion = terrain.data.get_region(nloc)
		_feather_edge(region.height_map, neighbor.height_map, dir, w_tex, size)
		neighbor.modified = true
		feathered += 1
	if feathered > 0:
		region.modified = true
		terrain.data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)
	return feathered


## Blend the strip across one shared edge. `dir` points from A's region toward
## the neighbor B. Anchors (the strip's outermost rows) stay untouched; the
## seam line lands on the anchors' interpolation, smoothstepped between.
static func _feather_edge(a: Image, b: Image, dir: Vector2i, w_tex: int, size: int) -> void:
	var horizontal: bool = dir.x != 0
	var a_forward: bool = (dir.x + dir.y) > 0  # A's edge is at index size-1
	for row: int in size:
		# Anchor heights at distance w_tex from the seam on each side.
		var a_anchor: float = _edge_px(a, horizontal, row, (size - 1 - w_tex) if a_forward else w_tex)
		var b_anchor: float = _edge_px(b, horizontal, row, w_tex if a_forward else (size - 1 - w_tex))
		var total: float = float(w_tex * 2)
		for i: int in w_tex:
			# A-side strip: distance from A anchor toward the seam.
			var t_a: float = float(i + 1) / total
			var idx_a: int = ((size - w_tex + i) if a_forward else (w_tex - 1 - i))
			_blend_px(a, horizontal, row, idx_a,
				lerpf(a_anchor, b_anchor, t_a), _feather_w(t_a))
			# B-side strip: continues from the seam to B's anchor.
			var t_b: float = float(w_tex + i + 1) / total
			var idx_b: int = (i if a_forward else (size - 1 - i))
			_blend_px(b, horizontal, row, idx_b,
				lerpf(a_anchor, b_anchor, t_b), _feather_w(t_b))


## 0 at the anchors, 1 at the seam, smoothstepped.
static func _feather_w(t: float) -> float:
	var tri: float = 1.0 - absf(2.0 * t - 1.0)
	return tri * tri * (3.0 - 2.0 * tri)


static func _edge_px(img: Image, horizontal: bool, row: int, idx: int) -> float:
	return img.get_pixel(idx, row).r if horizontal else img.get_pixel(row, idx).r


static func _blend_px(img: Image, horizontal: bool, row: int, idx: int,
		target: float, weight: float) -> void:
	var x: int = idx if horizontal else row
	var y: int = row if horizontal else idx
	var h: float = img.get_pixel(x, y).r
	img.set_pixel(x, y, Color(lerpf(h, target, weight), 0, 0, 1))
