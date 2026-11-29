extends RefCounted

const PAPER := Color("#f3eddf")
const INK := Color("#1d2926")
const MUTED := Color("#58605a")
const RULE := Color("#cbc1ac")
const RED := Color("#7d3529")
const GOLD := Color("#ecd5a7")
const WHITE := Color("#fff8e8")
const DARK := Color("#202b27")


static func box(fill: Color, edge: Color = Color.TRANSPARENT, padding: float = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	if edge.a > 0:
		style.set_border_width_all(1)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style


static func make_theme() -> Theme:
	var result := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "sans-serif"])
	result.default_font = bundled_font(font)
	result.default_font_size = 16
	result.set_color("font_color", "Label", INK)
	result.set_color("font_color", "Button", INK)
	result.set_color("font_hover_color", "Button", INK)
	result.set_color("font_pressed_color", "Button", INK)
	result.set_color("font_focus_color", "Button", INK)
	result.set_color("font_disabled_color", "Button", Color("#69685f"))
	result.set_stylebox("normal", "Button", box(Color("#ebe2cf"), RULE, 10))
	result.set_stylebox("hover", "Button", box(Color("#e0d3b7"), Color("#9c8a68"), 10))
	result.set_stylebox("pressed", "Button", box(Color("#d5c7a7"), Color("#8c7a56"), 10))
	result.set_stylebox("disabled", "Button", box(Color("#e7dfd0"), RULE, 10))
	var focus := box(Color.TRANSPARENT, Color("#c2812f"))
	focus.set_border_width_all(2)
	focus.set_expand_margin_all(2)
	result.set_stylebox("focus", "Button", focus)
	result.set_stylebox("focus", "LineEdit", focus)
	result.set_stylebox("normal", "LineEdit", box(Color("#18211e"), Color("#6a7769"), 12))
	result.set_stylebox("read_only", "LineEdit", box(Color("#2d3630"), Color("#5d675b"), 12))
	result.set_color("font_color", "LineEdit", WHITE)
	result.set_color("font_placeholder_color", "LineEdit", Color("#b6b9ad"))
	result.set_color("font_uneditable_color", "LineEdit", Color("#b6b9ad"))
	result.set_color("caret_color", "LineEdit", GOLD)
	return result


static func bundled_font(system_font: Font) -> Font:
	const FALLBACK_PATH := "res://art/portable-font.ttf"
	if ResourceLoader.exists(FALLBACK_PATH, "FontFile"):
		return load(FALLBACK_PATH) as Font
	return system_font


static func title_font() -> Font:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Songti SC", "STSong", "SimSun", "Noto Serif CJK SC", "Microsoft YaHei UI"])
	return bundled_font(font)


static func color_button(button: Button, color: Color, hover: Color, ink: Color) -> void:
	button.add_theme_stylebox_override("normal", box(color, Color.TRANSPARENT, 10))
	button.add_theme_stylebox_override("hover", box(hover, Color.TRANSPARENT, 10))
	button.add_theme_stylebox_override("pressed", box(hover.darkened(0.12), Color.TRANSPARENT, 10))
	for property in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(property, ink)
