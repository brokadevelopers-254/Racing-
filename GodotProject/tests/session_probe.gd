extends Node

## Gate 2 session probe: save/settings persistence, pause/resume, restart and
## scene routing, exercised through the real autoloads and real scenes.
##
## Run: godot --headless --path GodotProject res://tests/session_probe.tscn
##
## The probe scene immediately hands the work to a runner parented under the
## scene tree root, because the probe itself is replaced by every scene change.
## Everything here runs without a renderer; it proves routing and state, never
## device behaviour.

const SAVE_PATH := "user://nairobi_racing_save.json"
const MENU_SCENE_NAME := "MainMenu"
const RACE_SCENE_NAME := "NairobiCBD"

var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	if bool(get_meta("runner", false)):
		await _run()
		# Tear the scene down explicitly and let every deferred free finish;
		# quitting with a freshly-swapped 3D scene still inside the tree is a
		# known source of slow/hanging headless shutdowns.
		get_tree().paused = false
		var ending := get_tree().current_scene
		if ending != null:
			get_tree().current_scene = null
			ending.queue_free()
		await _frames(30)
		print("")
		print("session probe: %d checks, %d failed" % [_checks, _failures.size()])
		for failure: String in _failures:
			printerr("  FAIL  %s" % failure)
		print("  -- quitting with code %d" % (0 if _failures.is_empty() and _checks > 0 else 1))
		get_tree().quit(0 if _failures.is_empty() and _checks > 0 else 1)
		return

	var runner := Node.new()
	runner.name = "SessionProbeRunner"
	runner.set_script(get_script())
	runner.set_meta("runner", true)
	get_tree().root.add_child.call_deferred(runner)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("  FAIL  %s" % message)


func _check_equal(actual: Variant, expected: Variant, message: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [message, str(expected), str(actual)])


func _run() -> void:
	await _frames(2)
	_settings_persistence()
	await _scene_routing()
	await _pause_and_restart()
	_restore_settings()
	await _frames(2)
	get_tree().paused = false


# --- Settings and save file ---------------------------------------------------

func _settings_persistence() -> void:
	print("  -- settings / save persistence")
	SettingsManager.set_fps_target(30)
	_check_equal(Engine.max_fps, 30, "FPS target 30 is applied to the engine")
	_check_equal(SettingsManager.fps_target(), 30, "settings manager reports the new FPS target")

	SettingsManager.set_value("steering_sensitivity", 3.0)
	_check(absf(SettingsManager.steering_sensitivity() - 1.8) < 0.001, "out-of-range sensitivity is clamped before saving")
	SettingsManager.set_value("show_performance_overlay", true)

	_check(FileAccess.file_exists(SAVE_PATH), "settings are written to %s" % SAVE_PATH)
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	var parsed_ok: bool = raw is Dictionary
	_check(parsed_ok, "the save file is valid JSON")
	if parsed_ok:
		var document: Dictionary = raw
		var settings: Dictionary = document.get("settings", {})
		_check_equal(int(settings.get("target_fps", 0)), 30, "the saved document stores the FPS target")
		_check(bool(settings.get("show_performance_overlay", false)), "the saved document stores the overlay toggle")
		_check(absf(float(settings.get("steering_sensitivity", 0.0)) - 1.8) < 0.001, "the saved document stores the clamped sensitivity")

	# Simulate a relaunch: reload the document from disk, not from memory.
	var reloaded := SaveManager.load_data()
	_check_equal(int(reloaded.get("settings", {}).get("target_fps", 0)), 30, "a fresh load from disk restores the FPS target")
	_check(bool(reloaded.get("settings", {}).get("show_performance_overlay", false)), "a fresh load from disk restores the overlay toggle")

	# Corrupted / foreign documents fall back field by field instead of crashing.
	var bad_fps := SaveManager.sanitize({
		"schema_version": SaveManager.SCHEMA_VERSION,
		"settings": {"target_fps": "fast", "steering_sensitivity": 99.0},
	})
	_check_equal(int(bad_fps["settings"]["target_fps"]), 60, "a non-numeric FPS target falls back to 60")
	_check(absf(float(bad_fps["settings"]["steering_sensitivity"]) - 1.8) < 0.001, "a hand-edited sensitivity is clamped")
	_check_equal(SaveManager.sanitize("not a save").get("schema_version", 0), SaveManager.SCHEMA_VERSION, "a non-dictionary save sanitises to defaults")
	var future := SaveManager.sanitize({"schema_version": 99, "settings": {"target_fps": 30}})
	_check_equal(int(future["settings"]["target_fps"]), 60, "a future schema falls back to defaults")

	SettingsManager.set_value("show_performance_overlay", false)
	SettingsManager.set_value("steering_sensitivity", 1.0)


# --- Scene routing ------------------------------------------------------------

func _scene_routing() -> void:
	print("  -- scene routing")
	GameManager.return_to_menu()
	var menu_ok := await _wait_scene(MENU_SCENE_NAME)
	_check(menu_ok, "return_to_menu loads the main menu scene")
	_check_equal(GameManager.current_state(), GameState.State.MENU, "the menu state matches the menu scene")
	_check(not get_tree().paused, "the menu scene is unpaused")

	SettingsManager.set_selected_vehicle("safari")
	GameManager.start_free_drive()
	var race_ok := await _wait_scene(RACE_SCENE_NAME)
	_check(race_ok, "start_free_drive loads the Nairobi CBD scene")
	_check_equal(GameManager.current_state(), GameState.State.FREE_DRIVE, "free drive enters FREE_DRIVE")

	var car := _car()
	_check(car != null, "the player vehicle is spawned in the race scene")
	if car == null:
		return
	_check_equal(str(car.config.id), "safari", "the garage selection is used for the spawned car")
	_check(car.controls_enabled, "free drive enables the controls immediately")

	var hud := _hud()
	_check(hud != null, "the race HUD is bound to the scene")
	_check(_race() != null, "the race manager is present")

	# A short throttle burst proves the scene actually drives.
	Input.action_press("accelerate")
	await _physics_frames(40)
	var speed := car.speed_kmh
	Input.action_release("accelerate")
	_check(speed > 5.0, "the car accelerates in the real scene (%.1f km/h)" % speed)
	if hud != null:
		_check(str(hud.get_node("%SpeedLabel").text) != "0", "the HUD receives live telemetry")

	SettingsManager.set_selected_vehicle("rally")


# --- Pause, resume, restart ---------------------------------------------------

func _pause_and_restart() -> void:
	print("  -- pause / resume / restart")
	# Free drive pause and resume.
	GameManager.pause_game()
	_check(get_tree().paused, "pausing freezes the scene tree")
	_check_equal(GameManager.current_state(), GameState.State.PAUSED, "pause enters PAUSED")
	var pause_menu := get_tree().current_scene.get_node_or_null("PauseMenu")
	_check(pause_menu != null and pause_menu.visible, "the pause menu is visible while paused")

	# The HUD layer runs while paused; a touch must not press a control.
	var controls := _controls()
	if controls != null:
		var accel_rect: Rect2 = controls.control_rects().get("accelerate", Rect2())
		var touch := InputEventScreenTouch.new()
		touch.index = 41
		touch.pressed = true
		touch.position = accel_rect.get_center()
		controls._input(touch)
		_check(not Input.is_action_pressed("accelerate"), "a touch while paused does not press throttle")
		var release := InputEventScreenTouch.new()
		release.index = 41
		release.pressed = false
		release.position = accel_rect.get_center()
		controls._input(release)
		controls.release_all()

	var paused_position: Vector3 = _car().global_position
	await get_tree().create_timer(0.25).timeout
	_check(_car().global_position.is_equal_approx(paused_position), "the car does not move while paused")

	GameManager.resume_game()
	_check(not get_tree().paused, "resuming unpauses the tree")
	_check_equal(GameManager.current_state(), GameState.State.FREE_DRIVE, "free drive resumes to FREE_DRIVE")

	# Race mode: the countdown must hand over to RACING, and pause must work.
	GameManager.start_race()
	await _wait_scene(RACE_SCENE_NAME)
	_check_equal(GameManager.current_state(), GameState.State.COUNTDOWN, "a race starts in COUNTDOWN")
	var car := _car()
	_check(car != null, "a race spawns the player car")
	if car == null:
		return
	_check(not car.controls_enabled, "controls are locked during the countdown")
	await _physics_frames(200)
	_check_equal(GameManager.current_state(), GameState.State.RACING, "the countdown hands over to RACING")
	_check(car.controls_enabled, "controls unlock when the race starts")

	var race := _race()
	var clock_before := race.race_time() if race != null else 0.0
	await _physics_frames(12)
	_check(race != null and race.race_time() > clock_before, "the race clock advances while racing")

	GameManager.pause_game()
	_check(get_tree().paused, "a race can be paused once RACING is reached")
	var paused_clock := race.race_time()
	await get_tree().create_timer(0.25).timeout
	_check(absf(race.race_time() - paused_clock) < 0.001, "the race clock stops while paused")

	# Pause menu Restart, exactly as pause_menu.gd performs it.
	var before_scene := get_tree().current_scene.get_instance_id()
	get_tree().paused = false
	GameManager.restart_session()
	await _wait_scene(RACE_SCENE_NAME)
	_check_equal(GameManager.current_state(), GameState.State.COUNTDOWN, "restart from pause reloads a race countdown")
	_check(get_tree().current_scene.get_instance_id() != before_scene, "restart loads a fresh race scene")
	_check(not get_tree().paused, "restart leaves the tree unpaused")

	# Pause, then quit to the menu.
	await _physics_frames(200)
	_check_equal(GameManager.current_state(), GameState.State.RACING, "the restarted race reaches RACING")
	GameManager.pause_game()
	GameManager.return_to_menu()
	var menu_ok := await _wait_scene(MENU_SCENE_NAME)
	_check(menu_ok, "return_to_menu from a paused race loads the menu")
	_check(not get_tree().paused, "returning to the menu clears the pause")
	_check_equal(GameManager.current_state(), GameState.State.MENU, "the state machine ends in MENU")


func _restore_settings() -> void:
	SettingsManager.set_fps_target(60)
	SettingsManager.set_value("show_performance_overlay", false)
	SettingsManager.set_value("steering_sensitivity", 1.0)
	SettingsManager.set_selected_vehicle("rally")
	_check_equal(Engine.max_fps, 60, "the probe restores the 60 FPS target")


# --- Helpers ------------------------------------------------------------------

func _car() -> ArcadeVehicleController:
	return get_tree().get_first_node_in_group("player_vehicle") as ArcadeVehicleController


func _race() -> RaceManager:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	return scene.get_node_or_null("RaceManager") as RaceManager


func _hud() -> HudController:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	return scene.get_node_or_null("HUD") as HudController


func _controls() -> MobileControls:
	var hud := _hud()
	if hud == null:
		return null
	return hud.get_node_or_null("%MobileControls") as MobileControls


func _wait_scene(expected_name: String) -> bool:
	for index in 120:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and scene.name == expected_name:
			# One more frame so the new scene's _ready() has finished.
			await get_tree().process_frame
			return true
	return false


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _physics_frames(count: int) -> void:
	for index in count:
		await get_tree().physics_frame
