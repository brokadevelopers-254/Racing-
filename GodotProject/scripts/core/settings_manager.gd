extends Node

## Autoload: typed, clamped access to user settings. Persists through SaveManager.

signal settings_changed(key: String, value: Variant)

const RANGES: Dictionary = {
	"steering_sensitivity": Vector2(0.5, 1.8),
	"accel_sensitivity": Vector2(0.5, 1.8),
	"brake_sensitivity": Vector2(0.5, 1.8),
	"control_opacity": Vector2(0.25, 1.0),
}

var _values: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_values = SaveManager.data.get("settings", SaveManager.default_document()["settings"]).duplicate(true)
	SaveManager.saved.connect(_on_save_written)


func steering_sensitivity() -> float:
	return float(_values.get("steering_sensitivity", 1.0))


func accel_sensitivity() -> float:
	return float(_values.get("accel_sensitivity", 1.0))


func brake_sensitivity() -> float:
	return float(_values.get("brake_sensitivity", 1.0))


func control_opacity() -> float:
	return float(_values.get("control_opacity", 0.75))


func auto_drive() -> bool:
	return bool(_values.get("auto_drive", false))


func fps_target() -> int:
	return int(_values.get("target_fps", 60))


func set_fps_target(fps: int) -> void:
	set_value("target_fps", 30 if fps <= 30 else 60)
	Engine.max_fps = fps_target()


func show_performance_overlay() -> bool:
	return bool(_values.get("show_performance_overlay", false))


func tilt_steering() -> bool:
	return bool(_values.get("tilt_steering", false))


func selected_vehicle() -> String:
	var vehicle := str(SaveManager.data.get("selected_vehicle", "rally"))
	return vehicle if SaveManager.VEHICLE_IDS.has(vehicle) else "rally"


func set_selected_vehicle(vehicle_id: String) -> void:
	if not SaveManager.VEHICLE_IDS.has(vehicle_id):
		return
	SaveManager.data["selected_vehicle"] = vehicle_id
	SaveManager.save_data()


func set_value(key: String, value: Variant) -> void:
	if not _values.has(key):
		push_warning("Unknown setting: %s" % key)
		return
	if RANGES.has(key):
		var range_values: Vector2 = RANGES[key]
		value = clampf(float(value), range_values.x, range_values.y)
	_values[key] = value
	SaveManager.update_setting(key, value)
	settings_changed.emit(key, value)


func get_value(key: String, fallback: Variant = null) -> Variant:
	return _values.get(key, fallback)


func _on_save_written() -> void:
	_values = SaveManager.data.get("settings", _values).duplicate(true)
