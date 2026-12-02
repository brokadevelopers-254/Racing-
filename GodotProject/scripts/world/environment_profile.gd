class_name EnvironmentProfile
extends RefCounted

## Gate 2.6 lighting presets for the Nairobi CBD.
##
## The city is built once; only the WorldEnvironment and the sun change, so a
## future time-of-day selection never has to regenerate geometry. Golden hour is
## the shipped default for the race scene. Values stay inside plain Godot
## Environment / ProceduralSkyMaterial properties (mobile renderer, no custom
## shaders, no real-time GI).

const DEFAULT := "golden_hour"

const PRESETS := {
	"golden_hour": {
		"sun_rotation": Vector3(-0.66, -1.02, 0.0),
		"sun_color": Color(1.0, 0.83, 0.64),
		"sun_energy": 1.95,
		"sky_top": Color(0.18, 0.37, 0.66),
		"sky_horizon": Color(0.98, 0.66, 0.40),
		"sky_sun_angle": 9.0,
		"sky_sun_curve": 0.12,
		"ground_horizon": Color(0.62, 0.55, 0.45),
		"ground_bottom": Color(0.26, 0.26, 0.24),
		"ambient_color": Color(0.64, 0.7, 0.84),
		"ambient_energy": 0.66,
		"exposure": 1.0,
		"glow_intensity": 0.36,
		"glow_bloom": 0.04,
		"fog_color": Color(0.88, 0.79, 0.66),
		"fog_density": 0.00085,
		"fog_sun_scatter": 0.32,
		"fog_aerial": 0.3,
		"shadow_distance": 170.0,
		"shadow_softness": 1.35,
	},
	"bright_day": {
		"sun_rotation": Vector3(-0.95, -0.7, 0.0),
		"sun_color": Color(1.0, 0.96, 0.9),
		"sun_energy": 1.7,
		"sky_top": Color(0.16, 0.38, 0.72),
		"sky_horizon": Color(0.72, 0.82, 0.92),
		"sky_sun_angle": 14.0,
		"sky_sun_curve": 0.08,
		"ground_horizon": Color(0.58, 0.6, 0.6),
		"ground_bottom": Color(0.24, 0.26, 0.25),
		"ambient_color": Color(0.68, 0.76, 0.9),
		"ambient_energy": 0.85,
		"exposure": 1.0,
		"glow_intensity": 0.18,
		"glow_bloom": 0.02,
		"fog_color": Color(0.8, 0.84, 0.88),
		"fog_density": 0.0009,
		"fog_sun_scatter": 0.2,
		"fog_aerial": 0.25,
		"shadow_distance": 200.0,
		"shadow_softness": 1.1,
	},
	"sunset": {
		"sun_rotation": Vector3(-0.28, -1.35, 0.0),
		"sun_color": Color(1.0, 0.62, 0.38),
		"sun_energy": 1.6,
		"sky_top": Color(0.2, 0.22, 0.42),
		"sky_horizon": Color(0.98, 0.55, 0.36),
		"sky_sun_angle": 8.0,
		"sky_sun_curve": 0.18,
		"ground_horizon": Color(0.45, 0.35, 0.3),
		"ground_bottom": Color(0.16, 0.15, 0.16),
		"ambient_color": Color(0.5, 0.52, 0.7),
		"ambient_energy": 0.5,
		"exposure": 1.1,
		"glow_intensity": 0.4,
		"glow_bloom": 0.08,
		"fog_color": Color(0.7, 0.48, 0.38),
		"fog_density": 0.0014,
		"fog_sun_scatter": 0.45,
		"fog_aerial": 0.35,
		"shadow_distance": 150.0,
		"shadow_softness": 1.0,
	},
	"night": {
		"sun_rotation": Vector3(-0.9, 1.2, 0.0),
		"sun_color": Color(0.55, 0.66, 0.92),
		"sun_energy": 0.22,
		"sky_top": Color(0.02, 0.03, 0.08),
		"sky_horizon": Color(0.08, 0.1, 0.18),
		"sky_sun_angle": 4.0,
		"sky_sun_curve": 0.3,
		"ground_horizon": Color(0.06, 0.07, 0.09),
		"ground_bottom": Color(0.02, 0.02, 0.03),
		"ambient_color": Color(0.32, 0.4, 0.6),
		"ambient_energy": 0.35,
		"exposure": 1.15,
		"glow_intensity": 0.55,
		"glow_bloom": 0.1,
		"fog_color": Color(0.1, 0.12, 0.18),
		"fog_density": 0.0018,
		"fog_sun_scatter": 0.1,
		"fog_aerial": 0.2,
		"shadow_distance": 120.0,
		"shadow_softness": 0.9,
	},
}


static func presets() -> PackedStringArray:
	return PackedStringArray(PRESETS.keys())


## Applies a preset in place. Safe to call with missing nodes: the race scene and
## the garage both own their own environment.
static func apply(environment: Environment, sun: DirectionalLight3D,
		preset: String = DEFAULT) -> void:
	if environment == null:
		return
	var values: Dictionary = PRESETS.get(preset, PRESETS[DEFAULT])
	var sky_material: ProceduralSkyMaterial = null
	if environment.sky != null:
		sky_material = environment.sky.sky_material as ProceduralSkyMaterial
	if sky_material != null:
		sky_material.sky_top_color = values["sky_top"]
		sky_material.sky_horizon_color = values["sky_horizon"]
		sky_material.sky_curve = 0.12
		sky_material.sun_angle_max = float(values["sky_sun_angle"])
		sky_material.sun_curve = float(values["sky_sun_curve"])
		sky_material.ground_horizon_color = values["ground_horizon"]
		sky_material.ground_bottom_color = values["ground_bottom"]
		sky_material.ground_curve = 0.06
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_color = values["ambient_color"]
	environment.ambient_light_energy = float(values["ambient_energy"])
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = float(values["exposure"])
	environment.glow_enabled = true
	environment.glow_intensity = float(values["glow_intensity"])
	environment.glow_bloom = float(values["glow_bloom"])
	environment.fog_enabled = true
	environment.fog_light_color = values["fog_color"]
	environment.fog_density = float(values["fog_density"])
	environment.fog_sun_scatter = float(values["fog_sun_scatter"])
	environment.fog_aerial_perspective = float(values["fog_aerial"])
	environment.fog_sky_affect = 0.25
	if sun != null:
		sun.rotation = values["sun_rotation"]
		sun.light_color = values["sun_color"]
		sun.light_energy = float(values["sun_energy"])
		sun.light_angular_distance = float(values.get("shadow_softness", 0.9))
		sun.shadow_enabled = true
		sun.shadow_bias = 0.05
		sun.shadow_normal_bias = 1.8
		sun.directional_shadow_max_distance = float(values["shadow_distance"])
		sun.directional_shadow_fade_start = 0.82
