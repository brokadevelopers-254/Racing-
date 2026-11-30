extends Control

## Main menu: thin presentation over GameManager. No gameplay logic here.

@onready var race_button: Button = %RaceButton
@onready var free_drive_button: Button = %FreeDriveButton
@onready var garage_button: Button = %GarageButton
@onready var quit_button: Button = %QuitButton


func _ready() -> void:
	get_tree().paused = false
	race_button.pressed.connect(GameManager.start_race)
	free_drive_button.pressed.connect(GameManager.start_free_drive)
	garage_button.pressed.connect(GameManager.open_garage)
	quit_button.pressed.connect(_quit)
	var best_lap: Dictionary = SaveManager.data.get("best_lap", {})
	if not best_lap.is_empty():
		%BestLapLabel.text = "Best lap  %s" % _format_time(float(best_lap.get("lap_time", 0.0)))
	race_button.grab_focus()


func _quit() -> void:
	get_tree().quit()


func _format_time(seconds: float) -> String:
	var minutes := int(seconds / 60.0)
	return "%02d:%06.3f" % [minutes, seconds - float(minutes * 60)]
