extends SceneTree

## Dumps the runtime-generated vehicle meshes to JSON for offline visual review.
##
## The CI/desktop environment has no display or GPU, so the cars can never be
## rendered by Godot here. This script walks the same StylizedVehicle.build()
## output the game uses and writes every triangle with its world transform and
## material colour, which Tools/Review/render_vehicle_preview.py rasterises.
##
## Run:
##   godot --headless --path GodotProject --script res://tests/dump_vehicle_meshes.gd
##
## Output: /tmp/vehicle_mesh_dump.json (not committed; regenerate on demand).

const OUTPUT_PATH := "/tmp/vehicle_mesh_dump.json"


func _initialize() -> void:
	var data: Dictionary = TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var vehicles: Array = []
	for entry: Variant in data.get("vehicles", []):
		var config := VehicleConfig.from_dictionary(entry as Dictionary)
		var visual := StylizedVehicle.new()
		get_root().add_child(visual)
		visual.build(config)

		var meshes: Array = []
		# Accumulate transforms during the walk instead of reading global
		# transforms: the preview script must work before the first frame.
		_collect(visual, Transform3D.IDENTITY, meshes)

		vehicles.append({
			"id": str(config.id),
			"display_name": config.display_name,
			"meshes": meshes,
			"metrics": _metrics(visual, meshes),
		})
		visual.queue_free()

	var document := {"vehicles": vehicles}
	var file := FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	if file == null:
		printerr("could not write %s" % OUTPUT_PATH)
		quit(1)
		return
	file.store_string(JSON.stringify(document))
	file.close()
	print("wrote %s: %d vehicles" % [OUTPUT_PATH, vehicles.size()])
	quit(0)


func _collect(node: Node, parent_transform: Transform3D, out: Array) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var mesh := instance.mesh
		if mesh != null:
			var surface_count := mesh.get_surface_count()
			for surface in surface_count:
				var arrays := mesh.surface_get_arrays(surface)
				if arrays.size() <= Mesh.ARRAY_VERTEX:
					continue
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				if vertices.is_empty():
					continue
				var indices: PackedInt32Array = PackedInt32Array()
				if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
					indices = arrays[Mesh.ARRAY_INDEX]
				var normals: PackedVector3Array = PackedVector3Array()
				if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
					normals = arrays[Mesh.ARRAY_NORMAL]

				# The walk already accumulated this node's own transform.
				var transform: Transform3D = parent_transform
				var points := PackedFloat32Array()
				for vertex: Vector3 in vertices:
					var world: Vector3 = transform * vertex
					points.append(world.x)
					points.append(world.y)
					points.append(world.z)
				var normal_out := PackedFloat32Array()
				for normal: Vector3 in normals:
					var world_normal: Vector3 = (transform.basis * normal).normalized()
					normal_out.append(world_normal.x)
					normal_out.append(world_normal.y)
					normal_out.append(world_normal.z)

				var colour := Color(1, 0, 1, 1)
				var double_sided := false
				var material := instance.material_override
				if material is StandardMaterial3D:
					var standard := material as StandardMaterial3D
					colour = standard.albedo_color
					double_sided = standard.cull_mode == BaseMaterial3D.CULL_DISABLED
					if standard.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and standard.emission_enabled:
						colour = standard.emission
				out.append({
					"node": str(instance.name),
					"vertices": points,
					"normals": normal_out,
					"indices": indices,
					"colour": [colour.r, colour.g, colour.b, colour.a],
					"double_sided": double_sided,
				})
	for child in node.get_children():
		if child is Node3D:
			_collect(child, parent_transform * (child as Node3D).transform, out)
		else:
			_collect(child, parent_transform, out)


func _metrics(visual: StylizedVehicle, meshes: Array) -> Dictionary:
	var bounds := AABB()
	var first := true
	var triangles := 0
	var instances := meshes.size()
	for entry: Dictionary in meshes:
		var points: PackedFloat32Array = entry["vertices"]
		for index in range(0, points.size(), 3):
			var point := Vector3(points[index], points[index + 1], points[index + 2])
			if first:
				bounds = AABB(point, Vector3.ZERO)
				first = false
			else:
				bounds = bounds.expand(point)
		var indices: PackedInt32Array = entry["indices"]
		triangles += int(indices.size() / 3) if not indices.is_empty() else int(points.size() / 9)
	var wheel_radius := visual.wheel_radius
	return {
		"triangles": triangles,
		"mesh_instances": instances,
		"size": [bounds.size.x, bounds.size.y, bounds.size.z],
		"min_y": bounds.position.y,
		"max_y": bounds.position.y + bounds.size.y,
		"wheel_radius": wheel_radius,
		"wheel_z_front": visual.wheel_mounts[0].z if visual.wheel_mounts.size() > 0 else 0.0,
		"wheel_z_rear": visual.wheel_mounts[2].z if visual.wheel_mounts.size() > 2 else 0.0,
	}
