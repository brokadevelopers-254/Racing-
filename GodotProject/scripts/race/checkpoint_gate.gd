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
	# Gate 2.5 presentation: dark structural frame, emissive side strips, a lit
	# underside beam and (for the finish line) a chequered banner. Collision is
	# unchanged, so gate detection behaviour is identical to Gate 2.
	var post_color := Color(0.82, 0.83, 0.85) if is_finish else Color(0.16, 0.17, 0.19)
	var accent := Color(0.96, 0.97, 1.0) if is_finish else Color(1.0, 0.48, 0.12)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(1.1, GATE_HEIGHT, 1.1), Vector3(side * GATE_WIDTH * 0.5, GATE_HEIGHT * 0.5, 0.0), post_color)
		_add_box(Vector3(0.16, GATE_HEIGHT - 1.4, 0.16),
			Vector3(side * (GATE_WIDTH * 0.5 - 0.62), GATE_HEIGHT * 0.5, -0.58), accent, true)
		_add_box(Vector3(0.9, 0.4, 3.6), Vector3(side * GATE_WIDTH * 0.5, 0.2, 0.0), post_color)
	_add_box(Vector3(GATE_WIDTH, 0.9, 0.9), Vector3(0.0, GATE_HEIGHT - 0.45, 0.0), post_color)
	_add_box(Vector3(GATE_WIDTH - 1.4, 0.1, 0.34), Vector3(0.0, GATE_HEIGHT - 0.95, 0.0), accent, true)
	if is_finish:
		var squares := 20
		var width := GATE_WIDTH / float(squares)
		for index in squares:
			var color := Color(0.05, 0.05, 0.06) if index % 2 == 0 else Color(0.97, 0.97, 0.97)
			_add_box(Vector3(width, 1.5, 0.22),
				Vector3(-GATE_WIDTH * 0.5 + width * (float(index) + 0.5), GATE_HEIGHT - 1.55, 0.12), color)
	var label := Label3D.new()
	label.text = "FINISH" if is_finish else "CHECKPOINT %d" % (gate_index + 1)
	label.font_size = 42
	label.pixel_size = 0.008
	label.modulate = accent
	label.outline_modulate = Color(0.02, 0.02, 0.03)
	label.outline_size = 12
	label.shaded = false
	label.position = Vector3(0.0, GATE_HEIGHT - 2.15, 0.0)
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	add_child(label)

	var shape := BoxShape3D.new()
	shape.size = Vector3(GATE_WIDTH, GATE_HEIGHT, 4.0)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0.0, GATE_HEIGHT * 0.5, 0.0)
	add_child(collision)


func _add_box(size: Vector3, offset: Vector3, color: Color, emissive: bool = false) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.4
	else:
		material.roughness = 0.6
		material.metallic = 0.2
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
