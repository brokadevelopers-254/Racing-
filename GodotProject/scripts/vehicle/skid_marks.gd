class_name SkidMarks
extends MeshInstance3D

## Two rear-tyre skid strips as a capped ring buffer rebuilt a few times a
## second. One ImmediateMesh, one material, no decals and no textures, which
## keeps it affordable on the Mobile renderer. Old segments fade out through
## vertex alpha.

const MAX_POINTS := 420
const MIN_STEP_METRES := 0.35
const REBUILD_INTERVAL := 0.05
const HALF_WIDTH := 0.13

var _trails: Array = [[], []]
var _emitting: Array[bool] = [false, false]
var _dirty := false
var _rebuild_timer := 0.0

var _mesh := ImmediateMesh.new()
var _material: StandardMaterial3D


func _ready() -> void:
	mesh = _mesh
	_material = StandardMaterial3D.new()
	_material.albedo_color = Color(0.03, 0.03, 0.035, 0.62)
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = false
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	_rebuild_timer -= delta
	if _dirty and _rebuild_timer <= 0.0:
		_rebuild_timer = REBUILD_INTERVAL
		_rebuild()


func record(trail: int, point: Vector3, emitting: bool) -> void:
	if trail < 0 or trail >= _trails.size():
		return
	var trail_points: Array = _trails[trail]
	if not emitting:
		if _emitting[trail] and trail_points.size() >= 2:
			# Lift the pen: a new strip starts on the next touch.
			_trails[trail] = []
		_emitting[trail] = false
		return
	_emitting[trail] = true
	if not trail_points.is_empty():
		var last: Vector3 = trail_points[trail_points.size() - 1]
		if Vector2(point.x - last.x, point.z - last.z).length() < MIN_STEP_METRES:
			return
	trail_points.append(Vector3(point.x, point.y + 0.018, point.z))
	if trail_points.size() > MAX_POINTS:
		trail_points = trail_points.slice(trail_points.size() - MAX_POINTS)
		_trails[trail] = trail_points
	_dirty = true


func clear_marks() -> void:
	_trails = [[], []]
	_emitting = [false, false]
	_dirty = true
	_rebuild()


func _rebuild() -> void:
	_mesh.clear_surfaces()
	for trail_points: Array in _trails:
		if trail_points.size() < 2:
			continue
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for index in trail_points.size() - 1:
			var a: Vector3 = trail_points[index]
			var b: Vector3 = trail_points[index + 1]
			var direction := b - a
			if direction.length() < 0.001:
				continue
			var side := Vector3(-direction.z, 0.0, direction.x).normalized() * HALF_WIDTH
			var age_a := float(index) / float(trail_points.size())
			var age_b := float(index + 1) / float(trail_points.size())
			var alpha_a := clampf(age_a, 0.08, 1.0) * 0.55
			var alpha_b := clampf(age_b, 0.08, 1.0) * 0.55
			_mesh.surface_set_color(Color(1, 1, 1, alpha_a))
			_mesh.surface_add_vertex(a - side)
			_mesh.surface_set_color(Color(1, 1, 1, alpha_b))
			_mesh.surface_add_vertex(b - side)
			_mesh.surface_add_vertex(b + side)
			_mesh.surface_set_color(Color(1, 1, 1, alpha_a))
			_mesh.surface_add_vertex(a - side)
			_mesh.surface_add_vertex(b + side)
			_mesh.surface_set_color(Color(1, 1, 1, alpha_a))
			_mesh.surface_add_vertex(a + side)
		_mesh.surface_end()
	_dirty = false
