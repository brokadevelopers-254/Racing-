class_name VehicleAudio
extends Node3D

## Gate 2.5 layered vehicle audio.
##
## Six looping layers replace the Gate 2 placeholder tone: idle and load engine
## loops (crossfaded by throttle), turbo spool, tyre roll, tyre squeal and wind,
## plus a gear-shift sting driven by the rev ratio.
## Pitch and gain are driven from real telemetry — RPM, throttle, speed, slip and
## boost — so the engine pulls through the rev range instead of wobbling a single
## sine sweep. Every layer is an original OGG asset from audio_manifest.json and
## lives on the Vehicle bus, so one volume slider controls the whole car.
##
## The rig is a plain Node3D: pause inherits, so every loop stops with the scene
## and restarts cleanly. No nodes are created per frame.

const ENGINE_IDLE := "res://assets/audio/engine/%s_idle.ogg"
const ENGINE_LOAD := "res://assets/audio/engine/%s_load.ogg"
const TURBO := "res://assets/audio/sfx/turbo_spool.ogg"
const TYRE_ROLL := "res://assets/audio/sfx/tyre_roll.ogg"
const TYRE_SQUEAL := "res://assets/audio/sfx/tyre_squeal.ogg"
const WIND := "res://assets/audio/sfx/wind.ogg"
const NITRO := "res://assets/audio/sfx/nitro.ogg"
const COLLISION := "res://assets/audio/sfx/collision.ogg"
const GEAR_CHANGE := "res://assets/audio/sfx/gear_change.ogg"
const MIN_RPM := 820.0
const MAX_RPM := 7600.0

var vehicle_id: String = "rally"
var available: bool = false

var _idle: AudioStreamPlayer3D
var _load: AudioStreamPlayer3D
var _turbo: AudioStreamPlayer3D
var _roll: AudioStreamPlayer3D
var _squeal: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _one_shot: AudioStreamPlayer3D

var _rpm_ratio: float = 0.0
var _load_target: float = 0.0
var _load_smoothed: float = 0.0
var _idle_gain: float = -6.0
var _load_gain: float = -30.0
var _boosting: bool = false
var _impact_cooldown: float = 0.0
var _gear: int = -1
var _gear_cooldown: float = 0.0


func _ready() -> void:
	engine_id(vehicle_id)


func engine_id(id: String) -> void:
	vehicle_id = id
	_teardown()
	var idle_stream := AudioManager.stream(ENGINE_IDLE % id)
	var load_stream := AudioManager.stream(ENGINE_LOAD % id)
	if idle_stream == null or load_stream == null:
		push_warning("Engine audio for '%s' is unavailable; car will be silent." % id)
		available = false
		return
	_idle = _make(idle_stream, 4.0)
	_load = _make(load_stream, 4.0)
	_turbo = _make(AudioManager.stream(TURBO), 6.0)
	_roll = _make(AudioManager.stream(TYRE_ROLL), 3.0)
	_squeal = _make(AudioManager.stream(TYRE_SQUEAL), 5.0)
	_wind = _make(AudioManager.stream(WIND), 4.0)
	_one_shot = _make(null, 8.0)
	available = _idle != null and _load != null
	_idle_gain = -6.0
	_load_gain = -30.0
	_idle.pitch_scale = 0.7
	_load.pitch_scale = 0.7


func _make(stream: AudioStream, unit_size: float) -> AudioStreamPlayer3D:
	if stream == null:
		return null
	var player := AudioStreamPlayer3D.new()
	player.bus = "Vehicle"
	player.unit_size = unit_size
	player.max_distance = 60.0
	player.stream = stream
	_apply_loop(stream)
	add_child(player)
	player.play()
	return player


func _apply_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true


func _teardown() -> void:
	for child: Node in get_children():
		child.queue_free()
	_idle = null
	_load = null
	_turbo = null
	_roll = null
	_squeal = null
	_wind = null
	_one_shot = null


func _process(delta: float) -> void:
	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if _gear_cooldown > 0.0:
		_gear_cooldown = maxf(0.0, _gear_cooldown - delta)
	_update_gear()
	if not available:
		return
	# Smooth the throttle layer so gear changes and lift-off do not click.
	_load_smoothed = lerpf(_load_smoothed, _load_target, 1.0 - exp(-9.0 * delta))
	var pitch := lerpf(0.62, 2.35, _rpm_ratio)
	_idle.pitch_scale = pitch
	_load.pitch_scale = pitch
	_idle_gain = lerpf(_idle_gain, -9.0 + 8.0 * _load_smoothed, 1.0 - exp(-8.0 * delta))
	_load_gain = lerpf(_load_gain, -26.0 + 22.5 * _load_smoothed, 1.0 - exp(-8.0 * delta))
	_idle.volume_db = _idle_gain
	_load.volume_db = _load_gain
	if _turbo != null:
		var spool := 1.0 if _boosting else clampf(_rpm_ratio - 0.45, 0.0, 1.0) * 0.45
		_turbo.volume_db = lerpf(_turbo.volume_db, -34.0 + 26.0 * spool, 1.0 - exp(-6.0 * delta))
		_turbo.pitch_scale = 0.85 + 0.5 * _rpm_ratio


## Six virtual gears over the rev range: crossing a boundary plays the shift
## sting, so the drivetrain has a mechanical event and not just a pitch sweep.
func _update_gear() -> void:
	if not available:
		return
	var gear := clampi(int(_rpm_ratio * 6.0), 0, 5)
	if _gear < 0:
		_gear = gear
		return
	if gear == _gear or _gear_cooldown > 0.0:
		return
	_gear = gear
	_gear_cooldown = 0.35
	_play_one_shot(GEAR_CHANGE, -14.0)


## Called from the telemetry signal (kept from Gate 2 so wiring is unchanged).
func update_engine(rpm: float, throttle: float, is_boosting: bool) -> void:
	var ratio := clampf((rpm - MIN_RPM) / (MAX_RPM - MIN_RPM), 0.0, 1.0)
	_rpm_ratio = lerpf(_rpm_ratio, ratio, 0.35)
	_load_target = clampf(throttle, 0.0, 1.0) * (0.45 + 0.55 * ratio)
	_boosting = is_boosting
	if is_boosting:
		_load_target = maxf(_load_target, 0.92)


## Motion-driven layers: tyre roll from speed, squeal from measured slip, wind
## from speed squared. `slip_deg` is the controller's signed slip angle.
func update_motion(speed_mps: float, slip_deg: float, max_speed_mps: float) -> void:
	if not available:
		return
	var speed_ratio := clampf(absf(speed_mps) / maxf(max_speed_mps, 1.0), 0.0, 1.2)
	if _roll != null:
		_roll.volume_db = -34.0 + 24.0 * speed_ratio
		_roll.pitch_scale = 0.55 + 1.65 * speed_ratio
	if _squeal != null:
		var slip := absf(slip_deg)
		var squeal := clampf((slip - 9.0) / 26.0, 0.0, 1.0)
		_squeal.volume_db = lerpf(_squeal.volume_db, -40.0 + 34.0 * squeal, 0.2)
		_squeal.pitch_scale = 0.94 + 0.14 * squeal
	if _wind != null:
		_wind.volume_db = -46.0 + 30.0 * speed_ratio * speed_ratio


## Nitro burst and impact stings. Both reuse a single one-shot player, so
## repeated triggers can never accumulate nodes.
func play_nitro() -> void:
	_play_one_shot(NITRO, -7.0)


func play_impact(severity: float) -> void:
	if _impact_cooldown > 0.0:
		return
	_impact_cooldown = 0.25
	_play_one_shot(COLLISION, -6.0 + clampf(severity, 0.0, 1.0) * 6.0)


func _play_one_shot(path: String, volume_db: float) -> void:
	if _one_shot == null:
		return
	var resource := AudioManager.stream(path)
	if resource == null:
		return
	_one_shot.stream = resource
	_one_shot.volume_db = volume_db
	_one_shot.play()


func silence() -> void:
	for child: Node in get_children():
		if child is AudioStreamPlayer3D:
			(child as AudioStreamPlayer3D).stop()
	available = false
