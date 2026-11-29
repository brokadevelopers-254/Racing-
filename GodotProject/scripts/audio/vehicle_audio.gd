class_name VehicleAudio
extends AudioStreamPlayer3D

## Placeholder synthesized engine tone driven by RPM. This is a development
## placeholder mix, not production audio: Gate 2/Gate 5 replace it with layered
## RPM/load/tyre-slip samples.

const MIX_RATE := 22050.0
const MIN_FREQUENCY := 42.0
const MAX_FREQUENCY := 165.0

var _playback: AudioStreamGeneratorPlayback
var _phase: float = 0.0
var _frequency: float = MIN_FREQUENCY
var _enabled: bool = false


func _ready() -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = 0.12
	stream = generator
	play()
	_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	_enabled = _playback != null


func update_engine(rpm: float, throttle: float, is_boosting: bool) -> void:
	if not _enabled:
		return
	var ratio := clampf((rpm - 900.0) / 7000.0, 0.0, 1.0)
	var target := lerpf(MIN_FREQUENCY, MAX_FREQUENCY, ratio)
	if is_boosting:
		target *= 1.18
	_frequency = lerpf(_frequency, target, 0.12)
	var amplitude := 0.05 + 0.09 * clampf(throttle, 0.0, 1.0)
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	for index in frames:
		_phase = fmod(_phase + _frequency / MIX_RATE, 1.0)
		# Small harmonic stack: a cheap stand-in for an engine note.
		var sample := sin(_phase * TAU) * 0.6 + sin(_phase * TAU * 2.0) * 0.25
		_playback.push_frame(Vector2(sample * amplitude, sample * amplitude))


func silence() -> void:
	_enabled = false
	stop()
