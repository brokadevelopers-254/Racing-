class_name VehicleConfig
extends Resource

## Per-vehicle tuning resource. Values come from data/vehicle_configs.json, which
## is generated from the preserved legacy presets and documented as UNTUNED
## starting points. Controllers must never hardcode per-car values.

@export var id: StringName = &""
@export var display_name: String = ""
@export var subtitle: String = ""
@export var plate: String = ""
@export var mass_kg: float = 1400.0
@export var engine_force_n: float = 12000.0
@export var brake_force_n: float = 18000.0
@export var max_steer_rate_rad: float = 2.6
@export var max_speed_mps: float = 60.0
@export var lateral_grip: float = 9.0
@export var drift_grip: float = 0.85
@export var downforce: float = 1.0
@export var suspension_stiffness: float = 34.0
@export var suspension_damping: float = 4.2
@export var nitro_multiplier: float = 1.42
@export var nitro_duration_seconds: float = 3.5
@export var nitro_recharge_seconds: float = 6.0
@export var primary_color: Color = Color("#ea580c")
@export var accent_color: Color = Color("#facc15")


static func from_dictionary(source: Dictionary) -> VehicleConfig:
	var config := VehicleConfig.new()
	config.id = StringName(str(source.get("id", "")))
	config.display_name = str(source.get("display_name", ""))
	config.subtitle = str(source.get("subtitle", ""))
	config.plate = str(source.get("plate", ""))
	config.mass_kg = float(source.get("mass_kg", 1400.0))
	config.engine_force_n = float(source.get("engine_force_n", 12000.0))
	config.brake_force_n = float(source.get("brake_force_n", 18000.0))
	config.max_steer_rate_rad = float(source.get("max_steer_rate_rad", 2.6))
	config.max_speed_mps = float(source.get("max_speed_mps", 60.0))
	config.lateral_grip = float(source.get("lateral_grip", 9.0))
	config.drift_grip = float(source.get("drift_grip", 0.85))
	config.downforce = float(source.get("downforce", 1.0))
	config.suspension_stiffness = float(source.get("suspension_stiffness", 34.0))
	config.suspension_damping = float(source.get("suspension_damping", 4.2))
	config.nitro_multiplier = float(source.get("nitro_multiplier", 1.42))
	config.nitro_duration_seconds = float(source.get("nitro_duration_seconds", 3.5))
	config.nitro_recharge_seconds = float(source.get("nitro_recharge_seconds", 6.0))
	config.primary_color = Color.html(str(source.get("primary_color", "#ea580c")))
	config.accent_color = Color.html(str(source.get("accent_color", "#facc15")))
	return config


func max_speed_kph() -> float:
	return max_speed_mps * 3.6


func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if id == &"":
		problems.append("vehicle id is empty")
	if mass_kg < 500.0 or mass_kg > 4000.0:
		problems.append("%s: implausible mass %.1f kg" % [id, mass_kg])
	if engine_force_n <= 0.0:
		problems.append("%s: engine force must be positive" % id)
	if brake_force_n <= 0.0:
		problems.append("%s: brake force must be positive" % id)
	if max_steer_rate_rad <= 0.0 or max_steer_rate_rad > 6.0:
		problems.append("%s: implausible steer rate %.2f rad/s" % [id, max_steer_rate_rad])
	if max_speed_mps <= 0.0 or max_speed_mps > 120.0:
		problems.append("%s: implausible speed cap %.1f m/s" % [id, max_speed_mps])
	if lateral_grip <= 0.0 or drift_grip <= 0.0 or drift_grip >= 1.0:
		problems.append("%s: implausible grip profile" % id)
	if nitro_multiplier < 1.0 or nitro_duration_seconds <= 0.0 or nitro_recharge_seconds <= 0.0:
		problems.append("%s: implausible nitro profile" % id)
	return problems
