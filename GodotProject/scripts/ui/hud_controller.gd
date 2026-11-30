class_name HudController
extends CanvasLayer

## Gate 2 HUD: speed/gear, segmented nitro meter, drift score and combo, lap
## and race time, countdown, results and an optional performance overlay for
## device measurement. Owns no rules: it renders vehicle telemetry and signals.

@onready var speed_label: Label = %SpeedLabel
@onready var speed_unit: Label = %SpeedUnit
@onready var gear_label: Label = %GearLabel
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
@onready var results_button: Button = %ResultsButton
@onready var speed_lines: SpeedLines = %SpeedLines
@onready var performance_label: Label = %PerformanceLabel

var _car: ArcadeVehicleController
var _race: RaceManager
var _drift_total: int = 0
var _last_nitro: float = 1.0
var _popup_tween: Tween
var _performance_visible: bool = false
var _tach: ProgressBar
var _tach_fill: StyleBoxFlat


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_skin()
	results_panel.visible = false
	countdown_label.text = ""
	drift_panel.modulate.a = 0.0
	drift_popup.modulate.a = 0.0
	mobile_controls.opacity = SettingsManager.control_opacity()
	pause_button.pressed.connect(_on_pause_pressed)
	results_button.pressed.connect(GameManager.return_to_menu)
	speed_label.gui_input.connect(_on_speed_tapped)
	_performance_visible = SettingsManager.show_performance_overlay()
	performance_label.visible = _performance_visible


## Gate 2.5 HUD skin: one shared theme, a real tachometer strip under the speed
## readout and a colour shift as the engine approaches the limiter. All existing
## unique names, sizes and touch targets are preserved.
func _skin() -> void:
	for child: Node in get_children():
		if child is Control:
			(child as Control).theme = null
			UiTheme.apply(child as Control)
	speed_label.add_theme_font_size_override("font_size", 64)
	speed_label.add_theme_font_override("font", UiTheme.heading_font(1, 700))
	gear_label.add_theme_font_override("font", UiTheme.heading_font(2, 700))
	lap_label.add_theme_font_override("font", UiTheme.heading_font(3, 600))
	time_label.add_theme_font_override("font", UiTheme.heading_font(2, 600))
	var speed_block := speed_label.get_parent() as HBoxContainer
	if speed_block != null:
		var wrap := VBoxContainer.new()
		wrap.name = "TachWrap"
		wrap.add_theme_constant_override("separation", 2)
		_tach = ProgressBar.new()
		_tach.name = "TachBar"
		_tach.custom_minimum_size = Vector2(150, 7)
		_tach.max_value = 1.0
		_tach.step = 0.001
		_tach.show_percentage = false
		var background := StyleBoxFlat.new()
		background.bg_color = Color(1, 1, 1, 0.09)
		background.corner_radius_top_left = 4
		background.corner_radius_top_right = 4
		background.corner_radius_bottom_left = 4
		background.corner_radius_bottom_right = 4
		_tach_fill = StyleBoxFlat.new()
		_tach_fill.bg_color = UiTheme.ACCENT
		_tach_fill.corner_radius_top_left = 4
		_tach_fill.corner_radius_top_right = 4
		_tach_fill.corner_radius_bottom_left = 4
		_tach_fill.corner_radius_bottom_right = 4
		_tach.add_theme_stylebox_override("background", background)
		_tach.add_theme_stylebox_override("fill", _tach_fill)
		wrap.add_child(_tach)
		speed_block.add_child(wrap)


func bind(car: ArcadeVehicleController, race: RaceManager) -> void:
	_car = car
	_race = race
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
	if _tach != null:
		var rpm := float(telemetry.get("rpm", 900.0))
		var ratio := clampf((rpm - 800.0) / 6800.0, 0.0, 1.0)
		_tach.value = ratio
		if _tach_fill != null:
			_tach_fill.bg_color = UiTheme.ACCENT.lerp(Color(1.0, 0.18, 0.12), smoothstep(0.72, 1.0, ratio))
	var charge := float(telemetry.get("nitro_charge", 0.0))
	nitro_bar.value = charge * 100.0
	nitro_ready_label.visible = charge >= 0.999
	if charge < _last_nitro and nitro_ready_label.visible == false:
		nitro_bar.modulate = Color(0.55, 0.85, 1.0)
	else:
		nitro_bar.modulate = Color.WHITE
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
	drift_popup.modulate = Color(1.0, 0.35, 0.3, 1.0)
	drift_popup.modulate.a = 1.0
	if _popup_tween != null and _popup_tween.is_valid():
		_popup_tween.kill()
	_popup_tween = create_tween()
	_popup_tween.tween_interval(0.7)
	_popup_tween.tween_property(drift_popup, "modulate:a", 0.0, 0.4)


func _on_countdown(text: String) -> void:
	countdown_label.text = text


func _on_lap_completed(lap_number: int, lap_time: float) -> void:
	countdown_label.text = "LAP %d  %s" % [lap_number, _format_time(lap_time)]
	get_tree().create_timer(1.6).timeout.connect(func() -> void: countdown_label.text = "")


func _on_race_finished(summary: Dictionary) -> void:
	results_panel.visible = true
	results_button.grab_focus()
	var lines := [
		"FINISH",
		"Total  %s" % _format_time(float(summary.get("total_time", 0.0))),
		"Best lap  %s" % _format_time(float(summary.get("best_lap", 0.0))),
		"Laps  %d" % int(summary.get("laps", 0)),
	]
	if _drift_total > 0:
		lines.append("Drift  %d" % _drift_total)
	results_label.text = "\n".join(lines)


func _format_time(seconds: float) -> String:
	var safe := maxf(0.0, seconds)
	var minutes := int(safe / 60.0)
	var remainder := safe - float(minutes * 60)
	return "%02d:%06.3f" % [minutes, remainder]
