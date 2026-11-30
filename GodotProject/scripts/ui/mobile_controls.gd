class_name MobileControls
extends Control

## Large multi-touch driving controls drawn directly on a Control. Each finger is
## tracked by device index and mapped to at most one action, so steering +
## throttle + nitro work together. All held actions are released on pause, focus
## loss or visibility change, so a control can never remain stuck.

signal pause_requested

const ACTIONS: Dictionary = {
	"accelerate": "GO",
	"brake": "BRAKE",
	"nitro": "NOS",
	"handbrake": "DRIFT",
	"steer_left": "<",
	"steer_right": ">",
}

@export var opacity: float = 0.75

var _touch_actions: Dictionary = {}
var _action_owners: Dictionary = {}
var _rects: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(true)
	resized.connect(_layout)
	_layout()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			release_all()


func _layout() -> void:
	var size := get_viewport_rect().size
	var inset := minf(size.x, size.y) * 0.045
	var pedal := Vector2(size.x * 0.15, minf(size.y * 0.16, 150.0))
	var steer := Vector2(size.x * 0.11, minf(size.y * 0.15, 140.0))
	var bottom := size.y - inset
	_rects["accelerate"] = Rect2(Vector2(size.x - inset - pedal.x, bottom - pedal.y), pedal)
	_rects["brake"] = Rect2(Vector2(size.x - inset - pedal.x * 2.2, bottom - pedal.y), pedal)
	_rects["nitro"] = Rect2(Vector2(size.x - inset - pedal.x, bottom - pedal.y * 2.25), pedal * Vector2(0.8, 0.6))
	_rects["handbrake"] = Rect2(Vector2(size.x - inset - pedal.x * 2.2, bottom - pedal.y * 2.25), pedal * Vector2(0.8, 0.6))
	_rects["steer_left"] = Rect2(Vector2(inset, bottom - steer.y), steer)
	_rects["steer_right"] = Rect2(Vector2(inset + steer.x * 1.15, bottom - steer.y), steer)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_press(touch.index, touch.position)
		else:
			_release(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _touch_actions.has(drag.index):
			var action: String = _touch_actions[drag.index]
			if not (_rects[action] as Rect2).has_point(drag.position):
				_release(drag.index)


func _press(index: int, point: Vector2) -> void:
	if _touch_actions.has(index):
		return
	for action: String in _rects.keys():
		if (_rects[action] as Rect2).has_point(point) and not _action_owners.has(action):
			_touch_actions[index] = action
			_action_owners[action] = index
			Input.action_press(action)
			queue_redraw()
			return


func _release(index: int) -> void:
	if not _touch_actions.has(index):
		return
	var action: String = _touch_actions[index]
	_touch_actions.erase(index)
	_action_owners.erase(action)
	Input.action_release(action)
	queue_redraw()


func release_all() -> void:
	for action: String in _action_owners.keys():
		Input.action_release(action)
	_action_owners.clear()
	_touch_actions.clear()
	queue_redraw()


func _draw() -> void:
	if _rects.is_empty():
		return
	var font := ThemeDB.fallback_font
	for action: String in _rects.keys():
		var rect: Rect2 = _rects[action]
		var pressed := _action_owners.has(action)
		var fill := Color(1.0, 0.55, 0.12, (0.55 if pressed else 0.3) * opacity)
		var border := Color(1.0, 1.0, 1.0, 0.75 * opacity)
		draw_rect(rect, fill, true)
		draw_rect(rect, border, false, 2.0)
		var label: String = ACTIONS[action]
		var font_size := int(clampf(rect.size.y * 0.28, 13.0, 28.0))
		draw_string(
			font,
			rect.position + Vector2(0.0, rect.size.y * 0.55),
			label,
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			font_size,
			Color(1, 1, 1, 0.95),
		)
