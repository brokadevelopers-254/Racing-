extends CanvasLayer

## Pause menu. Runs while the tree is paused and only asks GameManager to change
## state; it never mutates gameplay nodes directly.

@onready var resume_button: Button = %ResumeButton
@onready var restart_button: Button = %RestartButton
@onready var fps_button: Button = %FpsButton
@onready var garage_button: Button = %GarageButton
@onready var menu_button: Button = %MenuButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	UiTheme.apply($Card)
	var title := $Card/Column/Title as Label
	var kicker := $Card/Column/Kicker as Label
	var hint := $Card/Column/Hint as Label
	if title != null:
		title.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
		title.add_theme_font_size_override("font_size", 48)
	if kicker != null:
		kicker.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
		kicker.add_theme_color_override("font_color", UiTheme.CYAN)
	if hint != null:
		hint.add_theme_font_override("font", UiTheme.FONT_TEXT)
	UiTheme.apply_primary(resume_button)
	GameManager.state_changed.connect(_on_state_changed)
	resume_button.pressed.connect(GameManager.resume_game)
	restart_button.pressed.connect(_restart)
	fps_button.pressed.connect(_cycle_fps_target)
	if garage_button != null:
		garage_button.pressed.connect(GameManager.open_garage)
	menu_button.pressed.connect(GameManager.return_to_menu)
	_update_fps_label()


func _on_state_changed(_previous: int, current: int) -> void:
	visible = current == GameState.State.PAUSED
	if visible:
		resume_button.grab_focus()


func _restart() -> void:
	get_tree().paused = false
	GameManager.restart_session()


func _cycle_fps_target() -> void:
	SettingsManager.set_fps_target(30 if SettingsManager.fps_target() == 60 else 60)
	_update_fps_label()


func _update_fps_label() -> void:
	fps_button.text = "TARGET FPS: %d" % SettingsManager.fps_target()
