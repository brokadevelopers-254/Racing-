extends Control

## Gate 2.5 cinematic main menu.
##
## The background is a live 3D hero shot (the player's saved car, lit on a
## turntable and orbited by a slow cinematic camera), not a flat colour. The menu
## itself stays a thin presentation layer over GameManager and adds an options
## panel for the audio mix and graphics quality, both persisted by
## SettingsManager.

const VOLUME_KEYS: Array[String] = [
	"master_volume", "music_volume", "vehicle_volume", "effects_volume", "ambience_volume", "ui_volume",
]
const VOLUME_LABELS := {
	"master_volume": "Master",
	"music_volume": "Music",
	"vehicle_volume": "Vehicle",
	"effects_volume": "Effects",
	"ambience_volume": "City ambience",
	"ui_volume": "Interface",
}

@onready var stage: VehicleStage = %Stage
@onready var race_button: Button = %RaceButton
@onready var free_drive_button: Button = %FreeDriveButton
@onready var garage_button: Button = %GarageButton
@onready var options_button: Button = %OptionsButton
@onready var quit_button: Button = %QuitButton
@onready var options_panel: Control = %OptionsPanel
@onready var options_slots: VBoxContainer = %OptionsSlots
@onready var close_options_button: Button = %CloseOptionsButton
@onready var selected_car_label: Label = %SelectedCarLabel

var _loader := TrackDataLoader.new()


func _ready() -> void:
	UiTheme.apply(self)
	_style_menu()
	get_tree().paused = false
	race_button.pressed.connect(_on_start_race)
	free_drive_button.pressed.connect(GameManager.start_free_drive)
	garage_button.pressed.connect(GameManager.open_garage)
	options_button.pressed.connect(_open_options)
	quit_button.pressed.connect(_quit)
	close_options_button.pressed.connect(_close_options)
	options_panel.visible = false
	for button: Button in [race_button, free_drive_button, garage_button, options_button, quit_button]:
		button.pressed.connect(_click)
	var best_lap: Dictionary = SaveManager.data.get("best_lap", {})
	if not best_lap.is_empty():
		%BestLapLabel.text = "Best lap  %s" % _format_time(float(best_lap.get("lap_time", 0.0)))
	_show_hero_car()
	race_button.grab_focus()
	AudioManager.play_menu_music(-9.0)


## Gate 2.6.1 menu skin: display title, cyan kicker, one amber primary action.
func _style_menu() -> void:
	var title := %Title as Label
	if title != null:
		title.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
		title.add_theme_font_size_override("font_size", 86)
	var title_acc := %TitleAccent as Label
	if title_acc != null:
		title_acc.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
		title_acc.add_theme_font_size_override("font_size", 86)
		title_acc.add_theme_color_override("font_color", UiTheme.ACCENT)
	var kicker := %Kicker as Label
	if kicker != null:
		kicker.add_theme_font_override("font", UiTheme.FONT_TEXT_SEMI)
		kicker.add_theme_font_size_override("font_size", 15)
		kicker.add_theme_color_override("font_color", UiTheme.EXPRESSWAY_MINT)
	var driver_card := get_node_or_null("DriverCard") as PanelContainer
	if driver_card != null:
		driver_card.add_theme_stylebox_override("panel", UiTheme.panel_style(0.78, 0.36, 16, UiTheme.ACCENT, 3))
	UiTheme.apply_primary(race_button)


func _show_hero_car() -> void:
	if not _loader.load_all():
		return
	var vehicle_id := SettingsManager.selected_vehicle()
	var config := _loader.find_vehicle(vehicle_id)
	if config == null:
		return
	var paint := VehicleArt.paint_color(str(config.id), SettingsManager.paint_index(str(config.id)))
	stage.show_vehicle(config, paint)
	stage.set_camera_preset("menu")
	selected_car_label.text = "Garage selection: %s" % config.display_name


func _click() -> void:
	AudioManager.play_ui("click")


func _on_start_race() -> void:
	AudioManager.play_ui("confirm")
	GameManager.start_race()


func _quit() -> void:
	get_tree().quit()


func _open_options() -> void:
	_build_options()
	options_panel.visible = true
	options_panel.modulate.a = 0.0
	create_tween().tween_property(options_panel, "modulate:a", 1.0, 0.18)
	close_options_button.grab_focus()


func _close_options() -> void:
	options_panel.visible = false
	AudioManager.play_ui("back")
	options_button.grab_focus()


func _build_options() -> void:
	for child: Node in options_slots.get_children():
		child.queue_free()
	for key: String in VOLUME_KEYS:
		options_slots.add_child(_make_volume_row(key))
	_make_control_rows()
	options_slots.add_child(_make_quality_row())
	options_slots.add_child(_make_fps_row())


func _make_volume_row(key: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiTheme.make_caption(str(VOLUME_LABELS[key]).to_upper(), 13, UiTheme.MUTED)
	label.custom_minimum_size = Vector2(150, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = SettingsManager.get_value(key, 0.8)
	slider.custom_minimum_size = Vector2(0, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(value: float) -> void:
		SettingsManager.set_value(key, value))
	row.add_child(slider)
	return row


func _make_quality_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiTheme.make_caption("GRAPHICS", 13, UiTheme.MUTED)
	label.custom_minimum_size = Vector2(150, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 44)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for quality: String in GraphicsProfile.QUALITIES:
		picker.add_item(quality.capitalize())
	var current := SettingsManager.graphics_quality()
	picker.select(maxi(GraphicsProfile.QUALITIES.find(current), 0))
	picker.item_selected.connect(func(index: int) -> void:
		SettingsManager.set_graphics_quality(GraphicsProfile.QUALITIES[index])
		AudioManager.play_ui("click"))
	row.add_child(picker)
	return row


func _make_fps_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiTheme.make_caption("FRAME CAP", 13, UiTheme.MUTED)
	label.custom_minimum_size = Vector2(150, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 44)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var caps: Array[int] = [30, 60, 120]
	for cap: int in caps:
		picker.add_item("%d FPS" % cap)
	picker.select(maxi(caps.find(SettingsManager.fps_target()), 0))
	picker.item_selected.connect(func(index: int) -> void:
		SettingsManager.set_fps_target(caps[index])
		AudioManager.play_ui("click"))
	row.add_child(picker)
	return row


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and options_panel.visible:
		_close_options()
		get_viewport().set_input_as_handled()


func _format_time(seconds: float) -> String:
	var minutes := int(seconds / 60.0)
	return "%02d:%06.3f" % [minutes, seconds - float(minutes * 60)]


func _make_control_rows() -> void:
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	var slabel := UiTheme.make_caption("STEER SENSITIVITY", 13, UiTheme.MUTED)
	slabel.custom_minimum_size = Vector2(150, 0)
	sens_row.add_child(slabel)
	var slider := HSlider.new()
	slider.min_value = 0.5
	slider.max_value = 1.8
	slider.step = 0.05
	slider.value = SettingsManager.steering_sensitivity()
	slider.custom_minimum_size = Vector2(0, 36)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(v: float) -> void: SettingsManager.set_value("steering_sensitivity", v))
	sens_row.add_child(slider)
	options_slots.add_child(sens_row)

	var layout_row := HBoxContainer.new()
	layout_row.add_theme_constant_override("separation", 12)
	var llabel := UiTheme.make_caption("STEER LAYOUT", 13, UiTheme.MUTED)
	llabel.custom_minimum_size = Vector2(150, 0)
	layout_row.add_child(llabel)
	var lbtn := Button.new()
	lbtn.custom_minimum_size = Vector2(160, 40)
	var modes := ["pad", "buttons", "wheel"]
	lbtn.text = SettingsManager.control_layout().to_upper()
	lbtn.pressed.connect(func() -> void:
		var cur := modes.find(SettingsManager.control_layout())
		var nxt: String = modes[(cur + 1) % modes.size()]
		SettingsManager.set_value("control_layout", nxt)
		lbtn.text = nxt.to_upper()
	)
	layout_row.add_child(lbtn)
	var tbtn := Button.new()
	tbtn.custom_minimum_size = Vector2(140, 40)
	tbtn.text = "TILT: %s" % ("ON" if SettingsManager.tilt_steering() else "OFF")
	tbtn.pressed.connect(func() -> void:
		var nxt := not SettingsManager.tilt_steering()
		SettingsManager.set_value("tilt_steering", nxt)
		tbtn.text = "TILT: %s" % ("ON" if nxt else "OFF")
	)
	layout_row.add_child(tbtn)
	options_slots.add_child(layout_row)
