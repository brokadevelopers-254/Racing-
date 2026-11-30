extends Node

## Offline render harness for Gate 2.5.1 visual acceptance.
##
## Runs the real project (autoloads, settings, save data, Mobile renderer) and
## saves PNG frames straight out of the Godot viewport, so acceptance evidence
## is renderer output rather than the CPU geometry previews under
## Documentation/Gate25/previews.
##
## Usage:
##   godot --path GodotProject res://tools/render/render_capture.tscn -- \
##       --scene=res://scenes/menus/main_menu.tscn --out=/tmp/shots/menu.png \
##       --size=1280x720 --frames=45 [--vehicle=nganya] [--paint=1]
##       [--orbit=0.7] [--camera=detail|hero|far] [--settle=0]
##
## Extra options:
##   --shots=3 --interval=30   save `out` with _0/_1/_2 suffixes every N frames
##   --drive                   hold accelerate for the whole capture (race scene)
##   --steer                   steer right then left across a multi-shot capture
##   --look=<x,y,z>            aim the active 3D camera at a world point
##   --camera_pos=<x,y,z>      place the active 3D camera at a world point
##   --hide_hud                hide CanvasLayer nodes before capture

var _out := "user://capture.png"
var _scene_path := ""
var _frames := 40
var _interval := 30
var _shots := 1
var _size := Vector2i(1280, 720)
var _vehicle := ""
var _paint := -1
var _orbit := INF
var _camera_preset := ""
var _drive := false
var _steer := false
var _hide_hud := false
var _camera_pos := Vector3.ZERO
var _look := Vector3.ZERO
var _has_camera_pos := false
var _has_look := false
var _lod := -1
var _warp := 1.0
var _crop := Rect2i()
var _instance: Node


func _ready() -> void:
	_parse_args()
	get_window().size = _size
	if not _vehicle.is_empty():
		SettingsManager.set_selected_vehicle(_vehicle)
	if _scene_path.is_empty():
		push_error("render_capture: --scene is required")
		get_tree().quit(2)
		return
	var packed := load(_scene_path) as PackedScene
	if packed == null:
		push_error("render_capture: cannot load %s" % _scene_path)
		get_tree().quit(3)
		return
	_instance = packed.instantiate()
	add_child(_instance)
	await get_tree().process_frame
	await get_tree().process_frame
	_apply_overrides()
	if _drive:
		Input.action_press("accelerate")
	if _steer:
		# Gameplay evidence: an actual steering input, not a camera-only flyby.
		Input.action_press("steer_right")
	await _capture_sequence()
	if _drive:
		Input.action_release("accelerate")
	if _steer:
		Input.action_release("steer_left")
		Input.action_release("steer_right")
	get_tree().quit(0)


func _parse_args() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var key := parts[0]
		var value := parts[1] if parts.size() > 1 else ""
		match key:
			"scene":
				_scene_path = value
			"out":
				_out = value
			"frames":
				_frames = int(value)
			"interval":
				_interval = int(value)
			"shots":
				_shots = maxi(1, int(value))
			"vehicle":
				_vehicle = value
			"paint":
				_paint = int(value)
			"orbit":
				_orbit = float(value)
			"camera":
				_camera_preset = value
			"drive":
				_drive = true
			"steer":
				_steer = true
			"hide_hud":
				_hide_hud = true
			"size":
				var dims := value.split("x")
				if dims.size() == 2:
					_size = Vector2i(int(dims[0]), int(dims[1]))
			"camera_pos":
				_camera_pos = _vec(value)
				_has_camera_pos = true
			"look":
				_look = _vec(value)
				_has_look = true
			"lod":
				_lod = int(value)
			"warp":
				_warp = maxf(1.0, float(value))
			"crop":
				var box := value.split(",")
				if box.size() == 4:
					_crop = Rect2i(int(box[0]), int(box[1]), int(box[2]), int(box[3]))


func _vec(text: String) -> Vector3:
	var parts := text.split(",")
	if parts.size() != 3:
		return Vector3.ZERO
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


func _apply_overrides() -> void:
	# A fixed camera position must stop the stage's own orbit/spin, otherwise the
	# turntable drifts under the requested shot.
	if _has_camera_pos:
		var stage := _find_vehicle_stage(_instance)
		if stage != null:
			stage.auto_spin = false
			stage.camera_orbit = false
	if _hide_hud:
		for layer: Node in _instance.find_children("*", "CanvasLayer", true, false):
			(layer as CanvasLayer).visible = false
	if not _camera_preset.is_empty():
		var stage := _find_vehicle_stage(_instance)
		if stage != null:
			stage.set_camera_preset(_camera_preset)
	if not is_inf(_orbit):
		var stage := _find_vehicle_stage(_instance)
		if stage != null:
			stage.orbit_by(_orbit)
	if _paint >= 0:
		var stage := _find_vehicle_stage(_instance)
		if stage != null:
			var vehicle_id := _vehicle if not _vehicle.is_empty() else SettingsManager.selected_vehicle()
			var paint := VehicleArt.paint_color(vehicle_id, _paint)
			if paint.a > 0.01:
				stage.set_paint(paint)
	_place_camera()
	if _lod >= 0:
		var stage := _find_vehicle_stage(_instance)
		if stage != null and stage.vehicle != null:
			stage.auto_spin = false
			stage.vehicle.set_lod(_lod)
			print("render_capture: forced LOD " + str(_lod) + " visible tris " + str(stage.vehicle.visible_triangles))


func _find_vehicle_stage(root: Node) -> VehicleStage:
	for child: Node in root.find_children("*", "Node", true, false):
		if child is VehicleStage:
			return child as VehicleStage
	return null


func _place_camera() -> void:
	var camera := get_viewport().get_camera_3d()
	# World shots (CBD landmark, expressway) have no vehicle stage to pose, so a
	# dedicated camera is created and made current for the capture.
	if camera == null or (_has_camera_pos and _find_vehicle_stage(_instance) == null):
		var free_camera := Camera3D.new()
		free_camera.name = "CaptureCamera"
		free_camera.fov = 55.0
		free_camera.far = 900.0
		add_child(free_camera)
		free_camera.global_position = _camera_pos if _has_camera_pos else Vector3(0, 20, 0)
		free_camera.look_at(_look if _has_look else Vector3.ZERO, Vector3.UP)
		free_camera.make_current()
		return
	if _has_camera_pos:
		camera.global_position = _camera_pos
	if _has_look:
		camera.look_at(_look, Vector3.UP)


## Prints the LOD actually being rendered, so a capture can evidence the
## selection rather than just the existence of three GLB files.
func _log_lod() -> void:
	if _instance == null:
		return
	for node: Node in _instance.find_children("*", "StylizedVehicle", true, false):
		var vehicle := node as StylizedVehicle
		if vehicle == null:
			continue
		var stats := vehicle.visual_stats()
		print("render_capture: lod=%d tris=%d art=%s" % [
			vehicle.active_lod, int(stats.get("triangles", 0)), str(vehicle.art_in_use)])
		return


func _capture_sequence() -> void:
	# Time-scale pre-roll: the race has a three second countdown, which would
	# otherwise cost 180 software-rendered frames before the car moves.
	if _warp > 1.0:
		Engine.time_scale = _warp
	var per_shot := _frames
	for shot in _shots:
		for frame in per_shot:
			if _steer:
				# Hold right through the first half of the run, then left, so the
				# frames show the car changing direction on the road.
				var hold_right := shot < maxi(1, _shots / 2)
				if hold_right:
					Input.action_press("steer_right")
					Input.action_release("steer_left")
				else:
					Input.action_press("steer_left")
					Input.action_release("steer_right")
			await get_tree().process_frame
			if _warp > 1.0 and frame >= 26:
				Engine.time_scale = 1.0
			if _shots > 1 and _interval > 0 and frame % _interval == _interval - 1:
				break
		await RenderingServer.frame_post_draw
		_log_lod()
		var image := get_viewport().get_texture().get_image()
		if _crop.size.x > 0 and _crop.size.y > 0:
			image = image.get_region(_crop)
		var path := _out
		if _shots > 1:
			path = "%s_%d.%s" % [_out.get_basename(), shot, _out.get_extension()]
		var error := image.save_png(path)
		print("render_capture: %s (%dx%d) error=%d" % [path, image.get_width(), image.get_height(), error])
