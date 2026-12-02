class_name VehicleStage
extends SubViewportContainer

## Reusable 3D vehicle stage used by the garage showroom and the main-menu hero
## background. It renders a real StylizedVehicle (the same GLB art the race
## uses, not a picture) into its own SubViewport with a studio rig:
##
##   * a soft three-point light setup with one shadow-casting key light,
##   * a glossy turntable disc on a dark cyclorama floor,
##   * a slowly orbiting camera and a continuous vehicle turntable,
##   * drag-to-orbit and pinch-free manual zoom for touch screens.
##
## The stage never touches gameplay: it only builds and poses a copy of the
## vehicle visual, so the handling model and save data stay untouched.

const CAMERA_HERO := Vector3(4.4, 2.35, 6.9)
const CAMERA_DETAIL := Vector3(3.1, 1.55, 4.4)
const LOOK_AT := Vector3(0.0, 0.72, 0.0)

@export var auto_spin: bool = true
@export var spin_speed: float = 0.32
@export var camera_orbit: bool = true

var viewport: SubViewport
var stage_root: Node3D
var turntable: Node3D
var camera: Camera3D
var key_light: DirectionalLight3D
var vehicle: StylizedVehicle

var _yaw: float = -0.5
var _orbit_time: float = 0.0
var _radius: float = 8.1
var _lift: float = 2.35
var _drag_active: bool = false
var _last_pointer: Vector2 = Vector2.ZERO
var _paint: Color = Color(0, 0, 0, 0)
var _pending_config: VehicleConfig


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_viewport()
	if _pending_config != null:
		_apply_vehicle(_pending_config)


func _build_viewport() -> void:
	viewport = SubViewport.new()
	viewport.name = "StageViewport"
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.msaa_3d = Viewport.MSAA_4X if GraphicsProfile.current_quality == "high" else Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.size = Vector2i(960, 540)
	add_child(viewport)

	stage_root = Node3D.new()
	stage_root.name = "Stage"
	viewport.add_child(stage_root)

	var world := WorldEnvironment.new()
	world.name = "StudioEnvironment"
	world.environment = _make_environment()
	stage_root.add_child(world)

	key_light = DirectionalLight3D.new()
	key_light.name = "KeyLight"
	# Key comes from the camera's front-quarter, not from behind the car: the old
	# yaw lit the far side and left the showroom face in shadow.
	key_light.rotation_degrees = Vector3(-46.0, 138.0, 0.0)
	key_light.light_color = Color(1.0, 0.95, 0.88)
	key_light.light_energy = 1.45
	key_light.shadow_enabled = true
	key_light.directional_shadow_max_distance = 20.0
	# The aero and livery panels sit a few millimetres off the body; without a
	# generous normal bias they shadow-acne into black shards on the bonnet.
	key_light.shadow_bias = 0.04
	key_light.shadow_normal_bias = 2.0
	stage_root.add_child(key_light)

	var rim := SpotLight3D.new()
	rim.name = "RimLight"
	rim.position = Vector3(-4.2, 3.6, -5.4)
	rim.light_color = Color(0.42, 0.72, 1.0)
	rim.light_energy = 18.0
	rim.spot_range = 16.0
	rim.spot_angle = 42.0
	stage_root.add_child(rim)

	var fill := OmniLight3D.new()
	fill.name = "FillLight"
	fill.position = Vector3(5.2, 2.6, -3.0)
	fill.light_color = Color(1.0, 0.72, 0.46)
	fill.light_energy = 2.4
	fill.omni_range = 14.0
	stage_root.add_child(fill)

	var floor_disc := CylinderMesh.new()
	floor_disc.top_radius = 6.4
	floor_disc.bottom_radius = 6.4
	floor_disc.height = 0.16
	floor_disc.radial_segments = 48
	var floor_instance := MeshInstance3D.new()
	floor_instance.name = "TurntableDisc"
	floor_instance.mesh = floor_disc
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.055, 0.06, 0.07)
	floor_material.roughness = 0.12
	floor_material.metallic = 0.5
	floor_instance.material_override = floor_material
	floor_instance.position = Vector3(0.0, -0.09, 0.0)
	stage_root.add_child(floor_instance)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 6.3
	ring_mesh.outer_radius = 6.45
	ring_mesh.rings = 64
	ring_mesh.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.name = "TurntableRing"
	ring.mesh = ring_mesh
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = Color(1.0, 0.45, 0.12)
	ring_material.emission_enabled = true
	ring_material.emission = Color(1.0, 0.42, 0.1)
	ring_material.emission_energy_multiplier = 1.6
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = ring_material
	ring.position = Vector3(0.0, 0.02, 0.0)
	stage_root.add_child(ring)

	# Dark cyclorama drum around the whole stage. A flat wall behind the car would
	# block the wide "far" camera that the LOD check needs, so the backdrop is a
	# large inward-facing cylinder the camera always sits inside of.
	var backdrop := CylinderMesh.new()
	backdrop.top_radius = 34.0
	backdrop.bottom_radius = 34.0
	backdrop.height = 22.0
	backdrop.radial_segments = 48
	backdrop.cap_top = false
	backdrop.cap_bottom = false
	var backdrop_instance := MeshInstance3D.new()
	backdrop_instance.name = "Cyclorama"
	backdrop_instance.mesh = backdrop
	var backdrop_material := StandardMaterial3D.new()
	backdrop_material.albedo_color = Color(0.055, 0.045, 0.058, 0.0)
	backdrop_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	backdrop_material.roughness = 1.0
	backdrop_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	backdrop_instance.material_override = backdrop_material
	backdrop_instance.position = Vector3(0.0, 5.0, 0.0)
	stage_root.add_child(backdrop_instance)

	turntable = Node3D.new()
	turntable.name = "Turntable"
	stage_root.add_child(turntable)

	_build_nairobi_skyline()
	var dash_mat := StandardMaterial3D.new()
	dash_mat.albedo_color = Color(0.98, 0.80, 0.08)
	dash_mat.emission_enabled = true
	dash_mat.emission = Color(0.98, 0.72, 0.10)
	dash_mat.emission_energy_multiplier = 0.65
	for d_i in 5:
		var dash := MeshInstance3D.new()
		dash.name = "RoadDash%d" % d_i
		var dm := BoxMesh.new()
		dm.size = Vector3(0.22, 0.02, 1.35)
		dash.mesh = dm
		dash.material_override = dash_mat
		dash.position = Vector3(-4.2, 0.01, -4.4 + float(d_i) * 2.2)
		stage_root.add_child(dash)

	camera = Camera3D.new()
	camera.name = "StageCamera"
	camera.fov = 42.0
	camera.near = 0.1
	camera.far = 80.0
	camera.position = CAMERA_HERO
	stage_root.add_child(camera)
	camera.look_at_from_position(CAMERA_HERO, LOOK_AT)


func _make_environment() -> Environment:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.06, 0.08, 0.16)
	sky_material.sky_horizon_color = Color(0.72, 0.34, 0.16)
	sky_material.ground_bottom_color = Color(0.03, 0.03, 0.04)
	sky_material.ground_horizon_color = Color(0.32, 0.16, 0.10)
	sky_material.sun_angle_max = 6.0
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.background_color = Color(0.045, 0.038, 0.048)
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.42, 0.48, 0.58)
	environment.ambient_light_energy = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.32
	environment.glow_bloom = 0.12
	environment.glow_hdr_threshold = 1.15
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.06, 0.07, 0.09)
	environment.fog_density = 0.012
	return environment


## Swaps the displayed vehicle. Safe to call before the stage is in the tree.
func show_vehicle(config: VehicleConfig, paint: Color = Color(0, 0, 0, 0)) -> void:
	_pending_config = config
	_paint = paint
	if config == null:
		_clear_vehicle()
		return
	if turntable == null:
		return
	_apply_vehicle(config)


func _apply_vehicle(config: VehicleConfig) -> void:
	_clear_vehicle()
	vehicle = StylizedVehicle.new()
	vehicle.name = "StageVehicle"
	turntable.add_child(vehicle)
	vehicle.build(config)
	if _paint.a > 0.01:
		vehicle.set_paint_color(_paint)
	for index in 4:
		vehicle.set_wheel_state(index, 0.0, 0.0, 0.0)


func _clear_vehicle() -> void:
	if vehicle != null and is_instance_valid(vehicle):
		vehicle.queue_free()
	vehicle = null


func set_paint(color: Color) -> void:
	_paint = color
	if vehicle != null:
		vehicle.set_paint_color(color)


func set_camera_preset(preset: String) -> void:
	if camera == null:
		return
	# Distances are chosen from the car's bounding sphere (~2.6 m) against the
	# 42-degree vertical FOV: closer than ~7.1 m the roof and shadow are cropped.
	_radius = 8.6 if preset == "detail" else 11.2
	_lift = 1.8 if preset == "detail" else 2.7
	# The main menu draws its text column over the left ~45% of the screen, so
	# the hero camera shifts the frustum right instead of parking the car behind
	# the buttons.
	camera.h_offset = -3.4 if preset == "menu" else 0.0
	if preset == "menu":
		_radius = 12.6
		_lift = 2.9
	# "far" is the LOD evidence shot: past 26 m the car must swap to its LOD1
	# mesh, which is what the garage stage shows here.
	if preset == "far":
		_radius = 30.0
		_lift = 7.5
	camera_orbit = true


func orbit_by(radians: float) -> void:
	_yaw += radians
	if turntable != null:
		turntable.rotation.y = _yaw


func _process(delta: float) -> void:
	if turntable == null or camera == null:
		return
	if auto_spin:
		_yaw += spin_speed * delta
		turntable.rotation.y = _yaw
	if camera_orbit:
		# Slow cinematic drift: a few degrees of parallax keeps the hero shot alive
		# without ever losing the three-quarter view of the car.
		_orbit_time += delta
		var lift := _lift + sin(_orbit_time * 0.35) * 0.28
		var angle := -0.86 + sin(_orbit_time * 0.22) * 0.16
		camera.position = Vector3(cos(angle) * _radius, lift, sin(angle) * _radius)
		camera.look_at(LOOK_AT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			_drag_active = button.pressed
			_last_pointer = button.position
			accept_event()
	elif event is InputEventMouseMotion and _drag_active:
		var motion := event as InputEventMouseMotion
		orbit_by(-(motion.position.x - _last_pointer.x) * 0.01)
		_last_pointer = motion.position
		accept_event()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		_drag_active = touch.pressed
		_last_pointer = touch.position
		accept_event()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		orbit_by(-(drag.position.x - _last_pointer.x) * 0.01)
		_last_pointer = drag.position
		accept_event()


## Snapshot used by the automated stage test.
func stage_stats() -> Dictionary:
	return {
		"has_vehicle": vehicle != null and vehicle.art_in_use,
		"triangles": vehicle.visual_stats().get("triangles", 0) if vehicle != null else 0,
		"materials": vehicle.visual_stats().get("materials", 0) if vehicle != null else 0,
		"viewport_size": viewport.size if viewport != null else Vector2i.ZERO,
		"lights": stage_root.get_child_count() if stage_root != null else 0,
		"yaw": _yaw,
	}


func _build_nairobi_skyline() -> void:
	var skyline := Node3D.new()
	skyline.name = "NairobiSkyline"
	stage_root.add_child(skyline)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.075, 0.095)
	mat.emission_enabled = true
	mat.emission = Color(0.95, 0.52, 0.18)
	mat.emission_energy_multiplier = 0.45
	mat.roughness = 0.9
	# KICC cylindrical tower + crown
	var kicc := MeshInstance3D.new()
	var kicc_mesh := CylinderMesh.new()
	kicc_mesh.top_radius = 1.4
	kicc_mesh.bottom_radius = 1.4
	kicc_mesh.height = 11.5
	kicc.mesh = kicc_mesh
	kicc.material_override = mat
	kicc.position = Vector3(-16.0, 5.2, -18.0)
	skyline.add_child(kicc)
	var crown := MeshInstance3D.new()
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 2.0
	crown_mesh.bottom_radius = 1.2
	crown_mesh.height = 1.2
	crown.mesh = crown_mesh
	crown.material_override = mat
	crown.position = Vector3(-16.0, 11.4, -18.0)
	skyline.add_child(crown)
	# Times Tower & GTC towers silhouette ring
	var towers := [
		[Vector3(-9.0, 6.8, -22.0), Vector3(2.4, 14.0, 2.4)],
		[Vector3(-2.5, 4.5, -24.0), Vector3(3.2, 9.2, 2.8)],
		[Vector3(6.5, 7.6, -21.0), Vector3(2.8, 15.5, 2.8)],
		[Vector3(12.5, 5.4, -19.0), Vector3(3.0, 11.0, 2.6)],
		[Vector3(18.0, 4.2, -15.0), Vector3(3.4, 8.6, 3.0)],
	]
	for t: Array in towers:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = t[1]
		b.mesh = bm
		b.material_override = mat
		b.position = t[0]
		skyline.add_child(b)


func set_orbit_angle(yaw_rad: float, lift: float = 2.0) -> void:
	_yaw = yaw_rad
	_lift = lift
