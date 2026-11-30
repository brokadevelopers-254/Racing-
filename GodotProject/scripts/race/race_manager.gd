class_name RaceManager
extends Node

## Scene-facing race orchestrator: countdown, clock, gate wiring, lap signals and
## finish classification. All legality lives in the pure RaceRules module.

signal countdown_changed(text: String)
signal race_started
signal lap_completed(lap_number: int, lap_time: float)
signal race_finished(summary: Dictionary)

var rules := RaceRules.new(3)
var track: Dictionary = {}
var car: ArcadeVehicleController
var session_mode: StringName = &"race"

var _countdown_left: float = 3.0
var _started: bool = false
var _time: float = 0.0


func setup(track_data: Dictionary, car_node: ArcadeVehicleController, gate_nodes: Array) -> void:
	track = track_data
	car = car_node
	for entry: Variant in gate_nodes:
		var gate: CheckpointGate = entry
		gate.crossed.connect(register_gate)
	if session_mode == &"free_drive":
		_started = true
		car.set_controls_enabled(true)
		countdown_changed.emit("")
	else:
		car.set_controls_enabled(false)
		countdown_changed.emit("3")


func register_gate(gate_index: int) -> void:
	if session_mode != &"race" or not _started or rules.finished:
		return
	var result := rules.register_gate(gate_index, _time)
	if not bool(result.get("accepted", false)):
		return
	if bool(result.get("finished", false)):
		_finish_race()
	elif str(result.get("reason", "")) == "lap_completed":
		var lap_time := float(result.get("lap_time", 0.0))
		if car != null and car.config != null:
			SaveManager.record_lap(str(car.config.id), lap_time, int(Time.get_unix_time_from_system()))
		lap_completed.emit(int(result.get("lap", 1)), lap_time)


func race_time() -> float:
	return _time


func is_running() -> bool:
	return _started and not rules.finished


func _physics_process(delta: float) -> void:
	if session_mode == &"free_drive":
		return
	if not _started:
		_countdown_left = maxf(0.0, _countdown_left - delta)
		var whole := int(ceilf(_countdown_left))
		countdown_changed.emit(str(whole) if whole > 0 else "GO!")
		if _countdown_left <= 0.0:
			_started = true
			_time = 0.0
			if car != null:
				car.set_controls_enabled(true)
			# Enter RACING (not COUNTDOWN) so pause, resume and restart stay legal
			# for the whole race instead of being refused by GameState.
			if GameManager.current_state() == GameState.State.COUNTDOWN:
				GameManager.transition_to(GameState.State.RACING)
			race_started.emit()
			get_tree().create_timer(0.9).timeout.connect(_clear_countdown)
		return
	if not rules.finished:
		_time += delta


func _clear_countdown() -> void:
	countdown_changed.emit("")


func _finish_race() -> void:
	if car != null:
		car.set_controls_enabled(false)
	var summary := {
		"total_time": rules.finish_time,
		"laps": rules.laps_completed,
		"best_lap": rules.best_lap_time(),
		"lap_times": rules.lap_times.duplicate(),
	}
	race_finished.emit(summary)
	GameManager.transition_to(GameState.State.RESULTS)
