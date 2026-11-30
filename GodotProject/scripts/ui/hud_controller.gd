class_name HudController
extends CanvasLayer

## Race HUD: speed/gear, nitro charge, lap and race time, countdown, results.
## Owns no race rules: it renders signals from RaceManager and the vehicle.

@onready var speed_label: Label = %SpeedLabel
@onready var gear_label: Label = %GearLabel
@onready var lap_label: Label = %LapLabel
@onready var time_label: Label = %TimeLabel
@onready var nitro_bar: ProgressBar = %NitroBar
@onready var countdown_label: Label = %CountdownLabel
@onready var results_panel: Control = %ResultsPanel
@onready var results_label: Label = %ResultsLabel
@onready var mobile_controls: MobileControls = %MobileControls
@onready var pause_button: Button = %PauseButton
@onready var results_button: Button = %ResultsButton

var _car: ArcadeVehicleController
var _race: RaceManager


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	results_panel.visible = false
	countdown_label.text = ""
	mobile_controls.opacity = SettingsManager.control_opacity()
	pause_button.pressed.connect(_on_pause_pressed)
	results_button.pressed.connect(GameManager.return_to_menu)


func bind(car: ArcadeVehicleController, race: RaceManager) -> void:
	_car = car
	_race = race
	car.telemetry_changed.connect(_on_telemetry)
	race.countdown_changed.connect(_on_countdown)
	race.lap_completed.connect(_on_lap_completed)
	race.race_finished.connect(_on_race_finished)
	lap_label.text = "LAP 1/%d" % race.rules.total_laps


func release_controls() -> void:
	if mobile_controls != null:
		mobile_controls.release_all()


func _process(_delta: float) -> void:
	if _race == null:
		return
	if _race.session_mode != &"free_drive":
		time_label.text = _format_time(_race.race_time())
		lap_label.text = "LAP %d/%d" % [_race.rules.current_lap(), _race.rules.total_laps]
	else:
		lap_label.text = "FREE DRIVE"
		time_label.text = ""


func _on_pause_pressed() -> void:
	release_controls()
	GameManager.pause_game()


func _on_telemetry(telemetry: Dictionary) -> void:
	speed_label.text = "%d km/h" % int(round(float(telemetry.get("speed_kmh", 0.0))))
	gear_label.text = str(telemetry.get("gear", "N"))
	nitro_bar.value = float(telemetry.get("nitro_charge", 0.0)) * 100.0


func _on_countdown(text: String) -> void:
	countdown_label.text = text


func _on_lap_completed(lap_number: int, lap_time: float) -> void:
	countdown_label.text = "LAP %d  %s" % [lap_number, _format_time(lap_time)]
	get_tree().create_timer(1.6).timeout.connect(func() -> void: countdown_label.text = "")


func _on_race_finished(summary: Dictionary) -> void:
	results_panel.visible = true
	results_button.grab_focus()
	results_label.text = "\n".join([
		"FINISH",
		"Total  %s" % _format_time(float(summary.get("total_time", 0.0))),
		"Best lap  %s" % _format_time(float(summary.get("best_lap", 0.0))),
		"Laps  %d" % int(summary.get("laps", 0)),
	])


func _format_time(seconds: float) -> String:
	var safe := maxf(0.0, seconds)
	var minutes := int(safe / 60.0)
	var remainder := safe - float(minutes * 60)
	return "%02d:%06.3f" % [minutes, remainder]
