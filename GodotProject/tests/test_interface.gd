extends MigrationTestCase

## Gate 2.6.1 interface suite: guards the redesigned HUD, pause screen and the
## shared theme without booting gameplay autoloads. Scenes are instantiated but
## never added to the tree, so `_ready()` side effects cannot touch the session.

const SIZES: Array[Vector2] = [
	Vector2(1280, 720),
	Vector2(1920, 1080),
	Vector2(2340, 1080),
	Vector2(2400, 1080),
	Vector2(1024, 768),
]


func suite_name() -> String:
	return "gate 2.6.1 interface"


func run() -> void:
	_test_theme()
	_test_hud_scene()
	_test_nitro_clearance()
	_test_pause_card()
	_test_menu_scenes()


func _test_theme() -> void:
	check(UiTheme.FONT_DISPLAY != null and UiTheme.FONT_TEXT != null,
		"the bundled display and body fonts load")
	check(str(UiTheme.FONT_DISPLAY.resource_path).ends_with("Rajdhani-Bold.ttf"),
		"headings use the bundled Rajdhani display face")
	check(str(UiTheme.FONT_TEXT.resource_path).ends_with("Barlow-Regular.ttf"),
		"body copy uses the bundled Barlow face")
	var control := Control.new()
	UiTheme.apply(control)
	check(control.theme != null, "the theme is applied to a control subtree")
	check(control.theme.default_font == UiTheme.FONT_TEXT, "the default font is the body face")
	var button_font: Font = control.theme.get_font("font", "Button")
	check(button_font != null, "buttons receive a themed font")
	var card := UiTheme.panel_style()
	check(card.corner_radius_top_left >= 12, "cards keep a soft modern radius")
	check(card.bg_color.a >= 0.6 and card.bg_color.a <= 0.95, "cards stay readable over gameplay")
	# WCAG-style contrast against the darkest card surface.
	var contrast := _contrast(UiTheme.INK, Color(UiTheme.PANEL.r, UiTheme.PANEL.g, UiTheme.PANEL.b))
	check(contrast >= 7.0, "primary text has high contrast on panels (%.1f:1)" % contrast)
	var cyan_contrast := _contrast(UiTheme.CYAN, Color(UiTheme.PANEL.r, UiTheme.PANEL.g, UiTheme.PANEL.b))
	check(cyan_contrast >= 4.5, "cyan accents remain legible on panels (%.1f:1)" % cyan_contrast)
	control.free()


func _test_hud_scene() -> void:
	var hud := (load("res://scenes/ui/race_hud.tscn") as PackedScene).instantiate()
	var required: Array[String] = [
		"SpeedLabel", "SpeedUnit", "GearLabel", "LapLabel", "TimeLabel", "TachBar",
		"NitroBar", "NitroReadyLabel", "DriftPanel", "DriftScoreLabel", "DriftComboLabel",
		"DriftPopup", "CountdownLabel", "ResultsPanel", "ResultsLabel", "MobileControls",
		"PauseButton", "ResultsButton", "SpeedLines", "PerformanceLabel",
	]
	for node_name: String in required:
		check(hud.find_child(node_name, true, false) != null, "HUD keeps %s" % node_name)
	var speed := hud.find_child("SpeedLabel", true, false) as Label
	check(speed != null and speed.get_theme_font_size("font_size") >= 64,
		"speed is one of the strongest elements (%.0f px)" % speed.get_theme_font_size("font_size"))
	var nitro := hud.find_child("NitroBar", true, false) as ProgressBar
	check(nitro != null and nitro.custom_minimum_size.x >= 320.0,
		"the nitro rail is wide enough to read at a glance")
	var pause := hud.find_child("PauseButton", true, false) as Button
	check(pause != null and pause.custom_minimum_size.x >= 44.0,
		"the pause button exceeds the 44 px touch minimum")
	# Information groups are separate cards, not one giant dark panel.
	check(hud.find_child("SpeedCard", true, false) is PanelContainer,
		"the speed readout lives in its own card")
	check(hud.find_child("RaceCard", true, false) is PanelContainer,
		"lap and race time share a separate card")
	hud.free()


func _test_nitro_clearance() -> void:
	# The nitro rail sits bottom-centre; it must never sit under a thumb control.
	var nitro_half_width := 196.0
	var nitro_height := 60.0
	for view: Vector2 in SIZES:
		var layout := MobileControls.compute_layout(view, Rect2(Vector2.ZERO, view), false)
		var rects: Dictionary = layout["rects"]
		var nitro := Rect2(Vector2(view.x * 0.5 - nitro_half_width, view.y - 116.0),
			Vector2(nitro_half_width * 2.0, nitro_height))
		for action: String in rects.keys():
			check(not nitro.intersects(rects[action]),
				"%.0fx%.0f: nitro does not collide with %s" % [view.x, view.y, action])
		var steer_center: Vector2 = layout["steer_center"]
		var steer_radius := float(layout["steer_radius"])
		var steer := Rect2(steer_center - Vector2(steer_radius, steer_radius),
			Vector2(steer_radius, steer_radius) * 2.0)
		check(not nitro.intersects(steer), "%.0fx%.0f: nitro clears the steering pad" % [view.x, view.y])


func _test_pause_card() -> void:
	var pause := (load("res://scenes/ui/pause_menu.tscn") as PackedScene).instantiate()
	for node_name: String in ["ResumeButton", "RestartButton", "FpsButton", "MenuButton", "Card"]:
		check(pause.find_child(node_name, true, false) != null, "pause screen keeps %s" % node_name)
	var resume := pause.find_child("ResumeButton", true, false) as Button
	check(resume != null and resume.custom_minimum_size.y >= 52.0,
		"resume is a comfortable primary touch target")
	pause.free()


func _test_menu_scenes() -> void:
	var menu := (load("res://scenes/menus/main_menu.tscn") as PackedScene).instantiate()
	for node_name: String in ["RaceButton", "FreeDriveButton", "GarageButton", "OptionsButton",
			"QuitButton", "OptionsPanel", "Stage"]:
		check(menu.find_child(node_name, true, false) != null, "main menu keeps %s" % node_name)
	menu.free()
	var garage := (load("res://scenes/menus/garage.tscn") as PackedScene).instantiate()
	for node_name: String in ["Stage", "StatsBox", "PaintBox", "RaceButton", "BackButton",
			"PrevButton", "NextButton"]:
		check(garage.find_child(node_name, true, false) != null, "garage keeps %s" % node_name)
	garage.free()


## Relative luminance contrast ratio (WCAG 2.x) for two opaque colours.
func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	var lighter := maxf(la, lb)
	var darker := minf(la, lb)
	return (lighter + 0.05) / (darker + 0.05)


func _luminance(color: Color) -> float:
	var channels: Array[float] = []
	for value: float in [color.r, color.g, color.b]:
		channels.append(value / 12.92 if value <= 0.03928 else pow((value + 0.055) / 1.055, 2.4))
	return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
