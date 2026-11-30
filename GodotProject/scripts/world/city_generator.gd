class_name CityGenerator
extends Node3D

## Builds the first playable Nairobi CBD greybox directly from the validated
## data set: roads, medians, roundabout islands, city blocks, landmark
## silhouettes, the elevated Expressway deck/piers and visible checkpoint gates.
##
## Everything here is procedural greybox placeholder geometry, not production
## art. Gate 4/5 replace hero silhouettes with original stylized low-poly assets.

const GATE_SCENE := preload("res://scenes/race/checkpoint_gate.tscn")

var _materials: Dictionary = {}
var _gate_parent: Node3D


func generate(track: Dictionary) -> Array:
	_clear()
	_gate_parent = Node3D.new()
	_gate_parent.name = "CheckpointGates"
	add_child(_gate_parent)

	_build_ground(track)
	_build_streets(track.get("streets", []))
	_build_roundabouts(track.get("roundabouts", []))
	_build_city_blocks(track.get("city_blocks", []))
	_build_landmarks(track.get("landmarks", []))
	_build_expressway(track.get("expressway_piers", []))
	return _build_gates(track)


func _clear() -> void:
	for child: Node in get_children():
		child.queue_free()
	_materials.clear()


func _material(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f" % [color.to_html(), roughness, metallic]
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	_materials[key] = material
	return material


func _add_box(
	box_name: String,
	size: Vector3,
	position: Vector3,
	color: Color,
	parent: Node3D = self,
	rotation_y: float = 0.0,
	roughness: float = 0.9,
	metallic: float = 0.0,
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = box_name
	instance.mesh = mesh
	instance.material_override = _material(color, roughness, metallic)
	instance.position = position
	instance.rotation.y = rotation_y
	parent.add_child(instance)
	return instance


func _build_ground(track: Dictionary) -> void:
	var bounds: Dictionary = track.get("world_bounds", {})
	var size_x := maxf(400.0, float(bounds.get("max_x", 200.0)) - float(bounds.get("min_x", -200.0)) + 120.0)
	var size_z := maxf(400.0, float(bounds.get("max_z", 200.0)) - float(bounds.get("min_z", -200.0)) + 120.0)
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(size_x, size_z)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	ground.material_override = _material(Color(0.20, 0.25, 0.18), 1.0)
	ground.position = Vector3(
		(float(bounds.get("max_x", 0.0)) + float(bounds.get("min_x", 0.0))) * 0.5,
		-0.02,
		(float(bounds.get("max_z", 0.0)) + float(bounds.get("min_z", 0.0))) * 0.5,
	)
	add_child(ground)

	var floor_body := StaticBody3D.new()
	floor_body.name = "GroundCollision"
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(size_x, 1.0, size_z)
	var floor_collision := CollisionShape3D.new()
	floor_collision.shape = floor_shape
	floor_body.position = Vector3(ground.position.x, -0.52, ground.position.z)
	floor_body.add_child(floor_collision)
	add_child(floor_body)


func _build_streets(streets: Array) -> void:
	var roads := Node3D.new()
	roads.name = "Streets"
	add_child(roads)
	for entry: Variant in streets:
		var street: Dictionary = entry
		var axis := str(street.get("axis", "ns"))
		var coord := float(street.get("coord", 0.0))
		var start := float(street.get("start", 0.0))
		var end := float(street.get("end", 0.0))
		var length := end - start
		var width := float(street.get("width", 20.0))
		var centre := (start + end) * 0.5
		var size := Vector3(width, 0.16, length) if axis == "ns" else Vector3(length, 0.16, width)
		var position := Vector3(coord, 0.06, centre) if axis == "ns" else Vector3(centre, 0.06, coord)
		# Slightly glossy tarmac picks up the sky reflection on the Mobile renderer
		# without screen-space reflections or an extra pass.
		_add_box("Road_%s" % street.get("id", "?"), size, position, Color(0.13, 0.14, 0.16), roads, 0.0, 0.38, 0.28)
		if bool(street.get("has_median", false)):
			var median_size := Vector3(0.9, 0.32, length) if axis == "ns" else Vector3(length, 0.32, 0.9)
			var median_position := Vector3(coord, 0.18, centre) if axis == "ns" else Vector3(centre, 0.18, coord)
			_add_box("Median_%s" % street.get("id", "?"), median_size, median_position, Color(0.55, 0.62, 0.35), roads)


func _build_roundabouts(roundabouts: Array) -> void:
	var group := Node3D.new()
	group.name = "Roundabouts"
	add_child(group)
	for entry: Variant in roundabouts:
		var roundabout: Dictionary = entry
		var island := CylinderMesh.new()
		island.top_radius = float(roundabout.get("island_radius", 7.0))
		island.bottom_radius = island.top_radius
		island.height = 1.2
		var instance := MeshInstance3D.new()
		instance.name = "Roundabout_%s" % roundabout.get("id", "?")
		instance.mesh = island
		instance.material_override = _material(Color(0.24, 0.42, 0.22), 1.0)
		instance.position = Vector3(float(roundabout.get("x", 0.0)), 0.6, float(roundabout.get("z", 0.0)))
		group.add_child(instance)


func _build_city_blocks(blocks: Array) -> void:
	var group := Node3D.new()
	group.name = "CityBlocks"
	add_child(group)
	for entry: Variant in blocks:
		var block: Dictionary = entry
		var height := maxf(6.0, float(block.get("height", 20.0)))
		var size := Vector3(float(block.get("half_w", 10.0)) * 2.0, height, float(block.get("half_d", 10.0)) * 2.0)
		var position := Vector3(float(block.get("x", 0.0)), height * 0.5, float(block.get("z", 0.0)))
		var shade := 0.42 + 0.08 * float(block.get("half_w", 10.0)) / 32.0
		_add_box("Block_%s" % block.get("id", "?"), size, position, Color(shade, shade * 1.02, shade * 1.06), group)


func _build_landmarks(landmarks: Array) -> void:
	var group := Node3D.new()
	group.name = "Landmarks"
	add_child(group)
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		var color := Color.html(str(landmark.get("color", "#9ca3af")))
		var height := maxf(8.0, float(landmark.get("height", 20.0)))
		var x := float(landmark.get("x", 0.0))
		var z := float(landmark.get("z", 0.0))
		if str(landmark.get("id", "")) == "kicc":
			var tower := CylinderMesh.new()
			tower.top_radius = 9.0
			tower.bottom_radius = 13.0
			tower.height = height
			var instance := MeshInstance3D.new()
			instance.name = "Landmark_kicc"
			instance.mesh = tower
			instance.material_override = _material(color)
			instance.position = Vector3(x, height * 0.5, z)
			group.add_child(instance)
			var cone := CylinderMesh.new()
			cone.top_radius = 0.5
			cone.bottom_radius = 9.0
			cone.height = 12.0
			var cap := MeshInstance3D.new()
			cap.name = "Landmark_kicc_cap"
			cap.mesh = cone
			cap.material_override = _material(color.darkened(0.2))
			cap.position = Vector3(x, height + 6.0, z)
			group.add_child(cap)
			continue
		var half_w := float(landmark.get("collider_half_w", 10.0))
		var half_d := float(landmark.get("collider_half_d", 10.0))
		if str(landmark.get("id", "")) == "times-tower":
			_add_box("Landmark_times_tower", Vector3(half_w * 1.6, height * 0.7, half_d * 1.6), Vector3(x, height * 0.35, z), color, group)
			_add_box("Landmark_times_tower_crown", Vector3(half_w, height * 0.3, half_d), Vector3(x, height * 0.85, z), color.darkened(0.15), group)
		else:
			_add_box(
				"Landmark_%s" % landmark.get("id", "?"),
				Vector3(half_w * 2.0, height, half_d * 2.0),
				Vector3(x, height * 0.5, z),
				color,
				group,
			)


func _build_expressway(piers: Array) -> void:
	if piers.is_empty():
		return
	var group := Node3D.new()
	group.name = "Expressway"
	add_child(group)
	var min_z := INF
	var max_z := -INF
	var deck_x := 0.0
	for entry: Variant in piers:
		var pier: Dictionary = entry
		min_z = minf(min_z, float(pier.get("z", 0.0)))
		max_z = maxf(max_z, float(pier.get("z", 0.0)))
		deck_x = float(pier.get("x", 0.0))
	_add_box("ExpresswayDeck", Vector3(18.0, 0.9, max_z - min_z + 40.0), Vector3(deck_x, 8.4, (min_z + max_z) * 0.5), Color(0.55, 0.56, 0.58), group)
	for entry: Variant in piers:
		var pier: Dictionary = entry
		var height := float(pier.get("height", 8.5))
		_add_box(
			"Pier_%s" % pier.get("id", "?"),
			Vector3(float(pier.get("half_w", 2.2)) * 2.0, height, float(pier.get("half_d", 2.2)) * 2.0),
			Vector3(float(pier.get("x", 0.0)), height * 0.5, float(pier.get("z", 0.0))),
			Color(0.5, 0.5, 0.5),
			group,
		)


func _build_gates(track: Dictionary) -> Array:
	var gates: Array = []
	var line: Array = track.get("racing_line", [])
	for entry: Variant in track.get("checkpoints", []):
		var gate_data: Dictionary = entry
		var heading := _gate_heading(line, str(gate_data.get("id", "")))
		var gate: CheckpointGate = GATE_SCENE.instantiate()
		gate.gate_index = int(gate_data.get("order", 1)) - 1
		gate.is_finish = bool(gate_data.get("is_finish_line", false))
		_gate_parent.add_child(gate)
		gate.configure(gate_data, heading)
		gates.append(gate)
	return gates


func _gate_heading(line: Array, gate_id: String) -> float:
	for index in line.size():
		var point: Dictionary = line[index]
		if str(point.get("checkpoint_id", "")) == gate_id:
			var next: Dictionary = line[(index + 1) % line.size()]
			var dx := float(next.get("x", 0.0)) - float(point.get("x", 0.0))
			var dz := float(next.get("z", 0.0)) - float(point.get("z", 0.0))
			return atan2(dx, -dz)
	if gate_id == "finish-line":
		return 0.0
	return 0.0
