extends MigrationTestCase

## Touch HUD layout across phone aspect ratios and safe areas. Verifies every
## control is reachable, large enough for a thumb and never off-screen.

const SIZES: Array[Vector2] = [
	Vector2(1280, 720),   # 16:9
	Vector2(1920, 1080),  # 16:9 large
	Vector2(2340, 1080),  # 19.5:9 modern Android
	Vector2(2400, 1080),  # 20:9
	Vector2(1024, 768),   # 4:3 tablet
	Vector2(800, 360),    # small landscape
]


func suite_name() -> String:
	return "gate 2 mobile layout"


func run() -> void:
	for view: Vector2 in SIZES:
		_test_layout(view, Rect2(Vector2.ZERO, view), false)
	# A phone with a notch and gesture bar: the usable rect is inset.
	var phone := Vector2(2340, 1080)
	_test_layout(phone, Rect2(0.0, 34.0, 2340.0, 1000.0), true)
	_test_narrow_override()


func _test_layout(view: Vector2, safe: Rect2, narrow: bool) -> void:
	var layout := MobileControls.compute_layout(view, safe, narrow)
	var rects: Dictionary = layout["rects"]
	var name := "%.0fx%.0f" % [view.x, view.y]
	check_equal(rects.size(), 4, "%s: four action targets" % name)

	var bounds := Rect2(Vector2.ZERO, view)
	var centres: Array[Vector2] = []
	for action: String in rects.keys():
		var rect: Rect2 = rects[action]
		check(rect.size.x >= MobileControls.MIN_TOUCH_PX, "%s: %s is at least the minimum touch size (%.0f)" % [name, action, rect.size.x])
		check(rect.size.x <= 140.0, "%s: %s is not oversized (%.0f)" % [name, action, rect.size.x])
		check(bounds.grow(2.0).encloses(rect), "%s: %s fits on screen" % [name, action])
		check(rect.get_center().y > view.y * 0.45, "%s: %s sits in the thumb zone" % [name, action])
		centres.append(rect.get_center())

	for first in centres.size():
		for second in range(first + 1, centres.size()):
			var gap := centres[first].distance_to(centres[second])
			var radius_a: float = (rects.values()[first] as Rect2).size.x * 0.5
			var radius_b: float = (rects.values()[second] as Rect2).size.x * 0.5
			check(gap >= radius_a + radius_b - 8.0, "%s: touch targets %d and %d do not overlap" % [name, first, second])

	var steer_center: Vector2 = layout["steer_center"]
	var steer_radius := float(layout["steer_radius"])
	check(steer_center.x - steer_radius >= -1.0, "%s: steering pad starts on screen" % name)
	check(steer_center.x + steer_radius <= view.x * 0.52, "%s: steering pad stays in the left half" % name)
	check(steer_center.y + steer_radius <= view.y + 1.0, "%s: steering pad does not leave the bottom" % name)
	check(steer_radius >= 90.0, "%s: steering pad is large enough to steer with a thumb (%.0f)" % [name, steer_radius])
	if safe.position.x > 0.0 or safe.position.y > 0.0:
		var accel: Rect2 = rects["accelerate"]
		check(accel.get_center().y < safe.position.y + safe.size.y, "%s: pedals respect the safe area" % name)


func _test_narrow_override() -> void:
	var view := Vector2(2340, 1080)
	var normal := MobileControls.compute_layout(view, Rect2(Vector2.ZERO, view), false)
	var narrow := MobileControls.compute_layout(view, Rect2(Vector2.ZERO, view), true)
	var normal_handbrake: Rect2 = normal["rects"]["handbrake"]
	var narrow_handbrake: Rect2 = narrow["rects"]["handbrake"]
	check(narrow_handbrake.get_center() != normal_handbrake.get_center(), "narrow layout repositions the handbrake")
	check(narrow_handbrake.size.x <= normal_handbrake.size.x, "narrow handbrake is never larger than normal")
