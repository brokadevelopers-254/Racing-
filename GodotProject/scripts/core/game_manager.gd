extends Node

## Autoload: owns the single game state machine and scene routing.
## Deliberately small: no physics, no world generation, no UI layout.

signal state_changed(previous: int, current: int)

const MENU_SCENE := "res://scenes/menus/main_menu.tscn"
const GARAGE_SCENE := "res://scenes/menus/garage.tscn"
const RACE_SCENE := "res://scenes/tracks/nairobi_cbd.tscn"

## "race" = three-lap circuit, "free_drive" = open-world cruising.
var session_mode: StringName = &"race"

var _state := GameState.new()


func _ready() -> void:
	# Let the pause menu and UI run while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Honour the player's 30/60 target before the first frame; SaveManager is
	# ready before this autoload, SettingsManager is not.
	var target := int(SaveManager.setting("target_fps", 60))
	Engine.max_fps = target if target in [30, 60, 120] else 60


func current_state() -> GameState.State:
	return _state.current


func state_name() -> String:
	return GameState.state_name(_state.current)


func transition_to(next_state: GameState.State) -> bool:
	var previous := _state.current
	if not _state.transition_to(next_state):
		push_warning("Illegal game state transition: %s -> %s" % [
			GameState.state_name(previous), GameState.state_name(next_state),
		])
		return false
	get_tree().paused = next_state == GameState.State.PAUSED
	if previous != _state.current:
		state_changed.emit(previous, _state.current)
	return true


func start_race() -> void:
	session_mode = &"race"
	_go_to_scene(RACE_SCENE, GameState.State.COUNTDOWN)


func start_free_drive() -> void:
	session_mode = &"free_drive"
	_go_to_scene(RACE_SCENE, GameState.State.FREE_DRIVE)


func open_garage() -> void:
	if _go_to_scene(GARAGE_SCENE, GameState.State.GARAGE):
		return
	# Garage is reachable from MENU and from RESULTS.
	transition_to(GameState.State.GARAGE)


func return_to_menu() -> void:
	transition_to(GameState.State.MENU)
	get_tree().paused = false
	_go_to_scene(MENU_SCENE, GameState.State.MENU)


func pause_game() -> void:
	if not GameState.is_driving(_state.current):
		return
	transition_to(GameState.State.PAUSED)


func resume_game() -> void:
	if _state.current != GameState.State.PAUSED:
		return
	transition_to(GameState.State.RACING if session_mode == &"race" else GameState.State.FREE_DRIVE)


func restart_session() -> void:
	if session_mode == &"race":
		start_race()
	else:
		start_free_drive()


func _go_to_scene(scene_path: String, target_state: GameState.State) -> bool:
	if not transition_to(target_state):
		return false
	var error := get_tree().change_scene_to_file(scene_path)
	if error != OK:
		push_error("Could not open scene %s (error %d)" % [scene_path, error])
		return false
	return true
