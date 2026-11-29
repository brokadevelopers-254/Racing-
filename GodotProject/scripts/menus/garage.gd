extends Control

## Garage: lists the three preserved fictional cars from the generated vehicle
## data and remembers the selection. Presentation stub for Gate 5.

@onready var vehicle_list: VBoxContainer = %VehicleList
@onready var detail_label: Label = %DetailLabel
@onready var race_button: Button = %RaceButton
@onready var back_button: Button = %BackButton

var _loader := TrackDataLoader.new()
var _selected: String = "rally"


func _ready() -> void:
	_selected = SettingsManager.selected_vehicle()
	back_button.pressed.connect(GameManager.return_to_menu)
	race_button.pressed.connect(GameManager.start_race)
	if not _loader.load_all():
		detail_label.text = "Vehicle data failed validation. Check the generated data files."
		return
	for config: VehicleConfig in _loader.vehicles:
		var button := Button.new()
		button.text = config.display_name
		button.custom_minimum_size = Vector2(0, 52)
		button.pressed.connect(_select.bind(str(config.id)))
		vehicle_list.add_child(button)
	_update_detail()


func _select(vehicle_id: String) -> void:
	_selected = vehicle_id
	SettingsManager.set_selected_vehicle(vehicle_id)
	_update_detail()


func _update_detail() -> void:
	var config := _loader.find_vehicle(_selected)
	detail_label.text = "\n".join([
		"%s — %s" % [config.display_name, config.plate],
		config.subtitle,
		"Mass %.0f kg · %.0f km/h · steering %.2f rad/s" % [
			config.mass_kg, config.max_speed_kph(), config.max_steer_rate_rad,
		],
		"Tuning values are generated starting points, not final handling.",
	])
