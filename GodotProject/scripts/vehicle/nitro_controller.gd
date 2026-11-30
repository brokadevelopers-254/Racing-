class_name NitroController
extends RefCounted

## Nitrous state machine: READY -> ACTIVE (3.5 s) -> COOLDOWN (6.0 s) -> READY.
## Pure and frame-rate independent; the vehicle controller only asks for a boost
## and reads the multiplier.

enum Phase { READY, ACTIVE, COOLDOWN }

var duration_seconds: float = 3.5
var recharge_seconds: float = 6.0
var multiplier: float = 1.42

var phase: Phase = Phase.READY
var timer: float = 0.0


func _init(
	boost_duration: float = 3.5,
	boost_recharge: float = 6.0,
	boost_multiplier: float = 1.42,
) -> void:
	duration_seconds = boost_duration
	recharge_seconds = boost_recharge
	multiplier = boost_multiplier


## Advances the state machine. `requested` is the button state: holding it never
## chains a second burst, a new burst needs a fresh READY phase and a new press.
func tick(delta: float, requested: bool) -> Phase:
	var dt := clampf(delta, 0.0, 0.1)
	match phase:
		Phase.READY:
			if requested:
				phase = Phase.ACTIVE
				timer = duration_seconds
		Phase.ACTIVE:
			timer = maxf(0.0, timer - dt)
			if timer <= 0.0:
				phase = Phase.COOLDOWN
				timer = recharge_seconds
		Phase.COOLDOWN:
			timer = maxf(0.0, timer - dt)
			if timer <= 0.0:
				phase = Phase.READY
				timer = 0.0
	return phase


func is_active() -> bool:
	return phase == Phase.ACTIVE


func speed_multiplier() -> float:
	return multiplier if phase == Phase.ACTIVE else 1.0


## 0..1 for the HUD bar: drains while active, refills during cooldown.
func charge() -> float:
	match phase:
		Phase.ACTIVE:
			return clampf(timer / maxf(duration_seconds, 0.001), 0.0, 1.0)
		Phase.COOLDOWN:
			return clampf(1.0 - timer / maxf(recharge_seconds, 0.001), 0.0, 1.0)
		_:
			return 1.0


func reset() -> void:
	phase = Phase.READY
	timer = 0.0
