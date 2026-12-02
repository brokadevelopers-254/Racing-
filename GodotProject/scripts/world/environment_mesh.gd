class_name EnvironmentMesh
extends RefCounted

## Accumulates flat-shaded geometry into a single ArrayMesh surface.
##
## The Gate 2.6 city is authored from many small pieces (piers, spandrels,
## ledges, awnings, railings), but a piece-per-node city would cost hundreds of
## draw calls on a phone. Everything that shares a material family is appended
## here and committed once, so the whole CBD facade set is a handful of meshes.
##
## UVs use planar box projection (dominant normal axis) with a tile size in
## metres, which keeps stone coursing and window atlases in real-world scale no
## matter how large the surface is.

var _st := SurfaceTool.new()
var _open := false
var _triangles := 0


func _ensure_open() -> void:
	if not _open:
		_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_open = true


func triangle_count() -> int:
	return _triangles


func is_empty() -> bool:
	return _triangles == 0


func _uv_for(point: Vector3, normal: Vector3, tile: Vector2) -> Vector2:
	var nx := absf(normal.x)
	var ny := absf(normal.y)
	var nz := absf(normal.z)
	var uv: Vector2
	if nx >= ny and nx >= nz:
		uv = Vector2(point.z, -point.y)
	elif ny >= nz:
		uv = Vector2(point.x, point.z)
	else:
		uv = Vector2(point.x, -point.y)
	return Vector2(uv.x / maxf(tile.x, 0.001), uv.y / maxf(tile.y, 0.001))


func _vertex(point: Vector3, normal: Vector3, tile: Vector2) -> void:
	_st.set_normal(normal)
	_st.set_uv(_uv_for(point, normal, tile))
	_st.add_vertex(point)


## Adds a planar quad. `outward` is the direction the visible side must face;
## winding is flipped when the supplied corner order faces the other way.
func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3,
		tile: Vector2 = Vector2.ONE) -> void:
	var normal := (b - a).cross(d - a)
	if normal.length_squared() < 0.0000001:
		return
	normal = normal.normalized()
	if normal.dot(outward) < 0.0:
		var swap := b
		b = d
		d = swap
		normal = -normal
	_ensure_open()
	_vertex(a, normal, tile)
	_vertex(c, normal, tile)
	_vertex(b, normal, tile)
	_vertex(a, normal, tile)
	_vertex(d, normal, tile)
	_vertex(c, normal, tile)
	_triangles += 2


func add_triangle(a: Vector3, b: Vector3, c: Vector3, outward: Vector3,
		tile: Vector2 = Vector2.ONE) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 0.0000001:
		return
	normal = normal.normalized()
	if normal.dot(outward) < 0.0:
		var swap := b
		b = c
		c = swap
		normal = -normal
	_ensure_open()
	_vertex(a, normal, tile)
	_vertex(c, normal, tile)
	_vertex(b, normal, tile)
	_triangles += 1


## Axis-aligned-in-local-space box, positioned by a transform so the same helper
## covers walls, ledges, piers and rotated awnings.
func add_box(local: Transform3D, size: Vector3, tile: Vector2 = Vector2.ONE) -> void:
	var h := size * 0.5
	var p := [
		local * Vector3(-h.x, -h.y, -h.z),
		local * Vector3(h.x, -h.y, -h.z),
		local * Vector3(h.x, -h.y, h.z),
		local * Vector3(-h.x, -h.y, h.z),
		local * Vector3(-h.x, h.y, -h.z),
		local * Vector3(h.x, h.y, -h.z),
		local * Vector3(h.x, h.y, h.z),
		local * Vector3(-h.x, h.y, h.z),
	]
	var x_axis := local.basis.x.normalized()
	var y_axis := local.basis.y.normalized()
	var z_axis := local.basis.z.normalized()
	add_quad(p[1], p[2], p[6], p[5], x_axis, tile)
	add_quad(p[3], p[0], p[4], p[7], -x_axis, tile)
	add_quad(p[0], p[1], p[5], p[4], -z_axis, tile)
	add_quad(p[2], p[3], p[7], p[6], z_axis, tile)
	add_quad(p[4], p[5], p[6], p[7], y_axis, tile)
	add_quad(p[3], p[2], p[1], p[0], -y_axis, tile)


## Box from a local-space AABB, which reads better for architecture maths.
func add_bounds(local_origin: Vector3, low: Vector3, high: Vector3, parent: Transform3D,
		tile: Vector2 = Vector2.ONE) -> void:
	var size := high - low
	var centre := (low + high) * 0.5
	add_box(Transform3D(parent.basis, parent * (local_origin + centre)), size, tile)


## Faceted cylinder / drum around the local Y axis. Used for KICC's drum,
#  the mosque minarets, rond-point planters and pier columns.
func add_cylinder(transform: Transform3D, radius_bottom: float, radius_top: float,
		height: float, segments: int = 12, tile: Vector2 = Vector2.ONE) -> void:
	segments = maxi(3, segments)
	var half := height * 0.5
	for index in segments:
		var a0 := TAU * float(index) / float(segments)
		var a1 := TAU * float(index + 1) / float(segments)
		var b0 := transform * Vector3(cos(a0) * radius_bottom, -half, sin(a0) * radius_bottom)
		var b1 := transform * Vector3(cos(a1) * radius_bottom, -half, sin(a1) * radius_bottom)
		var t0 := transform * Vector3(cos(a0) * radius_top, half, sin(a0) * radius_top)
		var t1 := transform * Vector3(cos(a1) * radius_top, half, sin(a1) * radius_top)
		var middle_angle := (a0 + a1) * 0.5
		var outward := (transform.basis * Vector3(cos(middle_angle), 0.0, sin(middle_angle))).normalized()
		add_quad(b0, b1, t1, t0, outward, tile)
	var up := (transform.basis * Vector3.UP).normalized()
	var top_centre := transform * Vector3(0.0, half, 0.0)
	var bottom_centre := transform * Vector3(0.0, -half, 0.0)
	for index in segments:
		var a0 := TAU * float(index) / float(segments)
		var a1 := TAU * float(index + 1) / float(segments)
		add_triangle(top_centre,
			transform * Vector3(cos(a0) * radius_top, half, sin(a0) * radius_top),
			transform * Vector3(cos(a1) * radius_top, half, sin(a1) * radius_top), up, tile)
		add_triangle(bottom_centre,
			transform * Vector3(cos(a1) * radius_bottom, -half, sin(a1) * radius_bottom),
			transform * Vector3(cos(a0) * radius_bottom, -half, sin(a0) * radius_bottom), -up, tile)


## Tapered rectangular shaft (Times Tower's silhouette, pier caps, plinths).
func add_frustum(local: Transform3D, bottom: Vector2, top: Vector2, height: float,
		tile: Vector2 = Vector2.ONE) -> void:
	var half := height * 0.5
	var b := [
		local * Vector3(-bottom.x * 0.5, -half, -bottom.y * 0.5),
		local * Vector3(bottom.x * 0.5, -half, -bottom.y * 0.5),
		local * Vector3(bottom.x * 0.5, -half, bottom.y * 0.5),
		local * Vector3(-bottom.x * 0.5, -half, bottom.y * 0.5),
	]
	var t := [
		local * Vector3(-top.x * 0.5, half, -top.y * 0.5),
		local * Vector3(top.x * 0.5, half, -top.y * 0.5),
		local * Vector3(top.x * 0.5, half, top.y * 0.5),
		local * Vector3(-top.x * 0.5, half, top.y * 0.5),
	]
	var axes := [
		[local.basis.x.normalized(), local.basis.x.normalized()],
		[local.basis.x.normalized(), local.basis.x.normalized()],
		[local.basis.z.normalized(), local.basis.z.normalized()],
		[local.basis.z.normalized(), local.basis.z.normalized()],
	]
	add_quad(b[1], b[2], t[2], t[1], axes[0][0], tile)
	add_quad(b[3], b[0], t[0], t[3], -axes[1][0], tile)
	add_quad(b[0], b[1], t[1], t[0], -axes[2][0], tile)
	add_quad(b[2], b[3], t[3], t[2], axes[3][0], tile)
	add_quad(t[0], t[1], t[2], t[3], local.basis.y.normalized(), tile)


## Pitched roof: two slopes plus gable ends. `ridge_axis` 0 runs the ridge
## along local X, 1 along local Z.
func add_gable_roof(local: Transform3D, width: float, depth: float, rise: float,
		ridge_axis: int = 0, tile: Vector2 = Vector2.ONE) -> void:
	var up := local.basis.y.normalized()
	if ridge_axis == 0:
		var ridge_a := local * Vector3(-width * 0.5, 0.0, 0.0) + up * rise
		var ridge_b := local * Vector3(width * 0.5, 0.0, 0.0) + up * rise
		var e0 := local * Vector3(-width * 0.5, 0.0, -depth * 0.5)
		var e1 := local * Vector3(width * 0.5, 0.0, -depth * 0.5)
		var e2 := local * Vector3(width * 0.5, 0.0, depth * 0.5)
		var e3 := local * Vector3(-width * 0.5, 0.0, depth * 0.5)
		add_quad(e0, e1, ridge_b, ridge_a, (e0 - e3).normalized() + up, tile)
		add_quad(e2, e3, ridge_a, ridge_b, (e2 - e1).normalized() + up, tile)
		add_triangle(e1, e2, ridge_b, local.basis.z.normalized(), tile)
		add_triangle(e3, e0, ridge_a, -local.basis.z.normalized(), tile)
	else:
		var ridge_a := local * Vector3(0.0, 0.0, -depth * 0.5) + up * rise
		var ridge_b := local * Vector3(0.0, 0.0, depth * 0.5) + up * rise
		var e0 := local * Vector3(-width * 0.5, 0.0, -depth * 0.5)
		var e1 := local * Vector3(width * 0.5, 0.0, -depth * 0.5)
		var e2 := local * Vector3(width * 0.5, 0.0, depth * 0.5)
		var e3 := local * Vector3(-width * 0.5, 0.0, depth * 0.5)
		add_quad(e1, e2, ridge_b, ridge_a, (e1 - e0).normalized() + up, tile)
		add_quad(e3, e0, ridge_a, ridge_b, (e3 - e2).normalized() + up, tile)
		add_triangle(e0, e1, ridge_a, -local.basis.x.normalized(), tile)
		add_triangle(e2, e3, ridge_b, local.basis.x.normalized(), tile)


func commit(parent: Node3D, mesh_name: String, material: Material) -> MeshInstance3D:
	if _triangles == 0 or parent == null:
		return null
	var mesh := _st.commit()
	var instance := MeshInstance3D.new()
	instance.name = mesh_name
	instance.mesh = mesh
	if material != null:
		instance.material_override = material
	parent.add_child(instance)
	_open = false
	return instance
