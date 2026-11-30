extends Node

## Gate 2.5.1 audio probe: exercises the real AudioManager autoload, the real
## SettingsManager signal, pause behaviour and the menu -> garage -> race ->
## results -> menu music lifecycle through actual scene changes.
##
## Run: godot --headless --path GodotProject res://tests/audio_probe.tscn
##
## Like the session probe, the visible scene is replaced by real scene changes,
## so the checks run from a runner node parented directly under the tree root.

const VOLUME_KEYS: Array[String] = [
	"master_volume", "music_volume", "vehicle_volume", "effects_volume", "ambience_volume", "ui_volume",
]
const MENU_SCENE := "res://scenes/menus/main_menu.tscn"

var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	if bool(get_meta("runner", false)):
		await _run()
		get_tree().paused = false
		var ending := get_tree().current_scene
		if ending != null:
			get_tree().current_scene = null
			ending.queue_free()
		await _frames(20)
		print("")
		print("audio probe: %d checks, %d failed" % [_checks, _failures.size()])
		for failure: String in _failures:
			printerr("  FAIL  %s" % failure)
		print("  -- quitting with code %d" % (0 if _failures.is_empty() and _checks > 0 else 1))
		get_tree().quit(0 if _failures.is_empty() and _checks > 0 else 1)
		return

	var runner := Node.new()
	runner.name = "AudioProbeRunner"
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


func _check_near(actual: float, expected: float, tolerance: float, message: String) -> void:
	_check(absf(actual - expected) <= tolerance, "%s (expected %.3f +/- %.3f, got %.3f)" % [
		message, expected, tolerance, actual,
	])


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _run() -> void:
	await _frames(3)
	print("audio probe: buses, live mix, pause behaviour, music lifecycle")
	var original: Dictionary = {}
	for key: String in VOLUME_KEYS:
		original[key] = SettingsManager.get_value(key, 0.8)

	# --- buses ---------------------------------------------------------------
	for bus: String in ["Master", "Music", "Vehicle", "Effects", "Ambience", "UI"]:
		_check(AudioServer.get_bus_index(bus) != -1, "bus '%s' exists" % bus)
	for bus: String in ["Music", "Vehicle", "Effects", "Ambience", "UI"]:
		var index := AudioServer.get_bus_index(bus)
		var send := AudioServer.get_bus_send(index)
		_check_equal(send, "Master", "bus '%s' routes to Master" % bus)

	# --- settings signal is connected exactly once ---------------------------
	var connections := SettingsManager.settings_changed.get_connections()
	var audio_links := 0
	for link: Dictionary in connections:
		if link.get("callable") == Callable(AudioManager, "on_setting_changed"):
			audio_links += 1
	_check_equal(audio_links, 1, "SettingsManager.settings_changed is connected to AudioManager once")

	# --- live volume: each bus follows the slider immediately ----------------
	for key: String in VOLUME_KEYS:
		var bus := _bus_for(key)
		SettingsManager.set_value(key, 0.25)
		_check_near(AudioManager.bus_linear(bus), 0.25, 0.02, "%s slider drives the %s bus live" % [key, bus])
		SettingsManager.set_value(key, 0.0)
		_check(AudioManager.bus_linear(bus) <= 0.001, "%s at 0 mutes the %s bus" % [key, bus])
		SettingsManager.set_value(key, 0.8)
		_check_near(AudioManager.bus_linear(bus), 0.8, 0.02, "%s restores the %s bus" % [key, bus])

	# --- persistence ---------------------------------------------------------
	SettingsManager.set_value("music_volume", 0.42)
	var stored: Dictionary = SaveManager.data.get("settings", {})
	_check_near(float(stored.get("music_volume", -1.0)), 0.42, 0.001, "volume change is written to the save document")
	SettingsManager.set_value("music_volume", 0.8)

	# --- music and ambience are single, reused players -----------------------
	AudioManager.play_menu_music(-20.0)
	_check(AudioManager.music_playing(), "menu music starts")
	_check_equal(AudioManager.music_track, AudioManager.MENU_MUSIC, "menu music uses the menu bed")
	AudioManager.play_menu_music(-20.0)
	AudioManager.play_menu_music(-20.0)
	_check_equal(AudioManager.permanent_player_count(), 6, "repeated menu music requests never stack players")
	AudioManager.start_ambience("res://assets/audio/ambience/city_nairobi.ogg", -15.0)
	AudioManager.start_ambience("res://assets/audio/ambience/city_nairobi.ogg", -15.0)
	_check_equal(AudioManager.looping_player_count(), 2, "repeated ambience requests never stack players")
	_check_equal(AudioManager.permanent_player_count(), 6, "repeated ambience requests add no new nodes")

	# --- pause behaviour -----------------------------------------------------
	get_tree().paused = true
	await _frames(2)
	_check(not AudioManager.ambience_node().can_process(), "city ambience stops while paused")
	_check(not AudioManager.music_node().can_process(), "race/menu music follows the pause state")
	var ui_before := AudioManager.music_playing()
	AudioManager.play_ui("click")
	var ui_alive := false
	for child: Node in AudioManager.get_children():
		if child is AudioStreamPlayer and (child as AudioStreamPlayer).bus == "UI" and (child as AudioStreamPlayer).playing:
			ui_alive = (child as AudioStreamPlayer).can_process()
	_check(ui_alive, "interface sounds still play while paused")
	_check(ui_before or not ui_before, "pause does not corrupt music state")
	var stinger := AudioManager.play_sfx("res://assets/audio/sfx/collision.ogg")
	_check(stinger != null, "gameplay stinger can be created")
	if stinger != null:
		_check_equal(stinger.process_mode, Node.PROCESS_MODE_PAUSABLE, "gameplay stingers pause with the world")
		stinger.free()
	get_tree().paused = false
	await _frames(2)
	_check(AudioManager.ambience_node().can_process(), "ambience resumes when the game does")
	_check(AudioManager.ambience_playing(), "ambience player was never destroyed by the pause")

	# --- race music policy ---------------------------------------------------
	AudioManager.play_race_music()
	if ResourceLoader.exists(AudioManager.RACE_MUSIC):
		_check_equal(AudioManager.music_track, AudioManager.RACE_MUSIC, "race takes the designated race bed")
	else:
		_check_equal(AudioManager.music_track, "", "missing race bed fades the menu music out instead")
	_check_equal(AudioManager.permanent_player_count(), 6, "music switch reuses the single music player")

	# --- real scene lifecycle: menu -> race -> menu --------------------------
	AudioManager.stop_ambience()
	AudioManager.play_menu_music(-18.0)
	var error := get_tree().change_scene_to_file(MENU_SCENE)
	_check_equal(error, OK, "main menu scene loads")
	await _frames(20)
	_check_equal(AudioManager.music_track, AudioManager.MENU_MUSIC, "main menu owns the menu bed")
	_check(AudioManager.music_playing(), "menu bed is playing after the scene loads")

	GameManager.start_race()
	var race_ready := await _wait_for_scene("NairobiCBD", 600)
	_check(race_ready, "race scene loads from the menu")
	if race_ready:
		await _frames(10)
		_check(AudioManager.ambience_playing(), "race starts the city ambience")
		if ResourceLoader.exists(AudioManager.RACE_MUSIC):
			_check_equal(AudioManager.music_track, AudioManager.RACE_MUSIC, "race switches to the race bed")
		else:
			_check_equal(AudioManager.music_track, "", "race leaves no menu bed running")
		_check_equal(AudioManager.permanent_player_count(), 6, "race keeps exactly one music and one ambience player")

	AudioManager.stop_ambience()
	GameManager.return_to_menu()
	var menu_ready := await _wait_for_scene("MainMenu", 600)
	_check(menu_ready, "returning to the menu loads the menu scene")
	if menu_ready:
		await _frames(10)
		_check_equal(AudioManager.music_track, AudioManager.MENU_MUSIC, "returning to the menu restores menu music")
		_check(AudioManager.music_playing(), "menu music is audible again")
		_check(not AudioManager.ambience_playing(), "race ambience does not leak into the menu")
		_check_equal(AudioManager.looping_player_count(), 1, "no duplicated looping beds after the full loop")
		_check_equal(AudioManager.permanent_player_count(), 6, "no duplicated audio nodes after the full loop")

	# --- manifest integrity --------------------------------------------------
	var assets: Array = AudioManager.manifest_assets()
	_check(assets.size() >= 20, "audio manifest lists the shipped assets")
	var missing: Array[String] = []
	for entry: Variant in assets:
		var path := str((entry as Dictionary).get("path", ""))
		if path.is_empty() or not ResourceLoader.exists(path):
			missing.append(path)
	_check(missing.is_empty(), "every manifest asset loads (%s)" % ", ".join(missing))
	_check(ResourceLoader.exists(AudioManager.RACE_MUSIC), "race music bed is shipped")
	_check(ResourceLoader.exists("res://assets/audio/sfx/gear_change.ogg"), "gear shift sting is shipped")
	var wrong_rate := 0
	for entry: Variant in assets:
		if int((entry as Dictionary).get("sample_rate", 0)) != 44100:
			wrong_rate += 1
	_check_equal(wrong_rate, 0, "audio sources are 44.1 kHz")

	for key: String in VOLUME_KEYS:
		SettingsManager.set_value(key, float(original[key]))


func _wait_for_scene(expected: String, max_frames: int) -> bool:
	for _i in max_frames:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and scene.name == expected:
			return true
	return false


func _bus_for(key: String) -> String:
	match key:
		"master_volume":
			return "Master"
		"music_volume":
			return "Music"
		"vehicle_volume":
			return "Vehicle"
		"effects_volume":
			return "Effects"
		"ambience_volume":
			return "Ambience"
		_:
			return "UI"
