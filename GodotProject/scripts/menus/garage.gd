extends Control

## Gate 2.5 garage showroom.
##
## Replaces the Gate 1/2 text-button list with a real 3D stage: the selected car
## is the same GLB the race spawns, lit by a studio rig on a turntable. Statistics
## are derived from vehicle_configs.json (never invented), the paint palette and
## catalogue copy come from vehicle_art.json, and the selection plus paint are
## persisted through SettingsManager, so the race scene spawns exactly what the
## player just built.
##
## Accessibility: every control keeps a >= 44 px touch target, the layout is a
## single scrolling-safe left column plus a large stage, and the whole screen
## works at any landscape aspect ratio because the stage is anchored while the
## panel keeps a fixed readable width.

const STAGE_FALLBACKS := {
	"rally": ["RALLY SPEC", "Twin-turbo AWD coupe."],
	"nganya": ["MATATU CLASS", "Route 111 matatu."],
	"safari": ["V8 CRUISER", "Armoured V8 cruiser."],
}

@onready var stage: VehicleStage = %Stage
@onready var name_label: Label = %NameLabel
@onready var meta_label: Label = %MetaLabel
@onready var description_label: Label = %DescriptionLabel
@onready var stats_box: VBoxContainer = %StatsBox
@onready var paint_box: HBoxContainer = %PaintBox
@onready var paint_name_label: Label = %PaintNameLabel
@onready var race_button: Button = %RaceButton
@onready var back_button: Button = %BackButton
@onready var prev_button: Button = %PrevButton
@onready var next_button: Button = %NextButton

var _loader := TrackDataLoader.new()
var _index: int = 0
var _paint_index: int = 0

var _max_speed := 1.0
var _max_accel := 1.0
var _max_handling := 1.0
var _max_grip := 1.0
var _max_nitro := 1.0


func _ready() -> void:
	UiTheme.apply(self)
	_style_showroom()
	get_tree().paused = false
	back_button.pressed.connect(GameManager.return_to_menu)
	race_button.pressed.connect(_start_race)
	prev_button.pressed.connect(_step.bind(-1))
	next_button.pressed.connect(_step.bind(1))
	if not _loader.load_all() or _loader.vehicles.is_empty():
		name_label.text = "VEHICLE DATA MISSING"
		description_label.text = "Generated vehicle data failed validation. Check data/vehicle_configs.json."
		race_button.disabled = true
		return
	_compute_scales()
	_index = _index_of(SettingsManager.selected_vehicle())
	_paint_index = SettingsManager.paint_index(str(_loader.vehicles[_index].id))
	_refresh()
	_build_camera_pills()
	AudioManager.play_menu_music(-10.0)


## Gate 2.6.1 showroom skin: brighter glass card, display typography and one
## clear primary action. The 3D stage and its lighting are untouched.
func _style_showroom() -> void:
	var panel := $Panel as PanelContainer
	panel.add_theme_stylebox_override("panel", UiTheme.panel_style(0.84, 0.32, 20, UiTheme.EXPRESSWAY_MINT, 4))
	$LeftShade.color = Color(0.015, 0.03, 0.05, 0.66)
	%Kicker.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	%Kicker.add_theme_font_size_override("font_size", 14)
	%Kicker.text = "NAIROBI SHOWROOM"
	%Kicker.add_theme_color_override("font_color", UiTheme.EXPRESSWAY_MINT)
	name_label.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	name_label.add_theme_font_size_override("font_size", 42)
	for path: String in ["Panel/Column/StatsCaption", "Panel/Column/PaintCaption"]:
		var caption := get_node_or_null(path) as Label
		if caption != null:
			caption.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	%PaintNameLabel.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
	var hint := get_node_or_null("HintLabel") as Label
	if hint != null:
		hint.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
		hint.add_theme_color_override("font_color", UiTheme.MUTED)
	UiTheme.apply_primary(race_button)
	prev_button.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	next_button.add_theme_font_override("font", UiTheme.FONT_DISPLAY)


func _compute_scales() -> void:
	for config: VehicleConfig in _loader.vehicles:
		_max_speed = maxf(_max_speed, config.max_speed_kph())
		_max_accel = maxf(_max_accel, _acceleration(config))
		_max_handling = maxf(_max_handling, config.max_steer_rate_rad)
		_max_grip = maxf(_max_grip, config.lateral_grip)
		_max_nitro = maxf(_max_nitro, config.nitro_multiplier)


func _acceleration(config: VehicleConfig) -> float:
	return config.engine_force_n / maxf(config.mass_kg, 1.0)


func _index_of(vehicle_id: String) -> int:
	for index in _loader.vehicles.size():
		if str(_loader.vehicles[index].id) == vehicle_id:
			return index
	return 0


func _step(direction: int) -> void:
	if _loader.vehicles.is_empty():
		return
	_index = wrapi(_index + direction, 0, _loader.vehicles.size())
	_paint_index = SettingsManager.paint_index(str(_loader.vehicles[_index].id))
	AudioManager.play_ui("click")
	_refresh()


func _refresh() -> void:
	var config: VehicleConfig = _loader.vehicles[_index]
	var art := VehicleArt.entry(str(config.id))
	var class_label := str(art.get("class_label", STAGE_FALLBACKS.get(str(config.id), ["STREET", ""])[0]))
	name_label.text = config.display_name
	meta_label.text = class_label
	var column := $Panel/Column
	var old_plate := column.get_node_or_null("PlateRow")
	if old_plate != null:
		old_plate.queue_free()
	var plate_row := HBoxContainer.new()
	plate_row.name = "PlateRow"
	plate_row.add_child(UiTheme.make_plate_badge(config.plate))
	column.add_child(plate_row)
	column.move_child(plate_row, meta_label.get_index() + 1)
	description_label.text = str(art.get("description", config.subtitle))
	stage.show_vehicle(config, VehicleArt.paint_color(str(config.id), _paint_index))
	_rebuild_stats(config)
	_rebuild_paints(config)
	paint_name_label.text = VehicleArt.paint_name(str(config.id), _paint_index)
	if paint_name_label.text.is_empty():
		paint_name_label.text = "Factory paint"


func _rebuild_stats(config: VehicleConfig) -> void:
	for child: Node in stats_box.get_children():
		child.queue_free()
	stats_box.add_child(UiTheme.make_stat_row("Top speed", config.max_speed_kph() / _max_speed))
	stats_box.add_child(UiTheme.make_stat_row("Acceleration", _acceleration(config) / _max_accel))
	stats_box.add_child(UiTheme.make_stat_row("Handling", config.max_steer_rate_rad / _max_handling))
	stats_box.add_child(UiTheme.make_stat_row("Grip", config.lateral_grip / _max_grip))
	stats_box.add_child(UiTheme.make_stat_row("Nitro", config.nitro_multiplier / _max_nitro,
		UiTheme.COOL))


func _rebuild_paints(config: VehicleConfig) -> void:
	for child: Node in paint_box.get_children():
		child.queue_free()
	var paints: Array = VehicleArt.entry(str(config.id)).get("paints", [])
	if paints.is_empty():
		return
	for index in paints.size():
		var paint: Dictionary = paints[index]
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(48, 48)
		swatch.tooltip_text = str(paint.get("name", "Paint %d" % index))
		swatch.focus_mode = Control.FOCUS_ALL
		var color := Color.html(str(paint.get("hex", "#ffffff")))
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var style := StyleBoxFlat.new()
			style.bg_color = color
			style.corner_radius_top_left = 8
			style.corner_radius_top_right = 8
			style.corner_radius_bottom_left = 8
			style.corner_radius_bottom_right = 8
			style.border_width_left = 2
			style.border_width_top = 2
			style.border_width_right = 2
			style.border_width_bottom = 2
			var border := Color(1, 1, 1, 0.75) if index == _paint_index else Color(0, 0, 0, 0.35)
			if state == "hover":
				border = Color(1, 1, 1, 0.9)
			style.border_color = border
			swatch.add_theme_stylebox_override(state, style)
		swatch.pressed.connect(_choose_paint.bind(index))
		paint_box.add_child(swatch)


func _choose_paint(index: int) -> void:
	var config: VehicleConfig = _loader.vehicles[_index]
	_paint_index = index
	SettingsManager.set_paint_index(str(config.id), index)
	stage.set_paint(VehicleArt.paint_color(str(config.id), index))
	paint_name_label.text = VehicleArt.paint_name(str(config.id), index)
	if paint_name_label.text.is_empty():
		paint_name_label.text = "Factory paint"
	AudioManager.play_ui("click")
	_rebuild_paints(config)


func _start_race() -> void:
	var config: VehicleConfig = _loader.vehicles[_index]
	SettingsManager.set_selected_vehicle(str(config.id))
	SettingsManager.set_paint_index(str(config.id), _paint_index)
	AudioManager.play_ui("confirm")
	GameManager.start_race()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameManager.return_to_menu()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_step(1)
	elif event.is_action_pressed("ui_left"):
		_step(-1)


## Used by the showroom regression test.
func selection() -> Dictionary:
	if _loader.vehicles.is_empty():
		return {}
	return {
		"index": _index,
		"vehicle_id": str(_loader.vehicles[_index].id),
		"paint_index": _paint_index,
		"stage": stage.stage_stats(),
		"stat_rows": stats_box.get_child_count(),
		"paint_swatches": paint_box.get_child_count(),
	}


func _build_camera_pills() -> void:
	var row := HBoxContainer.new()
	row.name = "CameraPills"
	row.add_theme_constant_override("separation", 8)
	row.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	row.offset_left = -360.0
	row.offset_top = -132.0
	row.offset_right = -36.0
	row.offset_bottom = -92.0
	row.alignment = BoxContainer.ALIGNMENT_END
	var presets := [
		["3/4 HERO", -0.5, 2.35],
		["SIDE", -1.57, 1.55],
		["REAR", 3.14, 1.85],
	]
	for item: Array in presets:
		var btn := Button.new()
		btn.text = str(item[0])
		btn.custom_minimum_size = Vector2(96, 40)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(func() -> void:
			AudioManager.play_ui("click")
			stage.set_orbit_angle(float(item[1]), float(item[2]))
		)
		row.add_child(btn)
	add_child(row)
