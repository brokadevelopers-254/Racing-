class_name TrafficVehicleController
extends Node3D

## Lightweight, non-rigid-body traffic agent. Traffic drives on the left: lane
## offsets come from TrackDataLoader.left_lane_offset(), never from mirrored
## hardcoded signs. Signals, matatu dwell time and boda-boda behaviour are Gate 4.

var axis: String = "ns"
var coord: float = 0.0
var start: float = 0.0
var end: float = 0.0
var direction: int = 1
var lane_offset: float = 0.0
var speed_mps: float = 8.0
var vehicle_kind: String = "car"
var _dwell_left: float = 0.0

@onready var body: MeshInstance3D = $Body


func configure(street: Dictionary, start_offset: float, travel_direction: int, kind: String = "car") -> void:
	axis = str(street.get("axis", "ns"))
	coord = float(street.get("coord", 0.0))
	start = float(street.get("start", 0.0))
	end = float(street.get("end", 0.0))
	direction = travel_direction
	vehicle_kind = kind
	lane_offset = TrackDataLoader.left_lane_offset(axis, direction).x if axis == "ns" else TrackDataLoader.left_lane_offset(axis, direction).y
	var width := float(street.get("width", 20.0))
	lane_offset *= width
	var along := start + fposmod(start_offset, maxf(end - start, 1.0))
	speed_mps = 8.0 if kind == "car" else 6.0
	_apply_pose(along)
	_apply_color()
	_build_silhouette()


func advance(delta: float, slow_factor: float = 1.0) -> void:
	if _dwell_left > 0.0:
		_dwell_left -= delta
		return
	var along := _along() + speed_mps * slow_factor * float(direction) * delta
	if along > end:
		along = start
	elif along < start:
		along = end
	_apply_pose(along)
	if vehicle_kind == "matatu" and randf() < 0.004:
		_dwell_left = 2.5


func _along() -> float:
	return global_position.z if axis == "ns" else global_position.x


func _apply_pose(along: float) -> void:
	if axis == "ns":
		global_position = Vector3(coord + lane_offset, 0.7, along)
		rotation.y = 0.0 if direction < 0 else PI
	else:
		global_position = Vector3(along, 0.7, coord + lane_offset)
		rotation.y = -PI / 2.0 if direction > 0 else PI / 2.0


func _apply_color() -> void:
	if body == null:
		return
	var material := StandardMaterial3D.new()
	match vehicle_kind:
		"matatu":
			material.albedo_color = Color(0.85, 0.35, 0.1)
		"boda":
			material.albedo_color = Color(0.2, 0.55, 0.75)
		_:
			material.albedo_color = Color(0.6, 0.62, 0.66)
	body.material_override = material


func _build_silhouette() -> void:
	if body == null:
		return
	if vehicle_kind == "matatu":
		body.scale = Vector3(1.12, 1.45, 1.28)
		var rack := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(1.75, 0.14, 3.6)
		rack.mesh = rm
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(0.95, 0.96, 0.98)
		rack.material_override = rmat
		rack.position = Vector3(0.0, 1.08, 0.0)
		add_child(rack)
	elif vehicle_kind == "boda":
		body.scale = Vector3(0.35, 0.72, 0.52)
