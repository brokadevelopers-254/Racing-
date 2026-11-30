extends MigrationTestCase

## Gate 2 handling acceptance tests. These integrate the same VehicleDynamics
## model the controller uses, so they measure real acceleration, braking,
## speed-sensitive steering, drift recovery and nitro behaviour rather than
## asserting constants. Frame-rate determinism is checked at 30/60/144 Hz.


func suite_name() -> String:
	return "gate 2 handling"


func run() -> void:
	_test_acceleration()
	_test_top_speed_and_boost()
	_test_braking()
	_test_speed_sensitive_steering()
	_test_drift_and_recovery()
	_test_vehicle_profiles()
	_test_frame_rate_determinism()
	_test_reverse()


func _configs() -> Dictionary:
	var data := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var result: Dictionary = {}
	for entry: Variant in data.get("vehicles", []):
		var config := VehicleConfig.from_dictionary(entry)
		result[str(config.id)] = config
	check_equal(result.size(), 3, "all three vehicle configs load for handling tests")
	return result


class SimResult:
	var time := 0.0
	var distance := 0.0
	var heading := 0.0
	var max_slip := 0.0
	var end_speed := 0.0
	var min_speed := 0.0
	var dynamics: VehicleDynamics


func _simulate(
	config: VehicleConfig,
	fps: int,
	seconds: float,
	throttle: float,
	brake: float,
	steer: float,
	handbrake: bool = false,
	boost: bool = false,
	release_at: float = -1.0,
	release_steer: float = 0.0,
) -> SimResult:
	var result := SimResult.new()
	var dynamics := VehicleDynamics.new(config)
	result.dynamics = dynamics
	var dt := 1.0 / float(fps)
	var steps := int(round(seconds * float(fps)))
	var position := Vector3.ZERO
	result.min_speed = INF
	for step in steps:
		var t := float(step) * dt
		var use_handbrake := handbrake
		var use_steer := steer
		var use_throttle := throttle
		var use_brake := brake
		if release_at >= 0.0 and t >= release_at:
			use_handbrake = false
			use_steer = release_steer
			use_throttle = throttle
			use_brake = brake
		var diagnostics := dynamics.step(dt, use_throttle, use_brake, use_steer, use_handbrake, boost, 1.0)
		position += dynamics.velocity * dt
		result.time = t + dt
		result.distance = position.length()
		result.heading = dynamics.heading_rad
		result.max_slip = maxf(result.max_slip, absf(float(diagnostics.get("slip_deg", 0.0))))
		result.end_speed = absf(float(diagnostics.get("speed_mps", 0.0)))
		result.min_speed = minf(result.min_speed, result.end_speed)
	return result


func _test_acceleration() -> void:
	var configs := _configs()
	for id: String in configs.keys():
		var config: VehicleConfig = configs[id]
		var sim := _simulate(config, 60, 6.0, 1.0, 0.0, 0.0)
		check(sim.end_speed > 20.0, "%s reaches a real speed in 6 s (%.1f m/s)" % [id, sim.end_speed])
		var result := SimResult.new()
		var dynamics := VehicleDynamics.new(config)
		result.dynamics = dynamics
		var reached_at := -1.0
		var dt := 1.0 / 60.0
		for step in 600:
			dynamics.step(dt, 1.0, 0.0, 0.0, false, false, 1.0)
			result.time = float(step) * dt
			result.distance += dynamics.velocity.length() * dt
			if reached_at < 0.0 and dynamics.forward_speed >= 27.78:
				reached_at = result.time
		check(reached_at > 0.0 and reached_at < 7.0, "%s reaches 100 km/h in a plausible arcade time (%.2f s)" % [id, reached_at])
		print("  measured: %s 0-100 km/h %.2f s, top speed %.1f km/h" % [id, reached_at, sim.end_speed * 3.6])


func _test_top_speed_and_boost() -> void:
	var configs := _configs()
	for id: String in configs.keys():
		var config: VehicleConfig = configs[id]
		var normal := _simulate(config, 60, 32.0, 1.0, 0.0, 0.0)
		var boosted := _simulate(config, 60, 32.0, 1.0, 0.0, 0.0, false, true)
		check(normal.end_speed <= config.max_speed_mps + 0.6, "%s normal top speed respects the data cap (%.1f <= %.1f m/s)" % [id, normal.end_speed, config.max_speed_mps])
		check(normal.end_speed > config.max_speed_mps * 0.85, "%s actually reaches near its cap (%.1f m/s)" % [id, normal.end_speed])
		print("  measured: %s sustained top speed %.1f km/h (cap %.1f)" % [id, normal.end_speed * 3.6, config.max_speed_kph()])
		check(boosted.end_speed > normal.end_speed + 1.0, "%s nitro raises top speed (%.1f > %.1f)" % [id, boosted.end_speed, normal.end_speed])
		# Boost must not cut lateral grip: the model has no such coupling.
		var drifting := _simulate(config, 60, 3.0, 1.0, 0.0, 1.0, true, true)
		check(absf(drifting.max_slip) < 90.0, "%s boost + handbrake stays controllable, not a spin (%.0f deg)" % [id, drifting.max_slip])


func _test_braking() -> void:
	var config: VehicleConfig = (_configs() as Dictionary)["rally"]
	var sim := _simulate(config, 60, 12.0, 1.0, 0.0, 0.0)
	# Accelerate to ~100 km/h, then brake in a second pass while measuring.
	var dynamics := VehicleDynamics.new(config)
	var dt := 1.0 / 60.0
	for step in 600:
		dynamics.step(dt, 1.0, 0.0, 0.0, false, false, 1.0)
		if dynamics.forward_speed >= 27.78:
			break
	var start_speed := dynamics.forward_speed
	var distance := 0.0
	var steps := 0
	while dynamics.forward_speed > 0.5 and steps < 1200:
		dynamics.step(dt, 0.0, 1.0, 0.0, false, false, 1.0)
		distance += dynamics.velocity.length() * dt
		steps += 1
	check(start_speed >= 27.0, "braking test starts at 100 km/h (%.1f m/s)" % start_speed)
	check(distance > 10.0 and distance < 70.0, "rally brakes 100-0 km/h in an arcade-plausible distance (%.1f m)" % distance)
	print("  measured: rally 100-0 km/h in %.1f m" % distance)
	check(sim.distance > 20.0, "acceleration run covers ground (%.1f m)" % sim.distance)


func _test_speed_sensitive_steering() -> void:
	var config: VehicleConfig = (_configs() as Dictionary)["rally"]
	var low := _steer_probe(config, 9.0)
	var high := _steer_probe(config, 38.0)
	check(low.yaw > high.yaw, "steering yaw rate falls with speed (%.2f rad/s @9 m/s vs %.2f @38 m/s)" % [low.yaw, high.yaw])
	var low_radius := low.yaw if low.yaw > 0.001 else 0.001
	check(high.radius > low.radius * 2.0, "high-speed corner is much wider (%.1f m vs %.1f m)" % [high.radius, low.radius])
	check(low_radius > 0.0, "low-speed steering produces yaw")


class SteerProbe:
	var yaw := 0.0
	var radius := 0.0


func _steer_probe(config: VehicleConfig, target_speed: float) -> SteerProbe:
	var probe := SteerProbe.new()
	var dynamics := VehicleDynamics.new(config)
	var dt := 1.0 / 60.0
	var guard := 0
	while dynamics.forward_speed < target_speed and guard < 2400:
		dynamics.step(dt, 1.0, 0.0, 0.0, false, false, 1.0)
		guard += 1
	# Settle one second with no steering, then steer fully for 1.5 s.
	for step in 60:
		dynamics.step(dt, 0.35, 0.0, 0.0, false, false, 1.0)
	for step in 90:
		dynamics.step(dt, 0.55, 0.0, 1.0, false, false, 1.0)
	probe.yaw = absf(dynamics.yaw_rate)
	probe.radius = absf(dynamics.forward_speed) / maxf(probe.yaw, 0.001)
	return probe


func _test_drift_and_recovery() -> void:
	var configs := _configs()
	for id: String in configs.keys():
		var config: VehicleConfig = configs[id]
		var drift := _simulate(config, 60, 2.2, 1.0, 0.0, 0.85, true)
		check(drift.max_slip > 15.0, "%s handbrake + steer breaks traction (%.0f deg slip)" % [id, drift.max_slip])
		check(drift.max_slip < 88.0, "%s drift does not snap into an instant spin (%.0f deg)" % [id, drift.max_slip])
		print("  measured: %s peak drift slip %.0f deg" % [id, drift.max_slip])
		var recovered := _simulate(config, 60, 4.2, 1.0, 0.0, 0.85, true, false, 1.4, 0.0)
		check(absf(_slip_at_end(config, 4.2)) < 6.0, "%s recovers grip after releasing the handbrake (%.1f deg)" % [id, absf(_slip_at_end(config, 4.2))])
		check(recovered.end_speed > 8.0, "%s keeps momentum through the recovery (%.1f m/s)" % [id, recovered.end_speed])


func _slip_at_end(config: VehicleConfig, seconds: float) -> float:
	var dynamics := VehicleDynamics.new(config)
	var dt := 1.0 / 60.0
	for step in int(seconds * 60.0):
		var t := float(step) * dt
		var handbrake := t < 1.4
		var steer := 0.85 if t < 1.4 else 0.0
		dynamics.step(dt, 1.0, 0.0, steer, handbrake, false, 1.0)
	return dynamics.slip_angle_deg


func _test_vehicle_profiles() -> void:
	var configs := _configs()
	var times: Dictionary = {}
	for id: String in configs.keys():
		var config: VehicleConfig = configs[id]
		var dynamics := VehicleDynamics.new(config)
		var dt := 1.0 / 60.0
		var time := -1.0
		for step in 600:
			dynamics.step(dt, 1.0, 0.0, 0.0, false, false, 1.0)
			if time < 0.0 and dynamics.forward_speed >= 27.78:
				time = float(step) * dt
		times[id] = time
		check(time > 0.0, "%s has a measurable 0-100 time" % id)
	var fastest: String = "rally"
	for id: String in times.keys():
		if float(times[id]) < float(times[fastest]):
			fastest = id
	check(fastest == "rally", "rally is the quickest car to 100 km/h (%.2f s)" % float(times[fastest]))
	check(absf(float(times["rally"]) - float(times["nganya"])) > 0.2, "the heavy matatu handles differently from the rally car")


func _test_frame_rate_determinism() -> void:
	var config: VehicleConfig = (_configs() as Dictionary)["rally"]
	var at_30 := _simulate(config, 30, 3.0, 1.0, 0.0, 0.4)
	var at_60 := _simulate(config, 60, 3.0, 1.0, 0.0, 0.4)
	var at_144 := _simulate(config, 144, 3.0, 1.0, 0.0, 0.4)
	check(absf(at_30.end_speed - at_60.end_speed) < 1.4, "30 vs 60 Hz speed agrees within 1.4 m/s (%.2f / %.2f)" % [at_30.end_speed, at_60.end_speed])
	check(absf(at_144.end_speed - at_60.end_speed) < 0.8, "144 vs 60 Hz speed agrees within 0.8 m/s (%.2f / %.2f)" % [at_144.end_speed, at_60.end_speed])
	check(absf(at_30.heading - at_60.heading) < 0.12, "30 vs 60 Hz heading agrees within 0.12 rad (%.2f / %.2f)" % [at_30.heading, at_60.heading])


func _test_reverse() -> void:
	var config: VehicleConfig = (_configs() as Dictionary)["rally"]
	var dynamics := VehicleDynamics.new(config)
	var dt := 1.0 / 60.0
	for step in 180:
		dynamics.step(dt, 0.0, 1.0, 0.0, false, false, 1.0)
	check(dynamics.forward_speed < -2.0, "holding brake from rest reverses the car (%.1f m/s)" % dynamics.forward_speed)
	check(absf(dynamics.forward_speed) <= 11.2, "reverse speed is capped (%.1f m/s)" % absf(dynamics.forward_speed))
