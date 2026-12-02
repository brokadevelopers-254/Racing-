class_name MobileControls
extends Control

## Gate 2 landscape touch HUD.
##
## Left thumb: analog steering pad (drag anywhere in the left half, spring back
## to centre). Right thumb: accelerator, brake, handbrake and nitro, laid out so
## all four are reachable without moving the hand. Every finger is tracked by
## device index and owns at most one control, which makes simultaneous
## steer + throttle + nitro + handbrake work.
##
## Mouse input is accepted too, so the same layout can be exercised on desktop.
## Rects are recomputed from the viewport and safe area on resize, and the whole
## layout is covered by an automated test across common phone aspect ratios.

signal pause_requested

const ACTIONS: Dictionary = {
	"accelerate": "GO",
	"brake": "BRAKE",
	"nitro": "NOS",
	"handbrake": "DRIFT",
	"steer_left": "<",
	"steer_right": ">",
}
const STEER_DEADZONE := 0.12
const MIN_TOUCH_PX := 66.0
const PAD_RADIUS_RATIO := 0.19

@export var opacity: float = 0.78

var _touch_actions: Dictionary = {}
var _action_owners: Dictionary = {}
var _rects: Dictionary = {}
var _steer_center := Vector2.ZERO
var _steer_touch := -1
var _steer_radius := 100.0
var _steer_value := 0.0
var _steer_fade := 0.0
var _pressed_visual: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(true)
	resized.connect(_layout)
	var viewport := get_viewport()
	if viewport != null:
		# The control can be ready before the window has its real size (the
		# offline capture harness, or a scene loaded during a resize). Without
		# this the rects stay empty and nothing is drawn at all.
		viewport.size_changed.connect(_layout)
	var sm := get_node_or_null("/root/SettingsManager")
	if sm != null:
		layout_mode_name = str(sm.call("control_layout"))
	_layout()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			release_all()


func _exit_tree() -> void:
	# Never leave a global input action held across a scene change.
	release_all()


## Pure layout maths, independent of the node, so placement can be tested for
## every phone aspect ratio in the headless suite.
static func compute_layout(view: Vector2, safe: Rect2, narrow: bool = false) -> Dictionary:
	if safe.size.x <= 1.0 or safe.size.y <= 1.0:
		safe = Rect2(Vector2.ZERO, view)
	var inset := clampf(minf(view.x, view.y) * 0.035, 12.0, 40.0)
	var left := safe.position.x + inset
	var right := safe.position.x + safe.size.x - inset
	var bottom := safe.position.y + safe.size.y - inset

	var short_side := minf(view.x, view.y)
	var pedal_size := clampf(short_side * 0.19, MIN_TOUCH_PX, 132.0)
	var small_size := clampf(short_side * 0.145, MIN_TOUCH_PX, 100.0)
	var steer_radius := clampf(short_side * PAD_RADIUS_RATIO, 96.0, 190.0)
	var steer_center := Vector2(left + steer_radius * 0.86, bottom - steer_radius * 0.86)

	var rects: Dictionary = {}
	rects["accelerate"] = _circle_rect(right - pedal_size * 0.52, bottom - pedal_size * 0.52, pedal_size)
	rects["brake"] = _circle_rect(right - pedal_size * 1.62, bottom - pedal_size * 0.55, small_size + 6.0)
	rects["nitro"] = _circle_rect(right - pedal_size * 0.55, bottom - pedal_size * 1.75, small_size)
	rects["handbrake"] = _circle_rect(right - pedal_size * 1.7, bottom - pedal_size * 1.78, small_size)
	# Keep the nitro bar (bottom centre) clear on narrow screens.
	if narrow:
		rects["handbrake"] = _circle_rect(right - pedal_size * 1.82, bottom - pedal_size * 1.9, small_size - 6.0)
	return {"rects": rects, "steer_center": steer_center, "steer_radius": steer_radius}


static func _circle_rect(center_x: float, center_y: float, diameter: float) -> Rect2:
	var centre := Vector2(center_x, center_y)
	return Rect2(centre - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter))


func _layout() -> void:
	var view: Vector2 = size if size.x > 10.0 else get_viewport_rect().size
	var safe := Rect2(Vector2.ZERO, view)
	var display_safe := DisplayServer.get_display_safe_area()
	if display_safe.size.x > 0 and display_safe.size.y > 0:
		# Convert the Android safe-area rect into this Control's coordinates.
		# The safe area is reported in *screen* pixels, so on a windowed desktop
		# (or the capture harness) it can be larger than the window and push the
		# controls off-screen; it is only trusted where it is a sane subset.
		var window_size := Vector2(DisplayServer.window_get_size())
		if window_size.x > 0.0 and window_size.y > 0.0:
			var ratio: Vector2 = view / window_size
			var scaled := Rect2(Vector2(display_safe.position) * ratio,
				Vector2(display_safe.size) * ratio).intersection(Rect2(Vector2.ZERO, view))
			if scaled.size.x > view.x * 0.5 and scaled.size.y > view.y * 0.5:
				safe = scaled

	var narrow := view.x / maxf(view.y, 1.0) < 1.7
	var layout := compute_layout(view, safe, narrow)
	_rects = layout["rects"]
	_steer_center = layout["steer_center"]
	_steer_radius = float(layout["steer_radius"])
	_pressed_visual.clear()
	queue_redraw()


func _input(event: InputEvent) -> void:
	# The HUD layer runs while the tree is paused, so a tap on a pause-menu
	# button that overlaps a control must not press throttle or steering.
	if get_tree().paused or not visible or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_press(touch.index, touch.position)
		else:
			_release(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _steer_touch:
			_update_steer(drag.position)
		elif _touch_actions.has(drag.index):
			var action: String = _touch_actions[drag.index]
			if not (_rects[action] as Rect2).grow(24.0).has_point(drag.position):
				_release(drag.index)
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			if mouse.pressed:
				_press(1000, mouse.position)
			else:
				_release(1000)


func _press(index: int, point: Vector2) -> void:
	if _touch_actions.has(index) or _action_owners.has(index):
		return
	var steering_hit := _steer_zone().has_point(point)
	if steering_hit and _steer_touch == -1:
		_steer_touch = index
		# The pad has a fixed centre so the drawn wheel and the input agree.
		_update_steer(point)
		return
	for action: String in _rects.keys():
		if (_rects[action] as Rect2).has_point(point) and not _action_owners.has(action):
			_touch_actions[index] = action
			_action_owners[action] = index
			Input.action_press(action)
			_pressed_visual[action] = true
			queue_redraw()
			return


func _release(index: int) -> void:
	if index == _steer_touch:
		_steer_touch = -1
		_steer_value = 0.0
		Input.action_release("steer_left")
		Input.action_release("steer_right")
		queue_redraw()
		return
	if not _touch_actions.has(index):
		return
	var action: String = _touch_actions[index]
	_touch_actions.erase(index)
	_action_owners.erase(action)
	_pressed_visual.erase(action)
	Input.action_release(action)
	queue_redraw()


func _update_steer(point: Vector2) -> void:
	var dx := clampf((point.x - _steer_center.x) / _steer_radius, -1.0, 1.0)
	if absf(dx) < STEER_DEADZONE:
		dx = 0.0
	else:
		dx = signf(dx) * (absf(dx) - STEER_DEADZONE) / (1.0 - STEER_DEADZONE)
	_steer_value = dx
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if dx > 0.001:
		Input.action_press("steer_right", absf(dx))
	elif dx < -0.001:
		Input.action_press("steer_left", absf(dx))
	queue_redraw()


func _steer_zone() -> Rect2:
	var view := size if size.x > 10.0 else get_viewport_rect().size
	return Rect2(0.0, view.y * 0.22, view.x * 0.46, view.y * 0.78)


func release_all() -> void:
	for action: String in _action_owners.keys():
		Input.action_release(action)
	_action_owners.clear()
	_touch_actions.clear()
	_pressed_visual.clear()
	if _steer_touch != -1:
		_steer_touch = -1
		_steer_value = 0.0
		Input.action_release("steer_left")
		Input.action_release("steer_right")
	queue_redraw()


## Read-only layout hook for the automated layout test.
func control_rects() -> Dictionary:
	return _rects.duplicate()


func steer_value() -> float:
	return _steer_value


func _process(delta: float) -> void:
	var target := 1.0 if _steer_touch != -1 or absf(_steer_value) > 0.01 else 0.0
	if not is_equal_approx(_steer_fade, target):
		_steer_fade = move_toward(_steer_fade, target, delta * 4.0)
		queue_redraw()


## Per-action identity colour: amber throttle, red brake, cyan nitro, lime drift.
const ACTION_COLORS := {
	"accelerate": Color(1.0, 0.54, 0.12),
	"brake": Color(1.0, 0.31, 0.28),
	"nitro": Color(0.36, 0.90, 0.63),
	"handbrake": Color(0.70, 0.53, 1.0),
}

var _nitro_charge: float = 1.0
var layout_mode_name: String = "pad"


func set_nitro_charge(charge: float) -> void:
	var clamped := clampf(charge, 0.0, 1.0)
	if not is_equal_approx(_nitro_charge, clamped):
		_nitro_charge = clamped
		queue_redraw()


func _draw() -> void:
	if _rects.is_empty():
		_layout()
	if _rects.is_empty():
		return
	var font := UiTheme.FONT_DISPLAY_SEMI
	_draw_steer_pad(font)
	for action: String in _rects.keys():
		var rect: Rect2 = _rects[action]
		var centre := rect.get_center()
		var pressed := bool(_pressed_visual.get(action, false))
		var radius := rect.size.x * 0.5 * (0.93 if pressed else 1.0)
		var tint: Color = ACTION_COLORS.get(action, Color(1, 0.55, 0.12))
		# Dark glass disc with a bright outer ring: it has to stay visible over
		# both pale pavement and near-black tarmac.
		draw_circle(centre, radius, Color(0.04, 0.07, 0.11, (0.72 if pressed else 0.55) * opacity))
		# A light rim carries the plate on dark tarmac, where a dark disc alone
		# disappears; the coloured ring inside it carries the action colour.
		draw_arc(centre, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.42 * opacity), 2.0, true)
		if pressed:
			draw_circle(centre, radius, Color(tint.r, tint.g, tint.b, 0.4 * opacity))
			draw_arc(centre, radius + 3.0, 0.0, TAU, 48, Color(tint.r, tint.g, tint.b, 0.5 * opacity), 7.0, true)
		if action == "nitro":
			draw_arc(centre, radius - 1.5, 0.0, TAU, 48, Color(tint.r, tint.g, tint.b, 0.22 * opacity), 2.5, true)
			draw_arc(centre, radius - 1.5, -PI * 0.5, -PI * 0.5 + TAU * _nitro_charge, 48, Color(tint.r, tint.g, tint.b, 0.98 * opacity), 3.5, true)
		else:
			draw_arc(centre, radius - 1.5, 0.0, TAU, 48, Color(tint.r, tint.g, tint.b, 0.95 * opacity), 2.5, true)
		_draw_action_icon(action, centre, radius, Color(1, 1, 1, 1.0 if pressed else 0.92))
		var label: String = ACTIONS[action]
		var font_size := int(clampf(radius * 0.3, 10.0, 16.0))
		draw_string(
			font,
			Vector2(rect.position.x, centre.y + radius * 0.72),
			label,
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			font_size,
			Color(tint.r, tint.g, tint.b, 0.95 * opacity),
		)


## Simple vector glyphs so the controls do not depend on a font icon set.
func _draw_action_icon(action: String, centre: Vector2, radius: float, tint: Color) -> void:
	var s := radius * 0.34
	match action:
		"accelerate":
			draw_colored_polygon(PackedVector2Array([
				centre + Vector2(0.0, -s), centre + Vector2(s * 0.82, s * 0.5),
				centre + Vector2(0.0, s * 0.24), centre + Vector2(-s * 0.82, s * 0.5),
			]), tint)
		"brake":
			for index in 3:
				var x := centre.x - s * 0.62 + float(index) * s * 0.62
				draw_line(Vector2(x, centre.y - s * 0.55), Vector2(x, centre.y + s * 0.55), tint, 3.0, true)
		"nitro":
			for index in 2:
				var x := centre.x - s * 0.2 + float(index) * s * 0.62
				draw_polyline(PackedVector2Array([
					Vector2(x - s * 0.3, centre.y - s * 0.5), Vector2(x + s * 0.25, centre.y),
					Vector2(x - s * 0.3, centre.y + s * 0.5),
				]), tint, 3.0, true)
		"handbrake":
			draw_arc(centre + Vector2(0.0, s * 0.5), s * 0.85, PI + 0.5, TAU - 0.5, 20, tint, 3.0, true)
			draw_circle(centre + Vector2(s * 0.7, s * 0.75), 3.0, tint)


func _draw_steer_pad(font: Font) -> void:
	if layout_mode_name == "buttons":
		var alpha_b := (0.55 + _steer_fade * 0.35) * opacity
		var bw := _steer_radius * 0.78
		var left_c := _steer_center + Vector2(-bw * 0.72, 0.0)
		var right_c := _steer_center + Vector2(bw * 0.72, 0.0)
		for pair: Array in [[left_c, "<", _steer_value < -0.1], [right_c, ">", _steer_value > 0.1]]:
			var c: Vector2 = pair[0]
			var active: bool = pair[2]
			draw_circle(c, bw * 0.56, Color(0.04, 0.07, 0.11, (0.78 if active else 0.52) * opacity))
			draw_arc(c, bw * 0.56, 0.0, TAU, 36, UiTheme.EXPRESSWAY_MINT if active else Color(1, 1, 1, 0.55 * alpha_b), 2.5, true)
			draw_string(font, c + Vector2(-12.0, 8.0), str(pair[1]), HORIZONTAL_ALIGNMENT_CENTER, 24.0, 24, UiTheme.INK)
		return
	if layout_mode_name == "wheel":
		var alpha_w := (0.52 + _steer_fade * 0.35) * opacity
		draw_arc(_steer_center, _steer_radius * 0.85, 0.0, TAU, 48, Color(0.92, 0.96, 1.0, 0.75 * alpha_w), 7.0, true)
		var ang := _steer_value * 1.15
		var spoke := Vector2(cos(ang), sin(ang)) * _steer_radius * 0.82
		draw_line(_steer_center - spoke, _steer_center + spoke, UiTheme.ACCENT, 5.0, true)
		draw_line(_steer_center, _steer_center + Vector2(-sin(ang), cos(ang)) * _steer_radius * 0.82, UiTheme.EXPRESSWAY_MINT, 4.0, true)
		draw_circle(_steer_center, _steer_radius * 0.22, Color(0.06, 0.08, 0.10, 0.9))
		return
	var alpha := (0.45 + _steer_fade * 0.35) * opacity
	draw_circle(_steer_center, _steer_radius, Color(0.04, 0.07, 0.11, 0.5 * alpha))
	draw_arc(_steer_center, _steer_radius, 0.0, TAU, 64, Color(1, 1, 1, 0.62 * alpha), 2.5, true)
	draw_arc(_steer_center, _steer_radius * 0.58, 0.0, TAU, 40, Color(0.14, 0.83, 1.0, 0.7 * alpha), 2.0, true)
	for side: float in [-1.0, 1.0]:
		var tip := _steer_center + Vector2(side * _steer_radius * 0.9, 0.0)
		draw_polyline(PackedVector2Array([
			tip + Vector2(-side * 7.0, -8.0), tip, tip + Vector2(-side * 7.0, 8.0),
		]), Color(1, 1, 1, 0.66 * alpha), 2.5, true)
	var knob := _steer_center + Vector2(_steer_value * _steer_radius * 0.62, 0.0)
	draw_circle(knob, _steer_radius * 0.28, Color(0.14, 0.83, 1.0, 0.16 * opacity))
	draw_circle(knob, _steer_radius * 0.2, Color(0.14, 0.83, 1.0, 0.82 * opacity))
	draw_arc(knob, _steer_radius * 0.2, 0.0, TAU, 28, Color(1, 1, 1, 0.9 * opacity), 2.0, true)
