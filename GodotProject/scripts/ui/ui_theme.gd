class_name UiTheme
extends RefCounted

## Gate 2.6.1 interface skin: a bright, modern motorsport language shared by the
## menu, garage, pause screen and race HUD.
##
## Typography ships with the game: Rajdhani (SIL OFL 1.1) for numerals and
## headings, Barlow (SIL OFL 1.1) for body copy. Both are bundled in
## `assets/fonts` with their licence files, so no runtime font download and no
## engine fallback look. Panels are translucent charcoal glass with a single
## accent edge instead of the old dark boxes everywhere.

const FONT_DISPLAY := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const FONT_DISPLAY_SEMI := preload("res://assets/fonts/Rajdhani-SemiBold.ttf")
const FONT_DISPLAY_MEDIUM := preload("res://assets/fonts/Rajdhani-Medium.ttf")
const FONT_TEXT := preload("res://assets/fonts/Barlow-Regular.ttf")
const FONT_TEXT_MEDIUM := preload("res://assets/fonts/Barlow-Medium.ttf")
const FONT_TEXT_SEMI := preload("res://assets/fonts/Barlow-SemiBold.ttf")

const INK := Color(0.96, 0.98, 1.0)
const MUTED := Color(0.66, 0.72, 0.8)
const SILVER := Color(0.78, 0.83, 0.89)
const ACCENT := Color(1.0, 0.48, 0.12)
const ACCENT_SOFT := Color(1.0, 0.68, 0.32)
const CYAN := Color(0.14, 0.83, 1.0)
const LIME := Color(0.49, 1.0, 0.69)
const RED := Color(1.0, 0.31, 0.28)
const COOL := CYAN
const GOOD := LIME
const PANEL := Color(0.035, 0.055, 0.08, 0.78)
const PANEL_SOLID := Color(0.045, 0.065, 0.095, 0.95)
const BORDER := Color(0.14, 0.83, 1.0, 0.28)
const SHADOW := Color(0.0, 0.0, 0.0, 0.42)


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


## Translucent charcoal card with a clear outline. `accent` draws a single
## coloured left rule so every screen shares the same "card + accent" language.
static func panel_style(alpha: float = 0.78, border_alpha: float = 0.28, radius: int = 16,
		accent: Color = Color(0, 0, 0, 0), accent_width: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(PANEL.r, PANEL.g, PANEL.b, alpha)
	_edges(style, radius)
	style.border_width_left = 1 + accent_width
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(CYAN.r, CYAN.g, CYAN.b, border_alpha)
	if accent_width > 0:
		style.border_color = accent
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.shadow_color = SHADOW
	style.shadow_size = 12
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
	style.shadow_color = Color(0, 0, 0, 0.3)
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
		button_style(Color(0.07, 0.09, 0.12, 0.86), Color(1, 1, 1, 0.14)))
	theme.set_stylebox("hover", "Button",
		button_style(Color(0.1, 0.14, 0.18, 0.95), Color(CYAN.r, CYAN.g, CYAN.b, 0.7)))
	theme.set_stylebox("pressed", "Button", primary_style(ACCENT))
	theme.set_stylebox("focus", "Button",
		button_style(Color(0, 0, 0, 0), Color(CYAN.r, CYAN.g, CYAN.b, 0.9)))
	theme.set_stylebox("disabled", "Button",
		button_style(Color(0.08, 0.09, 0.11, 0.55), Color(1, 1, 1, 0.07)))
	theme.set_color("font_color", "Label", INK)
	theme.set_font("font", "Label", FONT_TEXT)
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("panel", "Panel", panel_style(0.66, 0.2))
	theme.set_font("font", "OptionButton", FONT_TEXT_MEDIUM)
	theme.set_stylebox("normal", "OptionButton",
		button_style(Color(0.07, 0.09, 0.12, 0.9), Color(1, 1, 1, 0.14)))
	theme.set_stylebox("hover", "OptionButton",
		button_style(Color(0.1, 0.14, 0.18, 0.95), Color(CYAN.r, CYAN.g, CYAN.b, 0.6)))


## Bold, slightly tracked display heading.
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


## Small uppercase status pill, e.g. "READY" or the vehicle class tag.
static func make_chip(text: String, color: Color = CYAN, size: int = 13) -> Label:
	var label := make_caption(text.to_upper(), size, color)
	label.add_theme_constant_override("outline_size", 0)
	return label


## Marks a button as the primary action: amber fill, dark label.
static func apply_primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", primary_style(ACCENT))
	button.add_theme_stylebox_override("hover", primary_style(ACCENT_SOFT))
	button.add_theme_stylebox_override("pressed", primary_style(Color(0.85, 0.36, 0.06)))
	button.add_theme_color_override("font_color", Color(0.09, 0.07, 0.05))
	button.add_theme_color_override("font_hover_color", Color(0.09, 0.07, 0.05))
	button.add_theme_color_override("font_pressed_color", Color(1, 1, 1))


## Horizontal stat bar with a label and a numeric readout, used by the garage.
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
