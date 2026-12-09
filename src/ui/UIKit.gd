class_name UIKit
extends RefCounted
## Tema visual global e fábricas de componentes (botões com feedback, painéis, rótulos, sliders).

const GOLD := Color(1.0, 0.78, 0.32)
const FIRE := Color(1.0, 0.45, 0.12)
const ICE := Color(0.35, 0.78, 1.0)
const TEXT := Color(0.97, 0.95, 0.92)
const TEXT_DIM := Color(0.75, 0.72, 0.8)
const PANEL_BG := Color(0.07, 0.04, 0.11, 0.92)
const DANGER := Color(1.0, 0.28, 0.25)

static var _bold_font: FontVariation


static func clear_cache() -> void:
	_bold_font = null


static func bold_font() -> Font:
	if _bold_font == null:
		_bold_font = FontVariation.new()
		_bold_font.base_font = ThemeDB.fallback_font
		_bold_font.variation_embolden = 0.9
		_bold_font.spacing_glyph = 1
	return _bold_font


static func box(bg: Color, border: Color, border_w: int, radius: int, shadow: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 6
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	if shadow > 0:
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	return sb


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = bold_font()
	t.default_font_size = 26

	t.set_stylebox("normal", "Button", box(Color(0.14, 0.07, 0.18, 0.92), Color(0.95, 0.6, 0.22), 3, 16, 6))
	t.set_stylebox("hover", "Button", box(Color(0.22, 0.1, 0.24, 0.95), Color(1.0, 0.78, 0.35), 3, 16, 8))
	t.set_stylebox("pressed", "Button", box(Color(0.42, 0.16, 0.12, 0.98), Color(1.0, 0.9, 0.55), 4, 16, 2))
	t.set_stylebox("disabled", "Button", box(Color(0.12, 0.11, 0.14, 0.75), Color(0.35, 0.33, 0.38), 2, 16))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), Color(1, 1, 1, 0.85), 3, 18))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 0.95, 0.8))
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.48, 0.52))
	t.set_color("font_outline_color", "Button", Color(0, 0, 0, 0.8))
	t.set_constant("outline_size", "Button", 4)
	t.set_font_size("font_size", "Button", 28)

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	t.set_constant("outline_size", "Label", 5)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.4))
	t.set_constant("shadow_offset_y", "Label", 2)

	t.set_stylebox("panel", "PanelContainer", box(PANEL_BG, Color(0.95, 0.6, 0.22, 0.9), 3, 22, 14))
	t.set_stylebox("panel", "Panel", box(PANEL_BG, Color(0.95, 0.6, 0.22, 0.9), 3, 22, 14))

	var le_normal := box(Color(0.04, 0.02, 0.07, 0.95), Color(0.6, 0.45, 0.7), 2, 12)
	var le_focus := box(Color(0.06, 0.03, 0.1, 0.98), GOLD, 3, 12)
	t.set_stylebox("normal", "LineEdit", le_normal)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_font_size("font_size", "LineEdit", 26)

	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color(0.2, 0.15, 0.25)
	slider_bg.set_corner_radius_all(6)
	slider_bg.content_margin_top = 6
	slider_bg.content_margin_bottom = 6
	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = FIRE
	slider_fill.set_corner_radius_all(6)
	slider_fill.content_margin_top = 6
	slider_fill.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", slider_bg)
	t.set_stylebox("grabber_area", "HSlider", slider_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)
	t.set_icon("grabber", "HSlider", _circle_texture(30, GOLD))
	t.set_icon("grabber_highlight", "HSlider", _circle_texture(34, Color(1, 0.92, 0.6)))

	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Color(0.1, 0.07, 0.14, 0.6)
	sb_bg.set_corner_radius_all(6)
	var sb_grab := StyleBoxFlat.new()
	sb_grab.bg_color = Color(0.95, 0.6, 0.22, 0.85)
	sb_grab.set_corner_radius_all(6)
	sb_grab.content_margin_left = 6
	sb_grab.content_margin_right = 6
	t.set_stylebox("scroll", "VScrollBar", sb_bg)
	t.set_stylebox("grabber", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", sb_grab)

	t.set_stylebox("normal", "CheckButton", box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("pressed", "CheckButton", box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("hover", "CheckButton", box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("hover_pressed", "CheckButton", box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("focus", "CheckButton", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_pressed_color", "CheckButton", TEXT)
	t.set_color("font_hover_color", "CheckButton", TEXT)
	return t


static func _circle_texture(size: int, color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (float(size) - 1.0) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(float(x) - c, float(y) - c).length()
			var a := clampf(c - d + 0.5, 0.0, 1.0)
			var edge := d > c - 3.0
			var col := Color(0.25, 0.12, 0.05) if edge else color
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------------------------
# Fábricas
# ---------------------------------------------------------------------------------------------
static func label(text: String, size: int = 26, color: Color = TEXT,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func title(text: String, size: int = 54) -> Label:
	var l := label(text, size, GOLD)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.02, 0.95))
	return l


## Botão com som e animação de toque (escala 0,90 ao pressionar).
static func button(text: String, min_size: Vector2 = Vector2(320, 76), accent: Color = Color(0, 0, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	if accent.a > 0.0:
		var sb := box(Color(accent.r * 0.3, accent.g * 0.2, accent.b * 0.3, 0.92), accent, 3, 16, 6)
		b.add_theme_stylebox_override("normal", sb)
		var sbh := box(Color(accent.r * 0.42, accent.g * 0.3, accent.b * 0.42, 0.95), accent.lightened(0.3), 3, 16, 8)
		b.add_theme_stylebox_override("hover", sbh)
	add_press_feedback(b)
	return b


static func add_press_feedback(b: BaseButton) -> void:
	b.button_down.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE * 0.9, 0.06)
		AudioManager.play_sfx(&"ui_click", -4.0, 0.03))
	b.button_up.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))


## Botão primário de confirmação (barra de ação): grande para toque (>= 320x62), borda dourada,
## brilho, escala 0,94 ao tocar com retorno elástico, flash e som. Use set_pulse() para o pulso.
static func primary_button(text: String, accent: Color = FIRE) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 62)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.add_theme_font_override("font", bold_font())
	b.add_theme_font_size_override("font_size", 26)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", GOLD)
	b.add_theme_color_override("font_disabled_color", Color(0.85, 0.82, 0.88, 0.9))
	style_primary(b, accent)
	b.button_down.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE * 0.94, 0.05)
		AudioManager.play_sfx(&"ui_click", -4.0, 0.03))
	b.button_up.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT))
	b.pressed.connect(func() -> void:
		b.modulate = Color(1.7, 1.55, 1.3)
		var tw := b.create_tween()
		tw.tween_property(b, "modulate", Color.WHITE, 0.25))
	return b


## Aplica o estilo do botão primário com a cor elemental `accent` (borda dourada + brilho).
static func style_primary(b: Button, accent: Color) -> void:
	var normal := box(Color(accent.r * 0.42, accent.g * 0.26, accent.b * 0.3, 0.97), GOLD, 3, 18, 10)
	normal.shadow_color = Color(accent.r, accent.g * 0.8, accent.b * 0.6, 0.45)
	normal.content_margin_left = 30
	normal.content_margin_right = 30
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(accent.r * 0.55, accent.g * 0.36, accent.b * 0.4, 1.0)
	hover.border_color = GOLD.lightened(0.35)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(accent.r * 0.7, accent.g * 0.45, accent.b * 0.45, 1.0)
	pressed.border_color = Color.WHITE
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.16, 0.13, 0.2, 0.95)
	disabled.border_color = Color(0.55, 0.5, 0.6)
	disabled.shadow_size = 0
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## Liga/desliga o pulso sutil de brilho (aguardando confirmação).
static func set_pulse(b: Button, on: bool) -> void:
	var old: Variant = b.get_meta(&"pulse_tween", null)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	if b.has_meta(&"pulse_tween"):
		b.remove_meta(&"pulse_tween")
	b.self_modulate = Color.WHITE
	if not on:
		return
	var tw := b.create_tween().set_loops()
	tw.tween_property(b, "self_modulate", Color(1.22, 1.14, 1.0), 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(b, "self_modulate", Color.WHITE, 0.6).set_trans(Tween.TRANS_SINE)
	b.set_meta(&"pulse_tween", tw)


static func panel(min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	return p


static func vbox(separation: int = 14,
		align: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_CENTER) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", separation)
	v.alignment = align
	return v


static func hbox(separation: int = 14,
		align: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_CENTER) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", separation)
	h.alignment = align
	return h


static func texture_rect(path: String, min_size: Vector2 = Vector2.ZERO,
		stretch: TextureRect.StretchMode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(path) as Texture2D
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = stretch
	tr.custom_minimum_size = min_size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## Fundo de tela cheia (imagem + véu escuro opcional).
static func fullscreen_background(parent: Control, path: String, veil: float = 0.25) -> void:
	var bg := texture_rect(path, Vector2.ZERO, TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(bg)
	if veil > 0.0:
		var v := ColorRect.new()
		v.color = Color(0.02, 0.0, 0.04, veil)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(v)


## Linha "rótulo + slider + valor" para a tela de configurações.
static func slider_row(text: String, min_v: float, max_v: float, step_v: float, value: float,
		fmt: Callable) -> Dictionary:
	var row := hbox(18, BoxContainer.ALIGNMENT_BEGIN)
	var l := label(text, 24, TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	l.custom_minimum_size = Vector2(250, 48)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = value
	s.custom_minimum_size = Vector2(330, 48)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.focus_mode = Control.FOCUS_NONE
	row.add_child(s)
	var v := label(String(fmt.call(value)), 24, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	v.custom_minimum_size = Vector2(90, 48)
	row.add_child(v)
	s.value_changed.connect(func(nv: float) -> void: v.text = String(fmt.call(nv)))
	return {"row": row, "slider": s, "value_label": v}


## Grupo de botões exclusivos (ex.: Baixa/Média/Alta). Retorna o HBox; chama on_select(índice).
static func segmented(options: PackedStringArray, selected: int, on_select: Callable) -> HBoxContainer:
	var h := hbox(10, BoxContainer.ALIGNMENT_BEGIN)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = options[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.custom_minimum_size = Vector2(130, 54)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		var idx := i
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx(&"ui_click", -4.0)
			on_select.call(idx))
		h.add_child(b)
	return h


static func element_color(element: StringName) -> Color:
	return FIRE if element == &"fire" else ICE


static func vibrate(ms: int) -> void:
	if bool(SettingsManager.get_value("vibration")) and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
