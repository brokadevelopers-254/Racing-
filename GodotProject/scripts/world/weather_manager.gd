class_name WeatherManager
extends Node

## Weather profiles ported from the preserved legacy prototypes. Gate 4 wires
## these into grip/braking, fog, sun and rain particles; the multipliers are
## exposed here so the vehicle controller never hardcodes weather behaviour.

signal weather_changed(condition: StringName)

const ORDER: Array[StringName] = [&"clear", &"rainy", &"foggy"]

const PROFILES: Dictionary = {
	&"clear": {
		"label": "Clear Sun",
		"grip_multiplier": 1.0,
		"brake_multiplier": 1.0,
		"visibility_metres": 740.0,
		"fog_density": 0.00135,
		"fog_color": Color(0.835, 0.773, 0.722),
		"sun_intensity": 2.75,
		"sun_color": Color(1.0, 0.812, 0.6),
		"rain_intensity": 0.0,
	},
	&"rainy": {
		"label": "Nairobi Rain",
		"grip_multiplier": 0.62,
		"brake_multiplier": 0.76,
		"visibility_metres": 240.0,
		"fog_density": 0.0095,
		"fog_color": Color(0.267, 0.333, 0.416),
		"sun_intensity": 0.75,
		"sun_color": Color(0.58, 0.64, 0.72),
		"rain_intensity": 1.0,
	},
	&"foggy": {
		"label": "Highland Fog",
		"grip_multiplier": 0.84,
		"brake_multiplier": 0.88,
		"visibility_metres": 90.0,
		"fog_density": 0.025,
		"fog_color": Color(0.78, 0.824, 0.871),
		"sun_intensity": 0.95,
		"sun_color": Color(0.886, 0.91, 0.941),
		"rain_intensity": 0.0,
	},
}

var condition: StringName = &"clear"


func cycle() -> StringName:
	var index := ORDER.find(condition)
	var next: StringName = ORDER[(index + 1) % ORDER.size()]
	set_condition(next)
	return condition


func set_condition(next: StringName) -> void:
	if not PROFILES.has(next) or next == condition:
		return
	condition = next
	weather_changed.emit(condition)


func profile() -> Dictionary:
	return PROFILES.get(condition, PROFILES[&"clear"])


func grip_multiplier() -> float:
	return float(profile().get("grip_multiplier", 1.0))


func brake_multiplier() -> float:
	return float(profile().get("brake_multiplier", 1.0))


func visibility_metres() -> float:
	return float(profile().get("visibility_metres", 500.0))


func apply_environment(environment: Environment, sun: DirectionalLight3D = null) -> void:
	if environment == null:
		return
	var data := profile()
	environment.fog_enabled = true
	environment.fog_density = float(data.get("fog_density", 0.002))
	environment.fog_light_color = data.get("fog_color", Color(0.7, 0.75, 0.8))
	if sun != null:
		sun.light_energy = float(data.get("sun_intensity", 1.0))
		sun.light_color = data.get("sun_color", Color.WHITE)
