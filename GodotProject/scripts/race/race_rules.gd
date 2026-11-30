class_name RaceRules
extends RefCounted

## Pure, headless-testable circuit rules: ordered gates, lap counting, lap times
## and finish classification. No scene, physics or input dependency.

const GATE_COUNT := 7

var total_laps: int = 3
var next_gate: int = 0
var laps_completed: int = 0
var finished: bool = false
var finish_time: float = -1.0
var lap_times: Array[float] = []
var lap_start_time: float = 0.0
var elapsed: float = 0.0

var _last_crossing_time: float = -1.0


func _init(laps: int = 3, gate_count: int = GATE_COUNT) -> void:
	total_laps = maxi(1, laps)
	_gate_count = maxi(2, gate_count)


var _gate_count: int = GATE_COUNT


func gate_count() -> int:
	return _gate_count


## Attempts to register a gate crossing. Returns {accepted, reason, lap, finished}.
## Skips, duplicates and out-of-order gates are rejected by design.
func register_gate(gate_index: int, race_time: float) -> Dictionary:
	var result := {
		"accepted": false,
		"reason": "",
		"lap": laps_completed + 1,
		"finished": finished,
		"lap_time": 0.0,
	}
	if finished:
		result["reason"] = "race_finished"
		return result
	if gate_index < 0 or gate_index >= _gate_count:
		result["reason"] = "invalid_gate"
		return result
	if gate_index != next_gate:
		result["reason"] = "out_of_order"
		return result
	if not is_finite(race_time) or race_time < 0.0:
		result["reason"] = "invalid_time"
		return result
	if race_time < _last_crossing_time:
		result["reason"] = "time_went_backwards"
		return result

	_last_crossing_time = race_time
	elapsed = race_time
	result["accepted"] = true

	var is_finish := gate_index == _gate_count - 1
	if is_finish:
		var lap_time := race_time - lap_start_time
		if lap_time > 0.0:
			lap_times.append(lap_time)
			result["lap_time"] = lap_time
		lap_start_time = race_time
		laps_completed += 1
		next_gate = 0
		if laps_completed >= total_laps:
			finished = true
			finish_time = race_time
			result["finished"] = true
			result["reason"] = "finished"
			return result
		result["lap"] = laps_completed + 1
		result["reason"] = "lap_completed"
		return result

	next_gate += 1
	result["reason"] = "checkpoint"
	result["lap"] = laps_completed + 1
	return result


func progress_gates() -> int:
	return laps_completed * _gate_count + next_gate


func current_lap() -> int:
	return mini(total_laps, laps_completed + 1)


func best_lap_time() -> float:
	var best := -1.0
	for lap_time: float in lap_times:
		if best < 0.0 or lap_time < best:
			best = lap_time
	return best


## Orders standings by race progress. `entries` are dictionaries with:
## id, is_player, finished, finish_time, laps_completed, next_gate, distance_to_next.
static func order_standings(entries: Array) -> Array:
	var ordered := entries.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_finished := bool(a.get("finished", false))
		var b_finished := bool(b.get("finished", false))
		if a_finished != b_finished:
			return a_finished
		if a_finished and b_finished:
			return float(a.get("finish_time", INF)) < float(b.get("finish_time", INF))
		var a_progress := int(a.get("laps_completed", 0)) * GATE_COUNT + int(a.get("next_gate", 0))
		var b_progress := int(b.get("laps_completed", 0)) * GATE_COUNT + int(b.get("next_gate", 0))
		if a_progress != b_progress:
			return a_progress > b_progress
		return float(a.get("distance_to_next", INF)) < float(b.get("distance_to_next", INF))
	)
	return ordered
