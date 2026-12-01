class_name RivalController
extends CharacterBody3D

## Waypoint-following rival: steer toward a look-ahead point on the shared racing
## line, obey per-waypoint speed caps and keep a lane bias for overtaking space.
## Gate 3 adds racing-line overtaking, spacing and checkpoint progression; this
## controller deliberately shares no state with the player controller.

const LOOKAHEAD_METRES := 14.0
const ARRIVE_RADIUS := 8.0

@export var config: VehicleConfig
@export var lane_bias: float = 0.0
@export var speed_scale: float = 1.0

var racing_line: Array = []
var waypoint_index: int = 0
var speed_mps: float = 0.0
var race_started: bool = false


func setup(line: Array, start_position: Vector3, heading_rad: float, vehicle_config: VehicleConfig) -> void:
	racing_line = line
	config = vehicle_config
	global_position = start_position
	rotation.y = -heading_rad
	waypoint_index = _nearest_waypoint_index()


func _physics_process(delta: float) -> void:
	if not race_started or config == null or racing_line.size() < 2:
		return
	var dt := clampf(delta, 0.0, 0.05)
	var target: Dictionary = racing_line[waypoint_index]
	var target_position := Vector3(float(target.get("x", 0.0)), global_position.y, float(target.get("z", 0.0)))
	if global_position.distance_to(target_position) < ARRIVE_RADIUS:
		waypoint_index = (waypoint_index + 1) % racing_line.size()
		target = racing_line[waypoint_index]
		target_position = Vector3(float(target.get("x", 0.0)), global_position.y, float(target.get("z", 0.0)))

	var to_target := target_position - global_position
	var desired_heading := atan2(to_target.x, -to_target.z) + lane_bias
	var heading_error := wrapf(desired_heading - heading(), -PI, PI)
	var yaw := clampf(heading_error, -1.0, 1.0) * config.max_steer_rate_rad * 0.85
	rotate_y(-yaw * dt)

	var cap_kph := float(target.get("max_speed_kph", 50.0)) * speed_scale
	var cap := minf(config.max_speed_mps, cap_kph / 3.6)
	if absf(heading_error) > 0.6:
		cap *= 0.55
	speed_mps = move_toward(speed_mps, cap, 9.0 * dt)

	var forward := -global_transform.basis.z
	velocity = forward * speed_mps
	velocity.y = 0.0
	move_and_slide()


func heading() -> float:
	return -rotation.y


func _nearest_waypoint_index() -> int:
	var nearest := 0
	var best := INF
	for index in racing_line.size():
		var point: Dictionary = racing_line[index]
		var distance := global_position.distance_to(Vector3(float(point.get("x", 0.0)), global_position.y, float(point.get("z", 0.0))))
		if distance < best:
			best = distance
			nearest = index
	return nearest
