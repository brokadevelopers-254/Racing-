class_name CityGenerator
extends Node3D

## Gate 2.5 Nairobi CBD. Rebuilt from the Gate 1 greybox into a stylised-real
## production environment driven by the same authoritative track data:
##
##   * asphalt streets with kerbs, pavements, drained edges, lane markings,
##     crosswalks, medians and roundabout furniture,
##   * modular towers with procedurally generated facade textures, storefront
##     bands, rooftop plant and street signage,
##   * hand-built landmark silhouettes (KICC, Times Tower, Parliament, Nyayo
##     Stadium, Railway Station, Afya Centre, Jamia Mosque, Uhuru Park),
##   * the Expressway as a real viaduct (girders, caps, edge beams, barriers),
##   * street furniture instanced through MultiMesh (lamps, jacarandas, palms,
##     bollards, dashes) so the detail stays cheap on the Mobile renderer.
##
## The class deliberately keeps its Gate 1 contract: `generate(track)` builds the
## world and returns the checkpoint gates the race manager needs. Collision stays
## on the physics floor plane, so handling behaviour is untouched.

const GATE_SCENE := preload("res://scenes/race/checkpoint_gate.tscn")

const ROAD_TOP := 0.02
const MARK_Y := 0.028
const PAVEMENT_TOP := 0.17
const KERB_TOP := 0.21
const EXPRESSWAY_DECK_Y := 9.6
const EXPRESSWAY_HALF_WIDTH := 8.0

var _materials: Dictionary = {}
var _textures: Dictionary = {}
var _props: Dictionary = {}
var _gate_parent: Node3D
var _rng := RandomNumberGenerator.new()
var _shadow_props: bool = true
var _view_distance: float = 320.0
var _kit := NairobiKit.new()
var _streets_for_facing: Array = []
var _kit_stats: Dictionary = {}
var _landmarks_built: int = 0
var _blocks_built: int = 0
var _blocks_skipped: int = 0
var _infill_built: int = 0


func generate(track: Dictionary) -> Array:
	_clear()
	_rng.seed = 20251130
	_kit = NairobiKit.new()
	_kit.begin(20251130)
	_streets_for_facing = track.get("streets", [])
	# Quality is chosen by the caller before generating (track_scene applies the
	# saved Low/Medium/High profile first); the defaults are the High budget.
	_gate_parent = Node3D.new()
	_gate_parent.name = "CheckpointGates"
	add_child(_gate_parent)

	_build_ground(track)
	_build_streets(track.get("streets", []))
	_build_roundabouts(track.get("roundabouts", []))
	_build_landmarks(track.get("landmarks", []))
	_build_city_blocks(track.get("city_blocks", []), track.get("landmarks", []),
		track.get("racing_line", []))
	_build_infill(track)
	_build_plot_fill(track)
	_build_distant_city(track)
	_build_expressway(track.get("expressway_piers", []))
	_build_park(track.get("landmarks", []))
	_build_street_props(track)
	_build_expressway_gantries(track.get("expressway_piers", []))
	_build_world_colliders(track)
	_flush_kit()
	_flush_props()
	return _build_gates(track)


## Height of the lowest Expressway structure, used by the clearance test and by
## the HUD's "under the Expressway" hint.
func expressway_clearance() -> float:
	# Lowest permanent structure is the underside of the twin deck girders, not
	# the asphalt: the girders hang 1.7 m below the running surface.
	var node := get_node_or_null("Expressway")
	if node == null:
		return EXPRESSWAY_DECK_Y
	return EXPRESSWAY_DECK_Y - 1.70


## Chooses prop draw distance and shadow casting before `generate()` runs, so
## thin geometry is never added and then toggled per frame.
func set_quality(view_distance: float, shadows: bool) -> void:
	_view_distance = clampf(view_distance, 80.0, 400.0)
	_shadow_props = shadows


func _clear() -> void:
	for child: Node in get_children():
		child.queue_free()
	_materials.clear()
	_textures.clear()
	_props.clear()
	_kit_stats = {}
	_landmarks_built = 0
	_blocks_built = 0
	_blocks_skipped = 0
	_infill_built = 0


## Commits the architectural kit. All detailed facades in the CBD end up as a
## handful of meshes keyed by material family, which is what keeps the mobile
## draw-call budget intact while the facades gain real window depth.
func _flush_kit() -> void:
	var shells := Node3D.new()
	shells.name = "BuildingShells"
	add_child(shells)
	_kit_stats = _kit.flush(shells, _shadow_props)


## Read-only report used by the world regression suite and the render harness.
func environment_stats() -> Dictionary:
	return {
		"kit_meshes": _kit_stats.get("meshes", 0),
		"building_triangles": _kit_stats.get("triangles", 0),
		"per_material": _kit_stats.get("per_material", {}),
		"landmarks_built": _landmarks_built,
		"infill_built": _infill_built,
		"blocks_built": _blocks_built,
		"blocks_skipped": _blocks_skipped,
		"prop_groups": _props.size(),
		"shadow_props": _shadow_props,
		"quality_view_distance": _view_distance,
	}


# --- materials & textures ----------------------------------------------------

func _mat(key: String, color: Color, roughness: float = 0.9, metallic: float = 0.0,
		texture: Texture2D = null, uv_scale: Vector2 = Vector2.ONE) -> StandardMaterial3D:
	var cache_key := "%s_%s" % [key, uv_scale]
	if uv_scale == Vector2.ONE and _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	if texture != null:
		material.albedo_texture = texture
		material.uv1_scale = Vector3(uv_scale.x, uv_scale.y, 1.0)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if uv_scale == Vector2.ONE:
		_materials[key] = material
	return material


func _emissive_mat(key: String, color: Color, energy: float) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_materials[key] = material
	return material


## Small procedural facade atlas: four windows across, four floors down, with
## per-cell brightness variation so long facades never look like wallpaper.
func _facade_texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var wall := Color(0.52, 0.54, 0.57)
	var glass := Color(0.24, 0.33, 0.42)
	var mullion := Color(0.34, 0.36, 0.39)
	match kind:
		"office":
			wall = Color(0.44, 0.47, 0.52)
			glass = Color(0.19, 0.29, 0.39)
		"stone":
			wall = Color(0.62, 0.58, 0.52)
			glass = Color(0.17, 0.22, 0.28)
		"shop":
			wall = Color(0.38, 0.34, 0.31)
			glass = Color(0.7, 0.55, 0.32)
		"glass":
			wall = Color(0.3, 0.36, 0.44)
			glass = Color(0.16, 0.3, 0.42)
	image.fill(wall)
	var cell := size / 4
	for row in 4:
		for column in 4:
			var x := column * cell
			var y := row * cell
			var inset := 4
			var sill := 7
			var brightness := _rng.randf_range(0.78, 1.18)
			for px in range(x + inset, x + cell - inset):
				for py in range(y + sill, y + cell - inset):
					image.set_pixel(px, py, Color(
						glass.r * brightness, glass.g * brightness, glass.b * brightness, 1.0))
			for px in range(x + inset, x + cell - inset):
				image.set_pixel(px, y + cell - inset - 1, mullion)
			for px in range(x + cell - inset - 2, x + cell - inset):
				for py in range(y + sill, y + cell - inset):
					image.set_pixel(px, py, mullion)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_textures[kind] = texture
	return texture


## Asphalt: aggregate speckle plus a few darker repair patches, tiled in world
## space so a 300 m avenue never smears one tile across its whole length.
func _asphalt_material(uv: Vector2) -> StandardMaterial3D:
	var key := "tarmac_tex_%s" % uv
	if _materials.has(key):
		return _materials[key]
	var size := 256
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for py in size:
		for px in size:
			var value := 0.135 + _rng.randf_range(-0.016, 0.016)
			if _rng.randf() > 0.975:
				value += 0.055
			elif _rng.randf() > 0.992:
				value -= 0.04
			image.set_pixel(px, py, Color(value, value * 1.03, value * 1.1))
	# Tar repair seams: thin darker strokes break up large flat areas.
	for seam in 3:
		var seam_x := _rng.randi_range(8, size - 8)
		var seam_width := _rng.randi_range(1, 3)
		for py in size:
			var wobble := int(3.0 * sin(float(py) * 0.05 + float(seam)))
			for px in range(seam_width):
				image.set_pixel(clampi(seam_x + wobble + px, 0, size - 1), py, Color(0.075, 0.077, 0.082))
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.uv1_scale = Vector3(uv.x, uv.y, 1.0)
	material.roughness = 0.78
	material.metallic = 0.05
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_materials[key] = material
	return material


## Paving slabs: four by four slabs per tile with dark joints and per-slab tone
## variation, again triplanar so pavements of any length stay in scale.
## CBD ground: warm concrete plates with weathering, deliberately a touch
## darker than the pavement so kerbs still read from the chase camera.
func _urban_ground_material() -> StandardMaterial3D:
	if _materials.has("urban_ground"):
		return _materials["urban_ground"]
	var size := 256
	var plate := size / 3
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for py in size:
		for px in size:
			var tone := 0.34 + _rng.randf_range(-0.02, 0.02)
			if px % plate < 2 or py % plate < 2:
				tone -= 0.05
			var blotch := sin(float(px) * 0.05) * cos(float(py) * 0.037) * 0.018
			image.set_pixel(px, py, Color(tone + blotch, tone + blotch * 0.94, tone + blotch * 0.82))
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.uv1_scale = Vector3(150.0, 150.0, 1.0)
	material.roughness = 0.97
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_materials["urban_ground"] = material
	return material


func _paving_material(uv: Vector2) -> StandardMaterial3D:
	var key := "pavement_tex_%s" % uv
	if _materials.has(key):
		return _materials[key]
	var size := 256
	var slab := size / 4
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for row in 4:
		for column in 4:
			var tone := 0.44 + _rng.randf_range(-0.035, 0.035)
			for py in range(row * slab, (row + 1) * slab):
				for px in range(column * slab, (column + 1) * slab):
					var local := _rng.randf_range(-0.012, 0.012)
					var colour := Color(tone + local, tone + local * 0.95, tone + local * 0.88)
					if px - column * slab < 2 or py - row * slab < 2:
						colour = Color(0.3, 0.3, 0.29)
					image.set_pixel(px, py, colour)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.uv1_scale = Vector3(uv.x, uv.y, 1.0)
	material.roughness = 0.92
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
	return _add_box_mat(box_name, size, position, _mat(color.to_html(), color, roughness, metallic), parent, rotation_y)


func _add_box_mat(
	box_name: String,
	size: Vector3,
	position: Vector3,
	material: Material,
	parent: Node3D = self,
	rotation_y: float = 0.0,
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = box_name
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.rotation.y = rotation_y
	if _view_distance < 320.0:
		instance.visibility_range_end = _view_distance * 1.6
		instance.visibility_range_end_margin = 20.0
	parent.add_child(instance)
	return instance


func _add_cylinder(box_name: String, radius: float, height: float, position: Vector3,
		material: Material, parent: Node3D = self, segments: int = 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	var instance := MeshInstance3D.new()
	instance.name = box_name
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	parent.add_child(instance)
	return instance


# --- ground ------------------------------------------------------------------

func _build_ground(track: Dictionary) -> void:
	var bounds: Dictionary = track.get("world_bounds", {})
	var size_x := maxf(600.0, float(bounds.get("max_x", 200.0)) - float(bounds.get("min_x", -200.0)) + 240.0)
	var size_z := maxf(600.0, float(bounds.get("max_z", 200.0)) - float(bounds.get("min_z", -200.0)) + 240.0)
	var centre := Vector3(
		(float(bounds.get("max_x", 0.0)) + float(bounds.get("min_x", 0.0))) * 0.5,
		-0.02,
		(float(bounds.get("max_z", 0.0)) + float(bounds.get("min_z", 0.0))) * 0.5,
	)
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(size_x, size_z)
	ground_mesh.subdivide_width = 8
	ground_mesh.subdivide_depth = 8
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	ground.material_override = _urban_ground_material()
	ground.position = centre
	add_child(ground)

	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 2
	floor_body.collision_mask = 0
	floor_body.name = "GroundCollision"
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(size_x, 1.0, size_z)
	var floor_collision := CollisionShape3D.new()
	floor_collision.shape = floor_shape
	floor_body.position = Vector3(centre.x, -0.52, centre.z)
	floor_body.add_child(floor_collision)
	add_child(floor_body)


# --- streets -----------------------------------------------------------------

func _build_streets(streets: Array) -> void:
	var roads := Node3D.new()
	roads.name = "Streets"
	add_child(roads)
	var markings := Node3D.new()
	markings.name = "Markings"
	add_child(markings)
	var paint := _mat("paint", Color(0.92, 0.92, 0.88), 0.55)
	var kerb := _mat("kerb", Color(0.66, 0.65, 0.61), 0.9)
	var median_grass := _mat("median_grass", Color(0.27, 0.42, 0.24), 1.0)

	for entry: Variant in streets:
		var street: Dictionary = entry
		var axis := str(street.get("axis", "ns"))
		var coord := float(street.get("coord", 0.0))
		var start := float(street.get("start", 0.0))
		var end := float(street.get("end", 0.0))
		var length := end - start
		var width := float(street.get("width", 20.0))
		var centre := (start + end) * 0.5
		var along_z := axis == "ns"

		# One 4 m asphalt tile and one 2 m paving tile per face keeps aggregate
		# in scale on a 300 m avenue without triplanar sampling cost.
		var tarmac := _asphalt_material(Vector2(width / 4.0, length / 4.0))
		var pavement := _paving_material(Vector2(4.2 / 2.0, length / 2.0))
		var road_size := Vector3(width, 0.04, length) if along_z else Vector3(length, 0.04, width)
		var road_pos := Vector3(coord, ROAD_TOP - 0.02, centre) if along_z else Vector3(centre, ROAD_TOP - 0.02, coord)
		_add_box_mat("Road_%s" % street.get("id", "?"), road_size, road_pos, tarmac, roads)

		# Pavement + kerb on both sides, slightly proud of the tarmac.
		for side: float in [-1.0, 1.0]:
			var offset: float = side * (width * 0.5 + 2.1)
			var pave_size := Vector3(4.2, 0.17, length) if along_z else Vector3(length, 0.17, 4.2)
			var pave_pos := Vector3(coord + offset, PAVEMENT_TOP - 0.085, centre) if along_z \
				else Vector3(centre, PAVEMENT_TOP - 0.085, coord + offset)
			_add_box_mat("Pavement_%s_%d" % [street.get("id", "?"), int(side)], pave_size, pave_pos, pavement, roads)
			var kerb_offset: float = side * (width * 0.5 + 0.2)
			var kerb_size := Vector3(0.4, 0.21, length) if along_z else Vector3(length, 0.21, 0.4)
			var kerb_pos := Vector3(coord + kerb_offset, KERB_TOP - 0.105, centre) if along_z \
				else Vector3(centre, KERB_TOP - 0.105, coord + kerb_offset)
			_add_box_mat("Kerb_%s_%d" % [street.get("id", "?"), int(side)], kerb_size, kerb_pos, kerb, roads)
			# Solid edge line just inside the kerb.
			var edge_offset: float = side * (width * 0.5 - 0.55)
			_add_edge_line(along_z, coord + edge_offset, centre, length, paint, markings)

		if bool(street.get("has_median", false)):
			var median_size := Vector3(1.7, 0.22, length - 16.0) if along_z else Vector3(length - 16.0, 0.22, 1.7)
			var median_pos := Vector3(coord, 0.11, centre) if along_z else Vector3(centre, 0.11, coord)
			_add_box_mat("Median_%s" % street.get("id", "?"), median_size, median_pos, median_grass, roads)
			var kerb_median := Vector3(2.1, 0.24, length - 16.0) if along_z else Vector3(length - 16.0, 0.24, 2.1)
			_add_box_mat("MedianKerb_%s" % street.get("id", "?"), kerb_median,
				median_pos + Vector3(0.0, -0.02, 0.0), kerb, roads)
			# Centre dashes run in the median gaps: two lanes each side.
			for lane: float in [-1.0, 1.0]:
				_lane_dashes(along_z, coord, centre, length, width, lane * width * 0.25, markings)

		# Ground floor drain channel hint along the kerb line.
		for side: float in [-1.0, 1.0]:
			var drain_pos: float = side * (width * 0.5 + 0.05)
			var drain_size := Vector3(0.3, 0.02, length) if along_z else Vector3(length, 0.02, 0.3)
			var position := Vector3(coord + drain_pos, ROAD_TOP + 0.005, centre) if along_z \
				else Vector3(centre, ROAD_TOP + 0.005, coord + drain_pos)
			_add_box_mat("Drain_%s_%d" % [street.get("id", "?"), int(side)], drain_size, position,
				_mat("drain", Color(0.2, 0.2, 0.21), 0.95), roads)

	_build_intersections(streets, markings, paint)


func _add_edge_line(along_z: bool, x: float, z: float, length: float,
		material: Material, parent: Node3D) -> void:
	var size := Vector3(0.14, 0.012, length) if along_z else Vector3(length, 0.012, 0.14)
	_add_box_mat("EdgeLine", size, Vector3(x, MARK_Y, z), material, parent)


func _lane_dashes(along_z: bool, coord: float, centre: float, length: float, width: float,
		offset: float, parent: Node3D) -> void:
	var dash := 3.0
	var gap := 5.0
	var span := length - 24.0
	var count := int(span / (dash + gap))
	var start := centre - span * 0.5
	for index in count:
		var position := start + float(index) * (dash + gap) + dash * 0.5
		if along_z:
			_queue_prop("dash_ns", Transform3D(Basis(), Vector3(coord + offset, MARK_Y, position)))
		else:
			_queue_prop("dash_ns", Transform3D(Basis(Vector3.UP, PI * 0.5),
				Vector3(position, MARK_Y, coord + offset)))


## Crosswalks + stop bars at every street crossing; a Nairobi CBD street grid
## reads as unfinished without them.
func _build_intersections(streets: Array, parent: Node3D, paint: Material) -> void:
	var crossings: Array = []
	for i in streets.size():
		var a: Dictionary = streets[i]
		for j in range(i + 1, streets.size()):
			var b: Dictionary = streets[j]
			if str(a.get("axis", "ns")) == str(b.get("axis", "ns")):
				continue
			var ns := a if str(a.get("axis", "")) == "ns" else b
			var ew := b if ns == a else a
			var x := float(ns.get("coord", 0.0))
			var z := float(ew.get("coord", 0.0))
			var ns_width := float(ns.get("width", 20.0))
			if x < float(ew.get("start", 0.0)) or x > float(ew.get("end", 0.0)):
				continue
			if z < float(ns.get("start", 0.0)) or z > float(ns.get("end", 0.0)):
				continue
			crossings.append({"x": x, "z": z, "ns_width": ns_width, "ew_width": float(ew.get("width", 20.0))})
	for crossing: Dictionary in crossings:
		var x := float(crossing["x"])
		var z := float(crossing["z"])
		var ns_width := float(crossing["ns_width"])
		var ew_width := float(crossing["ew_width"])
		# Zebra across the north-south road (bars run east-west).
		for index in 6:
			var bar_z := z + (float(index) - 2.5) * 1.05 + ew_width * 0.5 + 2.6
			_add_box_mat("Crosswalk", Vector3(ns_width * 0.82, 0.012, 0.5),
				Vector3(x, MARK_Y, bar_z), paint, parent)
			var far := z - (float(index) - 2.5) * 1.05 - ew_width * 0.5 - 2.6
			_add_box_mat("Crosswalk", Vector3(ns_width * 0.82, 0.012, 0.5),
				Vector3(x, MARK_Y, far), paint, parent)
		for index in 6:
			var bar_x := x + (float(index) - 2.5) * 1.05 + ns_width * 0.5 + 2.6
			_add_box_mat("Crosswalk", Vector3(0.5, 0.012, ew_width * 0.82),
				Vector3(bar_x, MARK_Y, z), paint, parent)
			var far_x := x - (float(index) - 2.5) * 1.05 - ns_width * 0.5 - 2.6
			_add_box_mat("Crosswalk", Vector3(0.5, 0.012, ew_width * 0.82),
				Vector3(far_x, MARK_Y, z), paint, parent)
		_queue_traffic_light(x + ns_width * 0.5 + 1.4, z + ew_width * 0.5 + 1.4, 0.0)
		_queue_traffic_light(x - ns_width * 0.5 - 1.4, z - ew_width * 0.5 - 1.4, PI)
		# Stop bars sit 5 m back from the crossing on the left-hand approach
		# half of each carriageway, with a single arrow in the lane.
		var ns_half := ns_width * 0.5
		var ew_half := ew_width * 0.5
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(x + ns_half * 0.5, MARK_Y + 0.004, z - ew_half - 5.0)),
			Vector3(ns_half - 1.0, 0.012, 0.45))
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(x - ns_half * 0.5, MARK_Y + 0.004, z + ew_half + 5.0)),
			Vector3(ns_half - 1.0, 0.012, 0.45))
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(x + ns_half + 5.0, MARK_Y + 0.004, z + ew_half * 0.5)),
			Vector3(0.45, 0.012, ew_half - 1.0))
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(x - ns_half - 5.0, MARK_Y + 0.004, z - ew_half * 0.5)),
			Vector3(0.45, 0.012, ew_half - 1.0))
		_kit.add_arrow(Vector3(x + ns_half * 0.5, MARK_Y + 0.006, z - ew_half - 8.0), Vector3.BACK)
		_kit.add_arrow(Vector3(x - ns_half * 0.5, MARK_Y + 0.006, z + ew_half + 8.0), Vector3.FORWARD)
		_kit.add_arrow(Vector3(x + ns_half + 8.0, MARK_Y + 0.006, z + ew_half * 0.5), Vector3.LEFT)
		_kit.add_arrow(Vector3(x - ns_half - 9.0, MARK_Y + 0.006, z - ew_half * 0.5), Vector3.RIGHT)


# --- roundabouts -------------------------------------------------------------

func _build_roundabouts(roundabouts: Array) -> void:
	var group := Node3D.new()
	group.name = "Roundabouts"
	add_child(group)
	for entry: Variant in roundabouts:
		var roundabout: Dictionary = entry
		var x := float(roundabout.get("x", 0.0))
		var z := float(roundabout.get("z", 0.0))
		var island := float(roundabout.get("island_radius", 7.0))
		var apron := float(roundabout.get("outer_radius", 18.0))
		var apron_mesh := CylinderMesh.new()
		apron_mesh.top_radius = apron
		apron_mesh.bottom_radius = apron
		apron_mesh.height = 0.05
		apron_mesh.radial_segments = 40
		var apron_instance := MeshInstance3D.new()
		apron_instance.name = "Apron_%s" % roundabout.get("id", "?")
		apron_instance.mesh = apron_mesh
		apron_instance.material_override = _mat("tarmac", Color(0.115, 0.122, 0.135), 0.72, 0.05)
		apron_instance.position = Vector3(x, ROAD_TOP - 0.01, z)
		group.add_child(apron_instance)
		var kerb := _add_cylinder("KerbRing_%s" % roundabout.get("id", "?"), island + 0.35, 0.26,
			Vector3(x, 0.13, z), _mat("kerb", Color(0.72, 0.71, 0.67), 0.85), group, 32)
		kerb.name = "KerbRing"
		var grass := _add_cylinder("Island_%s" % roundabout.get("id", "?"), island, 0.3,
			Vector3(x, 0.16, z), _mat("median_grass", Color(0.27, 0.42, 0.24), 1.0), group, 32)
		grass.name = "Island"
		# Fountain / monument plinth in the middle of each island.
		_add_cylinder("Plinth", island * 0.28, 1.4, Vector3(x, 0.85, z),
			_mat("stone", Color(0.7, 0.68, 0.62), 0.8), group, 16)
		for index in 6:
			var angle := TAU * float(index) / 6.0
			_queue_palm(Vector3(x + cos(angle) * island * 0.75, 0.3, z + sin(angle) * island * 0.75), _rng.randf_range(0.85, 1.15))
		# Ring road paint.
		for index in 24:
			var angle := TAU * float(index) / 24.0
			_add_box_mat("RingMark", Vector3(1.6, 0.012, 0.16),
				Vector3(x + cos(angle) * (apron - 1.2), MARK_Y, z + sin(angle) * (apron - 1.2)),
				_mat("paint", Color(0.92, 0.92, 0.88), 0.55), group, -angle)


# --- buildings ---------------------------------------------------------------

func _build_city_blocks(blocks: Array, landmarks: Array, racing_line: Array) -> void:
	var group := Node3D.new()
	group.name = "CityBlocks"
	add_child(group)
	for entry: Variant in blocks:
		var block: Dictionary = entry
		var x := float(block.get("x", 0.0))
		var z := float(block.get("z", 0.0))
		var half_w := float(block.get("half_w", 10.0))
		var half_d := float(block.get("half_d", 10.0))
		if _inside_landmark(x, z, half_w, half_d, landmarks):
			# The landmark builder owns this slot; a duplicate box here would
			# z-fight with the hero geometry.
			_blocks_skipped += 1
			continue
		var height := maxf(6.0, float(block.get("height", 20.0)))
		var label := str(block.get("label", ""))
		var facing := _facing_for(x, z)
		var style := _kit.style_for(label, height)
		var detail := _distance_to_line(x, z, racing_line) <= 92.0
		var awning := absi(hash(str(block.get("id", label)))) % 4
		_kit.add_building(style, x, z, half_w, half_d, height, facing, detail, awning)
		_blocks_built += 1
		if detail and not label.is_empty() and height < 70.0:
			_building_sign(group, x, z, half_w, half_d, height, facing, label)
		# Rooftop tree pockets on the low blocks facing Uhuru Park read as the
		# green CBD edge without adding collision or plaza geometry.
		if detail and height < 30.0 and _distance_to_line(x, z, racing_line) < 55.0:
			_queue_jacaranda(Vector3(x + half_w * 0.55, height + 0.9, z - half_d * 0.55),
				_rng.randf_range(0.55, 0.7))


## Secondary street-wall infill: small commercial buildings that close the gaps
## between the authoritative city blocks. Positions are deterministic and are
## rejected if they would touch a landmark, the park, the expressway, a
## checkpoint, the spawn area, another block or a carriageway, so density is
## added without touching track data or blocking the racing camera.
func _build_infill(track: Dictionary) -> void:
	var streets: Array = track.get("streets", [])
	var landmarks: Array = track.get("landmarks", [])
	var blocks: Array = track.get("city_blocks", [])
	var gates: Array = track.get("checkpoints", [])
	var roundabouts: Array = track.get("roundabouts", [])
	var spawn: Dictionary = track.get("spawn", {})
	var spawn_point := Vector2(float(spawn.get("x", 0.0)), float(spawn.get("z", 0.0)))
	var park := Rect2(-206.0, -42.0, 120.0, 120.0)
	for entry: Variant in streets:
		var street: Dictionary = entry
		var axis := str(street.get("axis", "ns"))
		var coord := float(street.get("coord", 0.0))
		var start := float(street.get("start", 0.0))
		var end := float(street.get("end", 0.0))
		var width := float(street.get("width", 20.0))
		var along_z := axis == "ns"
		var step := 0
		var cursor := start + 24.0
		while cursor <= end - 22.0:
			step += 1
			for side: float in [-1.0, 1.0]:
				# Two rows deep: the street wall first, then a taller back-of-block
				# row that gives the skyline depth behind it.
				for row in 2:
					if _infill_built >= 64:
						return
					var half_w := 7.0 + float(absi(hash(str(street.get("id", "")) + str(step)
						+ str(int(side)) + str(row))) % 3)
					var half_d := 7.0
					var gap := 10.0 if row == 0 else 24.0
					var offset: float = side * (width * 0.5 + gap + half_d +
						(float(row) * (half_d * 2.0 + 5.0)))
					var x := coord + offset if along_z else cursor
					var z := cursor if along_z else coord + offset
					if not _infill_slot_clear(x, z, half_w, half_d, streets, landmarks, blocks,
							gates, roundabouts, spawn_point, park):
						continue
					var height := 11.0 + float(absi(hash(str(x) + str(z))) % 9) * 2.0
					if row == 1:
						height = 18.0 + float(absi(hash(str(z) + str(step))) % 12) * 2.5
					var style := _kit.style_for("infill%d" % step, height)
					if row == 0 and (style == "tower" or style == "glass"):
						style = "commercial"
					var facing := Vector3(-side, 0.0, 0.0) if along_z else Vector3(0.0, 0.0, -side)
					_kit.add_building(style, x, z, half_w, half_d, height, facing, false,
						absi(hash(str(x))) % 4)
					_infill_built += 1
			cursor += 30.0


func _infill_slot_clear(x: float, z: float, half_w: float, half_d: float,
		streets: Array, landmarks: Array, blocks: Array, gates: Array,
		roundabouts: Array, spawn_point: Vector2, park: Rect2) -> bool:
	var point := Vector2(x, z)
	if point.distance_to(spawn_point) < 40.0:
		return false
	if park.grow(8.0).has_point(point):
		return false
	# Uhuru Highway / elevated expressway corridor and its piers.
	if x > -146.0 and x < -100.0 and z > -235.0 and z < 108.0:
		return false
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		var reach := maxf(float(landmark.get("collider_half_w", 8.0)),
			float(landmark.get("collider_half_d", 8.0))) + 9.0
		if absf(x - float(landmark.get("x", 0.0))) < reach + half_w \
				and absf(z - float(landmark.get("z", 0.0))) < reach + half_d:
			return false
	for entry: Variant in blocks:
		var block: Dictionary = entry
		if absf(x - float(block.get("x", 0.0))) < half_w + float(block.get("half_w", 0.0)) + 2.5 \
				and absf(z - float(block.get("z", 0.0))) < half_d + float(block.get("half_d", 0.0)) + 2.5:
			return false
	for entry: Variant in gates:
		var gate: Dictionary = entry
		if absf(x - float(gate.get("x", 0.0))) < half_w + 15.0 \
				and absf(z - float(gate.get("z", 0.0))) < half_d + 15.0:
			return false
	for entry: Variant in roundabouts:
		var ring: Dictionary = entry
		var ring_radius := float(ring.get("radius", 16.0))
		if point.distance_to(Vector2(float(ring.get("x", 0.0)), float(ring.get("z", 0.0)))) \
				< ring_radius + half_w + 10.0:
			return false
	for entry: Variant in streets:
		var other: Dictionary = entry
		var axis := str(other.get("axis", "ns"))
		var along := z if axis == "ns" else x
		if along < float(other.get("start", 0.0)) - 8.0 \
				or along > float(other.get("end", 0.0)) + 8.0:
			continue
		var across := absf(x - float(other.get("coord", 0.0))) if axis == "ns" \
			else absf(z - float(other.get("coord", 0.0)))
		var clearance := float(other.get("width", 20.0)) * 0.5 + 6.0
		if axis == "ns":
			if across < clearance + half_w:
				return false
		else:
			if across < clearance + half_d:
				return false
	return true


## Nearest street direction for a block, so shopfronts, awnings and entrances
## face the road the player actually drives rather than an arbitrary axis.
func _facing_for(x: float, z: float) -> Vector3:
	var best := Vector3.FORWARD
	var best_distance := INF
	for entry: Variant in _streets_for_facing:
		var street: Dictionary = entry
		var axis := str(street.get("axis", "ns"))
		var coord := float(street.get("coord", 0.0))
		var distance: float
		var direction: Vector3
		if axis == "ns":
			distance = absf(x - coord)
			direction = Vector3(signf(coord - x), 0.0, 0.0)
		else:
			distance = absf(z - coord)
			direction = Vector3(0.0, 0.0, signf(coord - z))
		if distance < best_distance:
			best_distance = distance
			best = direction
	if best == Vector3.ZERO:
		best = Vector3.FORWARD
	return best


func _distance_to_line(x: float, z: float, line: Array) -> float:
	var point := Vector2(x, z)
	var best := INF
	for index in line.size():
		var a: Dictionary = line[index]
		var b: Dictionary = line[(index + 1) % line.size()]
		var start := Vector2(float(a.get("x", 0.0)), float(a.get("z", 0.0)))
		var end := Vector2(float(b.get("x", 0.0)), float(b.get("z", 0.0)))
		var segment := end - start
		var length_sq := segment.length_squared()
		var t := 0.0 if length_sq < 0.0001 else clampf((point - start).dot(segment) / length_sq, 0.0, 1.0)
		best = minf(best, point.distance_to(start + segment * t))
	return best


func _building_sign(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, facing: Vector3, text: String) -> void:
	var half_extent := half_d if absf(facing.z) > 0.5 else half_w
	var sign := Label3D.new()
	sign.name = "Signage"
	sign.text = text.to_upper()
	sign.font_size = 40
	sign.pixel_size = 0.013
	sign.modulate = Color(0.94, 0.92, 0.86)
	sign.outline_modulate = Color(0.07, 0.07, 0.09)
	sign.outline_size = 9
	sign.shaded = false
	sign.double_sided = false
	sign.position = Vector3(x + facing.x * (half_extent + 0.6),
		minf(height * 0.7, 26.0), z + facing.z * (half_extent + 0.6))
	sign.rotation.y = atan2(facing.x, facing.z)
	parent.add_child(sign)


func _inside_landmark(x: float, z: float, half_w: float, half_d: float, landmarks: Array) -> bool:
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		var dx := absf(x - float(landmark.get("x", 0.0)))
		var dz := absf(z - float(landmark.get("z", 0.0)))
		var lw := float(landmark.get("collider_half_w", 10.0))
		var ld := float(landmark.get("collider_half_d", 10.0))
		if dx < maxf(lw * 0.7, half_w * 0.6) and dz < maxf(ld * 0.7, half_d * 0.6):
			return true
	return false


# --- landmarks ---------------------------------------------------------------

func _build_landmarks(landmarks: Array) -> void:
	var group := Node3D.new()
	group.name = "Landmarks"
	add_child(group)
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		var id := str(landmark.get("id", ""))
		var x := float(landmark.get("x", 0.0))
		var z := float(landmark.get("z", 0.0))
		var height := maxf(8.0, float(landmark.get("height", 20.0)))
		var half_w := float(landmark.get("collider_half_w", 10.0))
		var half_d := float(landmark.get("collider_half_d", 10.0))
		var color := Color.html(str(landmark.get("color", "#9ca3af")))
		_landmarks_built += 1
		match id:
			"kicc":
				_kicc(group, x, z, height)
			"times-tower":
				_times_tower(group, x, z, half_w, half_d, height, color)
			"parliament":
				_parliament(group, x, z, half_w, half_d, height, color)
			"nyayo-stadium":
				_stadium(group, x, z, half_w, half_d, height)
			"railway-station":
				_railway_station(group, x, z, half_w, half_d, height, color)
			"afya-centre":
				_afya_centre(group, x, z, half_w, half_d, height, color)
			"jamia-mosque":
				_mosque(group, x, z, half_w, half_d, height, color)
			"uhuru-park":
				_park_monument(group, x, z, color)
			"archives":
				_archives(group, x, z, half_w, half_d, height, color)
			"uon-towers":
				_uon_towers(group, x, z, half_w, half_d, height, color)
			_:
				_kit.add_building("commercial", x, z, half_w, half_d, height,
					_facing_for(x, z), true, 1)


## KICC: the conference drum, the terracotta cylinder and the mushroom crown.
## The axis and coordinates come straight from the track data; the drum is kept
## inside the collider footprint so it never spills onto City Hall Way.
func _kicc(_parent: Node3D, x: float, z: float, height: float) -> void:
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, 0.55, z)),
		Vector3(34.0, 1.1, 34.0), NairobiKit.TILE_TRIM)
	# Conference centre podium drum
	_kit.add_cylinder("wall_terracotta", Transform3D(Basis(), Vector3(x, 4.8, z)),
		14.4, 14.0, 7.6, 40, NairobiKit.TILE_WALL)
	_kit.add_cylinder("trim_stone", Transform3D(Basis(), Vector3(x, 8.9, z)),
		15.0, 14.7, 0.6, 40, NairobiKit.TILE_TRIM)
	# Main cylindrical shaft with 22 tight terracotta sun-breaker rings (real KICC profile)
	var shaft_top := height - 15.0
	var shaft_bottom := 8.8
	var shaft_height := shaft_top - shaft_bottom
	_kit.add_cylinder("glass_window", Transform3D(Basis(),
		Vector3(x, shaft_bottom + shaft_height * 0.5, z)), 9.1, 8.9,
		shaft_height, 36, Vector2(4.0, 4.0))
	for index in 20:
		var angle := TAU * float(index) / 20.0
		var rib := Transform3D(Basis(Vector3.UP, -angle),
			Vector3(x + cos(angle) * 9.35, shaft_bottom + shaft_height * 0.5, z + sin(angle) * 9.35))
		_kit.add_box("wall_terracotta", rib, Vector3(0.45, shaft_height, 0.72), NairobiKit.TILE_TRIM)
	var ring_count := 22
	for band in ring_count:
		var y := shaft_bottom + shaft_height * (float(band) + 0.5) / float(ring_count)
		_kit.add_cylinder("wall_terracotta", Transform3D(Basis(), Vector3(x, y, z)),
			9.75, 9.72, 0.52, 36, NairobiKit.TILE_TRIM)
	# Mushroom crown + helipad + spire
	_kit.add_cylinder("wall_terracotta", Transform3D(Basis(),
		Vector3(x, shaft_top + 2.6, z)), 9.0, 14.8, 5.4, 36, NairobiKit.TILE_WALL)
	_kit.add_cylinder("trim_stone", Transform3D(Basis(),
		Vector3(x, shaft_top + 5.5, z)), 15.0, 14.7, 1.0, 36, NairobiKit.TILE_TRIM)
	_kit.add_cylinder("wall_terracotta", Transform3D(Basis(),
		Vector3(x, shaft_top + 7.8, z)), 5.6, 5.2, 3.6, 24, NairobiKit.TILE_WALL)
	_kit.add_box("metal_light", Transform3D(Basis(),
		Vector3(x, shaft_top + 14.5, z)), Vector3(0.35, 9.0, 0.35))
	# Iconic Conical Amphitheatre beside the tower
	var facing := _facing_for(x, z)
	var tangent := Vector3(facing.z, 0.0, -facing.x)
	var amph_pos := Vector3(x, 0.0, z) + tangent * 17.0 + facing * 6.0
	_kit.add_cylinder("wall_sandstone", Transform3D(Basis(), amph_pos + Vector3.UP * 2.4),
		9.5, 9.5, 4.8, 24, NairobiKit.TILE_WALL)
	_kit.add_cylinder("wall_terracotta", Transform3D(Basis(), amph_pos + Vector3.UP * 8.6),
		10.4, 0.6, 7.6, 24, NairobiKit.TILE_WALL)
	# Famous KICC Arched Entrance Gate with red KICC sign
	var gate_c := Vector3(x, 0.0, z) + facing * 17.5
	var basis := Basis(tangent, Vector3.UP, facing)
	_kit.add_box("trim_stone", Transform3D(basis, gate_c + Vector3.UP * 5.8),
		Vector3(14.0, 1.3, 1.8), NairobiKit.TILE_TRIM)
	_kit.add_box("kicc_red", Transform3D(basis, gate_c + Vector3.UP * 6.9 + facing * 0.2),
		Vector3(4.6, 1.35, 0.5), Vector2(1, 1))
	for side: float in [-1.0, 1.0]:
		_kit.add_box("trim_stone", Transform3D(basis, gate_c + tangent * side * 6.2 + Vector3.UP * 2.9),
			Vector3(1.6, 5.8, 1.8), NairobiKit.TILE_TRIM)


func _times_tower(_parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, _color: Color) -> void:
	# Podium keeps the tower's feet at street scale.
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, 3.0, z)),
		Vector3(half_w * 2.5, 6.0, half_d * 2.3), NairobiKit.TILE_WALL)
	_kit.add_box("glass_curtain", Transform3D(Basis(), Vector3(x, 3.1, z)),
		Vector3(half_w * 2.56, 2.8, half_d * 2.36), Vector2(1, 1))
	var base_w := half_w * 1.85
	var base_d := half_d * 1.7
	var top_w := half_w * 1.25
	var top_d := half_d * 1.15
	var shaft_h := height - 12.0
	_kit.add_frustum("glass_curtain", Transform3D(Basis(), Vector3(x, 6.0 + shaft_h * 0.5, z)),
		Vector2(base_w * 2.0, base_d * 2.0), Vector2(top_w * 2.0, top_d * 2.0), shaft_h,
		Vector2(4.0, 3.6))
	# Vertical facade fins follow the taper in four stepped runs.
	var runs := 6
	for run in runs:
		var t0 := float(run) / float(runs)
		var t1 := float(run + 1) / float(runs)
		var y := 6.0 + shaft_h * (t0 + t1) * 0.5
		var w := lerpf(base_w, top_w, (t0 + t1) * 0.5)
		var d := lerpf(base_d, top_d, (t0 + t1) * 0.5)
		var run_h := shaft_h / float(runs)
		for side: float in [-1.0, 1.0]:
			for index in 5:
				var offset := (float(index) - 2.0) * (w * 1.8 / 5.0)
				_kit.add_box("trim_stone", Transform3D(Basis(),
					Vector3(x + offset, y, z + side * (d + 0.22))),
					Vector3(0.34, run_h, 0.5), NairobiKit.TILE_TRIM)
				_kit.add_box("trim_stone", Transform3D(Basis(),
					Vector3(x + side * (w + 0.22), y, z + offset)),
					Vector3(0.5, run_h, 0.34), NairobiKit.TILE_TRIM)
	# Horizontal bands + crown + clock band.
	for band in 9:
		var t := float(band + 1) / 10.0
		var y := 6.0 + shaft_h * t
		var w := lerpf(base_w, top_w, t)
		var d := lerpf(base_d, top_d, t)
		_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, y, z)),
			Vector3(w * 2.1, 0.38, d * 2.1), NairobiKit.TILE_TRIM)
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, height - 2.5, z)),
		Vector3(top_w * 2.3, 2.0, top_d * 2.3), NairobiKit.TILE_TRIM)
	_kit.add_box("sign_amber", Transform3D(Basis(), Vector3(x, height - 1.4, z)),
		Vector3(top_w * 2.34, 1.15, top_d * 2.34), Vector2(1, 1))
	_kit.add_frustum("trim_stone", Transform3D(Basis(), Vector3(x, height + 3.4, z)),
		Vector2(top_w * 1.9, top_d * 1.9), Vector2(top_w * 1.1, top_d * 1.1), 3.4)
	_kit.add_box("metal_light", Transform3D(Basis(), Vector3(x, height + 11.0, z)),
		Vector3(0.32, 10.0, 0.32))


func _parliament(parent: Node3D, x: float, z: float, _half_w: float, _half_d: float,
		height: float, _color: Color) -> void:
	var facing := _facing_for(x, z)
	var tangent := Vector3(facing.z, 0.0, -facing.x)
	var basis := Basis(tangent, Vector3.UP, facing)
	var width := 34.0
	var depth := 26.0
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, 0.6, z)),
		Vector3(width + 4.0, 1.2, depth + 4.0), NairobiKit.TILE_TRIM)
	_kit.add_box("wall_cream", Transform3D(Basis(), Vector3(x, 8.0, z)),
		Vector3(width, 15.0, depth), NairobiKit.TILE_WALL)
	_kit.add_facades(Vector3(x, 0, z), width * 0.5, depth * 0.5, 15.0,
		"wall_cream", "glass_window", "trim_stone", 2.6)
	# Portico: stone columns, entablature and a copper pediment.
	var front := Vector3(x, 0.0, z) + facing * (depth * 0.5)
	var columns := 10
	for index in columns:
		var offset := (float(index) - (columns - 1) * 0.5) * 2.6
		var position := front + tangent * offset + facing * 0.8 + Vector3.UP * 8.2
		_kit.add_cylinder("trim_stone", Transform3D(Basis(), position), 0.56, 0.5, 13.2, 12)
	_kit.add_box("trim_stone", Transform3D(basis, front + facing * 0.9 + Vector3.UP * 15.1),
		Vector3(width + 1.0, 1.9, 3.0), NairobiKit.TILE_TRIM)
	_kit.add_gable_roof("roof_copper", Transform3D(basis, front + facing * 0.9 + Vector3.UP * 16.1),
		18.0, 2.6, 2.4, 0)
	# Central chamber dome and roof.
	var dome := SphereMesh.new()
	dome.radius = 6.2
	dome.height = 3.6
	dome.radial_segments = 24
	dome.rings = 8
	var dome_instance := MeshInstance3D.new()
	dome_instance.name = "ParliamentDome"
	dome_instance.mesh = dome
	dome_instance.material_override = _kit.material("roof_copper")
	dome_instance.position = Vector3(x + 6.0, 17.2, z - 3.0)
	parent.add_child(dome_instance)
	_kit.add_cylinder("trim_stone", Transform3D(Basis(), Vector3(x + 6.0, 15.0, z - 3.0)),
		6.6, 6.6, 1.6, 24, NairobiKit.TILE_TRIM)
	# Clock tower: the silhouette anchor at the south end of the complex.
	var tower_x := x - 10.0
	var tower_z := z - 2.0
	_kit.add_box("wall_cream", Transform3D(Basis(),
		Vector3(tower_x, height * 0.5, tower_z)),
		Vector3(7.6, height, 7.6), NairobiKit.TILE_WALL)
	for band in 3:
		_kit.add_box("trim_stone", Transform3D(Basis(),
			Vector3(tower_x, 17.0 + band * 8.0, tower_z)), Vector3(8.2, 0.5, 8.2))
	# Clock faces on all four sides. This is the detail that makes the tower
	# read as Parliament's clock tower from the road rather than a blank slab.
	for side in 4:
		var angle := TAU * float(side) / 4.0
		var normal := Vector3(cos(angle), 0.0, sin(angle))
		var right := Vector3(-normal.z, 0.0, normal.x)
		var dial_basis := Basis(right, Vector3.UP, normal)
		var dial := Vector3(tower_x, height - 5.2, tower_z) + normal * 3.88
		_kit.add_box("trim_stone", Transform3D(dial_basis, dial),
			Vector3(3.1, 3.1, 0.1), NairobiKit.TILE_TRIM)
		_kit.add_box("glass_window", Transform3D(dial_basis, dial + normal * 0.08),
			Vector3(2.6, 2.6, 0.06))
		_kit.add_box("trim_stone", Transform3D(dial_basis, dial + normal * 0.14 + Vector3.UP * 0.5),
			Vector3(0.16, 1.5, 0.06))
		_kit.add_box("trim_stone", Transform3D(dial_basis, dial + normal * 0.14
			+ right * 0.35 + Vector3.UP * 0.02), Vector3(0.9, 0.16, 0.06))
	_kit.add_frustum("roof_copper", Transform3D(Basis(), Vector3(tower_x, height + 2.6, tower_z)),
		Vector2(8.4, 8.4), Vector2(0.6, 0.6), 5.2)
	_kit.add_box("metal_light", Transform3D(Basis(), Vector3(tower_x, height + 7.8, tower_z)),
		Vector3(0.12, 5.0, 0.12))


func _stadium(_parent: Node3D, x: float, z: float, _half_w: float, _half_d: float, height: float) -> void:
	var ellipse := Basis().scaled(Vector3(1.0, 1.0, 0.66))
	# Three stands that step *inward* as they rise, so the silhouette is a bowl
	# with an open pitch instead of a mushroom of widening discs.
	var tier_height := (height - 2.0) / 3.0
	for tier in 3:
		var bottom_radius := 31.0 - float(tier) * 3.0
		var top_radius := bottom_radius - 3.0
		var y := 1.0 + tier_height * (float(tier) + 0.5)
		_kit.add_cylinder("wall_concrete", Transform3D(ellipse, Vector3(x, y, z)),
			top_radius, bottom_radius, tier_height, 44, NairobiKit.TILE_WALL)
	# Concourse ring, open pitch and a thin rim.
	_kit.add_cylinder("trim_stone", Transform3D(ellipse, Vector3(x, 0.15, z)),
		32.0, 32.0, 0.3, 44, NairobiKit.TILE_TRIM)
	_kit.add_cylinder("shrub", Transform3D(ellipse, Vector3(x, 0.22, z)),
		20.0, 20.0, 0.3, 40, Vector2(6, 6))
	_kit.add_cylinder("trim_stone", Transform3D(ellipse, Vector3(x, height + 0.4, z)),
		23.0, 22.0, 0.8, 44, NairobiKit.TILE_TRIM)
	for index in 10:
		var angle := TAU * float(index) / 10.0
		var position := Vector3(x + cos(angle) * 27.0, height + 4.2, z + sin(angle) * 17.8)
		_kit.add_box("metal_light", Transform3D(Basis(Vector3.UP, -angle), position),
			Vector3(0.3, 6.0, 0.3))
		_kit.add_box("lamp_warm", Transform3D(Basis(Vector3.UP, -angle),
			position + Vector3(0.0, 3.1, 0.0)), Vector3(2.4, 1.0, 0.5))
	for index in 6:
		var angle := TAU * float(index) / 6.0 + 0.4
		_queue_palm(Vector3(x + cos(angle) * 35.0, 0.0, z + sin(angle) * 24.0),
			_rng.randf_range(0.9, 1.2))


func _railway_station(_parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, _color: Color) -> void:
	var body_h := height * 0.62
	var width := half_w * 2.2
	var depth := half_d * 2.0
	_kit.add_box("wall_brick", Transform3D(Basis(), Vector3(x, body_h * 0.5, z)),
		Vector3(width, body_h, depth), NairobiKit.TILE_WALL)
	_kit.add_facades(Vector3(x, 0, z), width * 0.5, depth * 0.5, body_h,
		"wall_brick", "glass_window", "trim_stone", 2.0)
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, body_h + 0.3, z)),
		Vector3(width + 1.4, 0.6, depth + 1.4), NairobiKit.TILE_TRIM)
	# Twin pitched roofs over the concourse.
	_kit.add_gable_roof("roof_tile", Transform3D(Basis(), Vector3(x, body_h + 0.6, z)),
		width + 1.0, depth + 1.0, 4.4, 0)
	# Platform canopy along the track side.
	var canopy_y := body_h + 2.2
	for index in 6:
		var offset := (float(index) - 2.5) * 4.2
		_kit.add_cylinder("metal_dark", Transform3D(Basis(),
			Vector3(x + offset, canopy_y * 0.5, z - depth * 0.5 - 3.0)), 0.16, 0.13, canopy_y, 8)
	_kit.add_box("trim_stone", Transform3D(Basis(),
		Vector3(x, canopy_y + 0.2, z - depth * 0.5 - 3.4)),
		Vector3(width * 0.95, 0.18, 6.0), NairobiKit.TILE_TRIM)
	# Clock tower.
	var tower_x := x + width * 0.32
	var tower_z := z - depth * 0.32
	_kit.add_box("wall_brick", Transform3D(Basis(),
		Vector3(tower_x, height * 0.72, tower_z)), Vector3(5.4, height * 1.44, 5.4), NairobiKit.TILE_WALL)
	_kit.add_box("trim_stone", Transform3D(Basis(),
		Vector3(tower_x, height * 1.45, tower_z)), Vector3(6.0, 0.6, 6.0))
	_kit.add_gable_roof("roof_tile", Transform3D(Basis(),
		Vector3(tower_x, height * 1.48, tower_z)), 6.0, 6.0, 2.8, 0)
	for side: float in [-1.0, 1.0]:
		_kit.add_box("sign_amber", Transform3D(Basis(),
			Vector3(tower_x + side * 2.74, height * 1.28, tower_z)),
			Vector3(0.1, 1.5, 1.5))
	# Rails and platform edge.
	for rail: float in [-1.0, 1.0]:
		_kit.add_box("metal_dark", Transform3D(Basis(),
			Vector3(x, 0.16, z - depth * 0.5 - 7.0 + rail * 0.8)),
			Vector3(width * 1.1, 0.12, 0.14))
	_kit.add_box("trim_stone", Transform3D(Basis(),
		Vector3(x, 0.35, z - depth * 0.5 - 4.2)),
		Vector3(width * 1.05, 0.55, 3.2), NairobiKit.TILE_TRIM)


func _afya_centre(_parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, _color: Color) -> void:
	var center := Vector3(x, 0.0, z)
	var facing := _facing_for(x, z)
	var tangent := Vector3(facing.z, 0.0, -facing.x)
	var basis := Basis(tangent, Vector3.UP, facing)
	# Dark cantilevered entrance canopy
	_kit.add_box("trim_dark", Transform3D(basis, center + facing * (half_d + 1.5) + Vector3.UP * 4.8),
		Vector3(half_w * 1.9, 0.85, 4.2), NairobiKit.TILE_TRIM)
	# Distinctive Nairobi lime-green / chartreuse tower body
	var tower_h := height - 2.0
	_kit.add_box("wall_afya_lime", Transform3D(basis, Vector3(x, tower_h * 0.5, z)),
		Vector3(half_w * 2.0, tower_h, half_d * 2.0), NairobiKit.TILE_WALL)
	# Twin recessed vertical green-tinted glass curtain strips on all faces
	for side: float in [-1.0, 1.0]:
		_kit.add_box("glass_curtain", Transform3D(basis,
			Vector3(x, tower_h * 0.52, z) + tangent * side * (half_w * 0.52)),
			Vector3(half_w * 0.55, tower_h * 0.86, half_d * 2.08), Vector2(2.0, 4.0))
		_kit.add_box("glass_curtain", Transform3D(basis,
			Vector3(x, tower_h * 0.52, z) + facing * side * (half_d * 0.52)),
			Vector3(half_w * 2.08, tower_h * 0.86, half_d * 0.55), Vector2(2.0, 4.0))
	# Crown parapet
	_kit.add_box("wall_afya_lime", Transform3D(basis, Vector3(x, height - 0.6, z)),
		Vector3(half_w * 2.1, 1.4, half_d * 2.1), NairobiKit.TILE_TRIM)


func _mosque(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var center := Vector3(x, 0.0, z)
	var facing := _facing_for(x, z)
	var body_h := height * 0.62
	_kit.add_box("wall_white", Transform3D(Basis(), Vector3(x, body_h * 0.5, z)),
		Vector3(half_w * 1.9, body_h, half_d * 1.9), NairobiKit.TILE_WALL)
	_kit.add_facades(center, half_w * 0.95, half_d * 0.95, body_h,
		"wall_white", "glass_window", "trim_stone", 3.0)
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, body_h + 0.35, z)),
		Vector3(half_w * 2.05, 0.7, half_d * 2.05), NairobiKit.TILE_TRIM)
	# Main dome on a drum.
	_kit.add_cylinder("trim_stone", Transform3D(Basis(), Vector3(x, body_h + 1.4, z)),
		half_w * 0.8, half_w * 0.8, 1.6, 24, NairobiKit.TILE_TRIM)
	var dome := SphereMesh.new()
	dome.radius = half_w * 0.82
	dome.height = half_w * 1.05
	dome.radial_segments = 24
	dome.rings = 10
	var dome_instance := MeshInstance3D.new()
	dome_instance.name = "JamiaDome"
	dome_instance.mesh = dome
	dome_instance.material_override = _kit.material("metal_light")
	dome_instance.position = Vector3(x, body_h + 2.2 + half_w * 0.2, z)
	parent.add_child(dome_instance)
	# Twin minarets with balconies and green caps.
	for side: float in [-1.0, 1.0]:
		var mx := x + side * half_w * 0.78
		var mz := z + half_d * 0.72
		_kit.add_cylinder("wall_white", Transform3D(Basis(),
			Vector3(mx, height * 0.62, mz)), 1.25, 1.0, height * 1.24, 16)
		for band in 3:
			_kit.add_cylinder("trim_stone", Transform3D(Basis(),
				Vector3(mx, height * 0.42 + band * height * 0.28, mz)),
				1.5, 1.5, 0.35, 16)
		_kit.add_cylinder("roof_copper", Transform3D(Basis(),
			Vector3(mx, height * 1.28, mz)), 1.45, 0.25, 3.2, 16)
	# Arched entrance: two jambs and a lintel, with a recessed door.
	var basis := Basis(Vector3(facing.z, 0.0, -facing.x), Vector3.UP, facing)
	var front := center + facing * (half_d * 0.96)
	_kit.add_box("trim_stone", Transform3D(basis, front + Vector3.UP * 2.6),
		Vector3(5.4, 5.2, 0.6), NairobiKit.TILE_TRIM)
	_kit.add_box("metal_dark", Transform3D(basis, front + facing * 0.34 + Vector3.UP * 2.4),
		Vector3(3.4, 4.4, 0.12))
	_kit.add_cylinder("trim_stone", Transform3D(basis,
		front + facing * 0.34 + Vector3.UP * 4.6), 1.7, 1.7, 0.6, 16)


func _park_monument(parent: Node3D, x: float, z: float, color: Color) -> void:
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, 0.4, z)),
		Vector3(13.0, 0.8, 13.0), NairobiKit.TILE_TRIM)
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, 1.6, z)),
		Vector3(9.0, 2.0, 9.0), NairobiKit.TILE_TRIM)
	_kit.add_cylinder("trim_stone", Transform3D(Basis(), Vector3(x, 8.0, z)),
		1.5, 1.2, 11.0, 16)
	for index in 4:
		var angle := TAU * float(index) / 4.0
		_kit.add_box("trim_stone", Transform3D(Basis(Vector3.UP, -angle),
			Vector3(x + cos(angle) * 3.1, 3.1, z + sin(angle) * 3.1)),
			Vector3(6.4, 1.4, 0.55), NairobiKit.TILE_TRIM)
	var flame := SphereMesh.new()
	flame.radius = 1.1
	flame.height = 2.4
	var flame_instance := MeshInstance3D.new()
	flame_instance.name = "UhuruFlame"
	flame_instance.mesh = flame
	flame_instance.material_override = _emissive_mat("park_flame", Color(1.0, 0.6, 0.2), 2.2)
	flame_instance.position = Vector3(x, 15.5, z)
	parent.add_child(flame_instance)


func _archives(_parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, _color: Color) -> void:
	var center := Vector3(x, 0.0, z)
	var facing := _facing_for(x, z)
	var tangent := Vector3(facing.z, 0.0, -facing.x)
	var basis := Basis(tangent, Vector3.UP, facing)
	var body_h := height
	_kit.add_box("wall_cream", Transform3D(Basis(), Vector3(x, body_h * 0.5, z)),
		Vector3(half_w * 2.0, body_h, half_d * 2.0), NairobiKit.TILE_WALL)
	_kit.add_facades(center, half_w, half_d, body_h, "wall_cream", "glass_window", "trim_stone", 4.2)
	var front := center + facing * half_d
	# Arcade: piers with deep arched openings, in the Nairobi colonial manner.
	var bays := 6
	var width := half_w * 2.0 if absf(facing.z) > 0.5 else half_d * 2.0
	for index in bays + 1:
		var offset := -width * 0.5 + float(index) * width / float(bays)
		_kit.add_box("trim_stone", Transform3D(basis,
			front + facing * 0.6 + tangent * offset + Vector3.UP * 2.1),
			Vector3(0.7, 4.2, 1.2), NairobiKit.TILE_TRIM)
	_kit.add_box("trim_stone", Transform3D(basis,
		front + facing * 0.6 + Vector3.UP * 4.25), Vector3(width + 0.4, 0.5, 1.3), NairobiKit.TILE_TRIM)
	_kit.add_box("glass_shop", Transform3D(basis, front - facing * 0.25 + Vector3.UP * 2.0),
		Vector3(width * 0.92, 3.4, 0.1), Vector2(1, 1))
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, body_h + 0.4, z)),
		Vector3(half_w * 2.25, 0.8, half_d * 2.25), NairobiKit.TILE_TRIM)
	_kit.add_gable_roof("roof_tile", Transform3D(Basis(), Vector3(x, body_h + 0.8, z)),
		half_w * 2.1, half_d * 2.1, 3.4, 0)
	# Corner bastions and a flagpole.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_kit.add_box("trim_stone", Transform3D(Basis(),
				Vector3(x + sx * half_w, body_h * 0.5 + 0.4, z + sz * half_d)),
				Vector3(1.2, body_h + 0.8, 1.2))
			_kit.add_box("roof_tile", Transform3D(Basis(),
				Vector3(x + sx * half_w, body_h + 1.2, z + sz * half_d)),
				Vector3(1.6, 0.4, 1.6))
	_kit.add_box("metal_light", Transform3D(Basis(),
		Vector3(x + half_w * 0.4, body_h + 5.0, z - half_d * 0.3)), Vector3(0.12, 7.6, 0.12))


func _uon_towers(_parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, _color: Color) -> void:
	var center := Vector3(x, 0.0, z)
	var facing := _facing_for(x, z)
	_kit.add_box("wall_concrete", Transform3D(Basis(), Vector3(x, 3.5, z)),
		Vector3(half_w * 2.2, 7.0, half_d * 2.2), NairobiKit.TILE_WALL)
	_kit.add_storefront(center, half_w * 1.1, half_d * 1.1, facing, 4.8, 2)
	_kit.add_facades(center, half_w * 0.92, half_d * 0.92, height,
		"wall_bluegrey", "glass_curtain", "trim_dark", 7.0, false)
	for index in 8:
		var y := 8.0 + float(index) * (height - 9.0) / 8.0
		_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, y, z)),
			Vector3(half_w * 1.9, 0.35, half_d * 1.9), NairobiKit.TILE_TRIM)
	_kit.add_corner_fins(center, half_w * 0.92, half_d * 0.92, height, 7.0, "metal_dark")
	_kit.add_box("trim_stone", Transform3D(Basis(), Vector3(x, height + 0.5, z)),
		Vector3(half_w * 1.7, 1.0, half_d * 1.7), NairobiKit.TILE_TRIM)
	_kit.add_box("metal_light", Transform3D(Basis(), Vector3(x, height + 5.0, z)),
		Vector3(0.25, 8.0, 0.25))


# --- expressway --------------------------------------------------------------

## The Nairobi Expressway as a real viaduct: pier columns, cap beams, twin
## girders, deck slab, edge beams and noise barriers. The Gate 1 single box deck
## sat low enough over the racing line to read as a black ceiling; this version
## keeps ~9.2 m of soffit clearance and lights the underside.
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
	var length := max_z - min_z + 44.0
	var centre_z := (min_z + max_z) * 0.5
	# A light, warm concrete set: the viaduct used to read as a dark slab against
	# a bright sky, which is what made the underpass oppressive.
	var concrete := _mat("expressway_concrete", Color(0.74, 0.73, 0.7), 0.88)
	var soffit := _mat("expressway_soffit", Color(0.82, 0.8, 0.76), 0.95)
	var asphalt := _asphalt_material(Vector2(EXPRESSWAY_HALF_WIDTH * 2.0 / 4.0, length / 4.0))
	var deck_top := EXPRESSWAY_DECK_Y + 0.275

	# Deck slab (asphalt running surface on a concrete soffit).
	_add_box_mat("ExpresswayDeck", Vector3(EXPRESSWAY_HALF_WIDTH * 2.0, 0.55, length),
		Vector3(deck_x, EXPRESSWAY_DECK_Y, centre_z), asphalt, group)
	_add_box_mat("ExpresswaySoffit", Vector3(EXPRESSWAY_HALF_WIDTH * 2.0 - 0.2, 0.35, length),
		Vector3(deck_x, EXPRESSWAY_DECK_Y - 0.45, centre_z), soffit, group)
	# Twin girders, plus a cross girder every 8 m so the underside reads as a
	# real viaduct rather than a floating slab.
	for side: float in [-1.0, 1.0]:
		_add_box_mat("DeckGirder", Vector3(1.2, 1.1, length),
			Vector3(deck_x + side * (EXPRESSWAY_HALF_WIDTH - 1.6), EXPRESSWAY_DECK_Y - 1.15, centre_z),
			concrete, group)
	var cross_z := min_z - 18.0
	while cross_z < max_z + 18.0:
		_kit.add_box("concrete", Transform3D(Basis(),
			Vector3(deck_x, EXPRESSWAY_DECK_Y - 1.05, cross_z)),
			Vector3(EXPRESSWAY_HALF_WIDTH * 2.0 - 1.0, 0.75, 0.7))
		cross_z += 8.0
	# Deck edge beams, concrete parapet and the noise barrier above it.
	for side: float in [-1.0, 1.0]:
		var edge_x := deck_x + side * EXPRESSWAY_HALF_WIDTH
		_add_box_mat("EdgeBeam", Vector3(0.7, 0.9, length),
			Vector3(edge_x, EXPRESSWAY_DECK_Y + 0.35, centre_z), concrete, group)
		_kit.add_box("concrete", Transform3D(Basis(),
			Vector3(edge_x, deck_top + 0.55, centre_z)), Vector3(0.5, 1.1, length))
		_kit.add_box("metal_light", Transform3D(Basis(),
			Vector3(edge_x, deck_top + 1.55, centre_z)), Vector3(0.12, 0.6, length))
		_kit.add_box("glass_barrier", Transform3D(Basis(),
			Vector3(edge_x, deck_top + 2.35, centre_z)), Vector3(0.16, 1.2, length),
			Vector2(1, 1))
		# Lane edge line and the dashed centre line.
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(deck_x + side * 6.4, deck_top + 0.01, centre_z)),
			Vector3(0.16, 0.012, length - 4.0))
	var dash_z := min_z - 18.0
	while dash_z < max_z + 18.0:
		_kit.add_box("paint", Transform3D(Basis(),
			Vector3(deck_x, deck_top + 0.01, dash_z)), Vector3(0.14, 0.012, 3.0))
		dash_z += 9.0
	# Expansion joints across the deck.
	var joint_z := min_z - 16.0
	while joint_z < max_z + 16.0:
		_kit.add_box("metal_dark", Transform3D(Basis(),
			Vector3(deck_x, deck_top + 0.012, joint_z)),
			Vector3(EXPRESSWAY_HALF_WIDTH * 1.9, 0.02, 0.28))
		joint_z += 16.0
	# Deck lighting on alternating edges.
	var lamp_z := min_z - 12.0
	var lamp_side := 1.0
	while lamp_z < max_z + 12.0:
		var lamp_x := deck_x + lamp_side * (EXPRESSWAY_HALF_WIDTH - 0.55)
		_kit.add_box("metal_light", Transform3D(Basis(),
			Vector3(lamp_x, deck_top + 2.7, lamp_z)), Vector3(0.16, 5.2, 0.16))
		_kit.add_box("metal_light", Transform3D(Basis(),
			Vector3(lamp_x - lamp_side * 0.55, deck_top + 5.3, lamp_z)), Vector3(1.3, 0.12, 0.12))
		_kit.add_box("lamp_warm", Transform3D(Basis(),
			Vector3(lamp_x - lamp_side * 1.15, deck_top + 5.18, lamp_z)), Vector3(0.5, 0.12, 0.34))
		lamp_side = -lamp_side
		lamp_z += 26.0
	# Soffit light strips keep the underside from reading as a void.
	for index in 14:
		var z := min_z - 8.0 + float(index) * (length / 14.0)
		_add_box_mat("SoffitLight", Vector3(EXPRESSWAY_HALF_WIDTH * 1.55, 0.1, 0.4),
			Vector3(deck_x, EXPRESSWAY_DECK_Y - 0.68, z),
			_emissive_mat("soffit_light", Color(1.0, 0.88, 0.7), 2.6), group)

	# Low-cost warm pools under the deck (no shadows): the road below the
	# Expressway stays readable instead of collapsing into a black tunnel.
	var light_z := min_z - 10.0
	var wash_index := 0
	while light_z < max_z + 10.0:
		var wash := OmniLight3D.new()
		wash.name = "SoffitWash%d" % wash_index
		wash.position = Vector3(deck_x, EXPRESSWAY_DECK_Y - 1.6, light_z)
		wash.light_color = Color(1.0, 0.84, 0.62)
		wash.light_energy = 0.9
		wash.omni_range = 24.0
		wash.omni_attenuation = 1.4
		wash.shadow_enabled = false
		group.add_child(wash)
		wash_index += 1
		light_z += 34.0

	for entry: Variant in piers:
		var pier: Dictionary = entry
		var x := float(pier.get("x", 0.0))
		var z := float(pier.get("z", 0.0))
		var height := float(pier.get("height", 8.5))
		var half_w := float(pier.get("half_w", 2.2))
		var half_d := float(pier.get("half_d", 2.2))
		for side: float in [-1.0, 1.0]:
			var column := Vector3(x + side * 3.4, height * 0.5, z)
			# Slimmer tapered shaft with a base plinth and vertical reveals, so a
			# pier reads as engineered concrete rather than a blank drum.
			var shaft := half_w * 0.82
			_kit.add_cylinder("concrete", Transform3D(Basis(), column), shaft, shaft * 0.86,
				height, 16, NairobiKit.TILE_WALL)
			_kit.add_box("concrete", Transform3D(Basis(),
				Vector3(column.x, 0.45, z)), Vector3(half_w * 2.1, 0.9, half_d * 2.1))
			_kit.add_cylinder("metal_dark", Transform3D(Basis(),
				Vector3(column.x, 2.4, z)), shaft * 1.01, shaft * 1.01, 0.14, 16)
			for reveal in 4:
				var angle := TAU * float(reveal) / 4.0 + PI * 0.25
				var offset := Vector3(cos(angle), 0.0, sin(angle)) * shaft * 0.98
				_kit.add_box("trim_dark", Transform3D(Basis(),
					column + offset + Vector3.UP * (1.6 + (height - 3.4) * 0.5)),
					Vector3(0.12, height - 3.4, 0.12))
		_kit.add_frustum("concrete", Transform3D(Basis(),
			Vector3(x, height + 0.35, z)), Vector2(EXPRESSWAY_HALF_WIDTH * 2.05, half_d * 1.7),
			Vector2(EXPRESSWAY_HALF_WIDTH * 1.85, half_d * 1.5), 0.7)
		_kit.add_box("metal_dark", Transform3D(Basis(),
			Vector3(x, height + 0.82, z)), Vector3(EXPRESSWAY_HALF_WIDTH * 1.8, 0.22, half_d * 1.3))


## Low warehouses, workshops and walled plots on the land between the street
## grid and the circuit edge. They fill the "empty ground" the aerial view
## showed without touching a road, landmark or checkpoint. Sheds and roofs are
## two MultiMeshes, so the extra fabric costs two draw calls.
func _build_plot_fill(track: Dictionary) -> void:
	var streets: Array = track.get("streets", [])
	var landmarks: Array = track.get("landmarks", [])
	var blocks: Array = track.get("city_blocks", [])
	var gates: Array = track.get("checkpoints", [])
	var roundabouts: Array = track.get("roundabouts", [])
	var spawn: Dictionary = track.get("spawn", {})
	var spawn_point := Vector2(float(spawn.get("x", 0.0)), float(spawn.get("z", 0.0)))
	var park := Rect2(-206.0, -42.0, 120.0, 120.0)
	var group := Node3D.new()
	group.name = "PlotFill"
	add_child(group)
	var sheds: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	var tones: Array[Color] = []
	var x := -236.0
	while x <= 268.0:
		var z := -244.0
		while z <= 284.0:
			var roll := absi(hash("plot%.0f|%.0f" % [x, z]))
			# Breaks the grid so the fabric does not read as rows of blank boxes.
			var px := x + float(roll % 11) - 5.0
			var pz := z + float((roll / 11) % 11) - 5.0
			var half_w := 4.5 + float(roll % 4)
			var half_d := 4.0 + float((roll / 4) % 4)
			if _infill_slot_clear(px, pz, half_w, half_d, streets, landmarks, blocks,
					gates, roundabouts, spawn_point, park):
				var height := 4.4 + float((roll / 16) % 6) * 0.8
				var basis := Basis().scaled(Vector3(half_w * 2.0, height, half_d * 2.0))
				sheds.append(Transform3D(basis, Vector3(px, height * 0.5, pz)))
				var roof_basis := Basis().scaled(Vector3(half_w * 2.0 + 0.6, 0.26, half_d * 2.0 + 0.6))
				roofs.append(Transform3D(roof_basis, Vector3(px, height + 0.13, pz)))
				# Muted corrugated greys and rusts: a workshop wall must not glow
				# white in the sun and pull the eye off the street wall.
				var wall := 0.6 + float(roll % 5) * 0.035
				tones.append(Color(wall, wall * 0.95, wall * 0.88) if roll % 3 != 0
					else Color(0.5, 0.52, 0.54))
			z += 34.0
		x += 40.0
	var shed_material := _mat("plot_shed", Color(0.62, 0.6, 0.56), 0.95)
	shed_material.vertex_color_use_as_albedo = true
	var roof_material := _mat("plot_roof", Color(0.53, 0.47, 0.41), 0.92)
	_multimesh(group, "Sheds", sheds, tones, shed_material, false)
	_multimesh(group, "ShedRoofs", roofs, [], roof_material, false)


## Cheap horizon: a deterministic ring of low-poly blocks beyond the playable
## ground so the city does not end in a flat plane at the edge of the fog.
func _build_distant_city(_track: Dictionary) -> void:
	var group := Node3D.new()
	group.name = "DistantCity"
	add_child(group)
	var transforms: Array[Transform3D] = []
	var tones: Array[Color] = []
	var centre := Vector2(-20.0, 10.0)
	for index in 140:
		var roll := absi(hash("distant%d" % index))
		if roll % 5 == 0:
			continue
		var angle := TAU * float(index) / 110.0 + float(roll % 100) * 0.001
		var radius := 400.0 + float(roll % 190)
		var point := centre + Vector2(cos(angle), sin(angle)) * radius
		var width := 10.0 + float(roll % 9) * 1.8
		var depth := 10.0 + float((roll / 9) % 8) * 1.8
		var height := 10.0 + float((roll / 72) % 10) * 3.0
		var basis := Basis().scaled(Vector3(width, height, depth))
		transforms.append(Transform3D(basis, Vector3(point.x, height * 0.5, point.y)))
		# Cool, desaturated silhouettes: at this distance a bright block reads
		# as a cardboard box on the horizon instead of haze.
		var tone := 0.3 + float(roll % 6) * 0.014
		tones.append(Color(tone * 1.0, tone * 1.02, tone * 1.05))
	var material := _mat("distant_city", Color(0.4, 0.43, 0.47), 0.95)
	material.vertex_color_use_as_albedo = true
	# Unshaded: these read as haze, so the sun must not be able to blow them
	# into a white wall along the horizon at golden hour.
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var instance := _multimesh(group, "DistantBlocks", transforms, tones, material, false)
	instance.visibility_range_end = 1400.0


## Commits one MultiMesh group from unit-cube transforms (the mesh itself is a
## 1 m box, so every instance carries its own size).
func _multimesh(parent: Node3D, node_name: String, transforms: Array[Transform3D],
		colors: Array[Color], material: Material, shadows: bool) -> MultiMeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for index in transforms.size():
		multi.set_instance_transform(index, transforms[index])
		if multi.use_colors and index < colors.size():
			multi.set_instance_color(index, colors[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multi
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _build_park(landmarks: Array) -> void:
	var group := Node3D.new()
	group.name = "UhuruPark"
	add_child(group)
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		if str(landmark.get("id", "")) != "uhuru-park":
			continue
		var x := float(landmark.get("x", 0.0))
		var z := float(landmark.get("z", 0.0))
		# Layered lawns instead of one flat green plane.
		_lawn(group, Vector3(x - 22.0, 0.012, z + 24.0), Vector2(112.0, 118.0),
			Color(0.33, 0.43, 0.27))
		_lawn(group, Vector3(x - 6.0, 0.014, z + 96.0), Vector2(66.0, 48.0),
			Color(0.36, 0.46, 0.28))
		_lawn(group, Vector3(x - 56.0, 0.013, z + 108.0), Vector2(52.0, 44.0),
			Color(0.3, 0.4, 0.25))
		# Paved promenade along Uhuru Highway plus a cross walk to the monument.
		_kit.add_box("path_gravel", Transform3D(Basis(),
			Vector3(x + 34.0, 0.05, z + 40.0)), Vector3(4.6, 0.06, 190.0))
		_kit.add_box("path_gravel", Transform3D(Basis(),
			Vector3(x - 28.0, 0.05, z + 6.0)), Vector3(120.0, 0.06, 4.4))
		_kit.add_box("path_gravel", Transform3D(Basis(),
			Vector3(x - 44.0, 0.05, z + 72.0)), Vector3(4.0, 0.06, 100.0))
		# Monument plaza.
		_kit.add_box("path_gravel", Transform3D(Basis(),
			Vector3(x, 0.04, z)), Vector3(34.0, 0.05, 34.0), NairobiKit.TILE_PAVE)
		# The boating lake: an ellipse of dark water with a stone edge.
		var lake := Vector3(x - 42.0, 0.0, z + 78.0)
		_kit.add_cylinder("trim_stone", Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.62)),
			lake + Vector3(0.0, 0.06, 0.0)), 27.0, 27.0, 0.12, 40, NairobiKit.TILE_TRIM)
		_kit.add_cylinder("water", Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.62)),
			lake + Vector3(0.0, 0.11, 0.0)), 25.6, 25.6, 0.05, 40, Vector2(1, 1))
		# Path lighting, benches and planting along the promenade.
		for index in 9:
			var pz := z - 42.0 + float(index) * 20.0
			_queue_street_lamp(Vector3(x + 30.5, 0.0, pz), Vector3.LEFT)
		for index in 7:
			var pz := z - 30.0 + float(index) * 24.0
			_queue_prop("bench_seat", Transform3D(Basis(Vector3.UP, -PI * 0.5),
				Vector3(x + 31.9, 0.5, pz)))
			_queue_prop("bench_legs", Transform3D(Basis(Vector3.UP, -PI * 0.5),
				Vector3(x + 31.9, 0.26, pz)))
			_queue_prop("bin", Transform3D(Basis(), Vector3(x + 33.4, 0.0, pz + 1.6)))
		for index in 8:
			var pz := z - 20.0 + float(index) * 16.0
			_queue_prop("flower_bed", Transform3D(Basis(), Vector3(x + 28.4, 0.0, pz)))
			_queue_prop("shrub_low", Transform3D(Basis(), Vector3(x + 28.4, 0.35, pz)))
		# Tree grove: clustered species, never a grid of identical spheres.
		var placed := 0
		var attempts := 0
		while placed < 44 and attempts < 160:
			attempts += 1
			var tx := x - 84.0 + _rng.randf_range(0.0, 116.0)
			var tz := z - 24.0 + _rng.randf_range(0.0, 156.0)
			var lake_distance := Vector2(tx - lake.x, (tz - lake.z) / 0.62).length()
			if lake_distance < 30.0:
				continue
			if absf(tx - (x + 34.0)) < 4.5 or absf(tz - (z + 6.0)) < 4.5:
				continue
			if Vector2(tx - x, tz - z).length() < 22.0:
				continue
			placed += 1
			var roll := _rng.randf()
			if roll < 0.22:
				_queue_palm(Vector3(tx, 0.0, tz), _rng.randf_range(0.85, 1.25))
			elif roll < 0.86:
				_queue_jacaranda(Vector3(tx, 0.0, tz), _rng.randf_range(0.75, 1.35))
			else:
				_queue_jacaranda(Vector3(tx, 0.0, tz), _rng.randf_range(0.55, 0.7))
		# Low hedge along the highway edge, outside the carriageway.
		for index in 46:
			var hz := z - 52.0 + float(index) * 4.6
			_queue_prop("hedge", Transform3D(Basis(), Vector3(x + 35.5, 0.0, hz)))
		# Park entrance sign on the pavement edge, facing Uhuru Highway.
		var gate := Node3D.new()
		gate.name = "ParkEntrance"
		gate.position = Vector3(x + 36.2, 0.0, z - 26.0)
		gate.rotation.y = PI * 0.5
		group.add_child(gate)
		_add_box_mat("ParkSignFrame", Vector3(4.6, 1.1, 0.12), Vector3(0.0, 3.1, 0.0),
			_mat("park_sign_frame", Color(0.1, 0.24, 0.14), 0.7), gate)
		for side: float in [-1.0, 1.0]:
			_add_box_mat("ParkSignPost", Vector3(0.14, 2.6, 0.14), Vector3(side * 1.9, 1.3, 0.0),
				_mat("park_sign_frame", Color(0.1, 0.24, 0.14), 0.7), gate)
		var sign := Label3D.new()
		sign.name = "ParkSign"
		sign.text = "UHURU PARK"
		sign.font_size = 64
		sign.pixel_size = 0.0075
		sign.modulate = Color(0.96, 0.93, 0.82)
		sign.shaded = false
		sign.double_sided = false
		sign.position = Vector3(0.0, 3.1, 0.08)
		gate.add_child(sign)


func _lawn(parent: Node3D, position: Vector3, size: Vector2, color: Color) -> void:
	var lawn := PlaneMesh.new()
	lawn.size = size
	var instance := MeshInstance3D.new()
	instance.name = "ParkLawn"
	instance.mesh = lawn
	instance.material_override = _mat("lawn_%s" % color.to_html(), color, 1.0)
	instance.position = position
	parent.add_child(instance)


# --- street furniture --------------------------------------------------------

func _build_street_props(track: Dictionary) -> void:
	var streets: Array = track.get("streets", [])
	for entry: Variant in streets:
		var street: Dictionary = entry
		var axis := str(street.get("axis", "ns"))
		var coord := float(street.get("coord", 0.0))
		var start := float(street.get("start", 0.0)) + 10.0
		var end := float(street.get("end", 0.0)) - 10.0
		var width := float(street.get("width", 20.0))
		var along_z := axis == "ns"
		var distance := start
		var counter := 0
		while distance < end:
			var side: float = -1.0 if counter % 2 == 0 else 1.0
			var offset: float = side * (width * 0.5 + 5.4)
			var position := Vector3(coord + offset, 0.0, distance) if along_z \
				else Vector3(distance, 0.0, coord + offset)
			var toward := Vector3(-side, 0.0, 0.0) if along_z else Vector3(0.0, 0.0, -side)
			_queue_street_lamp(position, toward)
			if counter % 3 == 1:
				_queue_prop("bollard", Transform3D(Basis(),
					position + (Vector3(0.0, 0.0, 1.2) if along_z else Vector3(1.2, 0.0, 0.0))))
			if counter % 4 == 2:
				_queue_prop("planter", Transform3D(Basis(),
					position + (Vector3(0.0, 0.0, -2.2) if along_z else Vector3(-2.2, 0.0, 0.0))))
			if counter % 5 == 3:
				_queue_prop("bin", Transform3D(Basis(),
					position + (Vector3(0.0, 0.0, -3.4) if along_z else Vector3(-3.4, 0.0, 0.0))))
			counter += 1
			distance += 34.0
		# Kerbside jacarandas and drain grates between the lamps.
		var tree_distance := start + 17.0
		while tree_distance < end - 12.0:
			var side_offset := width * 0.5 + 4.8
			if _rng.randf() < 0.55:
				var position := Vector3(coord + side_offset, 0.17, tree_distance) if along_z \
					else Vector3(tree_distance, 0.17, coord + side_offset)
				_queue_jacaranda(position, _rng.randf_range(0.62, 0.9))
			tree_distance += 44.0
		var drain_distance := start + 9.0
		while drain_distance < end:
			for side: float in [-1.0, 1.0]:
				var position := Vector3(coord + side * (width * 0.5 + 0.35), 0.0, drain_distance) if along_z \
					else Vector3(drain_distance, 0.0, coord + side * (width * 0.5 + 0.35))
				_queue_prop("drain_grate", Transform3D(Basis(Vector3.UP, 0.0 if along_z else PI * 0.5), position))
			drain_distance += 27.0
		# Palms along medians for the boulevard feel.
		if bool(street.get("has_median", false)):
			var median_distance := start + 14.0
			while median_distance < end - 14.0:
				_queue_palm(Vector3(coord, 0.22, median_distance) if along_z \
					else Vector3(median_distance, 0.22, coord), _rng.randf_range(0.8, 1.1))
				median_distance += 26.0
		# Kenyan blue street-name boards at both ends of the street.
		_build_street_sign(street, start, true)
		_build_street_sign(street, end, false)

	# Matatu stops at the four busiest kerbs.
	var stops: Array[Vector3] = [
		Vector3(-84.0, 0.0, -20.0), Vector3(63.0, 0.0, 30.0),
		Vector3(-10.0, 0.0, 44.0), Vector3(120.0, 0.0, 78.0),
	]
	for index in stops.size():
		_build_matatu_stop(stops[index], PI * 0.5 if index % 2 == 0 else -PI * 0.5)

	# Roadside barriers where the Expressway piers meet the street.
	for entry: Variant in track.get("expressway_piers", []):
		var pier: Dictionary = entry
		var x := float(pier.get("x", 0.0))
		var z := float(pier.get("z", 0.0))
		for side: float in [-1.0, 1.0]:
			_queue_prop("bollard", Transform3D(Basis(), Vector3(x + side * 6.5, 0.0, z + 2.8)))
			_queue_prop("bollard", Transform3D(Basis(), Vector3(x + side * 6.5, 0.0, z - 2.8)))


func _build_street_sign(street: Dictionary, along: float, at_start: bool) -> void:
	var axis := str(street.get("axis", "ns"))
	var coord := float(street.get("coord", 0.0))
	var width := float(street.get("width", 20.0))
	var name := str(street.get("name", "")).to_upper()
	if name.is_empty():
		return
	var offset := width * 0.5 + 2.6
	var position := Vector3(coord + offset, 0.0, along) if axis == "ns" \
		else Vector3(along, 0.0, coord - offset)
	var group := Node3D.new()
	group.name = "StreetSign"
	group.position = position
	group.rotation.y = 0.0 if axis == "ns" else PI * 0.5
	add_child(group)
	_add_box_mat("SignPost", Vector3(0.1, 2.6, 0.1), Vector3(0.0, 1.3, 0.0),
		_mat("sign_post", Color(0.22, 0.24, 0.25), 0.5, 0.5), group)
	_add_box_mat("SignBoard", Vector3(2.4, 0.56, 0.08), Vector3(0.0, 2.55, 0.0),
		_mat("sign_blue", Color(0.05, 0.22, 0.4), 0.6), group)
	var label := Label3D.new()
	label.name = "SignText"
	label.text = name
	label.font_size = 40
	label.pixel_size = 0.008
	label.modulate = Color(0.94, 0.96, 0.98)
	label.shaded = false
	label.double_sided = false
	label.position = Vector3(0.0, 2.55, 0.05)
	group.add_child(label)


func _build_matatu_stop(position: Vector3, rotation: float) -> void:
	var group := Node3D.new()
	group.name = "MatatuStop"
	group.position = position
	group.rotation.y = rotation
	add_child(group)
	var frame := _mat("stop_frame", Color(0.16, 0.18, 0.2), 0.6, 0.4)
	var roof := _mat("stop_roof", Color(0.05, 0.42, 0.42), 0.55, 0.2)
	for side: float in [-1.0, 1.0]:
		_add_box_mat("StopPost", Vector3(0.16, 3.0, 0.16), Vector3(side * 2.2, 1.5, 0.0), frame, group)
	_add_box_mat("StopRoof", Vector3(5.2, 0.18, 2.6), Vector3(0.0, 3.05, 0.0), roof, group)
	# Route-coloured fascia along the shelter edge.
	_add_box_mat("StopFascia", Vector3(5.2, 0.3, 0.12), Vector3(0.0, 3.22, 1.24),
		_mat("stop_accent", Color(0.95, 0.6, 0.1), 0.7), group)
	_add_box_mat("StopBench", Vector3(3.6, 0.14, 0.62), Vector3(0.0, 0.55, -0.5), frame, group)
	_add_box_mat("StopBenchBack", Vector3(3.6, 0.5, 0.08), Vector3(0.0, 0.82, -0.82), frame, group)
	_add_box_mat("StopBack", Vector3(4.6, 1.6, 0.08), Vector3(0.0, 1.55, -1.15),
		_mat("stop_glass", Color(0.4, 0.58, 0.6), 0.15, 0.2), group)
	var sign := Label3D.new()
	sign.name = "StopSign"
	sign.text = "MATATU 111"
	sign.font_size = 64
	sign.pixel_size = 0.0065
	sign.modulate = Color(1.0, 0.94, 0.68)
	sign.outline_modulate = Color(0.05, 0.05, 0.05)
	sign.outline_size = 10
	sign.shaded = false
	sign.position = Vector3(0.0, 2.88, 0.9)
	group.add_child(sign)


func _queue_street_lamp(position: Vector3, toward: Vector3) -> void:
	var rotation := 0.0 if absf(toward.x) > 0.5 else PI * 0.5
	var basis := Basis(Vector3.UP, rotation)
	_queue_prop("lamp_pole", Transform3D(basis, position))
	var arm := position + toward * 1.35 + Vector3(0.0, 8.05, 0.0)
	_queue_prop("lamp_arm", Transform3D(basis, arm))
	_queue_prop("lamp_head", Transform3D(basis, arm + toward * 0.7 + Vector3(0.0, -0.1, 0.0)))
	if _rng.randf() < 0.3:
		_queue_prop("lamp_banner", Transform3D(basis, position + Vector3(0.0, 5.2, 0.0)))


func _queue_traffic_light(x: float, z: float, rotation: float) -> void:
	if _count_prop("traffic_pole") > 44:
		return
	var basis := Basis(Vector3.UP, rotation)
	_queue_prop("traffic_pole", Transform3D(basis, Vector3(x, 0.0, z)))
	_queue_prop("traffic_arm", Transform3D(basis, Vector3(x, 4.35, z) + basis * Vector3(1.7, 0.0, 0.0)))
	var head := Vector3(x, 4.05, z) + basis * Vector3(3.2, 0.0, 0.0)
	_queue_prop("traffic_head", Transform3D(basis, head))
	_queue_prop("signal_red", Transform3D(basis, head + basis * Vector3(0.0, 0.3, -0.18)))
	_queue_prop("signal_amber", Transform3D(basis, head + basis * Vector3(0.0, 0.0, -0.18)))
	_queue_prop("signal_green", Transform3D(basis, head + basis * Vector3(0.0, -0.3, -0.18)))


func _queue_palm(position: Vector3, scale_factor: float) -> void:
	var basis := Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
	# CylinderMesh is centred on its origin: lift the trunk so its base sits on
	# the ground and its top meets the fronds instead of burying half of it.
	_queue_prop("palm_trunk", Transform3D(basis, position + Vector3(0.0, 2.7 * scale_factor, 0.0)))
	var top := position + Vector3(0.0, 5.2 * scale_factor, 0.0)
	for index in 7:
		var angle := TAU * float(index) / 7.0 + _rng.randf_range(-0.16, 0.16)
		var frond_basis := Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, -0.52) \
			* Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
		var offset := Vector3(cos(angle) * 1.1, 0.16, sin(angle) * 1.1) * scale_factor
		_queue_prop("palm_frond", Transform3D(frond_basis, top + offset))


func _queue_jacaranda(position: Vector3, scale_factor: float) -> void:
	var basis := Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
	_queue_prop("tree_trunk", Transform3D(basis, position + Vector3(0.0, 1.75 * scale_factor, 0.0)))
	# Leafy green with occasional jacaranda bloom, hashed from the position so
	# the avenue is deterministic and never one flat colour.
	var palette := ["tree_canopy", "tree_canopy", "tree_canopy_deep", "jacaranda_canopy"]
	var pick := absi(int(position.x * 0.7) + int(position.z * 1.3)) % palette.size()
	var group: String = palette[pick]
	_queue_prop(group, Transform3D(basis, position + Vector3(0.0, 3.7 * scale_factor, 0.0)))
	_queue_prop(group, Transform3D(basis, position + Vector3(1.1, 4.5, 0.5) * scale_factor))
	_queue_prop(group, Transform3D(basis, position + Vector3(-0.9, 4.2, -0.6) * scale_factor))


func _queue_bollard(position: Vector3) -> void:
	_queue_prop("bollard", Transform3D(Basis(), position))


func _count_prop(group: String) -> int:
	var list: Array = _props.get(group, [])
	return list.size()


func _queue_prop(group: String, transform: Transform3D) -> void:
	if not _props.has(group):
		_props[group] = []
	var list: Array = _props[group]
	if list.size() >= 4096:
		return
	list.append(transform)


func _prop_mesh(group: String) -> Array:
	# Returns [mesh, material] built once per group.
	match group:
		"dash_ns":
			var dash := BoxMesh.new()
			dash.size = Vector3(0.14, 0.012, 3.0)
			return [dash, _mat("paint", Color(0.92, 0.92, 0.88), 0.55)]
		"dash_ew":
			var dash_ew := BoxMesh.new()
			dash_ew.size = Vector3(3.0, 0.012, 0.14)
			return [dash_ew, _mat("paint", Color(0.92, 0.92, 0.88), 0.55)]
		"bollard":
			var bollard := CylinderMesh.new()
			bollard.top_radius = 0.12
			bollard.bottom_radius = 0.15
			bollard.height = 1.0
			bollard.radial_segments = 10
			return [bollard, _mat("bollard", Color(0.82, 0.68, 0.2), 0.6, 0.2)]
		"lamp_pole":
			var pole := CylinderMesh.new()
			pole.top_radius = 0.085
			pole.bottom_radius = 0.16
			pole.height = 8.2
			pole.radial_segments = 10
			return [pole, _mat("lamp_pole", Color(0.22, 0.24, 0.26), 0.5, 0.65)]
		"lamp_arm":
			var arm := BoxMesh.new()
			arm.size = Vector3(1.5, 0.1, 0.1)
			return [arm, _mat("lamp_pole", Color(0.22, 0.24, 0.26), 0.5, 0.65)]
		"lamp_head":
			var head := BoxMesh.new()
			head.size = Vector3(0.85, 0.16, 0.34)
			return [head, _emissive_mat("lamp_glow", Color(1.0, 0.9, 0.72), 1.25)]
		"lamp_banner":
			var banner := BoxMesh.new()
			banner.size = Vector3(0.06, 1.4, 0.7)
			return [banner, _mat("banner", Color(0.06, 0.36, 0.36), 0.9)]
		"traffic_pole":
			var tpole := CylinderMesh.new()
			tpole.top_radius = 0.08
			tpole.bottom_radius = 0.13
			tpole.height = 4.4
			tpole.radial_segments = 10
			return [tpole, _mat("traffic_pole", Color(0.16, 0.17, 0.18), 0.5, 0.5)]
		"traffic_arm":
			var tarm := BoxMesh.new()
			tarm.size = Vector3(3.4, 0.11, 0.11)
			return [tarm, _mat("traffic_pole", Color(0.16, 0.17, 0.18), 0.5, 0.5)]
		"traffic_head":
			var thead := BoxMesh.new()
			thead.size = Vector3(0.34, 1.06, 0.3)
			return [thead, _mat("signal_body", Color(0.11, 0.12, 0.12), 0.7)]
		"signal_red":
			var red := SphereMesh.new()
			red.radius = 0.12
			red.height = 0.12
			red.radial_segments = 10
			red.rings = 4
			return [red, _emissive_mat("signal_red", Color(0.85, 0.08, 0.06), 0.35)]
		"signal_amber":
			var amber := SphereMesh.new()
			amber.radius = 0.12
			amber.height = 0.12
			amber.radial_segments = 10
			amber.rings = 4
			return [amber, _emissive_mat("signal_amber", Color(1.0, 0.55, 0.05), 0.35)]
		"signal_green":
			var green := SphereMesh.new()
			green.radius = 0.12
			green.height = 0.12
			green.radial_segments = 10
			green.rings = 4
			return [green, _emissive_mat("signal_green", Color(0.1, 0.9, 0.35), 2.0)]
		"planter":
			var planter := BoxMesh.new()
			planter.size = Vector3(1.1, 0.7, 1.1)
			return [planter, _mat("planter", Color(0.6, 0.58, 0.53), 0.95)]
		"shrub_low":
			var shrub := SphereMesh.new()
			shrub.radius = 0.55
			shrub.height = 0.8
			shrub.radial_segments = 8
			shrub.rings = 5
			return [shrub, _mat("shrub", Color(0.23, 0.4, 0.19), 0.95)]
		"bin":
			var bin := CylinderMesh.new()
			bin.top_radius = 0.28
			bin.bottom_radius = 0.24
			bin.height = 0.95
			bin.radial_segments = 12
			return [bin, _mat("bin", Color(0.09, 0.31, 0.22), 0.7, 0.2)]
		"bench_seat":
			var seat := BoxMesh.new()
			seat.size = Vector3(2.2, 0.1, 0.55)
			return [seat, _mat("bench", Color(0.36, 0.24, 0.15), 0.9)]
		"bench_legs":
			var legs := BoxMesh.new()
			legs.size = Vector3(1.8, 0.45, 0.4)
			return [legs, _mat("bench_leg", Color(0.2, 0.21, 0.22), 0.6, 0.4)]
		"hedge":
			var hedge := BoxMesh.new()
			hedge.size = Vector3(4.4, 0.95, 1.0)
			return [hedge, _mat("hedge", Color(0.2, 0.36, 0.16), 1.0)]
		"flower_bed":
			var bed := BoxMesh.new()
			bed.size = Vector3(2.6, 0.28, 1.4)
			return [bed, _mat("flower_soil", Color(0.3, 0.23, 0.16), 1.0)]
		"drain_grate":
			var grate := BoxMesh.new()
			grate.size = Vector3(0.9, 0.03, 0.5)
			return [grate, _mat("grate", Color(0.16, 0.17, 0.18), 0.65, 0.55)]
		"palm_trunk":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.15
			trunk.bottom_radius = 0.25
			trunk.height = 5.4
			trunk.radial_segments = 8
			return [trunk, _mat("palm_trunk", Color(0.44, 0.38, 0.3), 0.95)]
		"palm_frond":
			var frond := PrismMesh.new()
			frond.size = Vector3(2.8, 0.07, 0.62)
			return [frond, _mat("palm_frond", Color(0.24, 0.42, 0.19), 0.9)]
		"tree_trunk":
			var ttrunk := CylinderMesh.new()
			ttrunk.top_radius = 0.17
			ttrunk.bottom_radius = 0.29
			ttrunk.height = 3.6
			ttrunk.radial_segments = 8
			return [ttrunk, _mat("tree_trunk", Color(0.3, 0.24, 0.19), 0.95)]
		"jacaranda_canopy", "tree_canopy", "tree_canopy_deep":
			# Broad, slightly flattened umbrella crown. Palette is split across
			# material groups (not MultiMesh colours) so every backend keeps it.
			var canopy := SphereMesh.new()
			canopy.radius = 2.8
			canopy.height = 3.0
			canopy.radial_segments = 7
			canopy.rings = 5
			match group:
				"jacaranda_canopy":
					return [canopy, _mat("jacaranda", Color(0.56, 0.45, 0.68), 0.95)]
				"tree_canopy":
					return [canopy, _mat("canopy_leaf", Color(0.31, 0.44, 0.24), 0.95)]
				_:
					return [canopy, _mat("canopy_leaf_deep", Color(0.24, 0.35, 0.19), 0.95)]
		_:
			var fallback := BoxMesh.new()
			fallback.size = Vector3.ONE
			return [fallback, _mat("prop", Color(0.6, 0.6, 0.6), 0.9)]


func _flush_props() -> void:
	var root := Node3D.new()
	root.name = "StreetFurniture"
	add_child(root)
	for group: String in _props.keys():
		var transforms: Array = _props[group]
		if transforms.is_empty():
			continue
		var parts: Array = _prop_mesh(group)
		var mesh: Mesh = parts[0]
		var material: Material = parts[1]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		var tinted := group == "jacaranda_canopy"
		# Colour buffers must be enabled before the instance count is allocated.
		multimesh.use_colors = tinted
		multimesh.instance_count = transforms.size()
		if tinted:
			var tinted_material := (material as StandardMaterial3D).duplicate() as StandardMaterial3D
			tinted_material.vertex_color_use_as_albedo = true
			material = tinted_material
		for index in transforms.size():
			multimesh.set_instance_transform(index, transforms[index])
			if tinted:
				var shift := sin(float(index) * 2.399) * 0.5 + 0.5
				multimesh.set_instance_color(index,
					Color(0.9 + shift * 0.2, 0.92 + shift * 0.12, 1.0 - shift * 0.1))
		var instance := MultiMeshInstance3D.new()
		instance.name = group
		instance.multimesh = multimesh
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadow_props \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _view_distance < 320.0:
			instance.visibility_range_end = _view_distance
			instance.visibility_range_end_margin = 24.0
		root.add_child(instance)


# --- gates -------------------------------------------------------------------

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


func _build_expressway_gantries(piers: Array) -> void:
	if piers.is_empty():
		return
	var gantry_root := Node3D.new()
	gantry_root.name = "ExpresswayGantries"
	add_child(gantry_root)
	var green_mat := StandardMaterial3D.new()
	green_mat.albedo_color = Color(0.043, 0.365, 0.204)
	green_mat.roughness = 0.45
	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.95, 0.97, 0.96)
	white_mat.roughness = 0.5
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.24, 0.26, 0.29)
	steel_mat.roughness = 0.55
	var step := maxi(1, piers.size() / 4)
	for i in range(0, piers.size(), step):
		var entry: Variant = piers[i]
		if not (entry is Dictionary):
			continue
		var px := float(entry.get("x", 0.0))
		var pz := float(entry.get("z", 0.0))
		var yaw := float(entry.get("yaw", 0.0))
		var holder := Node3D.new()
		holder.position = Vector3(px, EXPRESSWAY_DECK_Y - 1.2, pz)
		holder.rotation.y = yaw
		gantry_root.add_child(holder)
		var sign_board := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(7.4, 1.85, 0.18)
		sign_board.mesh = sm
		sign_board.material_override = green_mat
		sign_board.position = Vector3(0.0, 0.0, 0.0)
		holder.add_child(sign_board)
		var border_top := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(7.55, 0.10, 0.22)
		border_top.mesh = bm
		border_top.material_override = white_mat
		border_top.position = Vector3(0.0, 0.92, 0.0)
		holder.add_child(border_top)
		var border_bot := MeshInstance3D.new()
		border_bot.mesh = bm
		border_bot.material_override = white_mat
		border_bot.position = Vector3(0.0, -0.92, 0.0)
		holder.add_child(border_bot)


## Phase 2: Static primitive colliders for every landmark, city block,
## expressway pier, and world perimeter barrier (collision_layer = 2).
func _build_world_colliders(track: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.name = "WorldColliders"
	body.collision_layer = 2
	body.collision_mask = 0
	add_child(body)

	# 1. Landmarks (skip open park ground; monument has its own plinth)
	for entry: Variant in track.get("landmarks", []):
		if not (entry is Dictionary):
			continue
		var lm: Dictionary = entry
		var lid := str(lm.get("id", ""))
		if lid == "uhuru-park":
			continue
		var hw := maxf(2.0, float(lm.get("collider_half_w", 10.0)))
		var hd := maxf(2.0, float(lm.get("collider_half_d", 10.0)))
		var h := maxf(8.0, float(lm.get("height", 20.0)))
		var shape := BoxShape3D.new()
		shape.size = Vector3(hw * 2.0, h, hd * 2.0)
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = Vector3(float(lm.get("x", 0.0)), h * 0.5, float(lm.get("z", 0.0)))
		body.add_child(col)

	# 2. City blocks (keep clear of racing line)
	var line: Array = track.get("racing_line", [])
	for entry: Variant in track.get("city_blocks", []):
		if not (entry is Dictionary):
			continue
		var blk: Dictionary = entry
		var bx := float(blk.get("x", 0.0))
		var bz := float(blk.get("z", 0.0))
		var hw := maxf(2.0, float(blk.get("half_w", 8.0)))
		var hd := maxf(2.0, float(blk.get("half_d", 8.0)))
		var h := maxf(6.0, float(blk.get("height", 16.0)))
		var blocked := false
		for pt: Variant in line:
			if pt is Dictionary:
				var dx := absf(float(pt.get("x", 0.0)) - bx)
				var dz := absf(float(pt.get("z", 0.0)) - bz)
				if dx < hw + 5.5 and dz < hd + 5.5:
					blocked = true
					break
		if blocked:
			continue
		var shape := BoxShape3D.new()
		shape.size = Vector3(hw * 2.0, h, hd * 2.0)
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = Vector3(bx, h * 0.5, bz)
		body.add_child(col)

	# 3. Expressway piers
	var pier_shape := CylinderShape3D.new()
	pier_shape.radius = 1.05
	pier_shape.height = EXPRESSWAY_DECK_Y
	for entry: Variant in track.get("expressway_piers", []):
		if not (entry is Dictionary):
			continue
		var col := CollisionShape3D.new()
		col.shape = pier_shape
		col.position = Vector3(float(entry.get("x", 0.0)), EXPRESSWAY_DECK_Y * 0.5, float(entry.get("z", 0.0)))
		body.add_child(col)

	# 4. World perimeter barriers
	var bounds: Dictionary = track.get("world_bounds", {})
	var min_x := float(bounds.get("min_x", -240.0)) - 24.0
	var max_x := float(bounds.get("max_x", 240.0)) + 24.0
	var min_z := float(bounds.get("min_z", -280.0)) - 24.0
	var max_z := float(bounds.get("max_z", 320.0)) + 24.0
	var span_x := max_x - min_x
	var span_z := max_z - min_z
	var cx := (min_x + max_x) * 0.5
	var cz := (min_z + max_z) * 0.5
	var walls := [
		[Vector3(cx, 4.0, min_z), Vector3(span_x, 8.0, 4.0)],
		[Vector3(cx, 4.0, max_z), Vector3(span_x, 8.0, 4.0)],
		[Vector3(min_x, 4.0, cz), Vector3(4.0, 8.0, span_z)],
		[Vector3(max_x, 4.0, cz), Vector3(4.0, 8.0, span_z)],
	]
	for w: Array in walls:
		var ws := BoxShape3D.new()
		ws.size = w[1]
		var wc := CollisionShape3D.new()
		wc.shape = ws
		wc.position = w[0]
		body.add_child(wc)
