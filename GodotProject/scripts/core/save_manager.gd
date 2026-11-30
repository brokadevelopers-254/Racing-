extends Node

## Autoload: local persistence for settings, records and the best-lap ghost.
## All reads go through sanitize(), so a corrupted or hand-edited save file can
## never crash the game or hand impossible values to gameplay code.

const SAVE_PATH := "user://nairobi_racing_save.json"
const SCHEMA_VERSION := 1
const MAX_RECORDS := 5
const VEHICLE_IDS: Array[String] = ["rally", "nganya", "safari"]

signal saved

var data: Dictionary = {}


func _ready() -> void:
	data = load_data()


static func default_document() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"selected_vehicle": "rally",
		"records": [],
		"best_lap": {},
		"settings": {
			"steering_sensitivity": 1.0,
			"accel_sensitivity": 1.0,
			"brake_sensitivity": 1.0,
			"auto_drive": false,
			"tilt_steering": false,
			"control_opacity": 0.75,
			"target_fps": 60,
			"show_performance_overlay": false,
			"graphics_quality": "high",
			"master_volume": 0.9,
			"music_volume": 0.7,
			"vehicle_volume": 0.9,
			"effects_volume": 0.85,
			"ambience_volume": 0.6,
			"ui_volume": 0.8,
			"vehicle_paints": {},
		},
		"ghost": {},
	}


## Returns a guaranteed-valid document. Unknown or malformed fields fall back
## to defaults per field instead of discarding the player's whole save.
static func sanitize(raw: Variant) -> Dictionary:
	var clean := default_document()
	if not raw is Dictionary:
		return clean
	var source: Dictionary = raw

	if int(source.get("schema_version", 0)) != SCHEMA_VERSION:
		return clean

	var vehicle := str(source.get("selected_vehicle", "rally"))
	clean["selected_vehicle"] = vehicle if VEHICLE_IDS.has(vehicle) else "rally"

	var records: Array = []
	var raw_records: Variant = source.get("records", [])
	if raw_records is Array:
		for entry: Variant in raw_records:
			if not entry is Dictionary:
				continue
			var record: Dictionary = entry
			var lap_time := float(record.get("lap_time", 0.0))
			if not is_finite(lap_time) or lap_time <= 0.0 or lap_time > 3600.0:
				continue
			records.append({
				"vehicle": str(record.get("vehicle", "rally")),
				"lap_time": lap_time,
				"recorded_unix": int(record.get("recorded_unix", 0)),
			})
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["lap_time"] < b["lap_time"])
	if records.size() > MAX_RECORDS:
		records = records.slice(0, MAX_RECORDS)
	clean["records"] = records

	var best_lap: Variant = source.get("best_lap", {})
	clean["best_lap"] = _sanitize_best_lap(best_lap)

	var raw_settings: Variant = source.get("settings", {})
	if raw_settings is Dictionary:
		var settings: Dictionary = clean["settings"]
		for key: String in settings.keys():
			if raw_settings.has(key):
				settings[key] = _sanitize_setting(key, raw_settings[key], settings[key])

	clean["ghost"] = _sanitize_ghost(source.get("ghost", {}))
	return clean


static func _sanitize_setting(key: String, raw: Variant, fallback: Variant) -> Variant:
	if raw == null:
		return fallback
	match key:
		"steering_sensitivity", "accel_sensitivity", "brake_sensitivity":
			var value := float(raw)
			if not is_finite(value):
				return fallback
			return clampf(value, 0.5, 1.8)
		"control_opacity":
			var opacity := float(raw)
			if not is_finite(opacity):
				return fallback
			return clampf(opacity, 0.25, 1.0)
		"auto_drive", "tilt_steering", "show_performance_overlay":
			return raw if raw is bool else fallback
		"target_fps":
			var fps := int(raw)
			return fps if fps in [30, 60, 120] else fallback
		"graphics_quality":
			var quality := str(raw)
			return quality if quality in ["low", "medium", "high"] else fallback
		"vehicle_paints":
			var paints: Dictionary = {}
			if raw is Dictionary:
				for vehicle_id: Variant in (raw as Dictionary).keys():
					var index := int((raw as Dictionary)[vehicle_id])
					if index >= 0 and index <= 7:
						paints[str(vehicle_id)] = index
			return paints
		"master_volume", "music_volume", "vehicle_volume", "effects_volume", "ambience_volume", "ui_volume":
			var level := float(raw)
			if not is_finite(level):
				return fallback
			return clampf(level, 0.0, 1.0)
		_:
			return fallback


static func _sanitize_best_lap(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var lap_time := float(raw.get("lap_time", 0.0))
	if not is_finite(lap_time) or lap_time <= 0.0 or lap_time > 3600.0:
		return {}
	var vehicle := str(raw.get("vehicle", "rally"))
	return {
		"lap_time": lap_time,
		"vehicle": vehicle if VEHICLE_IDS.has(vehicle) else "rally",
	}


static func _sanitize_ghost(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var samples: Variant = raw.get("samples", [])
	if not samples is Array or (samples as Array).is_empty():
		return {}
	var clean_samples: Array = []
	for entry: Variant in samples:
		if not entry is Dictionary:
			return {}
		var sample: Dictionary = entry
		var t := float(sample.get("t", -1.0))
		var x := float(sample.get("x", 0.0))
		var z := float(sample.get("z", 0.0))
		var heading := float(sample.get("heading", 0.0))
		if not (is_finite(t) and is_finite(x) and is_finite(z) and is_finite(heading)) or t < 0.0:
			return {}
		clean_samples.append({"t": t, "x": x, "z": z, "heading": heading})
		if clean_samples.size() > 20000:
			return {}
	return {"samples": clean_samples}


func load_data() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return default_document()
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("Save file exists but could not be opened; using defaults.")
		return default_document()
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	var clean := sanitize(parsed)
	if not parsed is Dictionary or clean.is_empty():
		push_warning("Save file was unreadable or from another schema; using defaults.")
	return clean


func save_data() -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Could not open %s for writing." % SAVE_PATH)
		return false
	file.store_string(JSON.stringify(data, "\t", false))
	file.close()
	saved.emit()
	return true


func record_lap(vehicle_id: String, lap_time: float, recorded_unix: int) -> void:
	if not is_finite(lap_time) or lap_time <= 0.0:
		return
	var records: Array = data.get("records", [])
	records.append({"vehicle": vehicle_id, "lap_time": lap_time, "recorded_unix": recorded_unix})
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["lap_time"] < b["lap_time"])
	data["records"] = records.slice(0, MAX_RECORDS)
	var best_lap: Dictionary = data.get("best_lap", {})
	var previous := float(best_lap.get("lap_time", 0.0))
	if previous <= 0.0 or lap_time < previous:
		data["best_lap"] = {"lap_time": lap_time, "vehicle": vehicle_id}
	save_data()


func update_setting(key: String, value: Variant) -> void:
	var settings: Dictionary = data.get("settings", {})
	settings[key] = _sanitize_setting(key, value, settings.get(key, null))
	data["settings"] = settings
	save_data()


func setting(key: String, fallback: Variant = null) -> Variant:
	var settings: Dictionary = data.get("settings", {})
	return settings.get(key, fallback)
