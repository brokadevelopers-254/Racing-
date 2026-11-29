extends Node

## Boot scene: the only job is to hand control to the main menu after the first
## frame, giving autoloads (save/settings) time to finish loading.


func _ready() -> void:
	call_deferred("_open_menu")


func _open_menu() -> void:
	GameManager.return_to_menu()
