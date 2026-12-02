class_name VehicleCameraRig
extends Camera3D

## Gate 2 chase camera.
##
## Chase mode uses a speed-sensitive boom, drift-aware look direction, terrain
## probing and a physics cast that pulls the camera in before it clips through a
## building. Overshoot, FOV, shake and boost rumble are all driven by pure
## functions in CameraRules so the feel is testable. Bumper/hood remain rigid
## presentation modes; aerial is a high smoothed orbit.

enum Mode { CHASE, BUMPER, HOOD, AERIAL }

@export var target: Node3D
@export var mode: Mode = Mode.CHASE

const MODE_NAMES: Array[String] = ["CHASE", "BUMPER", "HOOD", "AERIAL"]
const OFFSETS: Dictionary = {
	Mode.CHASE: Vector3(0.0, 3.1, 7.2),
	Mode.BUMPER: Vector3(0.0, 1.1, -2.25),
	Mode.HOOD: Vector3(0.0, 1.42, -0.55),
	Mode.AERIAL: Vector3(0.0, 22.0, 14.0),
}

var _smoothed_position := Vector3.ZERO
var _smoothed_look := Vector3.ZERO
var _fov := CameraRules.BASE_FOV
var _trauma := 0.0
var _boost_blend := 0.0
var _time := 0.0


func _ready() -> void:
	process_priority = 10


func set_target(new_target: Node3D) -> void:
	target = new_target
	if target == null:
		return
	if target is ArcadeVehicleController:
		(target as ArcadeVehicleController).set_shake_supplier(_add_shake)
	_snap_pose()


func next_mode() -> void:
	mode = ((mode + 1) % MODE_NAMES.size()) as Mode
	if target != null:
		_snap_pose()


func mode_name() -> String:
	return MODE_NAMES[mode]


func snap() -> void:
	_snap_pose()


func _snap_pose() -> void:
	if target == null:
		return
	var forward := -target.global_transform.basis.z
	_smoothed_position = _desired_position(atan2(forward.x, -forward.z), 0.0)
	_smoothed_look = target.global_position + Vector3.UP * 1.25 + forward * 2.5
	global_position = _smoothed_position
	look_at(_smoothed_look, Vector3.UP)


func _add_shake(amount: float) -> void:
	_trauma = CameraRules.add_trauma(_trauma, amount)


func _physics_process(delta: float) -> void:
	_time += delta
	if target == null or not is_instance_valid(target):
		return
	var dt := clampf(delta, 0.0, 0.1)
	var car := target as ArcadeVehicleController
	var speed := 0.0
	var max_speed := 1.0
	var boosting := false
	var slip := 0.0
	if car != null and car.config != null:
		speed = absf(car.speed_mps)
		max_speed = maxf(car.config.max_speed_mps, 1.0)
		boosting = car.nitro.is_active()
		slip = car.dynamics.slip_angle_deg
	var ratio := clampf(speed / max_speed, 0.0, 1.0)

	var forward := -target.global_transform.basis.z
	var car_yaw := atan2(forward.x, -forward.z)
	var velocity_yaw := car_yaw
	if car != null:
		var planar := Vector3(car.velocity.x, 0.0, car.velocity.z)
		if planar.length() > 3.5:
			velocity_yaw = atan2(planar.x, -planar.z)
	var look_yaw := CameraRules.drift_look_yaw(car_yaw, velocity_yaw, slip, speed)

	var desired := _desired_position(look_yaw, ratio, boosting)
	var anchor := target.global_position + Vector3.UP * 1.25
	desired = _clip_to_environment(anchor, desired)
	var ground := _ground_height(desired)
	desired = CameraRules.keep_above_ground(desired, ground, 0.7)

	if mode == Mode.BUMPER or mode == Mode.HOOD:
		_smoothed_position = desired
	else:
		_smoothed_position = CameraRules.smooth_vector(_smoothed_position, desired, 0.085, dt)

	var look_target := target.global_position + Vector3.UP * 1.25 + forward * (2.6 + ratio * 3.4)
	if mode == Mode.BUMPER or mode == Mode.HOOD:
		look_target = target.global_position + forward * 14.0 + Vector3.UP * 1.05
	_smoothed_look = CameraRules.smooth_vector(_smoothed_look, look_target, 0.07, dt)

	var shake := CameraRules.shake_offset(_trauma, _time)
	global_position = _smoothed_position + shake
	look_at(_smoothed_look + shake * 0.35, Vector3.UP)
	rotation.z += CameraRules.shake_roll(_trauma, _time)

	_boost_blend = move_toward(_boost_blend, 1.0 if boosting else 0.0, dt * 2.6)
	var target_fov := CameraRules.speed_fov(ratio, boosting, _boost_blend)
	_fov = CameraRules.smooth(_fov, target_fov, 0.14, dt)
	fov = _fov

	_trauma = CameraRules.decay_trauma(_trauma, dt, 0.85)
	if boosting:
		_trauma = CameraRules.add_trauma(_trauma, 0.4 * dt)


func _desired_position(look_yaw: float, speed_ratio: float, boosting: bool = false) -> Vector3:
	var offset: Vector3 = OFFSETS[mode]
	if mode == Mode.CHASE:
		var direction := Vector3(sin(look_yaw), 0.0, -cos(look_yaw))
		var distance := 6.6 + speed_ratio * 2.1 + (0.55 if boosting else 0.0)
		var height := 2.55 + speed_ratio * 0.45
		return target.global_position - direction * distance + Vector3.UP * height
	if mode == Mode.AERIAL:
		return target.global_position + Vector3.UP * offset.y + Vector3(offset.z * 0.35, 0.0, offset.z)
	return target.global_position + target.global_transform.basis * offset


## Sphere-free ray cast from the car toward the boom; shortens the boom before
## it passes through buildings, walls or the expressway deck.
func _clip_to_environment(anchor: Vector3, desired: Vector3) -> Vector3:
	var direction := desired - anchor
	var distance := direction.length()
	if distance < 0.01:
		return desired
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	if target is CollisionObject3D:
		exclude.append((target as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(anchor, desired, 2, exclude)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return desired
	var hit_distance := anchor.distance_to(hit.position)
	var clamped := CameraRules.clip_distance(distance, hit_distance)
	return anchor + direction.normalized() * clamped


func _ground_height(position: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var from := position + Vector3.UP * 4.0
	var to := position - Vector3.UP * 12.0
	var exclude: Array[RID] = []
	if target is CollisionObject3D:
		exclude.append((target as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(from, to, 2, exclude)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return -INF
	return float(hit.position.y)
