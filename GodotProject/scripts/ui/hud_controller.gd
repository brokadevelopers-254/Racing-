class_name HudController
extends CanvasLayer

## Gate 2.6.1 HUD: a bright motorsport layout over the Gate 2 telemetry signals.
## It owns no rules — it renders the vehicle, race manager and drift events into
## the speed card, race card, nitro rail, drift card, countdown and results.
##
## Every unique node name from the previous HUD is preserved so the probes keep
## exercising the same wiring; only the visual language changed.

@onready var speed_label: Label = %SpeedLabel
@onready var speed_unit: Label = %SpeedUnit
@onready var gear_label: Label = %GearLabel
@onready var position_label: Label = %PositionLabel
@onready var lap_label: Label = %LapLabel
@onready var time_label: Label = %TimeLabel
@onready var nitro_bar: ProgressBar = %NitroBar
@onready var nitro_ready_label: Label = %NitroReadyLabel
@onready var drift_panel: Control = %DriftPanel
@onready var drift_score_label: Label = %DriftScoreLabel
@onready var drift_combo_label: Label = %DriftComboLabel
@onready var drift_popup: Label = %DriftPopup
@onready var countdown_label: Label = %CountdownLabel
@onready var results_panel: Control = %ResultsPanel
@onready var results_label: Label = %ResultsLabel
@onready var mobile_controls: MobileControls = %MobileControls
@onready var pause_button: Button = %PauseButton
@onready var race_again_button: Button = %RaceAgainButton
@onready var results_button: Button = %ResultsButton
@onready var speed_lines: SpeedLines = %SpeedLines
@onready var performance_label: Label = %PerformanceLabel
@onready var tach_bar: ProgressBar = %TachBar
@onready var shift_lights: ShiftLights = %ShiftLights
@onready var speed_dial: SpeedDial = %SpeedDial
@onready var minimap_card: PanelContainer = %MinimapCard
@onready var minimap_view: NairobiMinimap = %MinimapView
@onready var street_toast: PanelContainer = %StreetToast
@onready var street_label: Label = %StreetLabel

var _car: ArcadeVehicleController
var _race: RaceManager
var _drift_total: int = 0
var _last_nitro: float = 1.0
var _popup_tween: Tween
var _performance_visible: bool = false
var _tach_fill: StyleBoxFlat
var _nitro_fill: StyleBoxFlat
var _street_tween: Tween
var _rivals: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_skin()
	results_panel.visible = false
	countdown_label.text = ""
	drift_panel.modulate.a = 0.0
	drift_popup.modulate.a = 0.0
	if street_toast != null:
		street_toast.modulate.a = 0.0
	if minimap_view != null:
		minimap_view.street_changed.connect(_on_street_changed)
		minimap_view.landmark_passed.connect(_on_landmark_passed)
	mobile_controls.opacity = SettingsManager.control_opacity()
	pause_button.pressed.connect(_on_pause_pressed)
	if race_again_button != null:
		race_again_button.pressed.connect(GameManager.restart_session)
	results_button.pressed.connect(GameManager.return_to_menu)
	speed_label.gui_input.connect(_on_speed_tapped)
	_performance_visible = SettingsManager.show_performance_overlay()
	performance_label.visible = _performance_visible


## Gate 2.6.1 skin. The scene supplies structure and one card per information
## group; this method owns typography, accent colours and the two progress rails
## so the whole HUD re-themes from one place.
func _skin() -> void:
	for child: Node in get_children():
		if child is Control:
			(child as Control).theme = null
			UiTheme.apply(child as Control)
	speed_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	speed_label.add_theme_font_size_override("font_size", 84)
	speed_label.add_theme_color_override("font_color", UiTheme.INK)
	speed_unit.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	speed_unit.add_theme_font_size_override("font_size", 14)
	speed_unit.add_theme_color_override("font_color", UiTheme.SILVER)
	gear_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	gear_label.add_theme_font_size_override("font_size", 36)
	gear_label.add_theme_color_override("font_color", UiTheme.ACCENT)
	lap_label.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	lap_label.add_theme_font_size_override("font_size", 15)
	lap_label.add_theme_color_override("font_color", UiTheme.SILVER)
	time_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY_SEMI)
	time_label.add_theme_font_size_override("font_size", 30)
	time_label.add_theme_color_override("font_color", UiTheme.INK)
	nitro_ready_label.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	nitro_ready_label.add_theme_color_override("font_color", UiTheme.LIME)
	drift_score_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	drift_score_label.add_theme_font_size_override("font_size", 52)
	drift_combo_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY_SEMI)
	drift_combo_label.add_theme_font_size_override("font_size", 28)
	drift_popup.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	countdown_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	countdown_label.add_theme_font_size_override("font_size", 96)
	results_label.add_theme_font_override("font", UiTheme.FONT_TEXT_MEDIUM)
	results_label.add_theme_font_size_override("font_size", 24)
	results_label.add_theme_color_override("font_color", UiTheme.SILVER)
	pause_button.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	if position_label != null:
		position_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
		position_label.add_theme_font_size_override("font_size", 20)
		position_label.add_theme_color_override("font_color", UiTheme.ACCENT)
	if race_again_button != null:
		UiTheme.apply_primary(race_again_button)
	else:
		UiTheme.apply_primary(results_button)

	# Tachometer rail: cool cyan through amber to red at the limiter.
	var tach_bg := StyleBoxFlat.new()
	tach_bg.bg_color = Color(1, 1, 1, 0.12)
	for corner: String in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		tach_bg.set("corner_radius_" + corner, 3)
	_tach_fill = StyleBoxFlat.new()
	_tach_fill.bg_color = UiTheme.CYAN
	for corner: String in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		_tach_fill.set("corner_radius_" + corner, 3)
	tach_bar.add_theme_stylebox_override("background", tach_bg)
	tach_bar.add_theme_stylebox_override("fill", _tach_fill)

	_nitro_fill = StyleBoxFlat.new()
	_nitro_fill.bg_color = Color(UiTheme.CYAN.r, UiTheme.CYAN.g, UiTheme.CYAN.b, 0.92)
	for corner: String in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		_nitro_fill.set("corner_radius_" + corner, 7)
	nitro_bar.add_theme_stylebox_override("fill", _nitro_fill)

	if minimap_card != null:
		minimap_card.add_theme_stylebox_override("panel", UiTheme.panel_style(0.80, 0.36, 14, UiTheme.EXPRESSWAY_MINT, 3))
	if street_toast != null:
		street_toast.add_theme_stylebox_override("panel", UiTheme.gantry_style(10))
	if street_label != null:
		street_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY_SEMI)
		street_label.add_theme_font_size_override("font_size", 17)
	drift_combo_label.add_theme_color_override("font_color", UiTheme.JACARANDA)
	var results_card := UiTheme.panel_style(0.94, 0.3, 20, UiTheme.ACCENT, 4)
	results_panel.add_theme_stylebox_override("panel", results_card)
	results_button.add_theme_font_override("font", UiTheme.FONT_DISPLAY_SEMI)
	results_button.add_theme_font_size_override("font_size", 21)


func bind(car: ArcadeVehicleController, race: RaceManager, rivals: Array = []) -> void:
	_car = car
	_race = race
	_rivals = rivals
	if minimap_view != null and race != null:
		minimap_view.configure(race.track)
	car.telemetry_changed.connect(_on_telemetry)
	car.drift_banked.connect(_on_drift_banked)
	car.drift_cancelled.connect(_on_drift_cancelled)
	race.countdown_changed.connect(_on_countdown)
	race.lap_completed.connect(_on_lap_completed)
	race.race_finished.connect(_on_race_finished)
	lap_label.text = "LAP 1/%d" % race.rules.total_laps


func release_controls() -> void:
	if mobile_controls != null:
		mobile_controls.release_all()


func _process(delta: float) -> void:
	if _race != null:
		if _race.session_mode != &"free_drive":
			time_label.text = _format_time(_race.race_time())
			lap_label.text = "LAP %d/%d" % [_race.rules.current_lap(), _race.rules.total_laps]
		else:
			lap_label.text = "FREE DRIVE"
			time_label.text = ""
	if _car != null and _car.config != null:
		var ratio := clampf(absf(_car.speed_mps) / maxf(_car.config.max_speed_mps, 1.0), 0.0, 1.0)
		speed_lines.set_speed(ratio, _car.nitro.is_active(), delta)
		# The numeral warms up as the car approaches its top speed so the eye can
		# read "near the limit" without another gauge competing for attention.
		speed_label.add_theme_color_override("font_color",
			UiTheme.INK.lerp(UiTheme.ACCENT_SOFT, smoothstep(0.72, 1.0, ratio) * 0.85))
		if minimap_view != null:
			var gate_idx := _race.rules.next_gate if _race != null and _race.rules != null else 0
			minimap_view.update_player(_car.global_position, _car.rotation.y, gate_idx, _rivals)
		if position_label != null:
			if _race != null and _race.session_mode != &"free_drive" and not _rivals.is_empty():
				position_label.visible = true
				position_label.text = "P%d / %d" % [_compute_standing(), _rivals.size() + 1]
			else:
				position_label.visible = false
		if _performance_visible:
			_update_performance()


func _update_performance() -> void:
	var fps := Engine.get_frames_per_second()
	var frame_ms := 1000.0 / maxf(float(fps), 1.0)
	var memory_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	performance_label.text = "FPS %d  %.1f ms  MEM %.0f MB  DC %d" % [fps, frame_ms, memory_mb, draw_calls]


func _on_pause_pressed() -> void:
	release_controls()
	GameManager.pause_game()


func _on_speed_tapped(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_performance_visible = not _performance_visible
		performance_label.visible = _performance_visible
		SettingsManager.set_value("show_performance_overlay", _performance_visible)
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_performance_visible = not _performance_visible
		performance_label.visible = _performance_visible
		SettingsManager.set_value("show_performance_overlay", _performance_visible)


func _on_telemetry(telemetry: Dictionary) -> void:
	speed_label.text = "%d" % int(round(float(telemetry.get("speed_kmh", 0.0))))
	gear_label.text = str(telemetry.get("gear", "N"))
	gear_label.add_theme_color_override("font_color",
		UiTheme.MUTED if gear_label.text == "N" else UiTheme.ACCENT)
	var rpm := float(telemetry.get("rpm", 900.0))
	var ratio := clampf((rpm - 800.0) / 6800.0, 0.0, 1.0)
	tach_bar.value = ratio
	if shift_lights != null:
		shift_lights.set_rpm_ratio(ratio, get_process_delta_time())
	if speed_dial != null:
		var spd := float(telemetry.get("speed_kmh", 0.0))
		var max_kph := _car.config.max_speed_kph() if _car != null and _car.config != null else 230.0
		speed_dial.set_telemetry(ratio, spd / maxf(max_kph, 1.0), bool(telemetry.get("is_boosting", false)))
	if _tach_fill != null:
		var warm := UiTheme.CYAN.lerp(UiTheme.ACCENT, smoothstep(0.55, 0.9, ratio))
		_tach_fill.bg_color = warm.lerp(UiTheme.RED, smoothstep(0.88, 1.0, ratio))
	var charge := float(telemetry.get("nitro_charge", 0.0))
	if mobile_controls != null:
		mobile_controls.set_nitro_charge(charge)
	nitro_bar.value = charge * 100.0
	nitro_ready_label.visible = charge >= 0.999
	var boosting := bool(telemetry.get("is_boosting", false))
	if _nitro_fill != null:
		if boosting:
			_nitro_fill.bg_color = Color(1, 1, 1, 0.98)
		elif nitro_ready_label.visible:
			_nitro_fill.bg_color = Color(UiTheme.LIME.r, UiTheme.LIME.g, UiTheme.LIME.b, 0.95)
		else:
			_nitro_fill.bg_color = Color(UiTheme.EXPRESSWAY_MINT.r, UiTheme.EXPRESSWAY_MINT.g, UiTheme.EXPRESSWAY_MINT.b, 0.92)
	nitro_bar.modulate = Color(1.35, 1.35, 1.35) if boosting else Color.WHITE
	_last_nitro = charge

	var score := int(telemetry.get("drift_score", 0))
	var combo := float(telemetry.get("drift_combo", 1.0))
	if score > 0:
		drift_panel.modulate.a = move_toward(drift_panel.modulate.a, 1.0, 0.2)
		drift_score_label.text = "%d" % score
		drift_combo_label.text = "x%.0f" % combo if combo > 1.0 else ""
	else:
		drift_panel.modulate.a = move_toward(drift_panel.modulate.a, 0.0, 0.08)


func _on_drift_banked(points: int, multiplier: float, total: int) -> void:
	_drift_total = total
	drift_popup.text = "DRIFT +%d%s" % [points, ("  x%.0f" % multiplier) if multiplier > 1.0 else ""]
	drift_popup.add_theme_color_override("font_color", UiTheme.LIME)
	drift_popup.modulate.a = 1.0
	if _popup_tween != null and _popup_tween.is_valid():
		_popup_tween.kill()
	_popup_tween = create_tween()
	_popup_tween.tween_interval(0.9)
	_popup_tween.tween_property(drift_popup, "modulate:a", 0.0, 0.45)


func _on_drift_cancelled(points_lost: int) -> void:
	if points_lost <= 0:
		return
	drift_popup.text = "DRIFT LOST"
	drift_popup.add_theme_color_override("font_color", UiTheme.RED)
	drift_popup.modulate.a = 1.0
	if _popup_tween != null and _popup_tween.is_valid():
		_popup_tween.kill()
	_popup_tween = create_tween()
	_popup_tween.tween_interval(0.7)
	_popup_tween.tween_property(drift_popup, "modulate:a", 0.0, 0.4)


func _on_countdown(text: String) -> void:
	countdown_label.text = text
	var accent := UiTheme.LIME if text == "GO!" else UiTheme.INK
	countdown_label.add_theme_color_override("font_color", accent)


func _on_lap_completed(lap_number: int, lap_time: float) -> void:
	countdown_label.text = "LAP %d  %s" % [lap_number, _format_time(lap_time)]
	get_tree().create_timer(1.6).timeout.connect(func() -> void: countdown_label.text = "")


func _on_race_finished(summary: Dictionary) -> void:
	results_panel.visible = true
	results_button.grab_focus()
	var lines := [
		"FINISH",
		"TOTAL      %s" % _format_time(float(summary.get("total_time", 0.0))),
		"BEST LAP   %s" % _format_time(float(summary.get("best_lap", 0.0))),
		"LAPS       %d" % int(summary.get("laps", 0)),
	]
	if _drift_total > 0:
		lines.append("DRIFT      %d" % _drift_total)
	results_label.text = "\n".join(lines)


func _format_time(seconds: float) -> String:
	var safe := maxf(0.0, seconds)
	var minutes := int(safe / 60.0)
	var remainder := safe - float(minutes * 60)
	return "%02d:%06.3f" % [minutes, remainder]


func _on_street_changed(street_name: String) -> void:
	if street_toast == null or street_label == null:
		return
	street_label.text = street_name.to_upper()
	street_toast.modulate.a = 1.0
	if _street_tween != null and _street_tween.is_valid():
		_street_tween.kill()
	_street_tween = create_tween()
	_street_tween.tween_interval(2.0)
	_street_tween.tween_property(street_toast, "modulate:a", 0.0, 0.45)


func _on_landmark_passed(landmark_name: String) -> void:
	if street_toast == null or street_label == null:
		return
	street_label.text = "LANDMARK · %s" % landmark_name.to_upper()
	street_toast.modulate.a = 1.0
	if _street_tween != null and _street_tween.is_valid():
		_street_tween.kill()
	_street_tween = create_tween()
	_street_tween.tween_interval(2.0)
	_street_tween.tween_property(street_toast, "modulate:a", 0.0, 0.45)


func _compute_standing() -> int:
	if _car == null or _race == null:
		return 1
	var line: Array = _race.track.get("racing_line", [])
	if line.is_empty():
		return 1
	var player_idx := _nearest_line_idx(_car.global_position, line)
	var player_score := _race.rules.laps_completed * line.size() + player_idx
	var ahead := 0
	for r: Variant in _rivals:
		if r is Node3D:
			var r_idx := _nearest_line_idx((r as Node3D).global_position, line)
			if r_idx > player_score:
				ahead += 1
	return 1 + ahead


func _nearest_line_idx(pos: Vector3, line: Array) -> int:
	var best := 0
	var best_d := INF
	for i in line.size():
		var pt: Dictionary = line[i]
		var d := pos.distance_squared_to(Vector3(float(pt.get("x", 0.0)), pos.y, float(pt.get("z", 0.0))))
		if d < best_d:
			best_d = d
			best = i
	return best
