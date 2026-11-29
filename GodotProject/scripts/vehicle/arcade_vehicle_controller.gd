class_name ArcadeVehicleController
extends CharacterBody3D

## Custom arcade vehicle controller (CharacterBody3D path).
##
## Gate 1 provides the drivable skeleton and data-driven force budget. Handling
## feel, suspension raycasts, tire slip curves and device tuning are Gate 2 work:
## nothing here is claimed as tuned. All per-car numbers come from VehicleConfig.

signal telemetry_changed(telemetry: Dictionary)
signal impacted(speed_kmh: float)

const GRAVITY := 9.8
const REVERSE_ACCEL := 7.0
const MAX_REVERSE_MPS := 8.0
const GEAR_THRESHOLDS: Array[float] = [7.0, 13.0, 20.0, 28.0, 37.0, 48.0]

@export var config: VehicleConfig
@export var controls_enabled: bool = true

var nitro := NitroController.new()
var speed_mps: float = 0.0
var speed_kmh: float = 0.0
var gear: String = "N"
var rpm: float = 900.0
var is_drifting: bool = false
var steering_input: float = 0.0

var _telemetry_accumulator: float = 0.0
var _wheel_nodes: Array[Node3D] = []


func _ready() -> void:
	add_to_group("player_vehicle")
	for child: Node in get_children():
		if child.name == "Wheels":
			for wheel: Node in child.get_children():
				if wheel is Node3D:
					_wheel_nodes.append(wheel)
	if config != null:
		_apply_nitro_config()


func set_config(new_config: VehicleConfig) -> void:
	config = new_config
	_apply_nitro_config()


func _apply_nitro_config() -> void:
	if config == null:
		return
	nitro = NitroController.new(
		config.nitro_duration_seconds,
		config.nitro_recharge_seconds,
		config.nitro_multiplier,
	)


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled
	if not enabled:
		steering_input = 0.0


func recover_to_track(track: Dictionary, target: Vector3) -> void:
	var pose := VehicleRecovery.nearest_street_pose(track, global_position, target)
	global_position = Vector3(float(pose.x), 0.4, float(pose.z))
	rotation.y = -float(pose.heading_rad)
	velocity = Vector3.ZERO
	speed_mps = 0.0


func _physics_process(delta: float) -> void:
	if config == null:
		return
	var dt := clampf(delta, 0.0, 0.05)
	var throttle := _action_strength("accelerate")
	var brake := _action_strength("brake")
	var steer_target := _action_strength("steer_right") - _action_strength("steer_left")
	var handbrake := _action_strength("handbrake") > 0.1
	var boost_requested := _action_strength("nitro") > 0.1

	if not controls_enabled:
		throttle = 0.0
		brake = 0.0
		steer_target = 0.0
		handbrake = false
		boost_requested = false

	nitro.tick(dt, boost_requested)

	if not is_on_floor():
		velocity.y -= GRAVITY * dt
	else:
		velocity.y = 0.0

	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	speed_mps = velocity.dot(forward)
	var max_speed := config.max_speed_mps * nitro.speed_multiplier()

	if throttle > 0.01 and speed_mps < max_speed:
		var engine := config.engine_force_n / maxf(config.mass_kg, 1.0)
		velocity += forward * engine * throttle * dt
	if brake > 0.01:
		if speed_mps > 1.0:
			velocity -= forward * (config.brake_force_n / maxf(config.mass_kg, 1.0)) * brake * dt
		else:
			velocity -= forward * REVERSE_ACCEL * brake * dt

	# Steering scales with speed so a parked car cannot pivot on the spot.
	var speed_factor := clampf(absf(speed_mps) / 6.0, 0.0, 1.0)
	steering_input = move_toward(steering_input, steer_target, 8.0 * dt)
	var yaw_rate := config.max_steer_rate_rad * steering_input * speed_factor
	if handbrake:
		yaw_rate *= 1.35
	rotate_y(-yaw_rate * dt)

	# Lateral grip damping plus drag. Downforce slightly increases grip with speed.
	var grip := config.lateral_grip * (0.55 if handbrake else 1.0)
	grip *= 1.0 + clampf(absf(speed_mps) / maxf(config.max_speed_mps, 1.0), 0.0, 1.0) * config.downforce * 0.15
	var lateral := velocity.dot(right)
	velocity -= right * lateral * clampf(grip * dt, 0.0, 1.0)
	if throttle < 0.01 and brake < 0.01:
		velocity.x *= exp(-0.7 * dt)
		velocity.z *= exp(-0.7 * dt)

	# Speed clamps: forward cap, gentle reverse cap.
	var clamped_forward := velocity.dot(forward)
	if clamped_forward > max_speed:
		velocity -= forward * (clamped_forward - max_speed)
	elif clamped_forward < -MAX_REVERSE_MPS:
		velocity -= forward * (clamped_forward + MAX_REVERSE_MPS)

	var before := velocity.length()
	move_and_slide()
	speed_mps = velocity.dot(-global_transform.basis.z)
	speed_kmh = absf(speed_mps) * 3.6
	is_drifting = handbrake and speed_kmh > 35.0
	if is_on_wall() and before > 8.0:
		impacted.emit(before * 3.6)

	_update_drivetrain(dt)
	_animate_wheels(dt)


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
	rpm = lerpf(900.0, 7800.0, ratio)
	if nitro.is_active():
		rpm = minf(8500.0, rpm + 500.0)

	_telemetry_accumulator += dt
	if _telemetry_accumulator >= 0.1:
		_telemetry_accumulator = 0.0
		telemetry_changed.emit({
			"speed_kmh": speed_kmh,
			"gear": gear,
			"rpm": rpm,
			"nitro_charge": nitro.charge(),
			"is_boosting": nitro.is_active(),
			"is_drifting": is_drifting,
		})


func _animate_wheels(dt: float) -> void:
	if _wheel_nodes.is_empty():
		return
	var spin := speed_mps / 0.34 * dt
	for wheel: Node3D in _wheel_nodes:
		wheel.rotate_x(spin)


func _action_strength(action: StringName) -> float:
	if not InputMap.has_action(action):
		return 0.0
	return Input.get_action_strength(action)
