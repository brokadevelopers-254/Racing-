class_name ArcadeVehicleController
extends CharacterBody3D

## Gate 2 player vehicle: CharacterBody3D motion, the pure VehicleDynamics
## handling model, nitro, drift scoring, raycast suspension presentation and
## runtime-built stylized art. No rigid-body addon and no external dependency.
##
## Motion ownership is split deliberately:
##   * VehicleDynamics integrates planar velocity and heading from the inputs.
##   * CharacterBody3D.move_and_slide() resolves collisions, walls and slopes.
##   * After the move the model is re-synchronised with the actual body
##     velocity, so a wall impact removes the same energy from the model.
## Because of this, the handling suite can integrate VehicleDynamics on its own
## and measure the same numbers the car produces in the scene.

signal telemetry_changed(telemetry: Dictionary)
signal impacted(speed_kmh: float, severity: float)
signal drift_started
signal drift_banked(points: int, multiplier: float, total: int)
signal drift_cancelled(points_lost: int)

const GRAVITY := 9.8
const GEAR_THRESHOLDS: Array[float] = [7.0, 13.0, 20.0, 28.0, 37.0, 48.0]
const SUSPENSION_RAY_UP := 0.3
const SUSPENSION_RAY_DOWN := 0.82
const MAX_SUSPENSION_OFFSET := 0.2

@export var config: VehicleConfig
@export var controls_enabled: bool = true

var dynamics := VehicleDynamics.new()
var nitro := NitroController.new()
var drift := DriftSystem.new()
var visual: StylizedVehicle
var effects: VehicleEffects

var speed_mps: float = 0.0
var speed_kmh: float = 0.0
var gear: String = "N"
var rpm: float = 900.0
var is_drifting: bool = false
var steering_input: float = 0.0
var throttle_input: float = 0.0
var brake_input: float = 0.0

var _steer_target: float = 0.0
var _throttle_target: float = 0.0
var _brake_target: float = 0.0
var _wheel_spin: float = 0.0
var _rear_spin: float = 0.0
var _suspension: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _telemetry_timer: float = 0.0
var _last_slip: float = 0.0
var _shake_supplier: Callable


func _ready() -> void:
	add_to_group("player_vehicle")
	floor_snap_length = 0.4
	wall_min_slide_angle = deg_to_rad(15.0)
	floor_max_angle = deg_to_rad(45.0)
	if config != null:
		_apply_config()
	drift.drift_started.connect(func() -> void: drift_started.emit())
	drift.drift_banked.connect(func(points: int, multiplier: float, total: int) -> void:
		drift_banked.emit(points, multiplier, total))
	drift.drift_cancelled.connect(func(lost: int) -> void: drift_cancelled.emit(lost))


func set_config(new_config: VehicleConfig) -> void:
	config = new_config
	if is_inside_tree():
		_apply_config()


func _apply_config() -> void:
	if config == null:
		return
	dynamics.setup(config)
	nitro = NitroController.new(
		config.nitro_duration_seconds,
		config.nitro_recharge_seconds,
		config.nitro_multiplier,
	)
	_build_visual()


func _build_visual() -> void:
	if is_instance_valid(visual):
		visual.queue_free()
	if is_instance_valid(effects):
		effects.queue_free()
	visual = StylizedVehicle.new()
	visual.name = "CarVisual"
	add_child(visual)
	visual.build(config)
	effects = VehicleEffects.new()
	effects.name = "Effects"
	add_child(effects)
	effects.setup(visual)


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		steering_input = 0.0
		throttle_input = 0.0
		brake_input = 0.0
		_steer_target = 0.0
		_throttle_target = 0.0
		_brake_target = 0.0
		dynamics.steer_input = 0.0


## Authoritative spawn/restart placement: aligns Node3D transform, VehicleDynamics
## heading, velocity, nitro, drift, and input targets from a single source.
func place_at_spawn(spawn_pos: Vector3, heading_rad: float) -> void:
	global_position = spawn_pos
	rotation.y = -heading_rad
	dynamics.place(spawn_pos, heading_rad)
	velocity = Vector3.ZERO
	speed_mps = 0.0
	speed_kmh = 0.0
	steering_input = 0.0
	throttle_input = 0.0
	brake_input = 0.0
	_steer_target = 0.0
	_throttle_target = 0.0
	_brake_target = 0.0
	nitro.reset()
	drift.abort()
	if effects != null:
		effects.clear()


func recover_to_track(track: Dictionary, target: Vector3) -> void:
	var pose := VehicleRecovery.nearest_street_pose(track, global_position, target)
	global_position = Vector3(float(pose.x), 0.4, float(pose.z))
	dynamics.place(global_position, float(pose.heading_rad))
	rotation.y = -float(pose.heading_rad)
	velocity = Vector3.ZERO
	speed_mps = 0.0
	speed_kmh = 0.0
	nitro.reset()
	drift.abort()
	if effects != null:
		effects.clear()


func _physics_process(delta: float) -> void:
	if config == null:
		return
	var dt := clampf(delta, 0.0, 0.05)
	_read_inputs(dt)
	nitro.tick(dt, Input.is_action_pressed("nitro") and controls_enabled)
	var grounded := is_on_floor()

	# Hand the body's post-collision velocity to the model, advance it, then
	# hand the model's velocity back to the body.
	dynamics.velocity = Vector3(velocity.x, 0.0, velocity.z)
	var diagnostics := dynamics.step(
		dt,
		_throttle_target,
		_brake_target,
		_steer_target,
		Input.is_action_pressed("handbrake") and controls_enabled,
		nitro.is_active(),
		1.0 if grounded else 0.0,
	)
	steering_input = dynamics.steer_input
	rotation.y = -dynamics.heading_rad
	velocity.x = dynamics.velocity.x
	velocity.z = dynamics.velocity.z
	if grounded:
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * dt

	var intended := Vector3(velocity.x, 0.0, velocity.z)
	move_and_slide()
	var actual := Vector3(velocity.x, 0.0, velocity.z)
	var severity := 0.0
	if intended.length() > 3.0:
		severity = clampf((intended - actual).length() / maxf(intended.length(), 6.0), 0.0, 1.0)
	if severity > 0.3:
		dynamics.absorb_collision(actual, severity)
		drift.impact(severity)
		impacted.emit(intended.length() * 3.6, severity)
		if _shake_supplier.is_valid():
			_shake_supplier.call(clampf(0.25 + severity * 0.75, 0.0, 1.0))
	else:
		dynamics.sync_from_velocity(actual)
	_update_readouts()
	_update_drift(dt)
	_update_suspension(dt, grounded)
	_update_drivetrain(dt)
	_update_effects(grounded)
	_emit_telemetry(dt)


func set_shake_supplier(supplier: Callable) -> void:
	_shake_supplier = supplier


func _read_inputs(dt: float) -> void:
	if not controls_enabled:
		_throttle_target = 0.0
		_brake_target = 0.0
		_steer_target = 0.0
		return
	var steer_sens := 1.0
	var accel_sens := 1.0
	var brake_sens := 1.0
	var tilt_on := false
	var settings := get_node_or_null("/root/SettingsManager")
	if settings != null:
		steer_sens = float(settings.call("steering_sensitivity"))
		accel_sens = float(settings.call("accel_sensitivity"))
		brake_sens = float(settings.call("brake_sensitivity"))
		tilt_on = bool(settings.call("tilt_steering"))
	var raw_accel := clampf(_action("accelerate") * accel_sens, 0.0, 1.0)
	var raw_brake := clampf(_action("brake") * brake_sens, 0.0, 1.0)
	_throttle_target = move_toward(_throttle_target, raw_accel, 5.2 * dt)
	_brake_target = move_toward(_brake_target, raw_brake, 6.8 * dt)
	var raw_steer := _action("steer_right") - _action("steer_left")
	if tilt_on and absf(raw_steer) < 0.05:
		var tilt_x := clampf(Input.get_accelerometer().x / 4.5, -1.0, 1.0)
		if absf(tilt_x) > 0.08:
			raw_steer = tilt_x
	_steer_target = clampf(raw_steer * steer_sens, -1.0, 1.0)


func _update_readouts() -> void:
	var forward := dynamics.forward_vector()
	var right := dynamics.right_vector()
	speed_mps = velocity.dot(forward)
	speed_kmh = absf(speed_mps) * 3.6
	_last_slip = rad_to_deg(atan2(velocity.dot(right), maxf(absf(speed_mps), 2.0)))
	dynamics.forward_speed = speed_mps
	dynamics.lateral_speed = velocity.dot(right)
	dynamics.slip_angle_deg = _last_slip
	dynamics.is_sliding = absf(_last_slip) > 7.5 and speed_kmh > 26.0
	is_drifting = drift.active


func _update_drift(dt: float) -> void:
	drift.tick(dt, _last_slip, absf(speed_mps), is_on_floor())


func _update_suspension(dt: float, grounded: bool) -> void:
	if visual == null:
		return
	var settled: Array[float] = [0.0, 0.0, 0.0, 0.0]
	if grounded:
		var space := get_world_3d().direct_space_state
		for index in visual.wheel_mounts.size():
			var mount := visual.wheel_pivots[index].global_position
			var from := mount + Vector3.UP * SUSPENSION_RAY_UP
			var to := from - Vector3.UP * SUSPENSION_RAY_DOWN
			var query := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var distance := from.y - float(hit.position.y)
				var rest := visual.wheel_radius + SUSPENSION_RAY_UP
				settled[index] = clampf(rest - distance, -MAX_SUSPENSION_OFFSET, MAX_SUSPENSION_OFFSET)
	_suspension = settled

	var travel_scale := 0.55
	for index in visual.wheel_mounts.size():
		var spin := _wheel_spin if index < 2 else _rear_spin
		visual.set_wheel_state(index, dynamics.steer_angle_rad, spin, _suspension[index] * travel_scale)

	# Body attitude: front lift raises the nose, right lift rolls onto the left.
	var front := (_suspension[0] + _suspension[1]) * 0.5
	var rear := (_suspension[2] + _suspension[3]) * 0.5
	var left := (_suspension[0] + _suspension[2]) * 0.5
	var right := (_suspension[1] + _suspension[3]) * 0.5
	var pitch := (front - rear) * 0.35 - dynamics.last_longitudinal_accel * 0.0045
	var roll := (right - left) * 0.42 - dynamics.yaw_rate * absf(speed_mps) * 0.006
	visual.set_body_attitude(pitch, roll, dt)

	if grounded:
		var spin_rate := speed_mps / maxf(visual.wheel_radius, 0.1)
		var rear_locked := Input.is_action_pressed("handbrake") and absf(speed_mps) > 2.0
		_wheel_spin += spin_rate * dt
		if not rear_locked:
			_rear_spin += spin_rate * dt
		# Under the handbrake the rear wheels stop turning while the skid
		# marks keep moving under the car, which sells the lock-up.


func _update_drivetrain(dt: float) -> void:
	var abs_speed := absf(speed_mps)
	if abs_speed < 0.5:
		gear = "N"
	elif speed_mps < -0.5:
		gear = "R"
	else:
		gear = "1"
		for index in GEAR_THRESHOLDS.size():
			if abs_speed >= GEAR_THRESHOLDS[index]:
				gear = str(index + 2)
	var ratio := clampf(abs_speed / maxf(config.max_speed_mps, 1.0), 0.0, 1.0)
	var target_rpm := lerpf(900.0, 7800.0, ratio)
	if nitro.is_active():
		target_rpm = minf(8500.0, target_rpm + 500.0)
	rpm = lerpf(rpm, target_rpm, clampf(dt * 8.0, 0.0, 1.0))
	_telemetry_timer += dt


func _update_effects(grounded: bool) -> void:
	if effects == null:
		return
	effects.update_effects(
		_last_slip,
		absf(speed_mps),
		grounded,
		Input.is_action_pressed("handbrake") and controls_enabled,
		nitro.is_active(),
		_brake_target > 0.15 or (speed_mps > 1.0 and _brake_target > 0.05),
		dynamics.wheelspin,
	)


func _emit_telemetry(dt: float) -> void:
	if _telemetry_timer < 0.08:
		return
	_telemetry_timer = 0.0
	telemetry_changed.emit({
		"speed_kmh": speed_kmh,
		"gear": gear,
		"rpm": rpm,
		"nitro_charge": nitro.charge(),
		"is_boosting": nitro.is_active(),
		"is_drifting": is_drifting,
		"drift_score": drift.displayed_score,
		"drift_combo": drift.combo,
		"drift_total": drift.banked_total,
		"slip_deg": _last_slip,
		"steer": dynamics.steer_input,
		"wheelspin": dynamics.wheelspin,
	})


func _action(action: StringName) -> float:
	if not InputMap.has_action(action):
		return 0.0
	return Input.get_action_strength(action)
