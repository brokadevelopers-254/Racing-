class_name AudioManagerService
extends Node

## Central audio front-end for Gate 2.5.
##
## Owns the bus layout, the volume mix, a small pool of reusable 2D players and
## the ambience bed, and hands out configured 3D players to gameplay code. All
## streams come from `res://data/audio_manifest.json`, so a missing or renamed
## asset degrades to silence with a warning instead of crashing a race.
##
## Pause behaviour is explicit rather than inherited from this node (which is
## PROCESS_MODE_ALWAYS so the pause menu itself stays interactive):
##   * UI pool           -> ALWAYS  (clicks, pause-menu taps)
##   * music             -> PAUSABLE (the race bed stops with the world)
##   * ambience bed      -> PAUSABLE (city hum stops on pause)
##   * one-shot effects  -> PAUSABLE (countdown, collisions, lap chimes)
##   * vehicle loops     -> PAUSABLE (parented to the car, inherit its scene)
## Menu scenes are never paused, so menu music is unaffected by this split.

const MANIFEST_PATH := "res://data/audio_manifest.json"
const BUSES: Array[String] = ["Music", "Vehicle", "Effects", "Ambience", "UI"]
const UI_POOL_SIZE := 4
const MENU_MUSIC := "res://assets/audio/music/menu_bed.ogg"
const RACE_MUSIC := "res://assets/audio/music/race_bed.ogg"
const RACE_TRACKS: Array[String] = [
	"res://assets/audio/music/race_bed.ogg",
	"res://assets/audio/music/race_backbencher.ogg",
	"res://assets/audio/music/race_chinje.ogg",
	"res://assets/audio/music/race_euphoria.ogg",
]
const MUSIC_SILENCE_DB := -60.0

var master_volume: float = 0.9
var music_volume: float = 0.7
var vehicle_volume: float = 0.9
var effects_volume: float = 0.85
var ambience_volume: float = 0.6
var ui_volume: float = 0.8

var _manifest: Dictionary = {}
var _streams: Dictionary = {}
var _ui_pool: Array[AudioStreamPlayer] = []
var _ui_index: int = 0
var _ambience: AudioStreamPlayer
var _music: AudioStreamPlayer
var music_track: String = ""
var _music_tween: Tween
var _rng := RandomNumberGenerator.new()
var _race_playlist_active: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_manifest()
	_build_buses()
	for index in UI_POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.name = "UIPlayer%d" % index
		player.bus = "UI"
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(player)
		_ui_pool.append(player)
	_ambience = AudioStreamPlayer.new()
	_ambience.name = "Ambience"
	_ambience.bus = "Ambience"
	_ambience.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_ambience)
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = "Music"
	_music.process_mode = Node.PROCESS_MODE_PAUSABLE
	_music.finished.connect(_on_music_finished)
	_rng.randomize()
	add_child(_music)
	apply_settings()
	_connect_settings()


## Keeps the live mix in sync with SettingsManager. Guarded so a re-entry into
## _ready (scene reload, autoload re-add) can never register the handler twice.
func _connect_settings() -> void:
	if SettingsManager == null:
		return
	if not SettingsManager.settings_changed.is_connected(on_setting_changed):
		SettingsManager.settings_changed.connect(on_setting_changed)


func _build_buses() -> void:
	for bus_name: String in BUSES:
		if AudioServer.get_bus_index(bus_name) != -1:
			continue
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, "Master")


func _load_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("audio_manifest.json missing; game will run silent.")
		return
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_warning("audio_manifest.json is malformed; game will run silent.")
		return
	_manifest = parsed


func manifest_assets() -> Array:
	return _manifest.get("assets", [])


## Returns a cached stream for a manifest path, loading it on first use.
func stream(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	if not ResourceLoader.exists(path):
		push_warning("Audio asset missing: %s" % path)
		return null
	var resource := load(path) as AudioStream
	if resource == null:
		push_warning("Audio asset failed to load: %s" % path)
		return null
	_streams[path] = resource
	return resource


func stream_for(category: String, path_hint: String = "") -> AudioStream:
	for entry: Variant in manifest_assets():
		var record: Dictionary = entry
		if not path_hint.is_empty() and str(record.get("path", "")) != path_hint:
			continue
		if path_hint.is_empty() and str(record.get("category", "")) != category:
			continue
		return stream(str(record.get("path", "")))
	return null


# --- volume ------------------------------------------------------------------

func apply_settings() -> void:
	if SettingsManager == null:
		return
	master_volume = float(SettingsManager.get_value("master_volume", master_volume))
	music_volume = float(SettingsManager.get_value("music_volume", music_volume))
	vehicle_volume = float(SettingsManager.get_value("vehicle_volume", vehicle_volume))
	effects_volume = float(SettingsManager.get_value("effects_volume", effects_volume))
	ambience_volume = float(SettingsManager.get_value("ambience_volume", ambience_volume))
	ui_volume = float(SettingsManager.get_value("ui_volume", ui_volume))
	_set_bus_linear("Master", master_volume)
	_set_bus_linear("Music", music_volume)
	_set_bus_linear("Vehicle", vehicle_volume)
	_set_bus_linear("Effects", effects_volume)
	_set_bus_linear("Ambience", ambience_volume)
	_set_bus_linear("UI", ui_volume)


func _set_bus_linear(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	var clamped := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(index, clamped <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(clamped, 0.0001)))


func on_setting_changed(key: String, _value: Variant) -> void:
	if key.ends_with("_volume"):
		apply_settings()


func bus_linear(bus_name: String) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return 0.0
	if AudioServer.is_bus_mute(index):
		return 0.0
	return clampf(db_to_linear(AudioServer.get_bus_volume_db(index)), 0.0, 1.0)


func music_playing() -> bool:
	return _music != null and _music.playing


func ambience_playing() -> bool:
	return _ambience != null and _ambience.playing


func music_node() -> AudioStreamPlayer:
	return _music


func ambience_node() -> AudioStreamPlayer:
	return _ambience


## Audible looping beds (music + ambience + any gameplay loop). The audio probe
## uses this to prove a scene reload never stacks a second copy of a bed.
func looping_player_count() -> int:
	var count := 0
	for child: Node in get_children():
		var player := child as AudioStreamPlayer
		if player == null or not player.playing:
			continue
		if player.stream is AudioStreamOggVorbis and (player.stream as AudioStreamOggVorbis).loop:
			count += 1
	return count


## Persistent players owned by the autoload (UI pool + music + ambience).
## Transient stingers are children too, but they queue_free themselves, so this
## number returning to its resting value is what "no duplicates" means.
func permanent_player_count() -> int:
	var count := 0
	for child: Node in get_children():
		if child is AudioStreamPlayer and not str(child.name).begins_with("@"):
			count += 1
	return count


# --- playback ----------------------------------------------------------------

## Interface feedback: always 2D, always available while paused.
func play_ui(sound: String) -> void:
	var path := "res://assets/audio/ui/%s.ogg" % sound
	var resource := stream(path)
	if resource == null:
		return
	var player := _ui_pool[_ui_index]
	_ui_index = (_ui_index + 1) % _ui_pool.size()
	player.stream = resource
	player.play()


## One-shot 2D effect (countdown, lap chime, collision sting).
func play_sfx(sound_path: String, bus: String = "Effects", volume_db: float = 0.0) -> AudioStreamPlayer:
	var resource := stream(sound_path)
	if resource == null:
		return null
	var player := AudioStreamPlayer.new()
	player.bus = bus
	# Gameplay stingers must stop with the world; pause-menu feedback goes
	# through play_ui(), which is always-on.
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.stream = resource
	player.volume_db = volume_db
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
	return player


## Configured looping 3D player parented to `parent` (vehicle, prop, emitter).
func make_3d(sound_path: String, parent: Node3D, bus: String, unit_size: float = 8.0) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.bus = bus
	player.unit_size = unit_size
	player.max_distance = 90.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.stream = stream(sound_path)
	if player.stream != null:
		_set_loop(player.stream)
	parent.add_child(player)
	return player


func _set_loop(resource: AudioStream) -> void:
	if resource is AudioStreamOggVorbis:
		(resource as AudioStreamOggVorbis).loop = true


## Starts (or keeps) the looping ambience bed. Idempotent: reloading the race
## scene never stacks a second copy.
func start_ambience(sound_path: String, volume_db: float = -12.0) -> void:
	var resource := stream(sound_path)
	if resource == null:
		return
	_set_loop(resource)
	if _ambience.playing and _ambience.stream == resource:
		return
	_ambience.stream = resource
	_ambience.volume_db = volume_db
	_ambience.play()


func stop_ambience() -> void:
	if _ambience != null:
		_ambience.stop()


## Plays (or continues) a looping music bed. Re-requesting the track that is
## already playing only re-levels it, so menu <-> garage navigation never
## restarts or stacks the bed.
func start_music(sound_path: String, volume_db: float = -10.0, fade_seconds: float = 0.8) -> void:
	var resource := stream(sound_path)
	if resource == null:
		return
	_set_loop(resource)
	if _music.playing and _music.stream == resource:
		music_track = sound_path
		_fade_music_to(volume_db, fade_seconds)
		return
	_music.stream = resource
	music_track = sound_path
	_music.volume_db = volume_db if fade_seconds <= 0.0 else MUSIC_SILENCE_DB
	_music.play()
	_fade_music_to(volume_db, fade_seconds)


func _fade_music_to(volume_db: float, seconds: float) -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	if seconds <= 0.0:
		_music.volume_db = volume_db
		return
	_music_tween = create_tween()
	_music_tween.tween_property(_music, "volume_db", volume_db, seconds)


## Music policy in one place: menus and the garage share the menu bed (with no
## restart when moving between them), a race either crossfades to the race bed
## or, while that asset is unavailable, fades the menu bed out so the player
## never hears lobby music over an engine.
func play_menu_music(volume_db: float = -9.0) -> void:
	_race_playlist_active = false
	start_music(MENU_MUSIC, volume_db)


func play_race_music(volume_db: float = -8.0) -> void:
	_race_playlist_active = true
	var available: Array[String] = []
	for t: String in RACE_TRACKS:
		if ResourceLoader.exists(t):
			available.append(t)
	if available.is_empty():
		push_warning("Race music bed missing; stopping menu music for the race.")
		stop_music(0.8)
		return
	var pick := available[_rng.randi_range(0, available.size() - 1)]
	if available.size() > 1 and pick == music_track:
		pick = available[(available.find(pick) + _rng.randi_range(1, available.size() - 1)) % available.size()]
	start_music(pick, volume_db, 0.8)
	if available.size() > 1 and _music != null and _music.stream is AudioStreamOggVorbis:
		(_music.stream as AudioStreamOggVorbis).loop = false


func _on_music_finished() -> void:
	if _race_playlist_active:
		play_race_music(-8.0)


func stop_music(fade_seconds: float = 0.6) -> void:
	_race_playlist_active = false
	if _music == null or not _music.playing:
		return
	music_track = ""
	if fade_seconds <= 0.0:
		_music.stop()
		return
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(_music, "volume_db", MUSIC_SILENCE_DB, fade_seconds)
	_music_tween.tween_callback(_music.stop)
