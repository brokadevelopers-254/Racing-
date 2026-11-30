class_name VehicleCameraRig
extends Camera3D

## Chase / bumper / hood / aerial camera rig. Smoothed in _physics_process so
## presentation never drives physics, and distance-culled by the Mobile renderer.

enum Mode { CHASE, BUMPER, HOOD, AERIAL }

@export var target: Node3D
@export var mode: Mode = Mode.CHASE

const MODE_NAMES: Array[String] = ["CHASE", "BUMPER", "HOOD", "AERIAL"]
const OFFSETS: Dictionary = {
	Mode.CHASE: Vector3(0.0, 3.6, 7.4),
	Mode.BUMPER: Vector3(0.0, 1.1, -2.2),
	Mode.HOOD: Vector3(0.0, 1.45, -0.6),
	Mode.AERIAL: Vector3(0.0, 22.0, 15.0),
}

var _smoothed_position := Vector3.ZERO


func set_target(new_target: Node3D) -> void:
	target = new_target
	if target != null:
		_smoothed_position = _desired_position()
		global_position = _smoothed_position
		look_at(target.global_position + Vector3.UP * 1.2, Vector3.UP)


func next_mode() -> void:
	mode = ((mode + 1) % MODE_NAMES.size()) as Mode


func mode_name() -> String:
	return MODE_NAMES[mode]


func _physics_process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var desired := _desired_position()
	var smoothing := 1.0 - exp(-8.0 * delta)
	if mode == Mode.BUMPER or mode == Mode.HOOD:
		smoothing = 1.0
	_smoothed_position = _smoothed_position.lerp(desired, smoothing)
	global_position = _smoothed_position
	var look_target := target.global_position + Vector3.UP * (1.6 if mode != Mode.AERIAL else 0.0)
	if mode == Mode.BUMPER or mode == Mode.HOOD:
		look_target = target.global_position + Vector3.UP * 1.1 - target.global_transform.basis.z * 12.0
	look_at(look_target, Vector3.UP)


func _desired_position() -> Vector3:
	var offset: Vector3 = OFFSETS[mode]
	if mode == Mode.AERIAL:
		return target.global_position + Vector3.UP * offset.y + Vector3(offset.z * 0.3, 0.0, offset.z)
	return target.global_position + target.global_transform.basis * offset
