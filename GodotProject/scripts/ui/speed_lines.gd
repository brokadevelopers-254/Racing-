class_name SpeedLines
extends Control

## Cheap 2D speed streaks drawn toward the screen edges. Intensity rises with
## speed and jumps under nitro; nothing is drawn when the car is slow, so the
## cost is zero while cruising.

const LINE_COUNT := 26

var intensity: float = 0.0
var _phase: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func set_speed(speed_ratio: float, boosting: bool, delta: float) -> void:
	var target := clampf((speed_ratio - 0.45) / 0.55, 0.0, 1.0)
	if boosting:
		target = maxf(target, 0.85)
	intensity = move_toward(intensity, target, delta * 3.0)
	if intensity > 0.01:
		_phase += delta * (1.2 + intensity * 2.0)
		queue_redraw()
	elif intensity > 0.001:
		# One last redraw once the streaks have faded out, so the final faint
		# frame is not left on screen when the car slows down.
		intensity = 0.0
		queue_redraw()


func _draw() -> void:
	if intensity <= 0.01:
		return
	var view := size if size.x > 1.0 else get_viewport_rect().size
	var centre := view * 0.5
	var max_radius := Vector2(view.x, view.y).length() * 0.62
	for index in LINE_COUNT:
		var fraction := float(index) / float(LINE_COUNT)
		var angle := fraction * TAU + sin(_phase + float(index)) * 0.05
		var direction := Vector2(cos(angle), sin(angle))
		var inner := max_radius * (0.55 + 0.12 * sin(_phase * 1.7 + float(index)))
		var outer := max_radius * (0.85 + 0.1 * sin(_phase * 2.3 + float(index) * 1.3))
		var alpha := 0.10 * intensity * (0.6 + 0.4 * sin(_phase * 3.0 + float(index)))
		draw_line(centre + direction * inner, centre + direction * outer, Color(0.85, 0.95, 1.0, alpha), 2.0, true)
		draw_line(
			centre + direction * (inner + 18.0),
			centre + direction * outer,
			Color(1.0, 0.75, 0.4, alpha * 0.7) if intensity > 0.75 else Color(0.85, 0.95, 1.0, alpha),
			1.0,
			true,
		)
