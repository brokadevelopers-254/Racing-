extends MigrationTestCase

## Vehicle-side rules: nitro timing at multiple frame rates, save sanitization,
## ghost interpolation, recovery poses and the input map contract.


func suite_name() -> String:
	return "vehicle rules"


func run() -> void:
	_test_nitro_timing()
	_test_nitro_hold_does_not_chain()
	_test_vehicle_configs()
	_test_save_sanitization()
	_test_recovery()
	_test_ghost()
	_test_input_map()


func _simulate_nitro(fps: int, seconds: float) -> NitroController:
	var nitro := NitroController.new()
	var dt := 1.0 / float(fps)
	var steps := int(round(seconds * float(fps)))
	for step in steps:
		nitro.tick(dt, step == 0)
	return nitro


func _test_nitro_timing() -> void:
	for fps: int in [30, 60, 144]:
		var after_burst := _simulate_nitro(fps, 3.4)
		check_equal(after_burst.phase, NitroController.Phase.ACTIVE, "nitro still active at 3.4 s at %d fps" % fps)
		check_float(after_burst.speed_multiplier(), 1.42, 0.0001, "nitro multiplier is 1.42x at %d fps" % fps)
		var after_drain := _simulate_nitro(fps, 3.6)
		check_equal(after_drain.phase, NitroController.Phase.COOLDOWN, "nitro drains after 3.5 s at %d fps" % fps)
		var after_recharge := _simulate_nitro(fps, 9.6)
		check_equal(after_recharge.phase, NitroController.Phase.READY, "nitro is ready after 9.5 s at %d fps" % fps)
		check_float(after_recharge.charge(), 1.0, 0.0001, "a recharged bar reads 100%% at %d fps" % fps)


func _test_nitro_hold_does_not_chain() -> void:
	var nitro := NitroController.new()
	var elapsed := 0.0
	while elapsed < 9.4:
		nitro.tick(1.0 / 60.0, true)
		elapsed += 1.0 / 60.0
	check_equal(nitro.phase, NitroController.Phase.COOLDOWN, "holding nitro cannot restart the burst before the recharge ends")
	while elapsed < 9.6:
		nitro.tick(1.0 / 60.0, true)
		elapsed += 1.0 / 60.0
	check_equal(nitro.phase, NitroController.Phase.ACTIVE, "a still-held button starts a fresh burst once fully recharged")
	nitro.tick(1.0 / 60.0, false)
	nitro.reset()
	nitro.tick(1.0 / 60.0, true)
	check_equal(nitro.phase, NitroController.Phase.ACTIVE, "a fresh press after reset starts a burst")


func _test_vehicle_configs() -> void:
	var data := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var entries: Array = data.get("vehicles", [])
	check_equal(entries.size(), 3, "three vehicle configs load")
	var seen_steering: Dictionary = {}
	for entry: Variant in entries:
		var config := VehicleConfig.from_dictionary(entry)
		check(config.validate().is_empty(), "%s config is internally valid" % config.id)
		seen_steering[snappedf(config.max_steer_rate_rad, 0.01)] = true
	check_equal(seen_steering.size(), 3, "each vehicle has a distinct steering rate")

	var bad := VehicleConfig.from_dictionary(entries[0])
	bad.mass_kg = 90.0
	bad.max_speed_mps = 0.0
	check(bad.validate().size() >= 2, "an implausible config is rejected by validation")


func _test_save_sanitization() -> void:
	var save_script: GDScript = load("res://scripts/core/save_manager.gd")
	var clean: Dictionary = save_script.sanitize(null)
	check_equal(str(clean.get("selected_vehicle", "")), "rally", "a missing save falls back to the default vehicle")
	check_equal((clean.get("records", []) as Array).size(), 0, "a missing save has no records")

	var corrupt: Dictionary = {
		"schema_version": 1,
		"selected_vehicle": "not-a-car",
		"records": [
			{"vehicle": "rally", "lap_time": -4.0},
			{"vehicle": "rally", "lap_time": INF},
			{"vehicle": "rally", "lap_time": 61.5},
			"not-a-record",
		],
		"best_lap": {"lap_time": -1.0},
		"settings": {"steering_sensitivity": 99.0, "control_opacity": 0.1, "auto_drive": "yes"},
		"ghost": {"samples": [{"t": -2.0, "x": 0.0, "z": 0.0, "heading": 0.0}]},
	}
	var sanitized: Dictionary = save_script.sanitize(corrupt)
	check_equal(str(sanitized.get("selected_vehicle", "")), "rally", "an unknown vehicle falls back to rally")
	check_equal((sanitized.get("records", []) as Array).size(), 1, "invalid lap records are discarded")
	check(sanitized.get("best_lap", {}).is_empty(), "an invalid best lap is discarded")
	check_float(float(sanitized.get("settings", {}).get("steering_sensitivity", 0.0)), 1.8, 0.001, "sensitivity clamps to its maximum")
	check_float(float(sanitized.get("settings", {}).get("control_opacity", 0.0)), 0.25, 0.001, "opacity clamps to its minimum")
	check_equal(bool(sanitized.get("settings", {}).get("auto_drive", true)), false, "a non-boolean setting falls back")
	check(sanitized.get("ghost", {}).is_empty(), "a negative-time ghost is discarded")

	var future: Dictionary = save_script.sanitize({"schema_version": 99, "records": [{"lap_time": 10.0}]})
	check_equal((future.get("records", []) as Array).size(), 0, "a future schema version falls back to defaults")


func _test_recovery() -> void:
	var data := TrackDataLoader._read_json(TrackDataLoader.TRACK_PATH)
	var pose := VehicleRecovery.nearest_street_pose(data, Vector3(200.0, 0.0, -45.0), Vector3(55.0, 0.0, -45.0))
	check_float(float(pose.get("z", 999.0)), -45.0, 0.01, "recovery snaps onto Kenyatta Avenue")
	check(is_finite(float(pose.get("heading_rad", NAN))), "recovery produces a finite heading")

	var roundabout_pose := VehicleRecovery.nearest_street_pose(data, Vector3(-95.0, 0.0, -45.0), Vector3(-95.0, 0.0, 0.0))
	var centre := Vector2(-95.0, -45.0)
	var distance := Vector2(float(roundabout_pose.get("x", 0.0)), float(roundabout_pose.get("z", 0.0))).distance_to(centre)
	check(distance > 8.5, "recovery never lands inside a roundabout island")

	var spawn: Dictionary = data.get("spawn", {})
	check_float(float(spawn.get("x", 0.0)), -168.0, 0.0001, "recovery data still uses the documented spawn")


func _test_ghost() -> void:
	var recorder := GhostRecorder.new()
	for step in 40:
		recorder.record(0.05, Vector3(float(step), 0.0, 2.0), 0.0)
	check(recorder.sample_count() > 10 and recorder.sample_count() < 25, "ghost samples at the configured interval")

	var samples: Array = [
		{"t": 0.0, "x": 0.0, "z": 0.0, "heading": 0.0},
		{"t": 1.0, "x": 10.0, "z": 20.0, "heading": PI / 2.0},
	]
	var midpoint := GhostRecorder.sample_at(samples, 0.5)
	check_float(float(midpoint.get("x", 0.0)), 5.0, 0.001, "ghost interpolation lerps X")
	check_float(float(midpoint.get("z", 0.0)), 10.0, 0.001, "ghost interpolation lerps Z")
	check_float(float(midpoint.get("heading", 0.0)), PI / 4.0, 0.001, "ghost heading interpolation wraps correctly")
	check(GhostRecorder.sample_at([], 1.0).is_empty(), "an empty ghost has no samples")

	var wrapped: Array = [
		{"t": 0.0, "x": 0.0, "z": 0.0, "heading": PI - 0.1},
		{"t": 1.0, "x": 0.0, "z": 0.0, "heading": -PI + 0.1},
	]
	var crossed := GhostRecorder.sample_at(wrapped, 0.5)
	var heading := float(crossed.get("heading", 0.0))
	check(absf(absf(heading) - PI) < 0.2, "ghost heading takes the short way across the -PI/PI seam")


func _test_input_map() -> void:
	for action: String in [
		"accelerate", "brake", "steer_left", "steer_right", "handbrake", "nitro",
		"camera_next", "recover", "pause",
	]:
		check(InputMap.has_action(action), "input action '%s' exists" % action)
	check_equal(InputMap.action_get_events("accelerate").size() > 0, true, "accelerate has bound inputs")
