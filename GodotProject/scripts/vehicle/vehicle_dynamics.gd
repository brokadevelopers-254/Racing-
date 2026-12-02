class_name VehicleDynamics
extends RefCounted

## Gate 2 arcade handling model.
##
## Pure and deterministic: no nodes, no physics server, no input singleton. The
## controller applies the resulting planar velocity through CharacterBody3D, and
## the headless handling tests integrate this same model directly.
##
## The model is deliberately not a rigid-body simulation. It is a tuned arcade
## approximation built from four ideas:
##   1. Longitudinal engine force with a power falloff toward the speed cap.
##   2. A lateral grip budget (m/s^2) that produces understeer at speed and cuts
##      sharply when the handbrake is pulled.
##   3. Yaw from a bicycle-model steering angle, clamped by both a maximum yaw
##      rate and the available lateral grip; rotating the body while the world
##      velocity keeps its direction is what creates a slide.
##   4. A self-aligning term that recovers a slide when the driver releases the
##      handbrake or countersteers, so drifting is controllable, not a spin.
##
## Heading convention follows the migration contract: 0 rad = north (-Z), and
## positive heading rotates toward +X (east). The controller maps this to
## rotation.y = -heading.

const GRAVITY := 9.81
const WHEELBASE := 2.62
const MAX_STEER_DEG := 34.0
const REVERSE_ACCEL := 6.8
const MAX_REVERSE_MPS := 11.0
const IDLE_STOP_MPS := 0.12
const STEER_RESPONSE := 7.2
const YAW_RESPONSE := 11.0
const ALIGN_GAIN := 2.8
const HANDBRAKE_ALIGN_SCALE := 0.22
const SLIP_START_DEG := 11.0
const SLIP_STOP_DEG := 6.5

var config: VehicleConfig

## Planar world velocity in m/s (Y is always 0; gravity lives in the controller).
var velocity := Vector3.ZERO
var heading_rad := 0.0
var yaw_rate := 0.0
var steer_input := 0.0
var steer_angle_rad := 0.0

## Diagnostics consumed by the controller, effects, HUD and tests.
var forward_speed := 0.0
var lateral_speed := 0.0
var slip_angle_deg := 0.0
var is_sliding := false
var handbrake_held := false
var boost_active := false
var grip_scale := 1.0
var wheelspin := 0.0
var last_longitudinal_accel := 0.0

var _steer_smoothed := 0.0
var _yaw_smoothed := 0.0
var _slide_latch := false


func _init(vehicle_config: VehicleConfig = null) -> void:
	if vehicle_config != null:
		setup(vehicle_config)


func setup(vehicle_config: VehicleConfig) -> void:
	config = vehicle_config
	reset()


func reset() -> void:
	velocity = Vector3.ZERO
	heading_rad = 0.0
	yaw_rate = 0.0
	steer_input = 0.0
	steer_angle_rad = 0.0
	forward_speed = 0.0
	lateral_speed = 0.0
	slip_angle_deg = 0.0
	is_sliding = false
	handbrake_held = false
	boost_active = false
	grip_scale = 1.0
	wheelspin = 0.0
	last_longitudinal_accel = 0.0
	_steer_smoothed = 0.0
	_yaw_smoothed = 0.0
	_slide_latch = false


func forward_vector() -> Vector3:
	return Vector3(sin(heading_rad), 0.0, -cos(heading_rad))


func right_vector() -> Vector3:
	return Vector3(cos(heading_rad), 0.0, sin(heading_rad))


## Effective lateral acceleration budget in m/s^2. Higher = more grip.
func lateral_capacity(handbrake: bool) -> float:
	if config == null:
		return 12.0
	var base := config.lateral_grip * 1.55
	var downforce := 1.0 + clampf(absf(forward_speed) / maxf(config.max_speed_mps, 1.0), 0.0, 1.0) * config.downforce * 0.16
	base *= downforce
	if handbrake:
		# Less drift_grip in the data = a looser rear end. 0.90 -> 0.45,
		# 0.84 -> 0.52, 0.88 -> 0.48 of the normal lateral budget.
		base *= 0.26 + (1.0 - config.drift_grip) * 1.25
	return maxf(base, 3.0)


func max_speed_mps() -> float:
	if config == null:
		return 55.0
	return config.max_speed_mps * (config.nitro_multiplier if boost_active else 1.0)


## Advances one fixed step.
## throttle/brake/steer are -1..1 (steer) and 0..1 (pedals). Returns diagnostics.
func step(
	delta: float,
	throttle: float,
	brake: float,
	steer: float,
	handbrake: bool,
	boosting: bool,
	surface_grip: float = 1.0,
) -> Dictionary:
	if config == null:
		return {}
	var dt := clampf(delta, 0.0, 0.05)
	throttle = clampf(throttle, 0.0, 1.0)
	brake = clampf(brake, 0.0, 1.0)
	steer = clampf(steer, -1.0, 1.0)
	handbrake_held = handbrake
	boost_active = boosting
	grip_scale = clampf(surface_grip, 0.0, 1.0)

	var forward := forward_vector()
	var right := right_vector()
	var v_long := velocity.dot(forward)
	var v_lat := velocity.dot(right)
	var cap := max_speed_mps()
	var mass := maxf(config.mass_kg, 1.0)

	# --- Steering ---------------------------------------------------------
	var progressive_steer := signf(steer) * pow(absf(steer), 1.32)
	_steer_smoothed = move_toward(_steer_smoothed, progressive_steer, STEER_RESPONSE * dt)
	steer_input = _steer_smoothed
	var speed_ratio := clampf(absf(v_long) / maxf(config.max_speed_mps, 1.0), 0.0, 1.0)
	var lock: float = deg_to_rad(MAX_STEER_DEG) * lerpf(1.0, 0.48, pow(speed_ratio, 0.72))
	steer_angle_rad = _steer_smoothed * lock

	# --- Longitudinal -----------------------------------------------------
	var engine_accel := config.engine_force_n / mass
	var power := clampf(1.0 - pow(maxf(v_long, 0.0) / maxf(cap, 1.0), 2.0) * 0.55, 0.0, 1.0)
	var longitudinal := 0.0
	if throttle > 0.001:
		longitudinal += engine_accel * throttle * power
		if v_long < -0.2:
			longitudinal *= 1.6  # prompt transition out of reverse
	if boost_active:
		longitudinal += engine_accel * throttle * 0.55
	if brake > 0.001:
		if v_long > 0.8:
			longitudinal -= (config.brake_force_n / mass) * brake
		else:
			longitudinal -= REVERSE_ACCEL * brake
	# Rolling + aero drag; keeps the car from coasting forever and stabilises
	# the top speed clamp instead of relying on it alone. Deliberately light:
	# this is an arcade car, not a coasting simulation.
	longitudinal -= v_long * 0.04
	longitudinal -= signf(v_long) * pow(absf(v_long) / maxf(cap, 1.0), 2.0) * 0.4
	if throttle < 0.02 and brake < 0.02 and absf(v_long) < 1.2:
		longitudinal -= signf(v_long) * 6.0
	last_longitudinal_accel = longitudinal
	velocity += forward * longitudinal * dt

	# --- Lateral grip -----------------------------------------------------
	var capacity := lateral_capacity(handbrake) * grip_scale
	# Free-rolling lateral damping: pull the velocity vector toward the heading.
	# The clamp models the grip circle; exceed it and the car slides. With no
	# ground contact (grip_scale 0) the tyres cannot resist anything at all.
	var lateral_accel := 0.0
	if capacity > 0.01:
		lateral_accel = clampf(-v_lat * 7.4, -capacity, capacity)
	velocity += right * lateral_accel * dt

	# --- Yaw --------------------------------------------------------------
	var yaw_from_steer := v_long * tan(steer_angle_rad) / WHEELBASE
	var slip := atan2(v_lat, maxf(absf(v_long), 3.0))
	# Positive slip means the velocity vector sits to the right of the nose, so
	# yawing right (positive) would deepen the slide. The aligning torque must
	# pull the nose back toward the direction of travel, hence the same sign.
	var align := slip * ALIGN_GAIN * clampf(absf(v_long) / 16.0, 0.0, 1.0)
	var align_scale := HANDBRAKE_ALIGN_SCALE if handbrake else 1.0
	var yaw_target := (yaw_from_steer + align * align_scale) * (1.0 if grip_scale > 0.05 else 0.15)
	if handbrake and absf(v_long) > 4.0:
		# Pulling the handbrake rotates the car even when the front tyres are
		# already saturated; this is what makes touch drifting feel immediate.
		yaw_target += _steer_smoothed * 1.7 * clampf(absf(v_long) / 18.0, 0.25, 1.0)
	var grip_yaw_limit := capacity / maxf(absf(v_long), 4.0) * 1.25
	if grip_scale <= 0.05:
		grip_yaw_limit = 0.6
	# On the handbrake the car is allowed to rotate past what the rear tyres can
	# hold, which is exactly what turns steering into a slide. Off it, grip wins
	# and the car tracks its nose.
	var yaw_limit := config.max_steer_rate_rad * (2.2 if handbrake else 1.2)
	if handbrake:
		yaw_limit = minf(yaw_limit, maxf(grip_yaw_limit * 1.7, 0.7))
	else:
		yaw_limit = minf(yaw_limit, maxf(grip_yaw_limit, 0.35))
	yaw_target = clampf(yaw_target, -yaw_limit, yaw_limit)
	_yaw_smoothed = move_toward(_yaw_smoothed, yaw_target, YAW_RESPONSE * dt)
	yaw_rate = _yaw_smoothed
	heading_rad = wrapf(heading_rad + yaw_rate * dt, -PI, PI)

	# --- Caps -------------------------------------------------------------
	var new_forward := velocity.dot(forward_vector())
	if new_forward > cap:
		velocity -= forward_vector() * (new_forward - cap)
	elif new_forward < -MAX_REVERSE_MPS:
		velocity -= forward_vector() * (new_forward + MAX_REVERSE_MPS)
	var planar_speed := velocity.length()
	if planar_speed > 0.001 and throttle < 0.02 and brake < 0.02 and planar_speed < 0.35:
		velocity = Vector3.ZERO

	# --- Diagnostics ------------------------------------------------------
	forward_speed = velocity.dot(forward_vector())
	lateral_speed = velocity.dot(right_vector())
	slip_angle_deg = rad_to_deg(atan2(lateral_speed, maxf(absf(forward_speed), 2.0)))
	var slide_now := absf(slip_angle_deg) > (SLIP_STOP_DEG if _slide_latch else SLIP_START_DEG)
	slide_now = slide_now and planar_speed > 6.0
	_slide_latch = slide_now
	is_sliding = slide_now
	wheelspin = clampf((throttle - clampf(absf(forward_speed) / maxf(cap, 1.0), 0.0, 1.0) * 0.9) * 1.4, 0.0, 1.0)

	return {
		"speed_mps": forward_speed,
		"speed_kmh": absf(forward_speed) * 3.6,
		"lateral_mps": lateral_speed,
		"slip_deg": slip_angle_deg,
		"yaw_rate": yaw_rate,
		"is_sliding": is_sliding,
		"wheelspin": wheelspin,
		"steer_angle": steer_angle_rad,
		"lateral_capacity": capacity,
	}


## Re-synchronises the model after CharacterBody3D resolved collisions.
func sync_from_velocity(planar_velocity: Vector3) -> void:
	velocity = Vector3(planar_velocity.x, 0.0, planar_velocity.z)
	forward_speed = velocity.dot(forward_vector())
	lateral_speed = velocity.dot(right_vector())
	slip_angle_deg = rad_to_deg(atan2(lateral_speed, maxf(absf(forward_speed), 2.0)))


## Applies a collision result back into the model. A hard impact kills most of
## the planar momentum and straightens the slide, so the car does not keep
## sliding with energy the physics server already removed.
func absorb_collision(actual_velocity: Vector3, severity: float) -> void:
	var keep := clampf(1.0 - severity * 0.55, 0.15, 0.9)
	var retained := Vector3(actual_velocity.x, 0.0, actual_velocity.z)
	velocity = retained * keep if severity > 0.35 else retained
	velocity = Vector3(velocity.x, 0.0, velocity.z)
	_yaw_smoothed *= clampf(1.0 - severity, 0.1, 0.8)
	yaw_rate = _yaw_smoothed
	_slide_latch = false


## Straightens the car after a recovery respawn.
func place(position: Vector3, heading: float) -> void:
	velocity = Vector3.ZERO
	heading_rad = wrapf(heading, -PI, PI)
	yaw_rate = 0.0
	_steer_smoothed = 0.0
	_slide_latch = false
	is_sliding = false
	slip_angle_deg = 0.0
	forward_speed = 0.0
	lateral_speed = 0.0
