class_name VehicleEffects
extends Node3D

## Gate 2 tyre and exhaust effects: rear-wheel smoke, nitro flames, brake light
## state and persistent skid marks. All effects are GPUParticles3D or a single
## ImmediateMesh, with no textures, no screen-space work and no per-frame
## allocation of nodes.

const SMOKE_AMOUNT := 24
const FLAME_AMOUNT := 14

var skid_marks: SkidMarks
var _smoke: Array[GPUParticles3D] = []
var _flames: Array[GPUParticles3D] = []
var _visual: StylizedVehicle
var _smoke_was_emitting := false
var _soft_disc: GradientTexture2D


func setup(visual: StylizedVehicle) -> void:
	_visual = visual
	if _visual == null:
		return
	for index in 2:
		var smoke := _make_smoke(_visual.rear_wheel_world(index))
		add_child(smoke)
		smoke.position = to_local(_visual.rear_wheel_world(index))
		_smoke.append(smoke)
	for point: Vector3 in _visual.exhaust_points:
		var flame := _make_flame()
		flame.position = point
		add_child(flame)
		_flames.append(flame)
	skid_marks = SkidMarks.new()
	skid_marks.name = "SkidMarks"
	var host := get_tree().current_scene
	if host == null:
		host = get_parent()
	if host != null:
		host.add_child(skid_marks)


## A 64x64 radial alpha ramp generated once and shared by every particle
## material. Un-textured quads read as hard white squares; this makes smoke and
## flames soft puffs for one small texture and no extra draw pass.
func _particle_texture() -> GradientTexture2D:
	if _soft_disc != null:
		return _soft_disc
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	_soft_disc = texture
	return _soft_disc


func _make_smoke(world_position: Vector3) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "TyreSmoke"
	particles.amount = SMOKE_AMOUNT
	particles.lifetime = 0.9
	particles.local_coords = false
	particles.emitting = false
	particles.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 5.0, 8.0))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ParticleProcessMaterial.new()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	material.emission_sphere_radius = 0.22
	material.direction = Vector3(0.0, 0.8, 0.0)
	material.spread = 55.0
	material.initial_velocity_min = 0.35
	material.initial_velocity_max = 1.5
	material.gravity = Vector3(0.0, 1.2, 0.0)
	material.damping_min = 1.2
	material.damping_max = 2.4
	material.scale_min = 0.45
	material.scale_max = 1.15
	material.color = Color(0.86, 0.86, 0.88, 0.42)
	particles.process_material = material
	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 1.1)
	particles.draw_pass_1 = quad
	var smoke_material := StandardMaterial3D.new()
	smoke_material.albedo_color = Color(0.92, 0.92, 0.94, 0.4)
	smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smoke_material.vertex_color_use_as_albedo = true
	smoke_material.albedo_texture = _particle_texture()
	particles.material_override = smoke_material
	particles.position = world_position + Vector3(0.0, 0.08, 0.0)
	return particles


func _make_flame() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "NitroFlame"
	particles.amount = FLAME_AMOUNT
	particles.lifetime = 0.22
	particles.local_coords = false
	particles.emitting = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ParticleProcessMaterial.new()
	material.direction = Vector3(0.0, 0.0, 1.0)
	material.spread = 12.0
	material.initial_velocity_min = 2.2
	material.initial_velocity_max = 4.6
	material.gravity = Vector3(0.0, 0.4, 0.0)
	material.scale_min = 0.35
	material.scale_max = 0.7
	material.color = Color(0.35, 0.65, 1.0, 0.9)
	particles.process_material = material
	var quad := QuadMesh.new()
	quad.size = Vector2(0.34, 0.34)
	particles.draw_pass_1 = quad
	var flame_material := StandardMaterial3D.new()
	flame_material.albedo_color = Color(0.55, 0.78, 1.0, 0.85)
	flame_material.emission_enabled = true
	flame_material.emission = Color(0.3, 0.6, 1.0)
	flame_material.emission_energy_multiplier = 3.5
	flame_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flame_material.vertex_color_use_as_albedo = true
	flame_material.albedo_texture = _particle_texture()
	particles.material_override = flame_material
	return particles


func update_effects(
	slip_deg: float,
	speed_mps: float,
	grounded: bool,
	handbrake: bool,
	boost_active: bool,
	braking: bool,
	wheelspin: float,
) -> void:
	var slipping := grounded and speed_mps > 7.0 and (absf(slip_deg) > 12.0 or wheelspin > 0.55)
	var smoke_on := slipping or (handbrake and grounded and speed_mps > 6.0)
	if _smoke_was_emitting != smoke_on:
		_smoke_was_emitting = smoke_on
		for particles: GPUParticles3D in _smoke:
			particles.emitting = smoke_on
	for particles: GPUParticles3D in _flames:
		particles.emitting = boost_active
	if _visual != null:
		_visual.set_brake_lights(braking or handbrake)
	if skid_marks != null and _visual != null:
		var marking := grounded and speed_mps > 5.0 and (absf(slip_deg) > 15.0 or wheelspin > 0.6 or (handbrake and speed_mps > 7.0))
		skid_marks.record(0, _visual.rear_wheel_world(0), marking)
		skid_marks.record(1, _visual.rear_wheel_world(1), marking)


func clear() -> void:
	if skid_marks != null:
		skid_marks.clear_marks()
	for particles: GPUParticles3D in _smoke:
		particles.emitting = false
	for particles: GPUParticles3D in _flames:
		particles.emitting = false
