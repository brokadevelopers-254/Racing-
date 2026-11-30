extends MigrationTestCase

## Drift scoring rules: start threshold, combo growth and cap, grace banking,
## cancellation on a hard impact and frame-rate independence.


func suite_name() -> String:
	return "gate 2 drift scoring"


func run() -> void:
	_test_start_threshold()
	_test_combo_growth_and_cap()
	_test_grace_banking()
	_test_impact_cancels()
	_test_frame_rate_independence()
	_test_totals()
	_test_bank_reports_multiplier()


func _tick(drift: DriftSystem, seconds: float, fps: int, slip: float, speed: float) -> Dictionary:
	var dt := 1.0 / float(fps)
	var last: Dictionary = {}
	for step in int(round(seconds * float(fps))):
		last = drift.tick(dt, slip, speed, true)
	return last


func _test_start_threshold() -> void:
	var drift := DriftSystem.new()
	_tick(drift, 2.0, 60, 5.0, 30.0)
	check(not drift.active, "gentle cornering does not start a drift")
	_tick(drift, 0.1, 60, 20.0, 30.0)
	check(drift.active, "a committed slide starts a drift")
	var slow := DriftSystem.new()
	_tick(slow, 1.0, 60, 30.0, 4.0)
	check(not slow.active, "a stationary car cannot farm drift points")


func _test_combo_growth_and_cap() -> void:
	var drift := DriftSystem.new()
	_tick(drift, 0.5, 60, 30.0, 30.0)
	var early := drift.combo
	_tick(drift, 5.0, 60, 30.0, 30.0)
	check(drift.combo > early, "combo grows during a long drift (%.0f -> %.0f)" % [early, drift.combo])
	_tick(drift, 30.0, 60, 30.0, 30.0)
	check_float(drift.combo, DriftSystem.MAX_MULTIPLIER, 0.001, "combo caps at the configured maximum")
	check(drift.displayed_score > 100, "a long fast drift scores real points (%d)" % drift.displayed_score)


func _test_grace_banking() -> void:
	var drift := DriftSystem.new()
	_tick(drift, 1.5, 60, 26.0, 28.0)
	var score := drift.displayed_score
	check(score > 0, "drift accumulates score")
	# A brief correction inside the grace window must not bank or cancel.
	var stale := drift.tick(0.2, 2.0, 28.0, true)
	check(not bool(stale.get("banked", false)), "a short correction does not instantly bank")
	check(drift.active, "the drift stays alive during the grace window")
	_tick(drift, DriftSystem.GRACE_SECONDS + 0.05, 60, 2.0, 28.0)
	check(not drift.active, "the drift ends after the grace window")
	check(drift.banked_total >= score, "the accumulated score is banked (%d)" % drift.banked_total)
	check(drift.best_single >= score, "best single drift is tracked")


func _test_impact_cancels() -> void:
	var drift := DriftSystem.new()
	_tick(drift, 2.0, 60, 30.0, 30.0)
	var before := drift.displayed_score
	check(before > 0, "there is score to lose")
	check(drift.impact(0.9), "a hard impact cancels the drift")
	check(not drift.active, "the drift is no longer active after a crash")
	check_equal(drift.banked_total, 0, "a cancelled drift is not banked")
	check_equal(drift.displayed_score, 0, "the un-banked score is wiped")
	var soft := drift.impact(0.2)
	check(not soft, "a light tap does not cancel")


func _test_frame_rate_independence() -> void:
	var at_30 := DriftSystem.new()
	_tick(at_30, 3.0, 30, 24.0, 26.0)
	var at_60 := DriftSystem.new()
	_tick(at_60, 3.0, 60, 24.0, 26.0)
	var at_144 := DriftSystem.new()
	_tick(at_144, 3.0, 144, 24.0, 26.0)
	check(absf(float(at_30.displayed_score) - float(at_60.displayed_score)) <= 6.0, "drift score is stable at 30 vs 60 Hz (%d / %d)" % [at_30.displayed_score, at_60.displayed_score])
	check(absf(float(at_144.displayed_score) - float(at_60.displayed_score)) <= 4.0, "drift score is stable at 144 vs 60 Hz (%d / %d)" % [at_144.displayed_score, at_60.displayed_score])


func _test_bank_reports_multiplier() -> void:
	var drift := DriftSystem.new()
	# Lambdas capture by value, so the reported multiplier is collected in an
	# array the callback can append to.
	var banked: Array[float] = []
	drift.drift_banked.connect(func(_points: int, multiplier: float, _total: int) -> void:
		banked.append(multiplier))
	_tick(drift, 12.0, 60, 30.0, 30.0)
	var combo := drift.combo
	check(combo > 1.0, "a long drift builds a multiplier before banking (x%.0f)" % combo)
	_tick(drift, 1.2, 60, 0.0, 30.0)
	var reported := banked[0] if not banked.is_empty() else 0.0
	check(reported > 1.0, "the bank signal reports the earned multiplier, not x1 (x%.0f)" % reported)
	check_float(reported, combo, 0.001, "the bank signal reports the combo at the end of the drift")
	check_float(drift.combo, 1.0, 0.001, "the combo resets only after banking")


func _test_totals() -> void:
	var drift := DriftSystem.new()
	_tick(drift, 2.0, 60, 28.0, 26.0)
	_tick(drift, 1.2, 60, 0.0, 26.0)
	var first := drift.banked_total
	check(first > 0, "first drift banks (%d)" % first)
	_tick(drift, 2.0, 60, -30.0, 30.0)
	_tick(drift, 1.2, 60, 0.0, 30.0)
	check(drift.banked_total > first, "second drift adds to the session total (%d)" % drift.banked_total)
	drift.reset()
	check_equal(drift.banked_total, 0, "reset clears the session total")
