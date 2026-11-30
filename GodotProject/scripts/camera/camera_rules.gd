class_name CameraRules
extends RefCounted

## Pure chase-camera maths, split out so the feel can be tested without a
## viewport: speed FOV, frame-rate-independent smoothing, trauma shake and
## camera-clip limits.

const BASE_FOV := 62.0
const MAX_FOV := 82.0
const BOOST_FOV_KICK := 7.0
const MIN_CAMERA_HEIGHT := 0.55
const MAX_TRAUMA := 1.0
const SHAKE_FREQUENCY := 23.0


## FOV grows with speed and gets an extra kick under nitro.
static func speed_fov(speed_ratio: float, boosting: bool, boost_blend: float = 1.0) -> float:
	var ratio := clampf(speed_ratio, 0.0, 1.0)
	var eased := sqrt(ratio)  # most of the widening happens in the usable range
	var target := lerpf(BASE_FOV, MAX_FOV, eased)
	if boosting:
		target += BOOST_FOV_KICK * clampf(boost_blend, 0.0, 1.0)
	return clampf(target, BASE_FOV, MAX_FOV + BOOST_FOV_KICK)


## Exponential smoothing that behaves identically at any frame rate.
static func smooth(current: float, target: float, half_life: float, delta: float) -> float:
	if half_life <= 0.0001:
		return target
	var weight := 1.0 - pow(0.5, delta / half_life)
	return lerpf(current, target, clampf(weight, 0.0, 1.0))


static func smooth_vector(current: Vector3, target: Vector3, half_life: float, delta: float) -> Vector3:
	var weight := 1.0 - pow(0.5, delta / maxf(half_life, 0.0001))
	return current.lerp(target, clampf(weight, 0.0, 1.0))


## Adds energy to the shake model; trauma decays linearly and is clamped.
static func add_trauma(current: float, amount: float) -> float:
	return clampf(current + amount, 0.0, MAX_TRAUMA)


static func decay_trauma(current: float, delta: float, decay_per_second: float = 0.9) -> float:
	return clampf(current - decay_per_second * delta, 0.0, MAX_TRAUMA)


## Deterministic shake offset; trauma^2 makes small knocks subtle.
static func shake_offset(trauma: float, time_seconds: float, seed_offset: float = 0.0) -> Vector3:
	var amount := clampf(trauma, 0.0, 1.0)
	amount *= amount
	if amount <= 0.0001:
		return Vector3.ZERO
	var t := time_seconds * SHAKE_FREQUENCY
	return Vector3(
		sin(t * 1.13 + seed_offset) * 0.24,
		sin(t * 1.71 + seed_offset * 2.0) * 0.18,
		sin(t * 0.93 + seed_offset * 3.0) * 0.12,
	) * amount


static func shake_roll(trauma: float, time_seconds: float) -> float:
	var amount := clampf(trauma, 0.0, 1.0)
	amount *= amount
	return sin(time_seconds * SHAKE_FREQUENCY * 0.71) * 0.035 * amount


## Keeps the camera above the sampled ground with a safety margin.
static func keep_above_ground(desired: Vector3, ground_y: float, height: float) -> Vector3:
	var result := desired
	result.y = maxf(result.y, ground_y + maxf(height, MIN_CAMERA_HEIGHT))
	return result


## Shortens a boom that would pass through geometry.
static func clip_distance(desired_distance: float, hit_distance: float, margin: float = 0.35) -> float:
	if hit_distance <= 0.0:
		return desired_distance
	return clampf(minf(desired_distance, hit_distance - margin), 2.2, desired_distance)


## Blends the camera's look heading toward the direction of travel while
## drifting, so the car visibly rotates on screen without whipping the camera.
static func drift_look_yaw(car_forward_yaw: float, velocity_yaw: float, slip_deg: float, speed_mps: float) -> float:
	if speed_mps < 4.0:
		return car_forward_yaw
	var blend := clampf((absf(slip_deg) - 6.0) / 40.0, 0.0, 0.55)
	return lerp_angle(car_forward_yaw, velocity_yaw, blend)
