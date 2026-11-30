extends Node3D

## Gate 2 integration probe. Runs the real PlayerCar through the real physics
## server: acceleration, steering, handbrake drift and recovery, nitro, a wall
## impact, the generated vehicle art and the touch HUD layout. Prints measured
## values so tuning changes are visible in CI logs.
##
## Run: godot --headless --path GodotProject res://tests/vehicle_probe.tscn

const PLAYER_CAR := preload("res://scenes/vehicles/player_car.tscn")
const HUD_SCENE := preload("res://scenes/ui/race_hud.tscn")
const WALL_Z := -62.0
const FPS_TARGETS: Array[int] = [30, 60]

var _checks := 0
var _failures: Array[String] = []
var _car: ArcadeVehicleController
var _impact_fired := false
var _impact_speed := 0.0


func _ready() -> void:
	Engine.max_fps = 60
	await _run()
	print("")
	print("vehicle probe: %d checks, %d failed" % [_checks, _failures.size()])
	for failure: String in _failures:
		printerr("  FAIL  %s" % failure)
	get_tree().quit(0 if _failures.is_empty() and _checks > 0 else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("  FAIL  %s" % message)


func _run() -> void:
	_build_world()
	var stats := _build_car()
	await _frames(10)

	_check(stats.get("body_meshes", 0) >= 4, "vehicle art has body, cabin and detail meshes (%d)" % int(stats.get("body_meshes", 0)))
	_check(int(stats.get("triangles", 0)) > 300 and int(stats.get("triangles", 0)) < 12000, "vehicle art triangle budget is sane (%d tris)" % int(stats.get("triangles", 0)))
	_check(int(stats.get("wheels", 0)) == 4, "four animated wheels are built")
	_check(int(stats.get("headlights", 0)) == 2, "two headlights are built")
	_check(stats.get("has_smoke", false), "tyre smoke emitters exist")
	_check(stats.get("has_nitro_flames", false), "nitro exhaust emitters exist")
	_check(stats.get("has_skid_marks", false), "skid mark layer exists")
	_check(stats.get("paint_clearcoat", false), "paint uses the Mobile-safe clearcoat material")
	var bounds: Dictionary = stats.get("bounds", {})
	_check(float(bounds.get("min_y", -1.0)) >= -0.02, "no car geometry sinks below the road (min y=%.3f)" % float(bounds.get("min_y", 0.0)))
	_check(float(bounds.get("wheel_outer", 0.0)) >= float(bounds.get("body_half_width", 0.0)) - 0.06, "wheels sit at the body edge instead of inside it (wheel %.2f vs body %.2f)" % [
		float(bounds.get("wheel_outer", 0.0)), float(bounds.get("body_half_width", 0.0)),
	])
	_check(stats.get("mesh_materials", 0) >= 4, "vehicle uses multiple materials (%d)" % int(stats.get("mesh_materials", 0)))

	await _acceleration_test()
	await _steering_test()
	await _drift_test()
	await _nitro_test()
	await _collision_test()
	await _camera_test()
	await _layout_test()
	_settings_test()
	_report_performance()


func _build_world() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.name = "ProbeFloor"
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(500.0, 1.0, 500.0)
	var floor_collision := CollisionShape3D.new()
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)

	var wall := StaticBody3D.new()
	wall.name = "ProbeWall"
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(40.0, 8.0, 2.0)
	var wall_collision := CollisionShape3D.new()
	wall_collision.shape = wall_shape
	wall.add_child(wall_collision)
	wall.position = Vector3(0.0, 3.0, WALL_Z)
	add_child(wall)


func _build_car() -> Dictionary:
	var data := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var config := VehicleConfig.from_dictionary((data.get("vehicles", []) as Array)[0])
	_car = PLAYER_CAR.instantiate()
	_car.set_config(config)
	add_child(_car)
	_car.global_position = Vector3(0.0, 0.4, 0.0)
	_car.impacted.connect(func(_speed: float, _severity: float) -> void:
		_impact_fired = true
		_impact_speed = _speed)

	var body_meshes := 0
	var triangles := 0
	var materials: Dictionary = {}
	if _car.visual != null:
		for child: Node in _car.visual.body_root.get_children():
			if child is MeshInstance3D:
				body_meshes += 1
				var mesh_instance := child as MeshInstance3D
				var mesh := mesh_instance.mesh
				if mesh != null:
					for surface in mesh.get_surface_count():
						var arrays := mesh.surface_get_arrays(surface)
						if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
															triangles += int((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
				if mesh_instance.material_override != null:
					materials[mesh_instance.material_override.get_instance_id()] = true
	var paint: StandardMaterial3D = _car.visual.paint_material if _car.visual != null else null
	var bounds := _visual_bounds()
	return {
		"body_meshes": body_meshes,
		"triangles": triangles,
		"wheels": _car.visual.wheel_pivots.size() if _car.visual != null else 0,
		"headlights": _car.visual.headlights.size() if _car.visual != null else 0,
		"has_smoke": _car.effects != null and _car.effects.get_child_count() >= 3,
		"has_nitro_flames": _car.effects != null and _car.effects.get_child_count() >= 4,
		"has_skid_marks": _car.effects != null and _car.effects.skid_marks != null,
		"paint_clearcoat": paint != null and paint.clearcoat_enabled,
		"mesh_materials": materials.size(),
		"bounds": bounds,
	}


## World-space bounds of the built car plus the wheel/body relationship, so the
## probe catches buried wheels or geometry under the tarmac.
func _visual_bounds() -> Dictionary:
	var result := {"min_y": 0.0, "body_half_width": 0.0, "wheel_outer": 0.0}
	if _car == null or _car.visual == null:
		return result
	var lowest := INF
	var half_width := 0.0
	for mesh_instance: MeshInstance3D in _car.visual.body_root.find_children("*", "MeshInstance3D", true, false):
		var aabb := mesh_instance.get_aabb()
		var origin := _car.visual.body_root.position + mesh_instance.position
		lowest = minf(lowest, origin.y + aabb.position.y)
		half_width = maxf(half_width, absf(origin.x) + maxf(absf(aabb.position.x), absf(aabb.position.x + aabb.size.x)))
	var width := float(_car.visual._spec.get("wheel_width", 0.3))
	var track := float(_car.visual._spec.get("track_half", 0.9))
	result["min_y"] = 0.0 if lowest == INF else lowest
	result["body_half_width"] = half_width
	result["wheel_outer"] = track + width * 0.5
	return result


func _frames(count: int) -> void:
	for index in count:
		await get_tree().physics_frame


func _reset_car(position: Vector3, heading: float) -> void:
	Input.action_release("accelerate")
	Input.action_release("brake")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	Input.action_release("handbrake")
	Input.action_release("nitro")
	_car.global_position = position
	_car.dynamics.place(position, heading)
	_car.rotation.y = -heading
	_car.velocity = Vector3.ZERO
	_car.nitro.reset()
	_car.drift.reset()
	await _frames(4)


func _acceleration_test() -> void:
	await _reset_car(Vector3(0.0, 0.4, 140.0), 0.0)
	Input.action_press("accelerate")
	await _frames(180)
	var speed := _car.speed_kmh
	var wheel_rotated := false
	if _car.visual != null and _car.visual.wheel_spins.size() > 0:
		wheel_rotated = absf(_car.visual.wheel_spins[0].rotation.x) > 0.5
	Input.action_release("accelerate")
	_check(speed > 70.0, "real physics: 3 s of throttle exceeds 70 km/h (%.1f km/h)" % speed)
	_check(wheel_rotated, "wheels visibly rotate with speed")
	_check(_car.speed_mps > 0.0, "forward speed is positive under throttle")
	await _frames(2)


func _steering_test() -> void:
	await _reset_car(Vector3(0.0, 0.4, 140.0), 0.0)
	Input.action_press("accelerate")
	await _frames(120)
	var heading_before := _car.dynamics.heading_rad
	Input.action_press("steer_right", 1.0)
	await _frames(60)
	var heading_after := _car.dynamics.heading_rad
	Input.action_release("steer_right")
	Input.action_release("accelerate")
	_check(absf(heading_after - heading_before) > 0.08, "steering changes heading in the scene (%.3f rad)" % absf(heading_after - heading_before))
	await _frames(30)


func _drift_test() -> void:
	await _reset_car(Vector3(0.0, 0.4, 120.0), 0.0)
	Input.action_press("accelerate")
	await _frames(150)
	Input.action_press("steer_right", 1.0)
	Input.action_press("handbrake")
	await _frames(70)
	var slip := absf(_car.dynamics.slip_angle_deg)
	var drifting := _car.drift.active or slip > 10.0
	var smoke_on := false
	if _car.effects != null:
		for child: Node in _car.effects.get_children():
			if child is GPUParticles3D and (child as GPUParticles3D).emitting:
				smoke_on = true
	Input.action_release("handbrake")
	Input.action_release("steer_right")
	await _frames(170)
	var recovered_slip := absf(_car.dynamics.slip_angle_deg)
	Input.action_release("accelerate")
	_check(drifting, "handbrake + steer produces a real slide (%.1f deg slip)" % slip)
	_check(smoke_on, "tyre smoke emits during the slide")
	_check(recovered_slip < 18.0, "the car recovers grip without spinning out (%.1f deg)" % recovered_slip)
	await _frames(20)


func _nitro_test() -> void:
	await _reset_car(Vector3(0.0, 0.4, 140.0), 0.0)
	Input.action_press("accelerate")
	await _frames(120)
	var before := _car.speed_mps
	Input.action_press("nitro")
	await _frames(60)
	var active := _car.nitro.is_active()
	var after := _car.speed_mps
	Input.action_release("nitro")
	Input.action_release("accelerate")
	_check(active, "nitro engages from the input action")
	_check(after > before + 0.8, "nitro adds real acceleration (%.1f -> %.1f m/s)" % [before, after])
	_check(absf(_car.dynamics.slip_angle_deg) < 25.0, "nitro does not destabilise the car (%.1f deg slip)" % absf(_car.dynamics.slip_angle_deg))
	await _frames(20)


func _collision_test() -> void:
	await _reset_car(Vector3(0.0, 0.4, WALL_Z + 26.0), 0.0)
	Input.action_press("accelerate")
	for frame in 200:
		await get_tree().physics_frame
		if _impact_fired:
			break
	Input.action_release("accelerate")
	var speed_after := _car.speed_kmh
	_check(_impact_fired, "driving into a wall raises the impact signal")
	_check(speed_after < 40.0, "the wall impact removes speed (%.1f km/h after)" % speed_after)
	await _frames(20)


func _camera_test() -> void:
	var camera := VehicleCameraRig.new()
	camera.name = "ProbeCamera"
	add_child(camera)
	await _reset_car(Vector3(0.0, 0.4, 40.0), 0.0)
	camera.set_target(_car)
	await _frames(40)
	var distance := camera.global_position.distance_to(_car.global_position)
	_check(distance > 3.0 and distance < 12.0, "chase camera settles at a sane boom length (%.1f m)" % distance)
	_check(camera.global_position.y > 0.3, "chase camera stays above the ground (y=%.2f)" % camera.global_position.y)
	# Park facing away from the wall so the boom would sit inside it; the camera
	# must pull in rather than clip through.
	await _reset_car(Vector3(0.0, 0.4, WALL_Z + 4.0), PI)
	await _frames(45)
	var clipped := camera.global_position.distance_to(_car.global_position)
	_check(clipped < 7.2, "camera boom shortens instead of clipping into a wall (%.1f m)" % clipped)
	_check(camera.global_position.y > 0.3, "clipped camera stays above the ground")
	camera.queue_free()
	await _frames(2)


func _layout_test() -> void:
	var hud := HUD_SCENE.instantiate()
	add_child(hud)
	await _frames(2)
	var controls: MobileControls = hud.get_node("%MobileControls")
	controls._layout()
	var rects := controls.control_rects()
	_check(rects.size() == 4, "accelerator, brake, nitro and handbrake have touch targets")
	var view := get_viewport().get_visible_rect().size
	var bounds := Rect2(Vector2.ZERO, view)
	for action: String in rects.keys():
		var rect: Rect2 = rects[action]
		_check(rect.size.x >= 60.0 and rect.size.y >= 60.0, "%s target is at least 60 px (%.0f)" % [action, rect.size.x])
		_check(bounds.grow(2.0).encloses(rect), "%s target fits on screen" % action)

	var accel_rect: Rect2 = rects["accelerate"]
	var brake_rect: Rect2 = rects["brake"]
	controls._press(11, accel_rect.get_center())
	controls._press(12, brake_rect.get_center())
	var both := Input.is_action_pressed("accelerate") and Input.is_action_pressed("brake")
	controls._press(13, Vector2(view.x * 0.12, view.y * 0.8))
	var steering := Input.is_action_pressed("steer_left") and controls.steer_value() < -0.05
	controls._release(11)
	controls._release(12)
	controls._release(13)
	var released := not Input.is_action_pressed("accelerate") and not Input.is_action_pressed("steer_left")
	_check(both, "multi-touch: accelerator and brake are held simultaneously")
	_check(steering, "multi-touch: steering is analog and independent of the pedals")
	_check(released, "releasing fingers releases every action")
	controls.release_all()
	hud.queue_free()
	await _frames(2)


func _settings_test() -> void:
	SettingsManager.set_fps_target(30)
	_check_equal_int(Engine.max_fps, 30, "FPS target setting selects 30 FPS")
	SettingsManager.set_fps_target(60)
	_check_equal_int(Engine.max_fps, 60, "FPS target setting selects 60 FPS")
	_check_equal_int(int(SaveManager.setting("target_fps", 0)), 60, "FPS target persists in the save")
	_check(SettingsManager.fps_target() == 60, "settings manager reports the saved FPS target")


func _check_equal_int(actual: int, expected: int, message: String) -> void:
	_check(actual == expected, "%s (got %d, want %d)" % [message, actual, expected])


func _report_performance() -> void:
	var memory_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("  measured: %.1f MB static memory, %d draw calls (headless renderer)" % [memory_mb, draw_calls])
	print("  fps targets configured: %d, %d (device measurement still required)" % [FPS_TARGETS[0], FPS_TARGETS[1]])
