extends MigrationTestCase

## Camera feel rules: monotonic speed FOV, boost kick, frame-rate-independent
## smoothing, bounded shake with decay, ground clamping and boom clipping.


func suite_name() -> String:
	return "gate 2 camera"


func run() -> void:
	_test_speed_fov()
	_test_smoothing()
	_test_shake()
	_test_ground_and_clip()
	_test_drift_look()


func _test_speed_fov() -> void:
	var previous := 0.0
	for ratio in [0.0, 0.25, 0.5, 0.75, 1.0]:
		var fov := CameraRules.speed_fov(float(ratio), false)
		check(fov >= previous, "FOV grows monotonically with speed (%.1f at %.2f)" % [fov, ratio])
		previous = fov
	check_equal(previous <= CameraRules.MAX_FOV + 0.001, true, "base FOV stays inside its maximum")
	var boosted := CameraRules.speed_fov(0.5, true, 1.0)
	var normal := CameraRules.speed_fov(0.5, false)
	check(boosted > normal + 3.0, "nitro adds a visible FOV kick (%.1f vs %.1f)" % [boosted, normal])
	check(boosted <= CameraRules.MAX_FOV + CameraRules.BOOST_FOV_KICK + 0.001, "boost FOV remains bounded")
	var half_blend := CameraRules.speed_fov(0.5, true, 0.5)
	check(half_blend > normal and half_blend < boosted, "boost FOV eases in with the blend")


func _test_smoothing() -> void:
	var at_30 := 0.0
	var at_60 := 0.0
	var at_144 := 0.0
	for step in 30:
		at_30 = CameraRules.smooth(at_30, 10.0, 0.12, 1.0 / 30.0)
	for step in 60:
		at_60 = CameraRules.smooth(at_60, 10.0, 0.12, 1.0 / 60.0)
	for step in 144:
		at_144 = CameraRules.smooth(at_144, 10.0, 0.12, 1.0 / 144.0)
	check(absf(at_30 - at_60) < 0.02, "one second of smoothing matches at 30 vs 60 Hz (%.3f / %.3f)" % [at_30, at_60])
	check(absf(at_144 - at_60) < 0.02, "one second of smoothing matches at 144 vs 60 Hz (%.3f / %.3f)" % [at_144, at_60])
	var vector_smoothed := CameraRules.smooth_vector(Vector3.ZERO, Vector3(10, 0, 0), 0.2, 1.0)
	check(vector_smoothed.x > 9.0, "vector smoothing converges within a second (%.2f)" % vector_smoothed.x)


func _test_shake() -> void:
	var trauma := CameraRules.add_trauma(0.0, 0.6)
	check_float(trauma, 0.6, 0.001, "trauma accepts a medium impact")
	trauma = CameraRules.add_trauma(trauma, 3.0)
	check_float(trauma, 1.0, 0.001, "trauma is clamped to the maximum")
	var offset := CameraRules.shake_offset(trauma, 0.3)
	check(offset.length() > 0.01, "full trauma produces a visible shake offset")
	check(offset.length() < 1.0, "shake offset stays small and controlled")
	var rolled := CameraRules.shake_roll(trauma, 0.3)
	check(absf(rolled) < 0.1, "shake roll stays subtle")
	var decayed := CameraRules.decay_trauma(1.0, 0.5, 0.9)
	check_float(decayed, 0.55, 0.001, "trauma decays linearly")
	var zero := CameraRules.shake_offset(0.0, 1.0)
	check_equal(zero, Vector3.ZERO, "no trauma means no shake")


func _test_ground_and_clip() -> void:
	var camera := CameraRules.keep_above_ground(Vector3(0, -3, 0), 0.0, 0.7)
	check_float(camera.y, 0.7, 0.001, "camera is lifted above sampled ground")
	var high := CameraRules.keep_above_ground(Vector3(0, 5, 0), 0.0, 0.7)
	check_float(high.y, 5.0, 0.001, "camera already above ground is untouched")
	check_float(CameraRules.clip_distance(7.0, 3.0), 2.65, 0.001, "boom shortens before a wall with a margin")
	check_float(CameraRules.clip_distance(7.0, 0.0), 7.0, 0.001, "no hit leaves the boom alone")
	check_float(CameraRules.clip_distance(7.0, 0.4), 2.2, 0.001, "boom never collapses inside the car")
	check_float(CameraRules.clip_distance(7.0, 20.0), 7.0, 0.001, "a far hit does not lengthen the boom")


func _test_drift_look() -> void:
	var car_yaw := 0.0
	var velocity_yaw := 0.6
	var straight := CameraRules.drift_look_yaw(car_yaw, velocity_yaw, 0.0, 30.0)
	check_float(straight, car_yaw, 0.001, "no slip means the camera looks where the car points")
	var drifting := CameraRules.drift_look_yaw(car_yaw, velocity_yaw, 30.0, 30.0)
	check(drifting > car_yaw and drifting < velocity_yaw, "drift look blends toward the direction of travel (%.2f)" % drifting)
	var slow := CameraRules.drift_look_yaw(car_yaw, velocity_yaw, 30.0, 1.0)
	check_float(slow, car_yaw, 0.001, "a stationary car never twists the camera")
