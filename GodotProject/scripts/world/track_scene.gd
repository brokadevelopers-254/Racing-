extends Node3D

## Nairobi CBD scene orchestrator: validates data, builds the greybox city,
## spawns the player, wires gates/camera/HUD/race manager. Owns no physics rules.

const PLAYER_CAR_SCENE := preload("res://scenes/vehicles/player_car.tscn")
const AI_CAR_SCENE := preload("res://scenes/vehicles/ai_car.tscn")
const FALL_RECOVERY_Y := -25.0

@onready var camera_rig: VehicleCameraRig = $CameraRig
@onready var hud: HudController = $HUD
@onready var race_manager: RaceManager = $RaceManager
@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $Sun

var loader := TrackDataLoader.new()
var city := CityGenerator.new()
var car: ArcadeVehicleController
var _audio: VehicleAudio
var _was_boosting: bool = false
var _rivals: Array[RivalController] = []
var _traffic: TrafficManager
var _pedestrians: PedestrianManager


func _ready() -> void:
	if not loader.load_all():
		push_error("Nairobi track data failed validation; race scene not started.")
		return

	# Apply the saved Low/Medium/High profile before the world is built so prop
	# shadows and view distances are chosen once, not toggled per frame.
	if GraphicsProfile != null:
		GraphicsProfile.apply(SettingsManager.graphics_quality())

	# Golden hour is the Gate 2.6 house look: warm key light, cool sky fill,
	# readable shadows. The preset only touches light/sky, never geometry.
	EnvironmentProfile.apply(world_environment.environment, sun, EnvironmentProfile.DEFAULT)

	add_child(city)
	city.set_quality(GraphicsProfile.prop_view_distance() if GraphicsProfile != null else 320.0,
		GraphicsProfile.prop_shadows_enabled() if GraphicsProfile != null else true)
	var gates := city.generate(loader.track)
	if gates.is_empty():
		push_error("No checkpoint gates were generated.")
		return

	car = PLAYER_CAR_SCENE.instantiate()
	car.set_config(loader.find_vehicle(SettingsManager.selected_vehicle()))
	add_child(car)
	car.global_position = loader.spawn_position() + Vector3.UP * 0.4
	car.rotation.y = -loader.spawn_heading()
	# The garage's paint choice is the paint that races.
	var paint_choice := SettingsManager.paint_index(str(car.config.id)) if car.config != null else 0
	if paint_choice > 0 and car.visual != null and car.config != null:
		var paint := VehicleArt.paint_color(str(car.config.id), paint_choice)
		if paint.a > 0.01:
			car.visual.set_paint_color(paint)

	_audio = VehicleAudio.new()
	_audio.name = "VehicleAudio"
	_audio.vehicle_id = str(car.config.id) if car.config != null else "rally"
	car.add_child(_audio)
	car.telemetry_changed.connect(_on_telemetry)
	car.impacted.connect(_on_impacted)
	race_manager.countdown_changed.connect(_on_countdown)
	race_manager.race_started.connect(_on_race_started)
	race_manager.lap_completed.connect(_on_lap_completed)
	# Race policy: leave the menu bed behind, take the city hum into gameplay.
	AudioManager.play_race_music()
	AudioManager.start_ambience("res://assets/audio/ambience/city_nairobi.ogg", -15.0)

	camera_rig.set_target(car)
	race_manager.session_mode = GameManager.session_mode
	race_manager.setup(loader.track, car, gates)
	_spawn_competitors_and_traffic()
	hud.bind(car, race_manager, _rivals)
	hud.release_controls()


func _physics_process(_delta: float) -> void:
	if car != null and car.global_position.y < FALL_RECOVERY_Y:
		recover_vehicle()


## Leaving the race (menu, restart, results -> garage) must not leave the city
## bed running underneath the menu: the ambience player is an autoload child and
## would otherwise outlive this scene.
func _exit_tree() -> void:
	AudioManager.stop_ambience()


func recover_vehicle() -> void:
	if car == null:
		return
	var gates: Array = loader.checkpoint_gates()
	var target := loader.spawn_position()
	if not gates.is_empty():
		var gate: Dictionary = gates[0]
		target = Vector3(float(gate.get("x", 0.0)), 0.0, float(gate.get("z", 0.0)))
	car.recover_to_track(loader.track, target)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if GameManager.current_state() == GameState.State.PAUSED:
			GameManager.resume_game()
		else:
			hud.release_controls()
			GameManager.pause_game()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("camera_next"):
		camera_rig.next_mode()
	elif event.is_action_pressed("recover"):
		recover_vehicle()


func _on_telemetry(telemetry: Dictionary) -> void:
	if _audio == null:
		return
	var boosting := bool(telemetry.get("is_boosting", false))
	_audio.update_engine(
		float(telemetry.get("rpm", 900.0)),
		1.0 if Input.is_action_pressed("accelerate") else 0.0,
		boosting,
	)
	var top_speed := car.config.max_speed_mps if car.config != null else 64.0
	_audio.update_motion(
		float(telemetry.get("speed_kmh", 0.0)) / 3.6,
		float(telemetry.get("slip_deg", 0.0)),
		top_speed,
	)
	if boosting and not _was_boosting:
		_audio.play_nitro()
	_was_boosting = boosting


func _on_impacted(_speed_kmh: float, severity: float) -> void:
	if _audio != null:
		_audio.play_impact(severity)


func _on_countdown(text: String) -> void:
	if text.is_empty():
		return
	var sound := "res://assets/audio/sfx/go_signal.ogg" if text == "GO!" \
		else "res://assets/audio/sfx/countdown_beep.ogg"
	AudioManager.play_sfx(sound, "UI", -6.0)


func _on_race_started() -> void:
	AudioManager.play_ui("confirm")
	for r: RivalController in _rivals:
		r.race_started = true


func _on_lap_completed(_lap_number: int, _lap_time: float) -> void:
	AudioManager.play_sfx("res://assets/audio/sfx/lap_complete.ogg", "UI", -4.0)



func _spawn_competitors_and_traffic() -> void:
	var line: Array = loader.track.get("racing_line", [])
	var spawn_pos := loader.spawn_position()
	var spawn_yaw := loader.spawn_heading()
	var forward := Vector3(sin(spawn_yaw), 0.0, cos(spawn_yaw)).normalized()
	var right := Vector3(forward.z, 0.0, -forward.x).normalized()
	if GameManager.session_mode != &"free_drive" and not line.is_empty():
		var rival_ids := ["nganya", "safari", "rally"]
		var offsets := [
			Vector2(-2.6, 8.0),
			Vector2(2.6, 15.0),
			Vector2(-2.6, 22.0),
		]
		for i in rival_ids.size():
			var r_cfg := loader.find_vehicle(rival_ids[i])
			if r_cfg == null:
				continue
			var rival := AI_CAR_SCENE.instantiate() as RivalController
			rival.name = "Rival_%s" % rival_ids[i]
			rival.lane_bias = -0.18 if i % 2 == 0 else 0.18
			rival.speed_scale = 0.88 + float(i) * 0.04
			add_child(rival)
			var grid_pos: Vector3 = spawn_pos + right * offsets[i].x + forward * offsets[i].y + Vector3.UP * 0.25
			rival.setup(line, grid_pos, spawn_yaw, r_cfg)
			var body := rival.get_node_or_null("Body")
			if body != null:
				body.visible = false
			var visual := StylizedVehicle.new()
			visual.build(r_cfg)
			var rival_paint := VehicleArt.paint_color(rival_ids[i], 1)
			if rival_paint.a > 0.01:
				visual.set_paint_color(rival_paint)
			rival.add_child(visual)
			_rivals.append(rival)
	_traffic = TrafficManager.new()
	_traffic.name = "TrafficManager"
	add_child(_traffic)
	_traffic.setup(loader.track, car)
	_pedestrians = PedestrianManager.new()
	_pedestrians.name = "PedestrianManager"
	add_child(_pedestrians)
	_pedestrians.setup(car)
