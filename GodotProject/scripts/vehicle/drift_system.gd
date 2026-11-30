class_name DriftSystem
extends RefCounted

## Drift scoring and combo tracking.
##
## A drift starts above a slip-angle threshold, keeps scoring while the car
## stays sideways, and banks after a short grace period so a quick correction
## does not instantly kill a combo. A hard impact cancels the run instead of
## banking it. Pure and frame-rate independent, so the same rules can be tested
## headlessly and replayed from telemetry.

signal drift_started
signal drift_banked(points: int, multiplier: float, total: int)
signal drift_cancelled(points_lost: int)

const START_SLIP_DEG := 12.0
const KEEP_SLIP_DEG := 7.0
const MIN_SPEED_MPS := 8.5
const GRACE_SECONDS := 0.85
const COMBO_STEP_SECONDS := 2.2
const MAX_MULTIPLIER := 5.0
const IMPACT_CANCEL := 0.55

var active := false
var score: float = 0.0
var displayed_score: int = 0
var combo: float = 1.0
var drift_time: float = 0.0
var grace: float = 0.0
var banked_total: int = 0
var best_single: int = 0
var _pending_milestone: float = COMBO_STEP_SECONDS


func tick(delta: float, slip_deg: float, speed_mps: float, grounded: bool = true) -> Dictionary:
	var dt := clampf(delta, 0.0, 0.1)
	var sideways := absf(slip_deg) >= (KEEP_SLIP_DEG if active else START_SLIP_DEG)
	var fast_enough := speed_mps >= MIN_SPEED_MPS
	var valid := sideways and fast_enough and grounded

	if not active:
		if valid:
			active = true
			score = 0.0
			combo = 1.0
			drift_time = 0.0
			grace = 0.0
			_pending_milestone = COMBO_STEP_SECONDS
			drift_started.emit()
		else:
			displayed_score = 0
		return {"active": active, "banked": false, "cancelled": false, "score": 0, "multiplier": combo}

	if valid:
		grace = 0.0
		drift_time += dt
		# Points reward angle and speed, not raw time: a fast committed drift is
		# worth more than a slow lazy one.
		var angle_factor := clampf((absf(slip_deg) - KEEP_SLIP_DEG) / 34.0, 0.08, 1.6)
		var speed_factor := clampf(speed_mps / 26.0, 0.35, 1.8)
		score += 42.0 * angle_factor * speed_factor * combo * dt
		if drift_time >= _pending_milestone and combo < MAX_MULTIPLIER:
			combo = minf(MAX_MULTIPLIER, combo + 1.0)
			_pending_milestone += COMBO_STEP_SECONDS
		displayed_score = int(score)
		return {"active": true, "banked": false, "cancelled": false, "score": int(score), "multiplier": combo}

	# Not a valid drift this frame: give the player a grace window to catch it.
	grace += dt
	if grace >= GRACE_SECONDS:
		return _bank()
	displayed_score = int(score)
	return {"active": true, "banked": false, "cancelled": false, "score": int(score), "multiplier": combo}


## A collision above the cancel threshold wipes the un-banked score.
func impact(severity: float) -> bool:
	if not active or severity < IMPACT_CANCEL:
		return false
	var lost := int(score)
	active = false
	score = 0.0
	combo = 1.0
	drift_time = 0.0
	grace = 0.0
	displayed_score = 0
	drift_cancelled.emit(lost)
	return true


## Cancels an in-progress drift without banking and without wiping session
## totals; used by track recovery so a respawn is not punished as a crash.
func abort() -> void:
	active = false
	score = 0.0
	displayed_score = 0
	combo = 1.0
	drift_time = 0.0
	grace = 0.0


func reset() -> void:
	active = false
	score = 0.0
	displayed_score = 0
	combo = 1.0
	drift_time = 0.0
	grace = 0.0
	banked_total = 0
	best_single = 0
	_pending_milestone = COMBO_STEP_SECONDS


func _bank() -> Dictionary:
	var points := int(score)
	# The multiplier is the one the drift was worth when it ended; report it
	# before the combo resets, otherwise every bank popup reads x1.
	var final_combo := combo
	active = false
	score = 0.0
	grace = 0.0
	combo = 1.0
	drift_time = 0.0
	displayed_score = 0
	if points > 0:
		banked_total += points
		best_single = maxi(best_single, points)
		drift_banked.emit(points, final_combo, banked_total)
	return {"active": false, "banked": points > 0, "cancelled": false, "score": points, "multiplier": final_combo}
