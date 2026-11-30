class_name GhostRecorder
extends RefCounted

## Best-lap ghost: records sampled positions at a fixed interval, validates on
## load and interpolates between samples. Persistence goes through SaveManager.

const SAMPLE_INTERVAL := 0.1
const MAX_SAMPLES := 20000

var samples: Array[Dictionary] = []
var _elapsed: float = 0.0
var _accumulator: float = 0.0


func reset() -> void:
	samples.clear()
	_elapsed = 0.0
	_accumulator = 0.0


func record(delta: float, position: Vector3, heading: float) -> void:
	_elapsed += maxf(delta, 0.0)
	_accumulator += maxf(delta, 0.0)
	if _accumulator < SAMPLE_INTERVAL or samples.size() >= MAX_SAMPLES:
		return
	_accumulator = 0.0
	samples.append({
		"t": snappedf(_elapsed, 0.001),
		"x": snappedf(position.x, 0.01),
		"z": snappedf(position.z, 0.01),
		"heading": snappedf(heading, 0.001),
	})


func to_dictionary() -> Dictionary:
	return {"samples": samples.duplicate(true)}


func sample_count() -> int:
	return samples.size()


## Interpolated pose at time t (seconds). Empty dictionary when unavailable.
static func sample_at(source: Array, time: float) -> Dictionary:
	if source.is_empty() or not is_finite(time):
		return {}
	if time <= float(source[0].get("t", 0.0)):
		return (source[0] as Dictionary).duplicate()
	for index in range(1, source.size()):
		var previous: Dictionary = source[index - 1]
		var current: Dictionary = source[index]
		var next_time := float(current.get("t", 0.0))
		if time <= next_time:
			var previous_time := float(previous.get("t", 0.0))
			var span := maxf(next_time - previous_time, 0.0001)
			var weight := clampf((time - previous_time) / span, 0.0, 1.0)
			var previous_heading := float(previous.get("heading", 0.0))
			var current_heading := float(current.get("heading", 0.0))
			var delta_heading := wrapf(current_heading - previous_heading, -PI, PI)
			return {
				"t": time,
				"x": lerpf(float(previous.get("x", 0.0)), float(current.get("x", 0.0)), weight),
				"z": lerpf(float(previous.get("z", 0.0)), float(current.get("z", 0.0)), weight),
				"heading": previous_heading + delta_heading * weight,
			}
	return (source[source.size() - 1] as Dictionary).duplicate()
