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


func generate(track: Dictionary) -> Array:
	_clear()
	_rng.seed = 20251130
	_shadow_props = GraphicsProfile.prop_shadows_enabled() if GraphicsProfile != null else true
	_view_distance = GraphicsProfile.prop_view_distance() if GraphicsProfile != null else 320.0
	_gate_parent = Node3D.new()
	_gate_parent.name = "CheckpointGates"
	add_child(_gate_parent)

	_build_ground(track)
	_build_streets(track.get("streets", []))
	_build_roundabouts(track.get("roundabouts", []))
	_build_landmarks(track.get("landmarks", []))
	_build_city_blocks(track.get("city_blocks", []), track.get("landmarks", []))
	_build_expressway(track.get("expressway_piers", []))
	_build_park(track.get("landmarks", []))
	_build_street_props(track)
	_flush_props()
	return _build_gates(track)


## Height of the lowest Expressway structure, used by the clearance test and by
## the HUD's "under the Expressway" hint.
func expressway_clearance() -> float:
	var node := get_node_or_null("Expressway/DeckGirder")
	if node == null:
		return EXPRESSWAY_DECK_Y
	return EXPRESSWAY_DECK_Y - 0.55


func _clear() -> void:
	for child: Node in get_children():
		child.queue_free()
	_materials.clear()
	_textures.clear()
	_props.clear()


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
			var value := 0.108 + _rng.randf_range(-0.016, 0.016)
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
	ground.material_override = _mat("ground", Color(0.21, 0.24, 0.18), 1.0)
	ground.position = centre
	add_child(ground)

	var floor_body := StaticBody3D.new()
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

func _build_city_blocks(blocks: Array, landmarks: Array) -> void:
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
			continue
		var height := maxf(6.0, float(block.get("height", 20.0)))
		_build_tower(group, x, z, half_w, half_d, height, str(block.get("label", "")))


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


func _build_tower(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, label: String) -> void:
	var kind := "office"
	if height < 30.0:
		kind = "stone"
	elif height > 55.0:
		kind = "glass"
	var facade := _facade_texture(kind)
	var material := _mat("facade_%s_%d_%d" % [kind, int(half_w), int(height)], Color(1, 1, 1), 0.82, 0.08,
		facade, Vector2(maxf(half_w / 6.0, 0.5), maxf(height / 14.4, 0.5)))
	var body := _add_box_mat("Tower", Vector3(half_w * 2.0, height, half_d * 2.0),
		Vector3(x, height * 0.5, z), material, parent)

	# Ground floor: shopfronts + awnings, plus a recessed entrance.
	var retail := _add_box_mat("Retail", Vector3(half_w * 2.02, 4.2, half_d * 2.02),
		Vector3(x, 2.1, z), _mat("shopfront", Color(0.2, 0.18, 0.17), 0.55, 0.2,
			_facade_texture("shop"), Vector2(half_w / 3.0, 1.0)), parent)
	retail.name = "Retail"

	# Cornice and rooftop plant give the silhouette a finished top.
	_add_box_mat("Cornice", Vector3(half_w * 2.3, 0.7, half_d * 2.3),
		Vector3(x, height + 0.35, z), _mat("cornice", Color(0.66, 0.65, 0.62), 0.85), parent)
	_add_box_mat("RoofSlab", Vector3(half_w * 1.9, 0.5, half_d * 1.9),
		Vector3(x, height + 0.95, z), _mat("roof", Color(0.34, 0.34, 0.35), 0.95), parent)
	var plant_height := clampf(height * 0.08, 1.6, 5.0)
	_add_box_mat("RoofPlant", Vector3(half_w * 0.7, plant_height, half_d * 0.7),
		Vector3(x + half_w * 0.3, height + 1.2 + plant_height * 0.5, z - half_d * 0.3),
		_mat("roof_plant", Color(0.42, 0.43, 0.44), 0.9), parent)
	if height > 45.0:
		# Setback upper tier for the taller CBD towers.
		var upper_width := half_w * 0.62
		var upper_depth := half_d * 0.62
		var upper_height := height * 0.22
		_add_box_mat("Setback", Vector3(upper_width * 2.0, upper_height, upper_depth * 2.0),
			Vector3(x, height + upper_height * 0.5, z),
			_mat("facade_%s_upper_%d" % [kind, int(half_w)], Color(1, 1, 1), 0.8, 0.1,
				facade, Vector2(upper_width / 6.0, upper_height / 12.0)), parent)
		_add_cylinder("Antenna", 0.18, 7.0, Vector3(x, height + upper_height + 3.5, z),
			_mat("antenna", Color(0.55, 0.56, 0.58), 0.5, 0.8), parent, 6)
	if label.is_empty():
		return
	var sign := Label3D.new()
	sign.name = "Signage"
	sign.text = label.to_upper()
	sign.font_size = 48
	sign.pixel_size = 0.016
	sign.modulate = Color(0.96, 0.94, 0.88)
	sign.outline_modulate = Color(0.08, 0.08, 0.1)
	sign.outline_size = 8
	sign.shaded = false
	sign.double_sided = false
	sign.position = Vector3(x, minf(height * 0.72, 34.0), z + half_d + 0.12)
	sign.rotation.y = 0.0
	parent.add_child(sign)
	body.name = "Tower"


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
			_:
				_add_box_mat("Landmark_%s" % id, Vector3(half_w * 2.0, height, half_d * 2.0),
					Vector3(x, height * 0.5, z),
					_mat("facade_stone_l%.0f" % height, Color(1, 1, 1), 0.82, 0.05,
						_facade_texture("stone"), Vector2(half_w / 6.0, height / 14.4)), group)


## KICC: the plinth-and-drum tower — a wide low base, the cylindrical shaft and
## the mushroom conference crown, finished with a slim spire.
func _kicc(parent: Node3D, x: float, z: float, height: float) -> void:
	var stone := _mat("kicc_stone", Color(0.78, 0.72, 0.63), 0.75, 0.02)
	var dark_stone := _mat("kicc_dark", Color(0.56, 0.51, 0.45), 0.8)
	# Conference centre base: low drum with a sloping roof ring.
	_add_cylinder("KiccBase", 27.0, 11.0, Vector3(x, 5.5, z), stone, parent, 28)
	var roof_ring := CylinderMesh.new()
	roof_ring.top_radius = 19.0
	roof_ring.bottom_radius = 28.0
	roof_ring.height = 5.0
	roof_ring.radial_segments = 28
	var ring := MeshInstance3D.new()
	ring.name = "KiccRoofRing"
	ring.mesh = roof_ring
	ring.material_override = dark_stone
	ring.position = Vector3(x, 13.5, z)
	parent.add_child(ring)
	# Tower shaft with vertical fins.
	_add_cylinder("KiccShaft", 11.0, height - 18.0, Vector3(x, 18.0 + (height - 18.0) * 0.5, z), stone, parent, 24)
	for index in 18:
		var angle := TAU * float(index) / 18.0
		_add_box_mat("KiccFin", Vector3(0.9, height - 20.0, 1.4),
			Vector3(x + cos(angle) * 11.2, 18.0 + (height - 20.0) * 0.5, z + sin(angle) * 11.2),
			dark_stone, parent, -angle)
	# Mushroom crown.
	var crown := CylinderMesh.new()
	crown.top_radius = 16.5
	crown.bottom_radius = 10.5
	crown.height = 5.5
	crown.radial_segments = 26
	var crown_instance := MeshInstance3D.new()
	crown_instance.name = "KiccCrown"
	crown_instance.mesh = crown
	crown_instance.material_override = stone
	crown_instance.position = Vector3(x, height - 1.0, z)
	parent.add_child(crown_instance)
	_add_cylinder("KiccSpire", 0.5, 12.0, Vector3(x, height + 7.0, z), dark_stone, parent, 8)


func _times_tower(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var glass := _mat("times_glass", color.darkened(0.25), 0.35, 0.55)
	var trim := _mat("times_trim", Color(0.86, 0.88, 0.9), 0.4, 0.6)
	_add_box_mat("TimesTowerShaft", Vector3(half_w * 1.7, height, half_d * 1.7),
		Vector3(x, height * 0.5, z), glass, parent)
	for index in 12:
		var y := 6.0 + float(index) * (height - 10.0) / 12.0
		_add_box_mat("TimesBand", Vector3(half_w * 1.78, 0.5, half_d * 1.78),
			Vector3(x, y, z), trim, parent)
	_add_box_mat("TimesCrown", Vector3(half_w * 1.2, height * 0.12, half_d * 1.2),
		Vector3(x, height + height * 0.06, z), trim, parent)
	_add_cylinder("TimesSpire", 0.35, 16.0, Vector3(x, height + 14.0, z), trim, parent, 8)
	# Digital clock band, a Times Tower signature.
	_add_box_mat("TimesClock", Vector3(half_w * 1.82, 1.6, half_d * 1.82),
		Vector3(x, height + 2.2, z), _emissive_mat("times_clock", Color(0.4, 0.85, 1.0), 1.6), parent)


func _parliament(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var stone := _mat("parliament_stone", color, 0.8)
	_add_box_mat("ParliamentWing", Vector3(half_w * 2.4, height * 0.5, half_d * 2.0),
		Vector3(x, height * 0.25, z), stone, parent)
	# Colonnade along the street face.
	for index in 10:
		var offset := (float(index) - 4.5) * (half_w * 2.2 / 10.0)
		_add_cylinder("ParliamentColumn", 0.55, height * 0.42, Vector3(x + offset, height * 0.21, z + half_d),
			_mat("parliament_column", color.darkened(0.08), 0.75), parent, 10)
	_add_box_mat("ParliamentRoof", Vector3(half_w * 2.6, 1.0, half_d * 2.2),
		Vector3(x, height * 0.52, z), _mat("parliament_roof", Color(0.4, 0.42, 0.36), 0.9), parent)
	# Central dome.
	var dome := SphereMesh.new()
	dome.radius = half_w * 0.5
	dome.height = half_w * 0.9
	dome.radial_segments = 20
	dome.rings = 8
	var dome_instance := MeshInstance3D.new()
	dome_instance.name = "ParliamentDome"
	dome_instance.mesh = dome
	dome_instance.material_override = _mat("parliament_dome", color.darkened(0.12), 0.6, 0.3)
	dome_instance.position = Vector3(x, height * 0.58, z)
	parent.add_child(dome_instance)


func _stadium(parent: Node3D, x: float, z: float, half_w: float, half_d: float, height: float) -> void:
	var outer := CylinderMesh.new()
	outer.top_radius = half_w
	outer.bottom_radius = half_w * 1.05
	outer.height = height
	outer.radial_segments = 40
	var stand := MeshInstance3D.new()
	stand.name = "NyayoStands"
	stand.mesh = outer
	stand.material_override = _mat("stadium_concrete", Color(0.68, 0.66, 0.62), 0.9)
	stand.position = Vector3(x, height * 0.5, z)
	stand.scale = Vector3(1.0, 1.0, half_d / half_w)
	parent.add_child(stand)
	var pitch := CylinderMesh.new()
	pitch.top_radius = half_w * 0.72
	pitch.bottom_radius = half_w * 0.72
	pitch.height = 1.2
	pitch.radial_segments = 36
	var pitch_instance := MeshInstance3D.new()
	pitch_instance.name = "NyayoPitch"
	pitch_instance.mesh = pitch
	pitch_instance.material_override = _mat("pitch", Color(0.24, 0.5, 0.22), 1.0)
	pitch_instance.position = Vector3(x, height - 0.4, z)
	pitch_instance.scale = Vector3(1.0, 1.0, half_d / half_w)
	parent.add_child(pitch_instance)
	# Roof ring over the main stand.
	var roof := CylinderMesh.new()
	roof.top_radius = half_w * 1.08
	roof.bottom_radius = half_w * 1.08
	roof.height = 0.7
	roof.radial_segments = 40
	var roof_instance := MeshInstance3D.new()
	roof_instance.name = "NyayoRoof"
	roof_instance.mesh = roof
	roof_instance.material_override = _mat("stadium_roof", Color(0.8, 0.82, 0.84), 0.6, 0.4)
	roof_instance.position = Vector3(x, height + 1.4, z)
	roof_instance.scale = Vector3(1.0, 1.0, half_d / half_w)
	parent.add_child(roof_instance)
	for index in 8:
		var angle := TAU * float(index) / 8.0
		_add_cylinder("NyayoMast", 0.22, 5.0,
			Vector3(x + cos(angle) * half_w, height + 3.0, z + sin(angle) * half_d),
			_mat("stadium_mast", Color(0.85, 0.86, 0.88), 0.5, 0.5), parent, 6)


func _railway_station(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var brick := _mat("station_brick", color.lightened(0.05), 0.88)
	_add_box_mat("StationBody", Vector3(half_w * 2.6, height * 0.8, half_d * 2.2),
		Vector3(x, height * 0.4, z), brick, parent)
	# Pitched roof: two slanted slabs.
	for side: float in [-1.0, 1.0]:
		var slab := _add_box_mat("StationRoof", Vector3(half_w * 2.8, 0.35, half_d * 1.4),
			Vector3(x, height * 0.85, z + side * half_d * 0.55),
			_mat("station_roof", Color(0.36, 0.3, 0.27), 0.95), parent)
		slab.rotation.x = side * 0.28
	# Clock tower.
	_add_box_mat("StationClockTower", Vector3(4.0, height * 1.35, 4.0),
		Vector3(x + half_w * 1.0, height * 0.67, z - half_d * 0.6), brick, parent)
	_add_cylinder("StationClock", 1.1, 0.4, Vector3(x + half_w * 1.0, height * 1.35, z - half_d * 0.6 + 2.1),
		_emissive_mat("station_clock", Color(0.98, 0.95, 0.85), 1.2), parent, 16)
	for index in 5:
		_add_box_mat("StationWindow", Vector3(half_w * 0.24, 2.6, 0.2),
			Vector3(x - half_w * 0.8 + float(index) * half_w * 0.4, height * 0.45, z + half_d * 1.11),
			_mat("station_glass", Color(0.2, 0.26, 0.3), 0.35, 0.4), parent)


func _afya_centre(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var facade := _mat("afya_facade", color, 0.55, 0.25, _facade_texture("office"),
		Vector2(half_w / 5.0, height / 12.0))
	_add_box_mat("AfyaTower", Vector3(half_w * 2.0, height * 0.8, half_d * 2.0),
		Vector3(x, height * 0.4, z), facade, parent)
	_add_box_mat("AfyaCrown", Vector3(half_w * 1.4, height * 0.2, half_d * 1.4),
		Vector3(x, height * 0.9, z), _mat("afya_crown", color.darkened(0.2), 0.6, 0.2), parent)
	for side: float in [-1.0, 1.0]:
		_add_box_mat("AfyaWing", Vector3(half_w * 0.5, height * 0.5, half_d * 2.6),
			Vector3(x + side * half_w * 1.25, height * 0.25, z),
			_mat("afya_wing", color.lightened(0.1), 0.6, 0.2), parent)


func _mosque(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var white := _mat("mosque_white", color, 0.55)
	_add_box_mat("JamiaHall", Vector3(half_w * 2.0, height * 0.55, half_d * 2.0),
		Vector3(x, height * 0.275, z), white, parent)
	var dome := SphereMesh.new()
	dome.radius = half_w * 0.55
	dome.height = half_w * 0.95
	dome.radial_segments = 20
	dome.rings = 10
	var dome_instance := MeshInstance3D.new()
	dome_instance.name = "JamiaDome"
	dome_instance.mesh = dome
	dome_instance.material_override = _mat("mosque_dome", Color(0.85, 0.93, 0.86), 0.35, 0.35)
	dome_instance.position = Vector3(x, height * 0.55 + half_w * 0.3, z)
	parent.add_child(dome_instance)
	for side: float in [-1.0, 1.0]:
		_add_cylinder("JamiaMinaret", 1.1, height * 1.1,
			Vector3(x + side * half_w * 0.8, height * 0.55, z + half_d * 0.75), white, parent, 12)
		_add_cylinder("JamiaMinaretCap", 1.5, 0.9,
			Vector3(x + side * half_w * 0.8, height * 1.15, z + half_d * 0.75),
			_mat("mosque_cap", Color(0.5, 0.78, 0.55), 0.5, 0.3), parent, 12)


func _park_monument(parent: Node3D, x: float, z: float, color: Color) -> void:
	var plinth := _mat("park_plinth", Color(0.62, 0.6, 0.55), 0.85)
	_add_box_mat("UhuruPlinth", Vector3(9.0, 2.0, 9.0), Vector3(x, 1.0, z), plinth, parent)
	_add_cylinder("UhuruColumn", 1.3, 13.0, Vector3(x, 8.5, z), plinth, parent, 12)
	for index in 4:
		var angle := TAU * float(index) / 4.0
		_add_box_mat("UhuruFrieze", Vector3(6.0, 1.4, 0.6),
			Vector3(x + cos(angle) * 3.2, 3.0, z + sin(angle) * 3.2), _mat("park_frieze", color, 0.7), parent, -angle)
	var flame := SphereMesh.new()
	flame.radius = 1.1
	flame.height = 2.2
	var flame_instance := MeshInstance3D.new()
	flame_instance.name = "UhuruFlame"
	flame_instance.mesh = flame
	flame_instance.material_override = _emissive_mat("park_flame", Color(1.0, 0.6, 0.2), 2.2)
	flame_instance.position = Vector3(x, 15.4, z)
	parent.add_child(flame_instance)


func _archives(parent: Node3D, x: float, z: float, half_w: float, half_d: float,
		height: float, color: Color) -> void:
	var stone := _mat("archives_stone", color.darkened(0.15), 0.85)
	_add_box_mat("ArchivesBody", Vector3(half_w * 2.0, height, half_d * 2.0),
		Vector3(x, height * 0.5, z), stone, parent)
	for index in 6:
		var offset := (float(index) - 2.5) * (half_w * 1.8 / 6.0)
		_add_box_mat("ArchivesBastion", Vector3(1.2, height * 1.12, 1.2),
			Vector3(x + offset, height * 0.56, z + half_d),
			_mat("archives_bastion", color.lightened(0.05), 0.85), parent)
	_add_box_mat("ArchivesRoof", Vector3(half_w * 2.2, 0.8, half_d * 2.2),
		Vector3(x, height + 0.4, z), _mat("archives_roof", Color(0.44, 0.38, 0.32), 0.9), parent)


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
	var concrete := _mat("expressway_concrete", Color(0.66, 0.66, 0.65), 0.88)
	var soffit := _mat("expressway_soffit", Color(0.74, 0.73, 0.7), 0.95)
	var asphalt := _mat("tarmac", Color(0.115, 0.122, 0.135), 0.72, 0.05)

	# Deck slab (asphalt running surface on a concrete soffit).
	_add_box_mat("ExpresswayDeck", Vector3(EXPRESSWAY_HALF_WIDTH * 2.0, 0.55, length),
		Vector3(deck_x, EXPRESSWAY_DECK_Y, centre_z), asphalt, group)
	_add_box_mat("ExpresswaySoffit", Vector3(EXPRESSWAY_HALF_WIDTH * 2.0 - 0.2, 0.35, length),
		Vector3(deck_x, EXPRESSWAY_DECK_Y - 0.45, centre_z), soffit, group)
	# Twin girders under the slab.
	for side: float in [-1.0, 1.0]:
		_add_box_mat("DeckGirder", Vector3(1.2, 1.1, length),
			Vector3(deck_x + side * (EXPRESSWAY_HALF_WIDTH - 1.6), EXPRESSWAY_DECK_Y - 1.15, centre_z),
			concrete, group)
		# Edge beam + noise barrier along the deck edge.
		_add_box_mat("EdgeBeam", Vector3(0.7, 0.9, length),
			Vector3(deck_x + side * EXPRESSWAY_HALF_WIDTH, EXPRESSWAY_DECK_Y + 0.35, centre_z),
			concrete, group)
		_add_box_mat("NoiseBarrier", Vector3(0.25, 1.5, length),
			Vector3(deck_x + side * EXPRESSWAY_HALF_WIDTH, EXPRESSWAY_DECK_Y + 1.5, centre_z),
			_mat("barrier", Color(0.55, 0.62, 0.68, 0.85), 0.45, 0.2), group)
		# Lane edge line on the deck.
		_add_box_mat("DeckLine", Vector3(0.16, 0.02, length),
			Vector3(deck_x + side * 6.4, EXPRESSWAY_DECK_Y + 0.3, centre_z),
			_mat("paint", Color(0.92, 0.92, 0.88), 0.55), group)
	# Soffit light strips: keeps the underside from reading as a void.
	for index in 9:
		var z := min_z - 8.0 + float(index) * (length / 9.0)
		_add_box_mat("SoffitLight", Vector3(EXPRESSWAY_HALF_WIDTH * 1.5, 0.08, 0.25),
			Vector3(deck_x, EXPRESSWAY_DECK_Y - 0.65, z),
			_emissive_mat("soffit_light", Color(1.0, 0.86, 0.66), 0.9), group)

	for entry: Variant in piers:
		var pier: Dictionary = entry
		var x := float(pier.get("x", 0.0))
		var z := float(pier.get("z", 0.0))
		var height := float(pier.get("height", 8.5))
		var half_w := float(pier.get("half_w", 2.2))
		var half_d := float(pier.get("half_d", 2.2))
		for side: float in [-1.0, 1.0]:
			_add_cylinder("Pier_%s_%d" % [pier.get("id", "?"), int(side)], half_w,
				height, Vector3(x + side * 3.4, height * 0.5, z), concrete, group, 12)
		_add_box_mat("PierCap_%s" % pier.get("id", "?"),
			Vector3(EXPRESSWAY_HALF_WIDTH * 1.9, 0.9, half_d * 1.5),
			Vector3(x, height + 0.45, z), concrete, group)


# --- park --------------------------------------------------------------------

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
		var lawn := PlaneMesh.new()
		lawn.size = Vector2(120.0, 150.0)
		var lawn_instance := MeshInstance3D.new()
		lawn_instance.name = "ParkLawn"
		lawn_instance.mesh = lawn
		lawn_instance.material_override = _mat("park_lawn", Color(0.29, 0.46, 0.26), 1.0)
		lawn_instance.position = Vector3(x - 20.0, 0.01, z + 30.0)
		group.add_child(lawn_instance)
		for index in 22:
			var tree_x := x - 70.0 + _rng.randf_range(0.0, 110.0)
			var tree_z := z - 25.0 + _rng.randf_range(0.0, 130.0)
			if index % 3 == 0:
				_queue_palm(Vector3(tree_x, 0.0, tree_z), _rng.randf_range(0.8, 1.25))
			else:
				_queue_jacaranda(Vector3(tree_x, 0.0, tree_z), _rng.randf_range(0.75, 1.3))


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
			var offset: float = side * (width * 0.5 + 3.0)
			var position := Vector3(coord + offset, 0.0, distance) if along_z \
				else Vector3(distance, 0.0, coord + offset)
			var toward := Vector3(-side, 0.0, 0.0) if along_z else Vector3(0.0, 0.0, -side)
			_queue_street_lamp(position, toward)
			_queue_bollard(position + Vector3(0.0, 0.0, 1.2) if along_z else position + Vector3(1.2, 0.0, 0.0))
			counter += 1
			distance += 34.0
		# Palms along medians for the boulevard feel.
		if bool(street.get("has_median", false)):
			var median_z := start + 14.0
			while median_z < end - 14.0:
				_queue_palm(Vector3(coord, 0.22, median_z) if along_z else Vector3(median_z, 0.22, coord),
					_rng.randf_range(0.75, 1.05))
				median_z += 26.0
		# Kerbside jacarandas every other lamp post.
		var tree_distance := start + 17.0
		while tree_distance < end - 12.0:
			var side_offset := width * 0.5 + 4.6
			if _rng.randf() < 0.45:
				var position := Vector3(coord + side_offset, 0.17, tree_distance) if along_z \
					else Vector3(tree_distance, 0.17, coord + side_offset)
				_queue_jacaranda(position, _rng.randf_range(0.7, 1.15))
			tree_distance += 31.0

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
			_queue_bollard(Vector3(x + side * 6.5, 0.0, z + 2.8))
			_queue_bollard(Vector3(x + side * 6.5, 0.0, z - 2.8))


func _build_matatu_stop(position: Vector3, rotation: float) -> void:
	var group := Node3D.new()
	group.name = "MatatuStop"
	group.position = position
	group.rotation.y = rotation
	add_child(group)
	var frame := _mat("stop_frame", Color(0.16, 0.18, 0.2), 0.6, 0.4)
	var roof := _mat("stop_roof", Color(0.14, 0.55, 0.55), 0.55, 0.2)
	for side: float in [-1.0, 1.0]:
		_add_box_mat("StopPost", Vector3(0.16, 3.0, 0.16), Vector3(side * 2.2, 1.5, 0.0), frame, group)
	_add_box_mat("StopRoof", Vector3(4.8, 0.16, 2.4), Vector3(0.0, 3.05, 0.0), roof, group)
	_add_box_mat("StopBench", Vector3(3.6, 0.12, 0.6), Vector3(0.0, 0.55, -0.5), frame, group)
	_add_box_mat("StopBack", Vector3(4.4, 1.4, 0.08), Vector3(0.0, 1.5, -1.1),
		_mat("stop_glass", Color(0.5, 0.7, 0.72, 0.55), 0.15, 0.2), group)
	var sign := Label3D.new()
	sign.name = "StopSign"
	sign.text = "MATATU 111"
	sign.font_size = 64
	sign.pixel_size = 0.006
	sign.modulate = Color(1.0, 0.95, 0.7)
	sign.outline_modulate = Color(0.05, 0.05, 0.05)
	sign.outline_size = 10
	sign.shaded = false
	sign.position = Vector3(0.0, 2.55, 0.6)
	group.add_child(sign)


func _queue_street_lamp(position: Vector3, toward: Vector3) -> void:
	var rotation := 0.0 if absf(toward.x) > 0.5 else PI * 0.5
	var basis := Basis(Vector3.UP, rotation)
	_queue_prop("lamp_pole", Transform3D(basis, position))
	var arm := position + toward * 1.5 + Vector3(0.0, 6.4, 0.0)
	_queue_prop("lamp_arm", Transform3D(basis, arm))
	_queue_prop("lamp_head", Transform3D(basis, arm + toward * 0.55 + Vector3(0.0, -0.12, 0.0)))


func _queue_traffic_light(x: float, z: float, rotation: float) -> void:
	if _count_prop("traffic_pole") > 40:
		return
	var basis := Basis(Vector3.UP, rotation)
	_queue_prop("traffic_pole", Transform3D(basis, Vector3(x, 0.0, z)))
	_queue_prop("traffic_head", Transform3D(basis, Vector3(x, 3.6, z) + basis * Vector3(0.0, 0.0, -0.2)))


func _queue_palm(position: Vector3, scale_factor: float) -> void:
	var basis := Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
	_queue_prop("palm_trunk", Transform3D(basis, position))
	var top := position + Vector3(0.0, 5.2 * scale_factor, 0.0)
	for index in 5:
		var angle := TAU * float(index) / 5.0 + _rng.randf_range(-0.2, 0.2)
		var frond_basis := Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, -0.45) \
			* Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
		_queue_prop("palm_frond", Transform3D(frond_basis, top + Vector3(cos(angle) * 1.0, 0.15, sin(angle) * 1.0) * scale_factor))


func _queue_jacaranda(position: Vector3, scale_factor: float) -> void:
	var basis := Basis().scaled(Vector3(scale_factor, scale_factor, scale_factor))
	_queue_prop("tree_trunk", Transform3D(basis, position))
	_queue_prop("jacaranda_canopy", Transform3D(basis, position + Vector3(0.0, 3.6 * scale_factor, 0.0)))
	_queue_prop("jacaranda_canopy", Transform3D(basis, position + Vector3(0.9, 4.3, 0.4) * scale_factor))
	_queue_prop("jacaranda_canopy", Transform3D(basis, position + Vector3(-0.8, 4.1, -0.5) * scale_factor))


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
		"bollard":
			var bollard := CylinderMesh.new()
			bollard.top_radius = 0.12
			bollard.bottom_radius = 0.14
			bollard.height = 0.95
			bollard.radial_segments = 8
			return [bollard, _mat("bollard", Color(0.85, 0.72, 0.24), 0.6, 0.2)]
		"lamp_pole":
			var pole := CylinderMesh.new()
			pole.top_radius = 0.1
			pole.bottom_radius = 0.15
			pole.height = 6.6
			pole.radial_segments = 8
			return [pole, _mat("lamp_pole", Color(0.24, 0.26, 0.28), 0.55, 0.6)]
		"lamp_arm":
			var arm := BoxMesh.new()
			arm.size = Vector3(1.7, 0.12, 0.12)
			return [arm, _mat("lamp_pole", Color(0.24, 0.26, 0.28), 0.55, 0.6)]
		"lamp_head":
			var head := BoxMesh.new()
			head.size = Vector3(0.75, 0.16, 0.32)
			return [head, _emissive_mat("lamp_glow", Color(1.0, 0.9, 0.72), 1.1)]
		"traffic_pole":
			var tpole := CylinderMesh.new()
			tpole.top_radius = 0.09
			tpole.bottom_radius = 0.12
			tpole.height = 3.8
			tpole.radial_segments = 8
			return [tpole, _mat("traffic_pole", Color(0.18, 0.19, 0.2), 0.5, 0.5)]
		"traffic_head":
			var thead := BoxMesh.new()
			thead.size = Vector3(0.34, 0.95, 0.28)
			return [thead, _emissive_mat("traffic_head", Color(0.2, 0.85, 0.35), 0.8)]
		"palm_trunk":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.16
			trunk.bottom_radius = 0.24
			trunk.height = 5.4
			trunk.radial_segments = 8
			return [trunk, _mat("palm_trunk", Color(0.44, 0.38, 0.3), 0.95)]
		"palm_frond":
			var frond := BoxMesh.new()
			frond.size = Vector3(2.6, 0.06, 0.55)
			return [frond, _mat("palm_frond", Color(0.26, 0.44, 0.2), 0.9)]
		"tree_trunk":
			var ttrunk := CylinderMesh.new()
			ttrunk.top_radius = 0.2
			ttrunk.bottom_radius = 0.28
			ttrunk.height = 3.4
			ttrunk.radial_segments = 7
			return [ttrunk, _mat("tree_trunk", Color(0.32, 0.26, 0.2), 0.95)]
		"jacaranda_canopy":
			var canopy := SphereMesh.new()
			canopy.radius = 2.4
			canopy.height = 3.4
			canopy.radial_segments = 8
			canopy.rings = 5
			return [canopy, _mat("jacaranda", Color(0.52, 0.38, 0.68), 0.9)]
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
		multimesh.instance_count = transforms.size()
		for index in transforms.size():
			multimesh.set_instance_transform(index, transforms[index])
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
