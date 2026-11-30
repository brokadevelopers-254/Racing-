class_name TrackDataLoader
extends RefCounted

## Loads and validates the single generated Godot data set (metres, +X east,
## +Z south, heading 0 = north). Every check here mirrors a check in
## Tools/Migration/validate_godot_data.mjs and tests/test_track_data.gd, so the
## renderer can never silently consume mirrored or stale map data.

const TRACK_PATH := "res://data/nairobi_track.json"
const VEHICLE_PATH := "res://data/vehicle_configs.json"
const SCHEMA_VERSION := 1
const EXPECTED_CIRCUIT_LENGTH_M := 1326.3
const EXPECTED_GATE_ORDER: Array[String] = [
	"kicc", "archives", "afya-centre", "times-tower", "nyayo-stadium", "uhuru-park", "finish-line",
]
const REQUIRED_LANDMARKS: Array[String] = [
	"kicc", "times-tower", "parliament", "uhuru-park", "nyayo-stadium",
	"archives", "railway-station", "afya-centre", "jamia-mosque", "uon-towers",
]

var track: Dictionary = {}
var vehicles: Array[VehicleConfig] = []
var errors: PackedStringArray = []


func load_all() -> bool:
	errors.clear()
	track = _read_json(TRACK_PATH)
	vehicles.clear()
	if track.is_empty():
		errors.append("Could not read %s" % TRACK_PATH)
		return false
	for problem: String in validate_track(track):
		errors.append(problem)
	var vehicle_data := _read_json(VEHICLE_PATH)
	if vehicle_data.is_empty():
		errors.append("Could not read %s" % VEHICLE_PATH)
	else:
		for problem: String in validate_vehicles(vehicle_data):
			errors.append(problem)
		for entry: Variant in vehicle_data.get("vehicles", []):
			vehicles.append(VehicleConfig.from_dictionary(entry))
	if not errors.is_empty():
		for problem: String in errors:
			push_error("Track data: %s" % problem)
		return false
	return true


func spawn_position() -> Vector3:
	var spawn: Dictionary = track.get("spawn", {})
	return Vector3(float(spawn.get("x", 0.0)), float(spawn.get("y", 0.0)), float(spawn.get("z", 0.0)))


func spawn_heading() -> float:
	var spawn: Dictionary = track.get("spawn", {})
	return float(spawn.get("heading_rad", 0.0))


func find_vehicle(vehicle_id: String) -> VehicleConfig:
	for config: VehicleConfig in vehicles:
		if str(config.id) == vehicle_id:
			return config
	return vehicles[0] if not vehicles.is_empty() else VehicleConfig.new()


func checkpoint_gates() -> Array:
	return track.get("checkpoints", [])


func racing_line_points() -> Array:
	return track.get("racing_line", [])


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func validate_track(data: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	_require(problems, int(data.get("schema_version", 0)) == SCHEMA_VERSION, "schema_version must be %d" % SCHEMA_VERSION)
	_require(problems, str(data.get("units", "")) == "metres", "data must be in metres")

	var spawn: Dictionary = data.get("spawn", {})
	_require(problems, _approximately(float(spawn.get("x", 0.0)), -168.0), "spawn x must be -168 m")
	_require(problems, _approximately(float(spawn.get("z", 0.0)), -50.5), "spawn z must be -50.5 m")
	_require(problems, absf(float(spawn.get("heading_rad", 0.0)) - PI / 2.0) < 0.0001, "spawn must face east (PI/2)")

	var gates: Array = data.get("checkpoints", [])
	_require(problems, gates.size() == 7, "there must be six checkpoints plus the finish gate")
	if gates.size() == 7:
		var ids: PackedStringArray = PackedStringArray()
		var finish_count := 0
		for gate: Variant in gates:
			var entry: Dictionary = gate
			ids.append(str(entry.get("id", "")))
			if bool(entry.get("is_finish_line", false)):
				finish_count += 1
			_require(problems, float(entry.get("radius_m", 0.0)) > 0.0, "gate %s needs a positive radius" % entry.get("id", "?"))
			_require(problems, is_finite(float(entry.get("x", NAN))) and is_finite(float(entry.get("z", NAN))), "gate %s has non-finite coordinates" % entry.get("id", "?"))
		_require(problems, ",".join(ids) == ",".join(EXPECTED_GATE_ORDER), "checkpoint order must be KICC..Uhuru Park..finish")
		_require(problems, finish_count == 1 and bool((gates[6] as Dictionary).get("is_finish_line", false)), "only the last gate is the finish")
	var stored_order: Variant = data.get("checkpoint_order", [])
	_require(problems, Array(EXPECTED_GATE_ORDER) == Array(stored_order), "checkpoint_order mirror must match the gate table")

	var line: Array = data.get("racing_line", [])
	_require(problems, line.size() == 23, "racing line must have 23 points")
	var length := circuit_length(data)
	_require(problems, absf(length - EXPECTED_CIRCUIT_LENGTH_M) < 0.2, "circuit length must be 1326.3 m (got %.1f)" % length)

	var bounds: Dictionary = data.get("world_bounds", {})
	var min_x := float(bounds.get("min_x", 0.0))
	var max_x := float(bounds.get("max_x", 0.0))
	var min_z := float(bounds.get("min_z", 0.0))
	var max_z := float(bounds.get("max_z", 0.0))
	_require(problems, max_x > min_x and max_z > min_z, "world bounds must be a positive rectangle")
	for point: Variant in line:
		var entry: Dictionary = point
		var x := float(entry.get("x", NAN))
		var z := float(entry.get("z", NAN))
		_require(problems, is_finite(x) and is_finite(z), "racing line has non-finite coordinates")
		_require(problems, x >= min_x and x <= max_x and z >= min_z and z <= max_z, "racing line leaves world bounds")

	var streets: Array = data.get("streets", [])
	_require(problems, streets.size() == 8, "there must be eight named streets")
	for street: Variant in streets:
		var entry: Dictionary = street
		var axis := str(entry.get("axis", ""))
		_require(problems, axis == "ns" or axis == "ew", "street %s has an invalid axis" % entry.get("id", "?"))
		_require(problems, float(entry.get("width", 0.0)) > 0.0, "street %s needs a width" % entry.get("id", "?"))
		_require(problems, float(entry.get("end", 0.0)) > float(entry.get("start", 0.0)), "street %s needs a forward span" % entry.get("id", "?"))
		_require(problems, typeof(entry.get("has_median", null)) == TYPE_BOOL, "street %s needs a median flag" % entry.get("id", "?"))

	var landmarks: Array = data.get("landmarks", [])
	_require(problems, landmarks.size() == 10, "there must be ten landmarks")
	var landmark_ids: PackedStringArray = PackedStringArray()
	for landmark: Variant in landmarks:
		landmark_ids.append(str((landmark as Dictionary).get("id", "")))
	for required: String in REQUIRED_LANDMARKS:
		_require(problems, landmark_ids.has(required), "missing landmark %s" % required)

	_require(problems, (data.get("roundabouts", []) as Array).size() == 5, "there must be five roundabouts")
	_require(problems, (data.get("city_blocks", []) as Array).size() == 20, "there must be twenty city blocks")
	return problems


static func validate_vehicles(data: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	_require(problems, int(data.get("schema_version", 0)) == SCHEMA_VERSION, "vehicle schema_version must be %d" % SCHEMA_VERSION)
	var entries: Array = data.get("vehicles", [])
	_require(problems, entries.size() == 3, "there must be three vehicle presets")
	var ids: PackedStringArray = PackedStringArray()
	for entry: Variant in entries:
		var config := VehicleConfig.from_dictionary(entry)
		ids.append(str(config.id))
		for problem: String in config.validate():
			problems.append(problem)
		_require(problems, config.max_speed_kph() > 100.0, "%s speed cap is implausibly low" % config.id)
	_require(problems, ids == PackedStringArray(["rally", "nganya", "safari"]), "vehicle ids must stay rally, nganya, safari")
	if entries.size() == 3:
		var rally := VehicleConfig.from_dictionary(entries[0])
		var nganya := VehicleConfig.from_dictionary(entries[1])
		_require(problems, rally.mass_kg < nganya.mass_kg, "the Nganya must stay heavier than the Rally GT")
		_require(problems, rally.max_steer_rate_rad > nganya.max_steer_rate_rad, "the Rally GT must turn tighter than the Nganya")
	return problems


static func circuit_length(data: Dictionary) -> float:
	var line: Array = data.get("racing_line", [])
	if line.size() < 2:
		return 0.0
	var total := 0.0
	for index in line.size():
		var current: Dictionary = line[index]
		var next: Dictionary = line[(index + 1) % line.size()]
		total += Vector2(
			float(next.get("x", 0.0)) - float(current.get("x", 0.0)),
			float(next.get("z", 0.0)) - float(current.get("z", 0.0)),
		).length()
	return total


## Left-hand lane offset from a street centreline, as a fraction of its width.
## `direction` is +1 along increasing axis coordinates (south / east).
## Northbound keeps west of the centreline, eastbound keeps north of it.
static func left_lane_offset(axis: String, direction: int) -> Vector2:
	if axis == "ns":
		return Vector2(0.25 * float(direction), 0.0)
	return Vector2(0.0, -0.25 * float(direction))


static func _require(problems: PackedStringArray, condition: bool, message: String) -> void:
	if not condition:
		problems.append(message)


static func _approximately(value: float, expected: float) -> bool:
	return absf(value - expected) < 0.0001
