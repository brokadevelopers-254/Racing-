class_name CheckpointGate
extends Area3D

## A visible ordered checkpoint gate. It emits exactly one `crossed` signal per
## entry; RaceRules owns whether that gate is legal. Presentation only.

signal crossed(gate_index: int)

const GATE_WIDTH := 26.0
const GATE_HEIGHT := 7.0

var gate_index: int = 0
var is_finish: bool = false
var _inside: bool = false


func _ready() -> void:
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = 1
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func configure(gate_data: Dictionary, heading: float) -> void:
	gate_index = int(gate_data.get("order", 1)) - 1
	is_finish = bool(gate_data.get("is_finish_line", false))
	position = Vector3(float(gate_data.get("x", 0.0)), 0.0, float(gate_data.get("z", 0.0)))
	# Godot faces -Z at rotation 0; the data heading measures 0 = north (-Z).
	rotation.y = -heading
	_build_visuals()


func _build_visuals() -> void:
	var post_color := Color(0.94, 0.94, 0.94) if is_finish else Color(0.95, 0.55, 0.15)
	var beam_color := Color(0.12, 0.12, 0.14)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(1.2, GATE_HEIGHT, 1.2), Vector3(side * GATE_WIDTH * 0.5, GATE_HEIGHT * 0.5, 0.0), post_color)
	_add_box(Vector3(GATE_WIDTH, 1.1, 1.1), Vector3(0.0, GATE_HEIGHT - 0.6, 0.0), beam_color if not is_finish else Color(0.05, 0.05, 0.05))

	var shape := BoxShape3D.new()
	shape.size = Vector3(GATE_WIDTH, GATE_HEIGHT, 4.0)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0.0, GATE_HEIGHT * 0.5, 0.0)
	add_child(collision)


func _add_box(size: Vector3, offset: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	instance.material_override = material
	instance.position = offset
	add_child(instance)


func _on_body_entered(body: Node3D) -> void:
	if _inside or not body is ArcadeVehicleController:
		return
	_inside = true
	crossed.emit(gate_index)


func _on_body_exited(body: Node3D) -> void:
	if body is ArcadeVehicleController:
		_inside = false
