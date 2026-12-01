class_name NairobiMinimap
extends Control

## Gate 3 CBD circuit minimap. Reads `racing_line`, `roundabouts`, and `streets`
## directly from `nairobi_track.json` (via RaceManager.track), draws the circuit
## loop with the player's heading arrow, and emits `street_changed` when the car
## enters a new named Nairobi street.

signal street_changed(street_name: String)
signal landmark_passed(landmark_name: String)

var _loop_points: PackedVector2Array = PackedVector2Array()
var _roundabouts: Array[Vector2] = []
var _streets: Array[Dictionary] = []
var _landmarks: Array[Dictionary] = []
var _checkpoints: Array[Vector2] = []
var _next_gate: int = 0
var _last_landmark: String = ""
var _bounds: Rect2 = Rect2(-220.0, -240.0, 440.0, 520.0)
var _player_pos: Vector2 = Vector2.ZERO
var _rival_positions: Array[Vector2] = []
var _player_yaw: float = 0.0
var _has_track: bool = false
var _current_street: String = ""


func configure(track_data: Dictionary) -> void:
	_loop_points.clear()
	_roundabouts.clear()
	_streets.clear()
	_landmarks.clear()
	_checkpoints.clear()
	_has_track = false
	if track_data.is_empty():
		queue_redraw()
		return
	var raw_line: Variant = track_data.get("racing_line", [])
	if raw_line is Array and not (raw_line as Array).is_empty():
		var min_v := Vector2(INF, INF)
		var max_v := Vector2(-INF, -INF)
		for pt: Variant in raw_line:
			if pt is Dictionary:
				var p := Vector2(float(pt.get("x", 0.0)), float(pt.get("z", 0.0)))
				_loop_points.append(p)
				min_v.x = minf(min_v.x, p.x)
				min_v.y = minf(min_v.y, p.y)
				max_v.x = maxf(max_v.x, p.x)
				max_v.y = maxf(max_v.y, p.y)
		if _loop_points.size() >= 3:
			var pad := Vector2(28.0, 28.0)
			_bounds = Rect2(min_v - pad, (max_v - min_v) + pad * 2.0)
			_has_track = true
	var raw_rbs: Variant = track_data.get("roundabouts", [])
	if raw_rbs is Array:
		for rb: Variant in raw_rbs:
			if rb is Dictionary:
				_roundabouts.append(Vector2(float(rb.get("x", 0.0)), float(rb.get("z", 0.0))))
	var raw_streets: Variant = track_data.get("streets", [])
	if raw_streets is Array:
		for st: Variant in raw_streets:
			if st is Dictionary:
				_streets.append(st)
	var raw_lm: Variant = track_data.get("landmarks", [])
	if raw_lm is Array:
		for lm: Variant in raw_lm:
			if lm is Dictionary:
				_landmarks.append(lm)
	var raw_cp: Variant = track_data.get("checkpoints", [])
	if raw_cp is Array:
		for cp: Variant in raw_cp:
			if cp is Dictionary:
				_checkpoints.append(Vector2(float(cp.get("x", 0.0)), float(cp.get("z", 0.0))))
	queue_redraw()


func update_player(world_pos: Vector3, yaw_rad: float, next_gate: int = 0, rivals: Array = []) -> void:
	_rival_positions.clear()
	for r: Variant in rivals:
		if r is Node3D:
			var rp := (r as Node3D).global_position
			_rival_positions.append(Vector2(rp.x, rp.z))
	_next_gate = next_gate
	_player_pos = Vector2(world_pos.x, world_pos.z)
	_player_yaw = yaw_rad
	var nearest := _find_nearest_street(_player_pos)
	if not nearest.is_empty() and nearest != _current_street:
		_current_street = nearest
		street_changed.emit(nearest)
	var lm_name := _find_nearby_landmark(_player_pos)
	if not lm_name.is_empty() and lm_name != _last_landmark:
		_last_landmark = lm_name
		landmark_passed.emit(lm_name)
	queue_redraw()


func _find_nearby_landmark(pos: Vector2) -> String:
	for lm: Dictionary in _landmarks:
		var lp := Vector2(float(lm.get("x", 0.0)), float(lm.get("z", 0.0)))
		if pos.distance_to(lp) < 55.0:
			return str(lm.get("name", ""))
	return ""


func _find_nearest_street(pos: Vector2) -> String:
	var best_name := ""
	var best_dist := 48.0
	for st: Dictionary in _streets:
		var name_str := str(st.get("name", ""))
		var pts: Variant = st.get("points", [])
		if name_str.is_empty() or not (pts is Array):
			continue
		var arr := pts as Array
		for i in range(arr.size() - 1):
			var a_d: Variant = arr[i]
			var b_d: Variant = arr[i + 1]
			if a_d is Dictionary and b_d is Dictionary:
				var a := Vector2(float(a_d.get("x", 0.0)), float(a_d.get("z", 0.0)))
				var b := Vector2(float(b_d.get("x", 0.0)), float(b_d.get("z", 0.0)))
				var closest := Geometry2D.get_closest_point_to_segment(pos, a, b)
				var d := pos.distance_to(closest)
				if d < best_dist:
					best_dist = d
					best_name = name_str
	return best_name


func _to_canvas(world_xz: Vector2) -> Vector2:
	var pad := 10.0
	var avail := size - Vector2(pad * 2.0, pad * 2.0)
	if avail.x <= 4.0 or avail.y <= 4.0:
		return size * 0.5
	var sx := avail.x / maxf(_bounds.size.x, 1.0)
	var sy := avail.y / maxf(_bounds.size.y, 1.0)
	var scale := minf(sx, sy)
	var offset := (size - _bounds.size * scale) * 0.5
	return offset + (world_xz - _bounds.position) * scale


func _draw() -> void:
	if not _has_track or _loop_points.size() < 3:
		return
	var mapped := PackedVector2Array()
	for p: Vector2 in _loop_points:
		mapped.append(_to_canvas(p))
	mapped.append(mapped[0])
	draw_polyline(mapped, Color(0.65, 0.72, 0.80, 0.42), 5.0, true)
	draw_polyline(mapped, Color(0.92, 0.96, 1.0, 0.82), 2.0, true)
	for lm: Dictionary in _landmarks:
		var lp := _to_canvas(Vector2(float(lm.get("x", 0.0)), float(lm.get("z", 0.0))))
		draw_rect(Rect2(lp - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(UiTheme.TERRACOTTA.r, UiTheme.TERRACOTTA.g, UiTheme.TERRACOTTA.b, 0.8))
	for rb: Vector2 in _roundabouts:
		var c := _to_canvas(rb)
		draw_circle(c, 3.8, UiTheme.EXPRESSWAY_MINT)
	if not _checkpoints.is_empty():
		var idx := posmod(_next_gate, _checkpoints.size())
		var gp := _to_canvas(_checkpoints[idx])
		draw_arc(gp, 6.5, 0.0, TAU, 24, UiTheme.ACCENT, 2.0, true)
	for rv: Vector2 in _rival_positions:
		var r_pt := _to_canvas(rv)
		draw_circle(r_pt, 4.0, UiTheme.CYAN)
	# Player directional chevron
	var p_pt := _to_canvas(_player_pos)
	var fwd := Vector2(-sin(_player_yaw), -cos(_player_yaw)).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var tri := PackedVector2Array([
		p_pt + fwd * 8.0,
		p_pt - fwd * 5.0 + right * 5.5,
		p_pt - fwd * 5.0 - right * 5.5,
	])
	draw_colored_polygon(tri, UiTheme.ACCENT)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(1, 1, 1, 0.95), 1.5, true)
