extends Node3D

## Nairobi CBD scene orchestrator: validates data, builds the greybox city,
## spawns the player, wires gates/camera/HUD/race manager. Owns no physics rules.

const PLAYER_CAR_SCENE := preload("res://scenes/vehicles/player_car.tscn")
const FALL_RECOVERY_Y := -25.0

@onready var camera_rig: VehicleCameraRig = $CameraRig
@onready var hud: HudController = $HUD
@onready var race_manager: RaceManager = $RaceManager

var loader := TrackDataLoader.new()
var city := CityGenerator.new()
var car: ArcadeVehicleController
var _audio: VehicleAudio


func _ready() -> void:
	if not loader.load_all():
		push_error("Nairobi track data failed validation; race scene not started.")
		return

	add_child(city)
	var gates := city.generate(loader.track)
	if gates.is_empty():
		push_error("No checkpoint gates were generated.")
		return

	car = PLAYER_CAR_SCENE.instantiate()
	car.set_config(loader.find_vehicle(SettingsManager.selected_vehicle()))
	add_child(car)
	car.global_position = loader.spawn_position() + Vector3.UP * 0.4
	car.rotation.y = -loader.spawn_heading()

	_audio = VehicleAudio.new()
	_audio.name = "VehicleAudio"
	car.add_child(_audio)
	car.telemetry_changed.connect(_on_telemetry)

	camera_rig.set_target(car)
	race_manager.session_mode = GameManager.session_mode
	race_manager.setup(loader.track, car, gates)
	hud.bind(car, race_manager)
	hud.release_controls()


func _physics_process(_delta: float) -> void:
	if car != null and car.global_position.y < FALL_RECOVERY_Y:
		recover_vehicle()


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
	if _audio != null:
		_audio.update_engine(
			float(telemetry.get("rpm", 900.0)),
			1.0 if Input.is_action_pressed("accelerate") else 0.0,
			bool(telemetry.get("is_boosting", false)),
		)

