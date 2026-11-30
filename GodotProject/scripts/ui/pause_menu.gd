extends CanvasLayer

## Pause menu. Runs while the tree is paused and only asks GameManager to change
## state; it never mutates gameplay nodes directly.

@onready var resume_button: Button = %ResumeButton
@onready var restart_button: Button = %RestartButton
@onready var menu_button: Button = %MenuButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	GameManager.state_changed.connect(_on_state_changed)
	resume_button.pressed.connect(GameManager.resume_game)
	restart_button.pressed.connect(_restart)
	menu_button.pressed.connect(GameManager.return_to_menu)


func _on_state_changed(_previous: int, current: int) -> void:
	visible = current == GameState.State.PAUSED
	if visible:
		resume_button.grab_focus()


func _restart() -> void:
	get_tree().paused = false
	GameManager.restart_session()
