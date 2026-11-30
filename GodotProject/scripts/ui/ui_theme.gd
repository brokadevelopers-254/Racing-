class_name UiTheme
extends RefCounted

## Shared Gate 2.5 interface skin. Built in code so every screen (menu, garage,
## options, HUD) uses the same typography, panel and button treatments without a
## duplicated .tres. No external font is shipped: headings use a FontVariation
## with extra tracking over the engine's default font, which keeps the APK small
## and avoids a licence question.

const INK := Color(0.96, 0.95, 0.92)
const MUTED := Color(0.68, 0.72, 0.78)
const ACCENT := Color(1.0, 0.42, 0.09)
const ACCENT_SOFT := Color(1.0, 0.62, 0.24)
const PANEL := Color(0.04, 0.05, 0.07, 0.82)
const PANEL_SOLID := Color(0.055, 0.065, 0.085, 0.96)
const BORDER := Color(1.0, 0.55, 0.18, 0.32)
const COOL := Color(0.36, 0.78, 1.0)
const GOOD := Color(0.42, 0.92, 0.62)


static func heading_font(spacing: int = 3, weight: int = 700) -> Font:
	var base := ThemeDB.fallback_font
	var variation := FontVariation.new()
	variation.base_font = base
	variation.spacing_glyph = spacing
	variation.variation_embolden = 0.6 if weight >= 700 else 0.2
	return variation


static func panel_style(alpha: float = 0.82, border_alpha: float = 0.32, radius: int = 14) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(PANEL.r, PANEL.g, PANEL.b, alpha)
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, border_alpha)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 10
	return style


static func button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = border
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


## Applies the skin to a Control subtree. Called by each screen's _ready().
static func apply(root: Control) -> void:
	if root == null:
		return
	var theme := root.theme
	if theme == null:
		theme = Theme.new()
		root.theme = theme
	theme.default_font_size = 18
	theme.set_font("font", "Button", heading_font(2, 600))
	theme.set_font_size("font_size", "Button", 20)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", Color(1, 1, 1))
	theme.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	theme.set_color("font_focus_color", "Button", ACCENT_SOFT)
	theme.set_stylebox("normal", "Button",
		button_style(Color(0.09, 0.1, 0.13, 0.9), Color(1, 1, 1, 0.12)))
	theme.set_stylebox("hover", "Button",
		button_style(Color(0.16, 0.13, 0.11, 0.95), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55)))
	theme.set_stylebox("pressed", "Button",
		button_style(Color(ACCENT.r * 0.62, ACCENT.g * 0.5, ACCENT.b * 0.4, 1.0), ACCENT))
	theme.set_stylebox("focus", "Button",
		button_style(Color(0, 0, 0, 0), Color(ACCENT_SOFT.r, ACCENT_SOFT.g, ACCENT_SOFT.b, 0.9)))
	theme.set_stylebox("disabled", "Button",
		button_style(Color(0.1, 0.1, 0.11, 0.6), Color(1, 1, 1, 0.08)))
	theme.set_color("font_color", "Label", INK)
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("panel", "Panel", panel_style(0.7, 0.22))


## A bold, tracked heading label.
static func make_heading(text: String, size: int = 44, color: Color = INK) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", heading_font(4, 700))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


static func make_caption(text: String, size: int = 15, color: Color = MUTED) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", heading_font(3, 400))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


## Horizontal stat bar with a label and a numeric readout, used by the garage.
static func make_stat_row(caption: String, value: float, accent: Color = ACCENT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label := make_caption(caption.to_upper(), 13, MUTED)
	name_label.custom_minimum_size = Vector2(118, 0)
	row.add_child(name_label)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.max_value = 100.0
	bar.value = clampf(value * 100.0, 0.0, 100.0)
	bar.show_percentage = false
	var background := StyleBoxFlat.new()
	background.bg_color = Color(1, 1, 1, 0.08)
	background.corner_radius_top_left = 6
	background.corner_radius_top_right = 6
	background.corner_radius_bottom_left = 6
	background.corner_radius_bottom_right = 6
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.corner_radius_top_left = 6
	fill.corner_radius_top_right = 6
	fill.corner_radius_bottom_left = 6
	fill.corner_radius_bottom_right = 6
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	var value_label := make_caption("%d" % int(round(value * 100.0)), 13, INK)
	value_label.custom_minimum_size = Vector2(38, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row
