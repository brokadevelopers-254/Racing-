class_name NairobiKit
extends RefCounted

## Gate 2.6 architectural kit for the Nairobi CBD.
##
## The kit replaces "one textured box per building" with a small library of
## original, game-ready Nairobi building modules:
##
##   * modern office tower with a podium, stepped shaft and roof plant,
##   * glass-fronted office with a real curtain wall and mullions,
##   * commercial CBD block with ribbon windows, cornice and awnings,
##   * older colonial commercial block with an arcade and hipped roof,
##   * retail building with shopfronts, awnings and roof signage,
##   * mid-rise residential/commercial block with balconies.
##
## Every piece of a module is appended to a per-material `EnvironmentMesh` and
## committed once, so a whole street of detailed buildings costs a handful of
## draw calls instead of thousands of nodes. Geometry is authored in metres,
## window openings are real holes in the facade (glass sits behind piers and
## spandrels), and UVs stay in world scale.
##
## Nothing here changes the authoritative track data: callers pass the block
## centre, footprint and height straight from `nairobi_track.json`.

const FLOOR_HEIGHT := 3.6
const BAY_WIDTH := 2.9
const TILE_WALL := Vector2(2.4, 1.8)
const TILE_TRIM := Vector2(1.6, 1.6)
const TILE_ROOF := Vector2(3.0, 3.0)
const TILE_PAVE := Vector2(2.0, 2.0)

const WALL_TONES := {
	"sandstone": Color(0.74, 0.65, 0.52),
	"sandstone_warm": Color(0.79, 0.68, 0.53),
	"cream": Color(0.82, 0.78, 0.68),
	"terracotta": Color(0.67, 0.42, 0.31),
	"bluegrey": Color(0.55, 0.61, 0.66),
	"office": Color(0.62, 0.63, 0.61),
	"concrete": Color(0.69, 0.68, 0.64),
	"white": Color(0.86, 0.84, 0.78),
	"brick": Color(0.55, 0.34, 0.27),
	"afya_lime": Color(0.76, 0.84, 0.36),
}

var _builders: Dictionary = {}
var _materials: Dictionary = {}
var _textures: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func begin(seed_value: int = 20251130) -> void:
	_rng.seed = seed_value


func _builder(key: String) -> EnvironmentMesh:
	if not _builders.has(key):
		_builders[key] = EnvironmentMesh.new()
	return _builders[key]


func add_box(key: String, transform: Transform3D, size: Vector3,
		tile: Vector2 = Vector2.ONE) -> void:
	_builder(key).add_box(transform, size, tile)


func add_cylinder(key: String, transform: Transform3D, radius_bottom: float,
		radius_top: float, height: float, segments: int = 12,
		tile: Vector2 = TILE_TRIM) -> void:
	_builder(key).add_cylinder(transform, radius_bottom, radius_top, height, segments, tile)


func add_frustum(key: String, transform: Transform3D, bottom: Vector2, top: Vector2,
		height: float, tile: Vector2 = TILE_WALL) -> void:
	_builder(key).add_frustum(transform, bottom, top, height, tile)


func add_gable_roof(key: String, transform: Transform3D, width: float, depth: float,
		rise: float, ridge_axis: int = 0, tile: Vector2 = TILE_ROOF) -> void:
	_builder(key).add_gable_roof(transform, width, depth, rise, ridge_axis, tile)


func add_quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		outward: Vector3, tile: Vector2 = Vector2.ONE) -> void:
	_builder(key).add_quad(a, b, c, d, outward, tile)


## Flat lane arrow lying on the road, pointing along `direction`.
func add_arrow(tip: Vector3, direction: Vector3) -> void:
	var forward := Vector3(direction.x, 0.0, direction.z).normalized()
	if forward.length_squared() < 0.001:
		return
	var side := Vector3(-forward.z, 0.0, forward.x)
	var tail := tip - forward * 2.8
	var shaft := 0.2
	var head_base := tip - forward * 1.0
	var head_half := 0.55
	add_quad("paint", tail - side * shaft, tail + side * shaft,
		head_base + side * shaft, head_base - side * shaft, Vector3.UP)
	add_quad("paint", head_base - side * head_half, head_base + side * head_half,
		tip, tip, Vector3.UP)
	add_quad("paint", head_base - side * head_half, head_base + side * head_half,
		tip + side * 0.001, tip - side * 0.001, Vector3.UP)


# --- materials ---------------------------------------------------------------

func material(key: String) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	match key:
		"glass_window":
			material.albedo_color = Color(0.75, 0.85, 0.94)
			material.albedo_texture = _glass_texture(Color(0.24, 0.36, 0.46), Color(0.95, 0.72, 0.42), 7)
			material.uv1_scale = Vector3(0.35, 0.35, 1.0)
			material.metallic = 0.0
			material.roughness = 0.16
			material.emission_enabled = true
			material.emission = Color(0.35, 0.26, 0.14)
			material.emission_energy_multiplier = 0.28
		"glass_curtain":
			material.albedo_color = Color(0.78, 0.88, 0.96)
			material.albedo_texture = _glass_texture(Color(0.22, 0.38, 0.50), Color(0.98, 0.76, 0.46), 19)
			material.uv1_scale = Vector3(0.28, 0.28, 1.0)
			material.metallic = 0.0
			material.roughness = 0.14
			material.emission_enabled = true
			material.emission = Color(0.30, 0.25, 0.16)
			material.emission_energy_multiplier = 0.32
		"glass_shop":
			material.albedo_color = Color(0.22, 0.28, 0.32)
			material.metallic = 0.0
			material.roughness = 0.2
		"glass_barrier":
			# Expressway noise barrier: a light, cool translucent panel. The old
			# dark curtain glass turned the viaduct into a heavy black band.
			material.albedo_color = Color(0.46, 0.55, 0.62, 0.72)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.metallic = 0.0
			material.roughness = 0.35
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		"trim_stone":
			material.albedo_color = Color(0.79, 0.76, 0.69)
			material.roughness = 0.82
			material.albedo_texture = _plaster_texture(Color(0.85, 0.82, 0.75), 11)
			material.uv1_scale = Vector3(TILE_TRIM.x, TILE_TRIM.y, 1.0)
		"trim_dark":
			material.albedo_color = Color(0.3, 0.29, 0.27)
			material.roughness = 0.78
		"metal_dark":
			material.albedo_color = Color(0.16, 0.17, 0.18)
			material.metallic = 0.7
			material.roughness = 0.42
		"metal_light":
			material.albedo_color = Color(0.6, 0.62, 0.63)
			material.metallic = 0.8
			material.roughness = 0.35
		"roof_flat":
			material.albedo_color = Color(0.92, 0.91, 0.87)
			material.roughness = 0.96
			material.albedo_texture = _roof_texture()
			material.uv1_scale = Vector3(TILE_ROOF.x, TILE_ROOF.y, 1.0)
		"roof_tile":
			material.albedo_color = Color(0.45, 0.24, 0.18)
			material.roughness = 0.9
		"roof_copper":
			material.albedo_color = Color(0.29, 0.5, 0.42)
			material.metallic = 0.35
			material.roughness = 0.62
		"water":
			# No reflection probe on the Mobile path: metallic water renders black.
			material.albedo_color = Color(0.17, 0.31, 0.32)
			material.metallic = 0.0
			material.roughness = 0.12
		"path_gravel":
			material.albedo_color = Color(0.63, 0.58, 0.48)
			material.roughness = 0.98
			material.albedo_texture = _plaster_texture(Color(0.66, 0.61, 0.51), 31)
			material.uv1_scale = Vector3(1.5, 1.5, 1.0)
		"paving":
			material.albedo_color = Color(0.5, 0.48, 0.44)
			material.roughness = 0.96
			material.albedo_texture = _plaster_texture(Color(0.55, 0.53, 0.48), 41)
			material.uv1_scale = Vector3(TILE_PAVE.x, TILE_PAVE.y, 1.0)
		"concrete":
			material.albedo_color = Color(0.68, 0.67, 0.63)
			material.roughness = 0.88
			material.albedo_texture = _plaster_texture(Color(0.75, 0.74, 0.7), 23)
			material.uv1_scale = Vector3(TILE_TRIM.x, TILE_TRIM.y, 1.0)
		"awning_teal":
			material.albedo_color = Color(0.08, 0.4, 0.4)
			material.roughness = 0.92
		"awning_rust":
			material.albedo_color = Color(0.62, 0.25, 0.13)
			material.roughness = 0.92
		"awning_amber":
			material.albedo_color = Color(0.78, 0.53, 0.12)
			material.roughness = 0.9
		"awning_cream":
			material.albedo_color = Color(0.8, 0.75, 0.62)
			material.roughness = 0.95
		"sign_dark":
			material.albedo_color = Color(0.09, 0.1, 0.11)
			material.roughness = 0.6
		"sign_amber":
			material.albedo_color = Color(0.95, 0.58, 0.12)
			material.emission_enabled = true
			material.emission = Color(1.0, 0.55, 0.1)
			material.emission_energy_multiplier = 1.4
		"lamp_warm":
			material.albedo_color = Color(1.0, 0.88, 0.66)
			material.emission_enabled = true
			material.emission = Color(1.0, 0.82, 0.55)
			material.emission_energy_multiplier = 1.5
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"paint":
			material.albedo_color = Color(0.9, 0.89, 0.84)
			material.roughness = 0.6
		"kicc_red":
			material.albedo_color = Color(0.82, 0.14, 0.12)
			material.roughness = 0.5
		"clock_face":
			material.albedo_color = Color(0.96, 0.96, 0.94)
			material.emission_enabled = true
			material.emission = Color(0.95, 0.92, 0.80)
			material.emission_energy_multiplier = 0.55
		"gold":
			material.albedo_color = Color(0.78, 0.62, 0.24)
			material.metallic = 0.85
			material.roughness = 0.28
		"soil":
			material.albedo_color = Color(0.29, 0.22, 0.16)
			material.roughness = 1.0
		"shrub":
			material.albedo_color = Color(0.22, 0.38, 0.18)
			material.roughness = 0.95
		_:
			if key.begins_with("wall_"):
				var tone_name := key.trim_prefix("wall_")
				var base: Color = WALL_TONES.get(tone_name, WALL_TONES["concrete"])
				material.albedo_color = Color(1, 1, 1)
				material.albedo_texture = _plaster_texture(base, key.hash())
				material.uv1_scale = Vector3(TILE_WALL.x, TILE_WALL.y, 1.0)
				material.roughness = 0.86
			else:
				material.albedo_color = Color(0.6, 0.6, 0.6)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_materials[key] = material
	return material


## Subtle ashlar/plaster coursing with fine grain. 128 px is deliberate: it is
## stretched over a 2.4 x 1.8 m tile, so it still reads at arm's length without a
## 2K texture budget on a phone.
func _plaster_texture(base: Color, salt: int) -> Texture2D:
	var key := "plaster_%s_%d" % [base.to_html(), salt]
	if _textures.has(key):
		return _textures[key]
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := RandomNumberGenerator.new()
	noise.seed = salt * 7919 + 13
	for py in size:
		for px in size:
			var grain := noise.randf_range(-0.03, 0.03)
			var colour := Color(
				clampf(base.r + grain, 0.0, 1.0),
				clampf(base.g + grain * 0.94, 0.0, 1.0),
				clampf(base.b + grain * 0.86, 0.0, 1.0),
			)
			# Ashlar joints: a horizontal course every 32 px and staggered
			# vertical joints, kept fainter than window frames so they do not
			# read as tiles from across the street.
			if py % 32 == 0:
				colour = colour.darkened(0.12)
			if (px + (py / 32) * 16) % 32 == 0:
				colour = colour.darkened(0.06)
			# Slight weathering toward the bottom of each course.
			if py % 32 > 29:
				colour = colour.darkened(0.08)
			image.set_pixel(px, py, colour)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_textures[key] = texture
	return texture


func _roof_texture() -> Texture2D:
	if _textures.has("roof"):
		return _textures["roof"]
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := RandomNumberGenerator.new()
	noise.seed = 424242
	for py in size:
		for px in size:
			var value := 0.86 + noise.randf_range(-0.04, 0.04)
			if noise.randf() > 0.97:
				value += 0.07
			image.set_pixel(px, py, Color(value, value * 0.98, value * 0.95))
	for seam in 4:
		var y := 16 + seam * 32
		for px in size:
			image.set_pixel(px, y, Color(0.62, 0.62, 0.6))
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_textures["roof"] = texture
	return texture


# --- facade ------------------------------------------------------------------

## Builds one facade face: a glazed plane behind vertical piers and horizontal
## spandrels, so windows have real depth instead of a painted-on grid.
##
## `plane_centre` is the centre of the wall's ground line, `normal` points away
## from the building, `width` runs along the facade.
func add_window_wall(wall_key: String, glass_key: String, trim_key: String,
		plane_centre: Vector3, normal: Vector3, width: float, height: float,
		floors: int, bays: int, sills: bool = true) -> void:
	if width < 1.0 or height < 1.0:
		return
	var tangent := Vector3(normal.z, 0.0, -normal.x).normalized()
	var basis := Basis(tangent, Vector3.UP, normal)
	bays = maxi(1, bays)
	floors = maxi(1, floors)
	var bay_w := width / float(bays)
	var floor_h := height / float(floors)
	var pier_w := clampf(bay_w * 0.16, 0.32, 0.55)
	var spandrel_h := clampf(floor_h * 0.19, 0.4, 0.7)
	var depth := 0.5

	# Glazing sits on the wall plane; piers and spandrels stand proud of it.
	var glass_origin := plane_centre - normal * 0.06
	_builder(glass_key).add_quad(
		glass_origin - tangent * width * 0.5,
		glass_origin + tangent * width * 0.5,
		glass_origin + tangent * width * 0.5 + Vector3.UP * height,
		glass_origin - tangent * width * 0.5 + Vector3.UP * height,
		normal, Vector2(1, 1))

	if glass_key == "glass_curtain":
		# A curtain wall without mullions is just a dark slab at distance.
		var grid := _builder("metal_light")
		for index in bays + 1:
			var gx := -width * 0.5 + float(index) * bay_w
			grid.add_box(Transform3D(basis, glass_origin + tangent * gx + normal * 0.045
				+ Vector3.UP * height * 0.5), Vector3(0.1, height, 0.08))
		for index in range(1, floors):
			var gy := float(index) * floor_h
			grid.add_box(Transform3D(basis, glass_origin + normal * 0.045 + Vector3.UP * gy),
				Vector3(width, 0.09, 0.08))

	var wall := _builder(wall_key)
	for index in bays + 1:
		var x := -width * 0.5 + float(index) * bay_w
		var centre := plane_centre + tangent * x + normal * depth * 0.5 + Vector3.UP * height * 0.5
		wall.add_box(Transform3D(basis, centre), Vector3(pier_w, height, depth), TILE_WALL)
	for index in floors + 1:
		var y := float(index) * floor_h
		var clamp_y := clampf(y, spandrel_h * 0.5, height - spandrel_h * 0.5)
		var centre := plane_centre + normal * depth * 0.5 + Vector3.UP * clamp_y
		wall.add_box(Transform3D(basis, centre), Vector3(width, spandrel_h, depth), TILE_WALL)
	if sills:
		var trim := _builder(trim_key)
		for index in range(1, floors):
			var y := float(index) * floor_h + spandrel_h * 0.5
			var centre := plane_centre + normal * 0.42 + Vector3.UP * y
			trim.add_box(Transform3D(basis, centre), Vector3(width + 0.3, 0.11, 0.55), TILE_TRIM)


## Public wrapper: detailed window walls on all four faces of a footprint.
func add_facades(center: Vector3, half_w: float, half_d: float, height: float,
		wall_key: String, glass_key: String, trim_key: String, base_y: float = 0.0,
		sills: bool = true, floor_height: float = FLOOR_HEIGHT,
		bay_width: float = BAY_WIDTH) -> void:
	_facade_faces(center, half_w, half_d, height, wall_key, glass_key, trim_key, base_y,
		sills, floor_height, bay_width)


## `floor_height` and `bay_width` let each building family pick its own window
## rhythm, so neighbouring blocks do not share one repeated storey grid.
func _facade_faces(center: Vector3, half_w: float, half_d: float, height: float,
		wall_key: String, glass_key: String, trim_key: String, base_y: float = 0.0,
		sills: bool = true, floor_height: float = FLOOR_HEIGHT,
		bay_width: float = BAY_WIDTH) -> void:
	var wall_height := height - base_y
	if wall_height < 1.0:
		return
	var floors := maxi(1, int(round(wall_height / maxf(floor_height, 2.4))))
	var faces := [
		[Vector3(center.x, base_y, center.z + half_d), Vector3.BACK, half_w * 2.0],
		[Vector3(center.x, base_y, center.z - half_d), Vector3.FORWARD, half_w * 2.0],
		[Vector3(center.x + half_w, base_y, center.z), Vector3.RIGHT, half_d * 2.0],
		[Vector3(center.x - half_w, base_y, center.z), Vector3.LEFT, half_d * 2.0],
	]
	for face: Array in faces:
		var width: float = face[2]
		var bays := maxi(1, int(round(width / maxf(bay_width, 1.8))))
		add_window_wall(wall_key, glass_key, trim_key, face[0], face[1],
			width, wall_height, floors, bays, sills)


## Ground floor for a commercial block: dark shopfront glazing, mullions, a
## fascia band and fabric awnings. `facing` is the street direction.
func add_storefront(center: Vector3, half_w: float, half_d: float, facing: Vector3,
		height: float = 4.2, awning_style: int = 0) -> void:
	var normal := Vector3(facing.x, 0.0, facing.z)
	if normal.length_squared() < 0.001:
		normal = Vector3.FORWARD
	normal = normal.normalized()
	var tangent := Vector3(normal.z, 0.0, -normal.x)
	var width := half_w * 2.0 if absf(normal.z) > 0.5 else half_d * 2.0
	var half_extent := half_d if absf(normal.z) > 0.5 else half_w
	var plane := center + normal * (half_extent + 0.02)
	var basis := Basis(tangent, Vector3.UP, normal)
	var shop := _builder("glass_shop")
	shop.add_quad(
		plane - tangent * width * 0.46,
		plane + tangent * width * 0.46,
		plane + tangent * width * 0.46 + Vector3.UP * (height - 0.7),
		plane - tangent * width * 0.46 + Vector3.UP * (height - 0.7),
		normal, Vector2(1, 1))
	var metal := _builder("metal_dark")
	var bays := maxi(2, int(round(width / 3.4)))
	for index in bays + 1:
		var x := -width * 0.46 + float(index) * (width * 0.92 / float(bays))
		metal.add_box(Transform3D(basis, plane + normal * 0.08 + tangent * x + Vector3.UP * (height - 0.7) * 0.5),
			Vector3(0.16, height - 0.7, 0.2))
	# Fascia / sign band above the shopfront.
	var sign := _builder("sign_dark")
	sign.add_box(Transform3D(basis, plane + normal * 0.12 + Vector3.UP * (height - 0.42)),
		Vector3(width * 0.96, 0.62, 0.34))
	_builder("sign_amber").add_box(
		Transform3D(basis, plane + normal * 0.32 + Vector3.UP * (height - 0.42)),
		Vector3(width * 0.52, 0.12, 0.06))
	# Awnings alternate colours and tilt down toward the street.
	var awning_keys := ["awning_teal", "awning_rust", "awning_amber", "awning_cream"]
	var awning_key: String = awning_keys[(awning_style + _rng.randi_range(0, 3)) % awning_keys.size()]
	var awning := _builder(awning_key)
	var awning_bays := maxi(2, int(width / 5.2))
	for index in awning_bays:
		var x := -width * 0.42 + (float(index) + 0.5) * (width * 0.84 / float(awning_bays))
		var tilt := Basis(tangent, Vector3.UP, normal) * Basis(Vector3.RIGHT, 0.34)
		var centre := plane + normal * 0.55 + tangent * x + Vector3.UP * (height - 0.95)
		awning.add_box(Transform3D(tilt, centre), Vector3(minf(3.4, width * 0.8 / float(awning_bays)), 0.08, 1.25))
	# Entrance recess: a darker inset with a canopy, on the facade centre.
	metal.add_box(Transform3D(basis, plane + normal * 0.05 + Vector3.UP * 1.35),
		Vector3(2.2, 2.7, 0.12))
	_builder("trim_stone").add_box(
		Transform3D(basis, plane + normal * 0.75 + Vector3.UP * 2.95),
		Vector3(3.4, 0.16, 1.5), TILE_TRIM)


## Vertical corner fins give the tall CBD towers their silhouette and catch the
## low sun on one edge. Merged into the stone trim mesh.
func add_corner_fins(center: Vector3, half_w: float, half_d: float, height: float,
		from_y: float = 6.0, key: String = "trim_stone") -> void:
	var trim := _builder(key)
	var corners := [
		Vector3(center.x + half_w + 0.18, 0.0, center.z + half_d + 0.18),
		Vector3(center.x - half_w - 0.18, 0.0, center.z + half_d + 0.18),
		Vector3(center.x + half_w + 0.18, 0.0, center.z - half_d - 0.18),
		Vector3(center.x - half_w - 0.18, 0.0, center.z - half_d - 0.18),
	]
	for corner: Vector3 in corners:
		trim.add_box(Transform3D(Basis(), corner + Vector3.UP * (from_y + (height - from_y) * 0.5)),
			Vector3(0.55, height - from_y, 0.55), TILE_TRIM)


## Roofscape: parapet, lift overrun, water tanks, AC plant and an antenna.
## This is what the chase camera actually sees on low-rise CBD blocks.
func add_roofscape(center: Vector3, half_w: float, half_d: float, height: float,
		tanks: int = 2, antenna: bool = true) -> void:
	var roof := _builder("roof_flat")
	var trim := _builder("trim_stone")
	# Parapet ring.
	var parapet := 0.75
	trim.add_box(Transform3D(Basis(), center + Vector3(0, height + parapet * 0.5, half_d)),
		Vector3(half_w * 2.0 + 0.4, parapet, 0.35), TILE_TRIM)
	trim.add_box(Transform3D(Basis(), center + Vector3(0, height + parapet * 0.5, -half_d)),
		Vector3(half_w * 2.0 + 0.4, parapet, 0.35), TILE_TRIM)
	trim.add_box(Transform3D(Basis(), center + Vector3(half_w, height + parapet * 0.5, 0)),
		Vector3(0.35, parapet, half_d * 2.0), TILE_TRIM)
	trim.add_box(Transform3D(Basis(), center + Vector3(-half_w, height + parapet * 0.5, 0)),
		Vector3(0.35, parapet, half_d * 2.0), TILE_TRIM)
	roof.add_box(Transform3D(Basis(), center + Vector3(0, height + 0.08, 0)),
		Vector3(half_w * 2.0 + 0.5, 0.16, half_d * 2.0 + 0.5), TILE_ROOF)
	# Lift overrun.
	var overrun := Vector3(half_w * 0.62, 2.6, half_d * 0.62)
	roof.add_box(Transform3D(Basis(), center + Vector3(-half_w * 0.25, height + overrun.y * 0.5, -half_d * 0.2)),
		overrun, TILE_ROOF)
	# Water tanks read instantly as a Nairobi roofline.
	var metal := _builder("metal_light")
	for index in tanks:
		var x := half_w * (0.35 if index % 2 == 0 else -0.45)
		var z := half_d * (0.3 if index % 3 == 0 else -0.25)
		var drum := Transform3D(Basis(), center + Vector3(x, height + 1.05, z))
		metal.add_cylinder(drum, 0.85, 0.85, 1.5, 10, Vector2(1, 1))
		metal.add_box(Transform3D(Basis(), center + Vector3(x, height + 0.3, z)),
			Vector3(1.5, 0.3, 1.5))
	# AC boxes.
	for index in 2:
		var position := center + Vector3(half_w * (0.15 + index * 0.35), height + 0.75, half_d * 0.45)
		roof.add_box(Transform3D(Basis(), position), Vector3(1.4, 1.0, 1.1), TILE_ROOF)
	if antenna:
		var mast_height := 6.0 + _rng.randf_range(0.0, 5.0)
		metal.add_box(Transform3D(Basis(), center + Vector3(half_w * 0.55, height + mast_height * 0.5, half_d * 0.55)),
			Vector3(0.14, mast_height, 0.14))
		_builder("sign_amber").add_box(
			Transform3D(Basis(), center + Vector3(half_w * 0.55, height + mast_height, half_d * 0.55)),
			Vector3(0.3, 0.3, 0.3))


## Balcony stack for the residential/commercial module: slab, rail and planter.
func add_balconies(center: Vector3, half_w: float, half_d: float, height: float,
		facing: Vector3) -> void:
	var normal := Vector3(facing.x, 0.0, facing.z).normalized()
	var tangent := Vector3(normal.z, 0.0, -normal.x)
	var half_extent := half_d if absf(normal.z) > 0.5 else half_w
	var plane := center + normal * half_extent
	var basis := Basis(tangent, Vector3.UP, normal)
	var trim := _builder("trim_stone")
	var metal := _builder("metal_dark")
	var soil := _builder("soil")
	var shrub := _builder("shrub")
	var floors := maxi(1, int(height / FLOOR_HEIGHT))
	for floor in range(2, floors, 2):
		var y := float(floor) * FLOOR_HEIGHT
		for side: float in [-1.0, 1.0]:
			var x := side * half_w * 0.42
			var slab := plane + normal * 0.55 + tangent * x + Vector3.UP * y
			trim.add_box(Transform3D(basis, slab), Vector3(2.4, 0.18, 1.1), TILE_TRIM)
			# Three horizontal rails and three posts: enough to read as a rail.
			for rail in 3:
				metal.add_box(Transform3D(basis, slab + Vector3.UP * (0.45 + rail * 0.32) + normal * 0.42),
					Vector3(2.4, 0.05, 0.05))
			for post in 3:
				metal.add_box(Transform3D(basis, slab + tangent * (float(post - 1) * 1.05) + normal * 0.42 + Vector3.UP * 0.48),
					Vector3(0.05, 0.95, 0.05))
			# Planter with a clipped shrub at the balcony edge.
			soil.add_box(Transform3D(basis, slab + normal * 0.36 + tangent * 0.85 + Vector3.UP * 0.24),
				Vector3(0.7, 0.32, 0.32))
			shrub.add_box(Transform3D(basis, slab + normal * 0.36 + tangent * 0.85 + Vector3.UP * 0.52),
				Vector3(0.6, 0.42, 0.42))


# --- building modules --------------------------------------------------------

## Builds one complete block. `style` comes from `style_for`; `facing` is the
## horizontal direction of the nearest street. Geometry is appended to the kit
## and committed later by `flush`.
func add_building(style: String, x: float, z: float, half_w: float, half_d: float,
		height: float, facing: Vector3, detail: bool = true, awning_style: int = 0) -> void:
	# Paved plot: a 1.6 m apron either side of the footprint so buildings read as
	# fronting a street rather than floating on bare ground.
	_builder("paving").add_box(Transform3D(Basis(), Vector3(x, 0.05, z)),
		Vector3((half_w + 1.6) * 2.0, 0.1, (half_d + 1.6) * 2.0), TILE_PAVE)
	match style:
		"tower":
			_add_tower(x, z, half_w, half_d, height, facing, detail)
		"glass":
			_add_glass_office(x, z, half_w, half_d, height, facing, detail)
		"colonial":
			_add_colonial(x, z, half_w, half_d, height, facing, detail)
		"retail":
			_add_retail(x, z, half_w, half_d, height, facing, detail, awning_style)
		"residential":
			_add_residential(x, z, half_w, half_d, height, facing, detail)
		_:
			_add_commercial(x, z, half_w, half_d, height, facing, detail, awning_style)


## Deterministic style choice: silhouettes vary along a street but the same
## track data always yields the same city.
func style_for(label: String, height: float) -> String:
	var roll := absi(label.hash() + int(height)) % 100
	if height >= 58.0:
		return "glass" if roll < 42 else "tower"
	if height >= 34.0:
		return "commercial" if roll < 70 else "tower"
	if height >= 22.0:
		return "colonial" if roll < 38 else ("residential" if roll < 60 else "commercial")
	return "retail" if roll < 55 else "colonial"


func _seed_for(x: float, z: float) -> int:
	return absi(hash("%.2f|%.2f" % [x, z]))


func _add_commercial(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool, awning_style: int) -> void:
	var seed := _seed_for(x, z)
	var tone := seed % 3
	var wall_key: String = ["wall_sandstone", "wall_cream", "wall_bluegrey"][tone]
	var center := Vector3(x, 0.0, z)
	var body_base := 4.2
	# Storeys and window bays vary per building so a street never repeats one
	# identical facade grid: 3.2-3.8 m floors, 2.45-3.3 m bays.
	var floor_h := 3.2 + float(seed % 5) * 0.15
	var bay_w := 2.45 + float((seed / 5) % 4) * 0.28
	# Solid base behind the shopfront, then glazed floors above.
	add_box(wall_key, Transform3D(Basis(), center + Vector3(0, body_base * 0.5, 0)),
		Vector3((half_w - 0.4) * 2.0, body_base, (half_d - 0.4) * 2.0), TILE_WALL)
	_facade_faces(center, half_w, half_d, height, wall_key, "glass_window", "trim_stone",
		body_base, true, floor_h, bay_w)
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, body_base + 0.18, 0)),
		Vector3(half_w * 2.0 + 0.4, 0.36, half_d * 2.0 + 0.4), TILE_TRIM)
	add_storefront(center, half_w, half_d, facing, body_base, awning_style)
	# A fascia sign over the shopfront gives the block a tenant identity.
	var normal := Vector3(facing.x, 0.0, facing.z).normalized()
	var tangent := Vector3(normal.z, 0.0, -normal.x)
	var sign_basis := Basis(tangent, Vector3.UP, normal)
	var sign_x := half_w if absf(normal.z) > 0.5 else half_d
	var sign_centre := center + normal * (sign_x + 0.2) + Vector3.UP * (body_base + 0.55)
	_builder("sign_dark").add_box(Transform3D(sign_basis, sign_centre), Vector3(3.0, 0.9, 0.12))
	if seed % 3 != 0:
		_builder("sign_amber").add_box(Transform3D(sign_basis, sign_centre + Vector3.UP * 0.22
			+ normal * 0.08), Vector3(2.4, 0.22, 0.05))
	# Heavy cornice and a low parapet.
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, height + 0.45, 0)),
		Vector3(half_w * 2.3, 0.9, half_d * 2.3), TILE_TRIM)
	# Some blocks keep the older stone corner pilasters instead of a clean edge.
	if seed % 4 == 0:
		var stone := _builder("trim_stone")
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				stone.add_box(Transform3D(Basis(),
					center + Vector3(sx * half_w, height * 0.5, sz * half_d)),
					Vector3(0.7, height, 0.7), TILE_TRIM)
	add_roofscape(center, half_w, half_d, height + 0.9, 2 if detail else 1, detail)


func _add_tower(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool) -> void:
	var wall_key: String = "wall_sandstone_warm" if absi(hash(str(x))) % 2 == 0 else "wall_office"
	var center := Vector3(x, 0.0, z)
	var podium_h := clampf(height * 0.14, 5.5, 9.0)
	var podium_w := half_w + 2.4
	var podium_d := half_d + 2.4
	add_box(wall_key, Transform3D(Basis(), center + Vector3(0, podium_h * 0.5, 0)),
		Vector3((podium_w - 0.4) * 2.0, podium_h, (podium_d - 0.4) * 2.0), TILE_WALL)
	# Podium glazing and a street canopy.
	_facade_faces(center, podium_w, podium_d, podium_h, wall_key, "glass_shop", "trim_stone", 0.6)
	add_storefront(center, podium_w, podium_d, facing, minf(podium_h, 4.8), 1)
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, podium_h + 0.3, 0)),
		Vector3(podium_w * 2.3, 0.6, podium_d * 2.3), TILE_TRIM)
	# Two stepped shaft tiers: tall CBD towers are never one extruded box.
	var seed := _seed_for(x, z)
	var lower_h := (height - podium_h) * 0.62
	var upper_h := (height - podium_h) - lower_h
	var floor_h := 3.4 + float(seed % 4) * 0.2
	_facade_faces(center, half_w, half_d, podium_h + lower_h,
		wall_key, "glass_curtain", "trim_stone", podium_h, false, floor_h, 3.1)
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, podium_h + lower_h, 0)),
		Vector3(half_w * 2.2, 0.55, half_d * 2.2), TILE_TRIM)
	var upper_w := half_w * 0.74
	var upper_d := half_d * 0.74
	_facade_faces(center, upper_w, upper_d, height,
		wall_key, "glass_curtain", "trim_stone", podium_h + lower_h, false, floor_h, 2.6)
	# Alternating crown treatment: a lit band versus the plain roof plant.
	if seed % 2 == 0:
		_builder("sign_amber").add_box(Transform3D(Basis(),
			center + Vector3(0, height - 1.1, 0)),
			Vector3(upper_w * 2.15, 0.42, upper_d * 2.15))
	add_corner_fins(center, half_w, half_d, height, podium_h, "trim_stone")
	add_roofscape(center + Vector3(0, podium_h + lower_h, 0), upper_w, upper_d, upper_h,
		1 if detail else 0, detail)
	_builder("sign_amber").add_box(
		Transform3D(Basis(), center + Vector3(0, height + 0.7, 0)), Vector3(0.35, 0.35, 0.35))


func _add_glass_office(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool) -> void:
	var center := Vector3(x, 0.0, z)
	var base_h := 3.0
	add_box("wall_bluegrey", Transform3D(Basis(), center + Vector3(0, base_h * 0.5, 0)),
		Vector3((half_w - 0.4) * 2.0, base_h, (half_d - 0.4) * 2.0), TILE_WALL)
	add_storefront(center, half_w, half_d, facing, base_h, 0)
	# Curtain wall: fine mullions and a slab edge per floor.
	var seed := _seed_for(x, z)
	_facade_faces(center, half_w, half_d, height, "wall_bluegrey", "glass_curtain", "trim_dark",
		base_h, false, 3.9 + float(seed % 3) * 0.2, 1.5 + float((seed / 3) % 3) * 0.25)
	var trim := _builder("trim_dark")
	var floors := maxi(4, int((height - base_h) / FLOOR_HEIGHT))
	for floor in floors + 1:
		var y := base_h + float(floor) * (height - base_h) / float(floors)
		trim.add_box(Transform3D(Basis(), center + Vector3(0, y, 0)),
			Vector3(half_w * 2.25, 0.28, half_d * 2.25))
	add_corner_fins(center, half_w, half_d, height, base_h, "metal_dark")
	# Crown slab and plant, no pitched roof.
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, height + 0.4, 0)),
		Vector3(half_w * 1.9, 0.8, half_d * 1.9), TILE_TRIM)
	add_roofscape(center + Vector3(0, 0, 0), half_w * 0.7, half_d * 0.7, height + 0.8,
		1 if detail else 0, detail)


func _add_colonial(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool) -> void:
	var wall_key: String = "wall_cream" if absi(hash(str(z))) % 2 == 0 else "wall_sandstone"
	var center := Vector3(x, 0.0, z)
	var arcade_h := 4.4
	var normal := Vector3(facing.x, 0.0, facing.z).normalized()
	var tangent := Vector3(normal.z, 0.0, -normal.x)
	var half_extent := half_d if absf(normal.z) > 0.5 else half_w
	var width := half_w * 2.0 if absf(normal.z) > 0.5 else half_d * 2.0
	# Upper body is inset so the facade's recessed glazing and proud piers read
	# from outside instead of being buried inside a solid extrusion.
	add_box(wall_key, Transform3D(Basis(), center + Vector3(0, height * 0.5, 0)),
		Vector3((half_w - 0.4) * 2.0, height, (half_d - 0.4) * 2.0), TILE_WALL)
	_facade_faces(center, half_w, half_d, height, wall_key, "glass_window", "trim_stone", arcade_h)
	var plane := center + normal * half_extent
	var basis := Basis(tangent, Vector3.UP, normal)
	var stone := _builder("trim_stone")
	var columns := maxi(4, int(width / 4.2))
	for index in columns + 1:
		var offset := -width * 0.5 + float(index) * width / float(columns)
		var position := plane + normal * 0.75 + tangent * offset + Vector3.UP * (arcade_h * 0.5)
		stone.add_cylinder(Transform3D(Basis(), position), 0.34, 0.3, arcade_h, 10, TILE_TRIM)
	_builder("trim_stone").add_box(Transform3D(Basis(), plane + normal * 0.55 + Vector3.UP * arcade_h),
		Vector3(width + 0.8, 0.7, 1.8), TILE_TRIM)
	# Recessed arcade back wall so the colonnade reads as depth, not a fence.
	_builder("glass_shop").add_quad(
		plane - tangent * width * 0.46 - normal * 0.55,
		plane + tangent * width * 0.46 - normal * 0.55,
		plane + tangent * width * 0.46 - normal * 0.55 + Vector3.UP * (arcade_h - 0.4),
		plane - tangent * width * 0.46 - normal * 0.55 + Vector3.UP * (arcade_h - 0.4),
		normal, Vector2(1, 1))
	# Cornice and hipped tile roof.
	stone.add_box(Transform3D(Basis(), center + Vector3(0, height + 0.35, 0)),
		Vector3(half_w * 2.4, 0.7, half_d * 2.4), TILE_TRIM)
	var roof := _builder("roof_tile")
	roof.add_gable_roof(Transform3D(Basis(), center + Vector3(0, height + 0.7, 0)),
		half_w * 2.1, half_d * 2.1, minf(3.2, half_w * 0.35), 0)
	if detail:
		add_roofscape(center, half_w * 0.62, half_d * 0.62, height + 0.7, 1, false)


func _add_retail(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool, awning_style: int) -> void:
	var center := Vector3(x, 0.0, z)
	var seed := _seed_for(x, z)
	var wall_key: String = ["wall_terracotta", "wall_sandstone_warm", "wall_white"][seed % 3]
	var shop_h := minf(4.0, height * 0.5)
	add_box(wall_key, Transform3D(Basis(), center + Vector3(0, height * 0.5, 0)),
		Vector3((half_w - 0.4) * 2.0, height, (half_d - 0.4) * 2.0), TILE_WALL)
	_facade_faces(center, half_w, half_d, height, wall_key, "glass_window", "trim_stone",
		shop_h, true, 3.0 + float(seed % 3) * 0.2, 3.4)
	add_storefront(center, half_w, half_d, facing, shop_h, awning_style)
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, height + 0.35, 0)),
		Vector3(half_w * 2.2, 0.7, half_d * 2.2), TILE_TRIM)
	# Rooftop billboard: a dark frame with a warm emissive strip, readable from
	# the chase camera without a per-frame Label3D.
	var normal := Vector3(facing.x, 0.0, facing.z).normalized()
	var tangent := Vector3(normal.z, 0.0, -normal.x)
	var basis := Basis(tangent, Vector3.UP, normal)
	var board := center + normal * (half_d + 0.3) + Vector3.UP * (height + 2.4)
	_builder("metal_dark").add_box(Transform3D(basis, board), Vector3(half_w * 1.5, 2.0, 0.16))
	_builder("sign_amber").add_box(Transform3D(basis, board + normal * 0.12),
		Vector3(half_w * 1.2, 0.35, 0.05))
	add_roofscape(center, half_w, half_d, height + 0.7, 1, false)


func _add_residential(x: float, z: float, half_w: float, half_d: float, height: float,
		facing: Vector3, detail: bool) -> void:
	var center := Vector3(x, 0.0, z)
	var seed := _seed_for(x, z)
	var wall_key: String = "wall_cream" if seed % 2 == 0 else "wall_sandstone"
	add_box(wall_key, Transform3D(Basis(), center + Vector3(0, height * 0.5, 0)),
		Vector3((half_w - 0.4) * 2.0, height, (half_d - 0.4) * 2.0), TILE_WALL)
	_facade_faces(center, half_w, half_d, height, wall_key, "glass_window", "trim_stone",
		3.6, true, 3.1 + float(seed % 3) * 0.25, 2.7)
	add_storefront(center, half_w, half_d, facing, 3.6, 2)
	# Only part of the street gets balconies (and some get a deep veranda), so
	# the residential row does not read as one copied module.
	if detail and seed % 3 != 0:
		add_balconies(center, half_w, half_d, height, facing)
	_builder("trim_stone").add_box(Transform3D(Basis(), center + Vector3(0, height + 0.35, 0)),
		Vector3(half_w * 2.2, 0.7, half_d * 2.2), TILE_TRIM)
	add_roofscape(center, half_w, half_d, height + 0.7, 2, detail)


# --- commit ------------------------------------------------------------------

## Commits every material family into one mesh. Returns a small report so the
## generator (and tests) can assert draw-call and triangle budgets.
func flush(parent: Node3D, shadow_casters: bool = true) -> Dictionary:
	var meshes := 0
	var triangles := 0
	var per_key: Dictionary = {}
	for key: String in _builders.keys():
		var builder: EnvironmentMesh = _builders[key]
		if builder.is_empty():
			continue
		var instance := builder.commit(parent, "Kit_" + key, material(key))
		if instance == null:
			continue
		# Glazing is a thin shell: letting it cast shadows makes every pane
		# self-shadow along its triangle split (diagonal acne on towers).
		var casts := shadow_casters and not key.begins_with("glass")
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		meshes += 1
		var tris := builder.triangle_count()
		triangles += tris
		per_key[key] = tris
	return {"meshes": meshes, "triangles": triangles, "per_material": per_key}


func stats() -> Dictionary:
	var triangles := 0
	for key: String in _builders.keys():
		triangles += (_builders[key] as EnvironmentMesh).triangle_count()
	return {"families": _builders.size(), "triangles": triangles}


func _glass_texture(base: Color, warm_lit: Color, seed_offset: int) -> ImageTexture:
	var cache_key := "glass_%s_%d" % [base.to_html(false), seed_offset]
	if _textures.has(cache_key):
		return _textures[cache_key]
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001 + seed_offset
	for py in 64:
		var grad := float(py) / 64.0
		for px in 64:
			var col := base.lerp(Color(0.55, 0.66, 0.76), (1.0 - grad) * 0.45)
			var cell_x := px / 16
			var cell_y := py / 16
			var in_frame := (px % 16 == 0) or (py % 16 == 0)
			if in_frame:
				col = col * 0.55
			elif ((cell_x * 7 + cell_y * 13 + seed_offset) % 5) == 0:
				col = col.lerp(warm_lit, 0.62)
			img.set_pixel(px, py, col)
	var tex := ImageTexture.create_from_image(img)
	_textures[cache_key] = tex
	return tex
