class_name BrushState
extends RefCounted
## Shared brush parameters (CLAUDE.md §5 brush/). UI writes via the setters,
## hotkeys via the scale helpers; everyone reacts to `changed`. M2 adds
## per-mode size memory on top of this.

signal changed

const SIZE_MIN: float = 2.0
const SIZE_MAX: float = 256.0
const STRENGTH_MIN: float = 0.02
const STRENGTH_MAX: float = 2.0
const GAMMA_MIN: float = 0.2
const GAMMA_MAX: float = 3.0

var size: float = 30.0:
	set(value):
		var v: float = clampf(value, SIZE_MIN, SIZE_MAX)
		if v != size:
			size = v
			changed.emit()

var strength: float = 0.4:
	set(value):
		var v: float = clampf(value, STRENGTH_MIN, STRENGTH_MAX)
		if v != strength:
			strength = v
			changed.emit()

## Falloff curve exponent, passed to Terrain3DEditor as brush "gamma".
var gamma: float = 1.0:
	set(value):
		var v: float = clampf(value, GAMMA_MIN, GAMMA_MAX)
		if v != gamma:
			gamma = v
			changed.emit()


func scale_size(factor: float) -> void:
	size = size * factor


func scale_strength(factor: float) -> void:
	strength = strength * factor
