class_name SpeedDial
extends Control

## Gate 3 radial motorsport arc gauge: draws a sweeping RPM & speed arc
## (Expressway Mint -> Golden-Hour Amber -> Red Limiter) with tick marks.

var _rpm_ratio: float = 0.0
var _speed_ratio: float = 0.0
var _boosting: bool = false


func set_telemetry(rpm_ratio: float, speed_ratio: float, boosting: bool) -> void:
	_rpm_ratio = clampf(rpm_ratio, 0.0, 1.0)
	_speed_ratio = clampf(speed_ratio, 0.0, 1.0)
	_boosting = boosting
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	var radius := minf(size.x, size.y) * 0.44
	if radius < 12.0:
		return
	var start_angle := deg_to_rad(135.0)
	var sweep := deg_to_rad(270.0)
	var end_angle := start_angle + sweep

	# Background track
	draw_arc(centre, radius, start_angle, end_angle, 48, Color(1.0, 1.0, 1.0, 0.12), 7.0, true)

	# Tick marks around the arc
	for i in 10:
		var t := float(i) / 9.0
		var ang := start_angle + sweep * t
		var dir := Vector2(cos(ang), sin(ang))
		var col := UiTheme.RED if i >= 8 else Color(1.0, 1.0, 1.0, 0.35)
		draw_line(centre + dir * (radius - 9.0), centre + dir * (radius - 3.0), col, 2.0, true)

	# Active sweeping RPM arc
	if _rpm_ratio > 0.01:
		var active_end := start_angle + sweep * _rpm_ratio
		var arc_col := UiTheme.EXPRESSWAY_MINT
		if _boosting:
			arc_col = UiTheme.CYAN
		elif _rpm_ratio > 0.86:
			arc_col = UiTheme.RED
		elif _rpm_ratio > 0.58:
			arc_col = UiTheme.ACCENT
		draw_arc(centre, radius, start_angle, active_end, 48, arc_col, 7.0, true)
		# Glowing tip dot
		var tip := centre + Vector2(cos(active_end), sin(active_end)) * radius
		draw_circle(tip, 5.0, Color(1.0, 1.0, 1.0, 0.95))

	# Inner thin speed-ratio ring
	if _speed_ratio > 0.01:
		draw_arc(centre, radius - 12.0, start_angle, start_angle + sweep * _speed_ratio, 36,
			Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.65), 2.5, true)
