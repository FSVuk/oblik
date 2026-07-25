class_name EnvironmentBuilder
extends RefCounted
## The two Look Lab environments (CLAUDE.md §9 M0). The "game" environment is the
## working proposal for Vanzemala's look — vz-godot has no 3D environment yet, so
## whatever gets settled here becomes the reference the game adopts. The neutral
## environment is a flat viewing rig for judging raw terrain and textures.
## Compatibility-renderer safe: no volumetric fog, no SSAO/SSR/SDFGI.

const SKY_TOP := Color("#4f6b8f")
const SKY_HORIZON := Color("#b9a988")
const GROUND_HORIZON := Color("#8f8574")
const GROUND_BOTTOM := Color("#3c352c")
const FOG_COLOR := Color("#b9ab8d")
const FOG_DENSITY: float = 0.0006
const AMBIENT_GAME := Color("#9aa0a8")
const AMBIENT_NEUTRAL := Color("#808080")
const NEUTRAL_BG := Color("#2e2e33")


static func build_game_env() -> Environment:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = SKY_TOP
	sky_mat.sky_horizon_color = SKY_HORIZON
	sky_mat.ground_horizon_color = GROUND_HORIZON
	sky_mat.ground_bottom_color = GROUND_BOTTOM
	sky_mat.sun_angle_max = 30.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_GAME
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = FOG_COLOR
	env.fog_density = FOG_DENSITY
	env.fog_sky_affect = 0.25
	return env


static func build_neutral_env() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = NEUTRAL_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_NEUTRAL
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = false
	return env
