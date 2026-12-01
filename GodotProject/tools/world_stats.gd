extends SceneTree

## Prints the structural world report used by Gate 2.6.1's PERFORMANCE.md.
##   godot --headless --path GodotProject --script res://tools/world_stats.gd
## It measures what the generator actually built (nodes, meshes, triangles,
## instances) — never frame time, which needs a real device.


func _initialize() -> void:
	var track: Dictionary = TrackDataLoader._read_json("res://data/nairobi_track.json")
	if track.is_empty():
		printerr("world_stats: track data missing")
		quit(1)
		return
	var city := CityGenerator.new()
	city.set_quality(320.0, true)
	city.generate(track)
	var stats := city.environment_stats()
	print("kit_meshes=%d" % int(stats.get("kit_meshes", 0)))
	print("building_triangles=%d" % int(stats.get("building_triangles", 0)))
	print("blocks_built=%d blocks_skipped=%d infill=%d" % [
		int(stats.get("blocks_built", 0)), int(stats.get("blocks_skipped", 0)),
		int(stats.get("infill_built", 0))])
	print("prop_groups=%d" % int(stats.get("prop_groups", 0)))
	var sheds := city.get_node_or_null("PlotFill/Sheds") as MultiMeshInstance3D
	var distant := city.get_node_or_null("DistantCity/DistantBlocks") as MultiMeshInstance3D
	print("plot_sheds=%d distant_blocks=%d" % [
		sheds.multimesh.instance_count if sheds != null else 0,
		distant.multimesh.instance_count if distant != null else 0])
	var bins: Dictionary = {}
	for child: Node in city.get_children():
		bins[str(child.name)] = bins.get(str(child.name), 0) + 1
	print("top_level=%s" % str(bins))
	var stats_render := {"instances": 0, "multi_instances": 0, "materials": {}}
	_count(city, stats_render)
	print("render_instances=%d multimesh_instances=%d distinct_materials=%d" % [
		int(stats_render["instances"]), int(stats_render["multi_instances"]),
		(stats_render["materials"] as Dictionary).size()])
	print("cameras=%d" % _count_type(city, "Camera3D"))
	print("lights=%d" % _count_type(city, "Light3D"))
	city.free()
	quit(0)


func _count(node: Node, stats: Dictionary) -> void:
	for child: Node in node.get_children():
		if child is MultiMeshInstance3D:
			stats["instances"] += 1
			var multi := (child as MultiMeshInstance3D).multimesh
			if multi != null:
				stats["multi_instances"] += multi.instance_count
		elif child is MeshInstance3D:
			stats["instances"] += 1
		var geometry := child as GeometryInstance3D
		if geometry != null and geometry.material_override != null:
			stats["materials"][geometry.material_override.get_instance_id()] = true
		_count(child, stats)


func _count_type(node: Node, type_name: String) -> int:
	var count := 0
	for child: Node in node.get_children():
		if child.is_class(type_name):
			count += 1
		count += _count_type(child, type_name)
	return count
