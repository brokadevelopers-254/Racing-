extends MigrationTestCase

## Deterministic rules tests: ordered gates, rejected skips/duplicates, laps,
## finish classification and standings ordering.


func suite_name() -> String:
	return "race rules"


func run() -> void:
	_test_ordered_lap()
	_test_rejections()
	_test_three_lap_finish()
	_test_standings()
	_test_state_machine()


func _test_ordered_lap() -> void:
	var rules := RaceRules.new(3)
	var accepted := 0
	for gate in 7:
		var result := rules.register_gate(gate, float(gate) * 10.0 + 1.0)
		if bool(result.get("accepted", false)):
			accepted += 1
	check_equal(accepted, 7, "an in-order lap accepts all seven gates")
	check_equal(rules.laps_completed, 1, "crossing the finish gate completes lap 1")
	check_equal(rules.next_gate, 0, "the next gate resets for lap 2")
	check_equal(rules.lap_times.size(), 1, "lap 1 records exactly one lap time")
	check_float(rules.lap_times[0], 61.0, 0.001, "lap time is measured from the lap start")
	check_equal(rules.finished, false, "one lap does not finish a three-lap race")


func _test_rejections() -> void:
	var rules := RaceRules.new(3)
	check(not bool(rules.register_gate(1, 1.0).get("accepted", true)), "a skipped first gate is rejected")
	check(not bool(rules.register_gate(6, 2.0).get("accepted", true)), "crossing the finish first is rejected")
	check(bool(rules.register_gate(0, 3.0).get("accepted", false)), "the correct first gate is accepted")
	check(not bool(rules.register_gate(0, 4.0).get("accepted", true)), "a duplicated gate is rejected")
	check(not bool(rules.register_gate(2, 5.0).get("accepted", true)), "an out-of-order gate is rejected")
	check(not bool(rules.register_gate(99, 6.0).get("accepted", true)), "an invalid gate index is rejected")
	check(not bool(rules.register_gate(1, 2.0).get("accepted", true)), "a backwards clock sample is rejected")
	check_equal(rules.next_gate, 1, "rejections leave progression untouched")


func _test_three_lap_finish() -> void:
	var rules := RaceRules.new(3)
	var time := 0.0
	for lap in 3:
		for gate in 7:
			time += 10.0
			var result := rules.register_gate(gate, time)
			if bool(result.get("finished", false)):
				check_equal(lap, 2, "the race only finishes on the final lap")
	check(rules.finished, "three complete laps finish the race")
	check_equal(rules.laps_completed, 3, "three laps are counted")
	check_float(rules.finish_time, 210.0, 0.001, "finish time is the finish-gate crossing time")
	check_equal(rules.lap_times.size(), 3, "every lap has a recorded lap time")
	check_float(rules.best_lap_time(), 70.0, 0.001, "best lap is the fastest lap time")
	check(not bool(rules.register_gate(0, 500.0).get("accepted", true)), "no gates are accepted after the finish")


func _test_standings() -> void:
	var entries: Array = [
		{"id": "rival", "finished": false, "laps_completed": 1, "next_gate": 4, "distance_to_next": 40.0},
		{"id": "player", "finished": false, "laps_completed": 2, "next_gate": 1, "distance_to_next": 90.0},
		{"id": "winner", "finished": true, "finish_time": 200.0, "laps_completed": 3, "next_gate": 0},
		{"id": "early", "finished": true, "finish_time": 190.0, "laps_completed": 3, "next_gate": 0},
	]
	var ordered := RaceRules.order_standings(entries)
	check_equal(str(ordered[0].get("id", "")), "early", "fastest finisher is classified first")
	check_equal(str(ordered[1].get("id", "")), "winner", "second finisher follows")
	check_equal(str(ordered[2].get("id", "")), "player", "unfinished racer with more progress comes next")
	check_equal(str(ordered[3].get("id", "")), "rival", "least progress is classified last")


func _test_state_machine() -> void:
	var state := GameState.new()
	check_equal(state.current, GameState.State.MENU, "the game starts in MENU")
	check(state.transition_to(GameState.State.COUNTDOWN), "MENU -> COUNTDOWN is legal")
	check(state.transition_to(GameState.State.RACING), "COUNTDOWN -> RACING is legal")
	check(state.transition_to(GameState.State.PAUSED), "RACING -> PAUSED is legal")
	check(state.transition_to(GameState.State.RACING), "PAUSED -> RACING is legal")
	check(state.transition_to(GameState.State.PAUSED), "RACING -> PAUSED is legal again")
	check(state.transition_to(GameState.State.COUNTDOWN), "PAUSED -> COUNTDOWN is legal so Restart reloads a race")
	check(state.transition_to(GameState.State.RACING), "COUNTDOWN -> RACING is legal after a restart")
	check(state.transition_to(GameState.State.PAUSED), "RACING -> PAUSED is legal after a restart")
	check(state.transition_to(GameState.State.RESULTS), "RACING -> RESULTS is legal")
	check(not state.transition_to(GameState.State.PAUSED), "RESULTS -> PAUSED is rejected")
	check(state.transition_to(GameState.State.MENU), "RESULTS -> MENU is legal")
	check(state.transition_to(GameState.State.FREE_DRIVE), "MENU -> FREE_DRIVE is legal")
	check(state.transition_to(GameState.State.MENU), "FREE_DRIVE -> MENU is legal")
	check_equal(GameState.state_name(GameState.State.RACING), "RACING", "state names are stable")
