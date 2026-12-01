class_name ShiftLights
extends Control

## 12-LED motorsport shift-light strip: Expressway Mint -> Amber -> Red limiter.

var _ratio: float = 0.0
var _blink: float = 0.0


func set_rpm_ratio(ratio: float, delta: float = 0.016) -> void:
	_ratio = clampf(ratio, 0.0, 1.0)
	_blink = fmod(_blink + delta * 14.0, TAU)
	queue_redraw()


func _draw() -> void:
	var count := 12
	var gap := 3.0
	var led_w := maxf(4.0, (size.x - gap * float(count - 1)) / float(count))
	var led_h := maxf(6.0, size.y)
	var active := int(round(_ratio * float(count)))
	var flash := _ratio >= 0.92 and sin(_blink) > 0.0
	for i in count:
		var x := float(i) * (led_w + gap)
		var rect := Rect2(x, 0.0, led_w, led_h)
		var col := Color(1.0, 1.0, 1.0, 0.12)
		if i < active:
			if i >= 9 or flash:
				col = UiTheme.RED
			elif i >= 6:
				col = UiTheme.ACCENT
			else:
				col = UiTheme.EXPRESSWAY_MINT
		draw_rect(rect, col)
