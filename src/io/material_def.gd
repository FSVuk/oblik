class_name MaterialDef
extends RefCounted
## One entry of materials.json (CLAUDE.md §7.1). IDs are forever: 0-31, never reused.

const MAX_ID: int = 31
const DEPRECATED_TAG: String = "deprecated"

var id: int = -1
var name: String = ""
var albedo: String = ""
var normal: String = ""
var uv_scale: float = 1.0
var movement_cost: float = 1.0
var tags: PackedStringArray = PackedStringArray()
## The original JSON entry — unknown fields (future schema extensions like
## footstep audio) must round-trip untouched through the Material Manager (§7.1).
var raw: Dictionary = {}


static func from_dict(d: Dictionary) -> MaterialDef:
	if not (d.get("id") is float or d.get("id") is int):
		return null
	var def := MaterialDef.new()
	def.raw = d.duplicate(true)
	def.id = int(d["id"])
	if def.id < 0 or def.id > MAX_ID:
		return null
	def.name = str(d.get("name", ""))
	if def.name.is_empty():
		return null
	var alb: Variant = d.get("albedo")
	def.albedo = str(alb) if alb is String else ""
	var nrm: Variant = d.get("normal")
	def.normal = str(nrm) if nrm is String else ""
	def.uv_scale = float(d.get("uv_scale", 1.0))
	def.movement_cost = float(d.get("movement_cost", 1.0))
	var raw_tags: Variant = d.get("tags", [])
	if raw_tags is Array:
		for t: Variant in raw_tags:
			def.tags.append(str(t))
	return def


## Serialize for materials.json: known fields overwrite, unknown fields survive.
func to_dict() -> Dictionary:
	var out: Dictionary = raw.duplicate(true)
	out["id"] = id
	out["name"] = name
	out["albedo"] = albedo if not albedo.is_empty() else null
	out["normal"] = normal if not normal.is_empty() else null
	out["uv_scale"] = uv_scale
	out["movement_cost"] = movement_cost
	out["tags"] = Array(tags)
	return out


func is_deprecated() -> bool:
	return tags.has(DEPRECATED_TAG)


func set_deprecated(deprecated: bool) -> void:
	var idx: int = tags.find(DEPRECATED_TAG)
	if deprecated and idx < 0:
		tags.append(DEPRECATED_TAG)
	elif not deprecated and idx >= 0:
		tags.remove_at(idx)
