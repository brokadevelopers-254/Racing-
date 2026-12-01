class_name UiTheme
extends RefCounted

## Gate 3 Nairobi UI skin: modern motorsport telemetry grounded in Nairobi's
## visual DNA — A104 tarmac charcoal, Kenyan Class C Expressway green signage,
## Golden-Hour amber, and Uhuru Park jacaranda lilac.
##
## Typography ships with the game: Rajdhani (SIL OFL 1.1) for numerals and
## headings, Barlow (SIL OFL 1.1) for body copy.

const FONT_DISPLAY := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const FONT_DISPLAY_SEMI := preload("res://assets/fonts/Rajdhani-SemiBold.ttf")
const FONT_DISPLAY_MEDIUM := preload("res://assets/fonts/Rajdhani-Medium.ttf")
const FONT_TEXT := preload("res://assets/fonts/Barlow-Regular.ttf")
const FONT_TEXT_MEDIUM := preload("res://assets/fonts/Barlow-Medium.ttf")
const FONT_TEXT_SEMI := preload("res://assets/fonts/Barlow-SemiBold.ttf")

const INK := Color(0.96, 0.97, 0.98)
const MUTED := Color(0.66, 0.72, 0.8)
const SILVER := Color(0.80, 0.84, 0.90)
const ACCENT := Color(1.0, 0.54, 0.12)
const ACCENT_SOFT := Color(1.0, 0.70, 0.36)
const CYAN := Color(0.22, 0.86, 1.0)
const LIME := Color(0.49, 1.0, 0.69)
const RED := Color(1.0, 0.31, 0.28)
const EXPRESSWAY_GREEN := Color(0.043, 0.365, 0.204)
const EXPRESSWAY_MINT := Color(0.36, 0.90, 0.63)
const JACARANDA := Color(0.70, 0.53, 1.0)
const KENYA_YELLOW := Color(0.98, 0.80, 0.08)
const TERRACOTTA := Color(0.71, 0.44, 0.35)
const COOL := EXPRESSWAY_MINT
const GOOD := LIME
const PANEL := Color(0.043, 0.049, 0.059, 0.82)
const PANEL_SOLID := Color(0.055, 0.062, 0.075, 0.95)
const BORDER := Color(0.36, 0.90, 0.63, 0.30)
const SHADOW := Color(0.0, 0.0, 0.0, 0.46)


static func heading_font(spacing: int = 0, _weight: int = 700) -> Font:
	var variation := FontVariation.new()
	variation.base_font = FONT_DISPLAY
	variation.spacing_glyph = spacing
	return variation


static func body_font(spacing: int = 0) -> Font:
	var variation := FontVariation.new()
	variation.base_font = FONT_TEXT
	variation.spacing_glyph = spacing
	return variation


static func _edges(style: StyleBoxFlat, radius: int) -> void:
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius


## Translucent A104 tarmac charcoal card with a clear outline.
static func panel_style(alpha: float = 0.82, border_alpha: float = 0.30, radius: int = 16,
		accent: Color = Color(0, 0, 0, 0), accent_width: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(PANEL.r, PANEL.g, PANEL.b, alpha)
	_edges(style, radius)
	style.border_width_left = 1 + accent_width
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(EXPRESSWAY_MINT.r, EXPRESSWAY_MINT.g, EXPRESSWAY_MINT.b, border_alpha)
	if accent_width > 0:
		style.border_color = accent
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.shadow_color = SHADOW
	style.shadow_size = 12
	return style


## Kenyan Class C highway gantry sign style (deep highway green + crisp white rim).
static func gantry_style(radius: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(EXPRESSWAY_GREEN.r, EXPRESSWAY_GREEN.g, EXPRESSWAY_GREEN.b, 0.94)
	_edges(style, radius)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.95, 0.98, 0.96, 0.9)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	style.shadow_color = SHADOW
	style.shadow_size = 10
	return style


static func button_style(fill: Color, border: Color, radius: int = 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	_edges(style, radius)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = border
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 13
	style.content_margin_bottom = 13
	return style


## Filled call-to-action button (the one primary action on a screen).
static func primary_style(fill: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	_edges(style, 12)
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 13
	style.content_margin_bottom = 13
	style.shadow_color = Color(0, 0, 0, 0.32)
	style.shadow_size = 8
	return style


## Applies the skin to a Control subtree. Called by each screen's _ready().
static func apply(root: Control) -> void:
	if root == null:
		return
	var theme := root.theme
	if theme == null:
		theme = Theme.new()
		root.theme = theme
	theme.default_font = FONT_TEXT
	theme.default_font_size = 18
	theme.set_font("font", "Button", FONT_DISPLAY_SEMI)
	theme.set_font_size("font_size", "Button", 21)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", Color(1, 1, 1))
	theme.set_color("font_pressed_color", "Button", Color(0.08, 0.06, 0.04))
	theme.set_color("font_focus_color", "Button", INK)
	theme.set_color("font_disabled_color", "Button", Color(0.5, 0.55, 0.62))
	theme.set_stylebox("normal", "Button",
		button_style(Color(0.075, 0.085, 0.105, 0.88), Color(1, 1, 1, 0.15)))
	theme.set_stylebox("hover", "Button",
		button_style(Color(0.11, 0.14, 0.17, 0.96), Color(EXPRESSWAY_MINT.r, EXPRESSWAY_MINT.g, EXPRESSWAY_MINT.b, 0.78)))
	theme.set_stylebox("pressed", "Button", primary_style(ACCENT))
	theme.set_stylebox("focus", "Button",
		button_style(Color(0, 0, 0, 0), Color(EXPRESSWAY_MINT.r, EXPRESSWAY_MINT.g, EXPRESSWAY_MINT.b, 0.92)))
	theme.set_stylebox("disabled", "Button",
		button_style(Color(0.08, 0.09, 0.11, 0.55), Color(1, 1, 1, 0.07)))
	theme.set_color("font_color", "Label", INK)
	theme.set_font("font", "Label", FONT_TEXT)
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("panel", "Panel", panel_style(0.70, 0.24))
	theme.set_font("font", "OptionButton", FONT_TEXT_MEDIUM)
	theme.set_stylebox("normal", "OptionButton",
		button_style(Color(0.075, 0.085, 0.105, 0.92), Color(1, 1, 1, 0.15)))
	theme.set_stylebox("hover", "OptionButton",
		button_style(Color(0.11, 0.14, 0.17, 0.96), Color(EXPRESSWAY_MINT.r, EXPRESSWAY_MINT.g, EXPRESSWAY_MINT.b, 0.65)))


static func make_heading(text: String, size: int = 44, color: Color = INK) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", FONT_DISPLAY)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


static func make_caption(text: String, size: int = 15, color: Color = MUTED) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", FONT_TEXT_SEMI)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


static func make_chip(text: String, color: Color = EXPRESSWAY_MINT, size: int = 13) -> Label:
	var label := make_caption(text.to_upper(), size, color)
	label.add_theme_constant_override("outline_size", 0)
	return label


## Authentic Kenyan yellow-and-black rear registration plate badge.
static func make_plate_badge(plate_text: String) -> PanelContainer:
	var badge := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = KENYA_YELLOW
	_edges(style, 6)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.08, 0.08, 0.08)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	badge.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = plate_text.to_upper()
	label.add_theme_font_override("font", FONT_DISPLAY)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.07, 0.07, 0.07))
	badge.add_child(label)
	return badge


static func apply_primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", primary_style(ACCENT))
	button.add_theme_stylebox_override("hover", primary_style(ACCENT_SOFT))
	button.add_theme_stylebox_override("pressed", primary_style(Color(0.85, 0.36, 0.06)))
	button.add_theme_color_override("font_color", Color(0.09, 0.07, 0.05))
	button.add_theme_color_override("font_hover_color", Color(0.09, 0.07, 0.05))
	button.add_theme_color_override("font_pressed_color", Color(1, 1, 1))


static func make_stat_row(caption: String, value: float, accent: Color = ACCENT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label := make_caption(caption.to_upper(), 13, MUTED)
	name_label.custom_minimum_size = Vector2(118, 0)
	row.add_child(name_label)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.max_value = 100.0
	bar.value = clampf(value * 100.0, 0.0, 100.0)
	bar.show_percentage = false
	var background := StyleBoxFlat.new()
	background.bg_color = Color(1, 1, 1, 0.1)
	_edges(background, 5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	_edges(fill, 5)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	var value_label := make_caption("%d" % int(round(value * 100.0)), 13, INK)
	value_label.custom_minimum_size = Vector2(38, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row
