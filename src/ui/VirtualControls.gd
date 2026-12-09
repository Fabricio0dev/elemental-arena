class_name VirtualControls
extends Control
## Controles touch multitoque (cada dedo rastreado por event.index):
##  * Joystick flutuante de 8 direções (zona morta 0,22; setores de 45°) na metade esquerda.
##  * Botões em diamante: A (baixo) Chute, B (direita) Magia Fraca, C (cima) Magia Forte, D (esquerda) Soco.
##  * Zona "C+B" entre C e B para o Especial com um dedo; o acorde também funciona com dois dedos.
##  * Feedback de toque (escala 0,90), recarga da Magia Fraca, energia da Forte e aviso de Especial.
##  * Tamanho 80–130% e opacidade ajustáveis; teclado do PC mesclado para testes.

const BTN_OFFSET := 118.0
const BTN_RADIUS := 80.0
const STICK_RADIUS := 140.0
const KNOB_RADIUS := 60.0
const CHORD_RADIUS := 34.0
const MIN_PRESS_TIME := 0.06
const BIT_ORDER: Array[int] = [InputUtils.BTN_A, InputUtils.BTN_B, InputUtils.BTN_C, InputUtils.BTN_D]
const BTN_CAPTIONS := {1: "CHUTE", 2: "FRACA", 4: "FORTE", 8: "SOCO"}

var fighter: FighterController
var scale_factor: float = 1.0
var opacity: float = 0.75

var _tex_base: Texture2D
var _tex_knob: Texture2D
var _tex_btn: Dictionary = {}
var _stick_touch: int = -1
var _stick_center: Vector2 = Vector2.ZERO
var _stick_rest: Vector2 = Vector2.ZERO
var _stick_vec: Vector2 = Vector2.ZERO
var _btn_center: Vector2 = Vector2.ZERO
var _btn_pos: Dictionary = {}
var _chord_pos: Vector2 = Vector2.ZERO
var _button_touches: Dictionary = {}
var _press_time: Dictionary = {1: -10.0, 2: -10.0, 4: -10.0, 8: -10.0}
var _time: float = 0.0
var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UIKit.bold_font()
	_tex_base = load("res://assets/sprites/ui/joystick_base.png") as Texture2D
	_tex_knob = load("res://assets/sprites/ui/joystick_knob.png") as Texture2D
	_tex_btn[InputUtils.BTN_A] = load("res://assets/sprites/ui/btn_a.png") as Texture2D
	_tex_btn[InputUtils.BTN_B] = load("res://assets/sprites/ui/btn_b.png") as Texture2D
	_tex_btn[InputUtils.BTN_C] = load("res://assets/sprites/ui/btn_c.png") as Texture2D
	_tex_btn[InputUtils.BTN_D] = load("res://assets/sprites/ui/btn_d.png") as Texture2D
	resized.connect(_layout)
	EventBus.settings_changed.connect(_on_settings_changed)
	apply_settings()


func _on_settings_changed(key: String) -> void:
	if key == "controls_scale" or key == "controls_opacity":
		apply_settings()


func apply_settings() -> void:
	scale_factor = clampf(float(SettingsManager.get_value("controls_scale")), 0.8, 1.3)
	opacity = clampf(float(SettingsManager.get_value("controls_opacity")), 0.25, 1.0)
	modulate.a = opacity
	_layout()


func _layout() -> void:
	var s := scale_factor
	var vs := size
	if vs.x <= 0.0 or vs.y <= 0.0:
		# antes do primeiro layout do Control: usa a área visível do viewport
		vs = get_viewport_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)
	if vs.x <= 0.0 or vs.y <= 0.0:
		vs = Vector2(1280.0, 720.0)
	var ins := SafeArea.compute_insets(vs)
	_stick_rest = Vector2(ins.x + 40.0 + STICK_RADIUS * s, vs.y - ins.w - 36.0 - STICK_RADIUS * s)
	if _stick_touch == -1:
		_stick_center = _stick_rest
	var reach := (BTN_OFFSET + BTN_RADIUS) * s
	_btn_center = Vector2(vs.x - ins.z - 44.0 - reach, vs.y - ins.w - 30.0 - reach)
	var off := BTN_OFFSET * s
	_btn_pos[InputUtils.BTN_A] = _btn_center + Vector2(0.0, off)
	_btn_pos[InputUtils.BTN_B] = _btn_center + Vector2(off, 0.0)
	_btn_pos[InputUtils.BTN_C] = _btn_center + Vector2(0.0, -off)
	_btn_pos[InputUtils.BTN_D] = _btn_center + Vector2(-off, 0.0)
	_chord_pos = _btn_center + Vector2(off, -off) * 0.62
	queue_redraw()


# ---------------------------------------------------------------------------------------------
# Entrada
# ---------------------------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touch_move(d.index, d.position)


func _touch_down(index: int, pos: Vector2) -> void:
	var mask := hit_test(pos)
	if mask != 0:
		_button_touches[index] = mask
		_register_press(mask)
		queue_redraw()
		return
	if _stick_touch == -1 and pos.x < size.x * 0.5 and pos.y > size.y * 0.28:
		_stick_touch = index
		var r := STICK_RADIUS * scale_factor
		_stick_center = Vector2(clampf(pos.x, r * 0.6, size.x * 0.5 - r * 0.6), clampf(pos.y, size.y * 0.28 + r * 0.5, size.y - r * 0.6))
		_update_stick(pos)


func _touch_up(index: int) -> void:
	if index == _stick_touch:
		_stick_touch = -1
		_stick_vec = Vector2.ZERO
		_stick_center = _stick_rest
		queue_redraw()
	if _button_touches.has(index):
		_button_touches.erase(index)
		queue_redraw()


func _touch_move(index: int, pos: Vector2) -> void:
	if index == _stick_touch:
		_update_stick(pos)
		return
	if _button_touches.has(index):
		var old := int(_button_touches[index])
		var mask := hit_test(pos)
		if mask == 0:
			# tolera pequenos deslizes para fora do botão original
			var still := false
			for bit in BIT_ORDER:
				if (old & bit) != 0 and pos.distance_to(_btn_pos[bit] as Vector2) <= BTN_RADIUS * scale_factor * 1.3:
					still = true
			if not still:
				_button_touches.erase(index)
		elif mask != old:
			_register_press(mask & ~old)
			_button_touches[index] = mask
		queue_redraw()


func _update_stick(pos: Vector2) -> void:
	var r := STICK_RADIUS * scale_factor
	var d := pos - _stick_center
	if d.length() > r:
		d = d.normalized() * r
	_stick_vec = d / r
	queue_redraw()


## Retorna a máscara de botões sob o ponto (a zona C+B tem prioridade).
func hit_test(pos: Vector2) -> int:
	if _btn_pos.size() < BIT_ORDER.size():
		_layout()
	var s := scale_factor
	if pos.distance_to(_chord_pos) <= CHORD_RADIUS * s:
		return InputUtils.BTN_B | InputUtils.BTN_C
	var best := 0
	var best_d := INF
	for bit in BIT_ORDER:
		var d := pos.distance_to(_btn_pos[bit] as Vector2)
		if d <= BTN_RADIUS * s * 1.05 and d < best_d:
			best = bit
			best_d = d
	return best


func _register_press(mask: int) -> void:
	for bit in BIT_ORDER:
		if mask & bit:
			_press_time[bit] = _time


func release_all() -> void:
	_button_touches.clear()
	_stick_touch = -1
	_stick_vec = Vector2.ZERO
	_stick_center = _stick_rest
	for bit in BIT_ORDER:
		_press_time[bit] = -10.0
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()


## Máscara atual (toque + trava mínima de 60 ms para toques rápidos + teclado).
func get_buttons() -> int:
	var mask := 0
	for idx in _button_touches.keys():
		mask |= int(_button_touches[idx])
	for bit in BIT_ORDER:
		if _time - float(_press_time[bit]) < MIN_PRESS_TIME:
			mask |= bit
	if Input.is_action_pressed("ea_punch"):
		mask |= InputUtils.BTN_D
	if Input.is_action_pressed("ea_kick"):
		mask |= InputUtils.BTN_A
	if Input.is_action_pressed("ea_weak"):
		mask |= InputUtils.BTN_B
	if Input.is_action_pressed("ea_strong"):
		mask |= InputUtils.BTN_C
	if Input.is_action_pressed("ea_special"):
		mask |= InputUtils.BTN_B | InputUtils.BTN_C
	return mask


func get_stick() -> Vector2:
	if _stick_touch != -1:
		return _stick_vec
	var kb := Vector2(Input.get_axis("ea_left", "ea_right"), Input.get_axis("ea_up", "ea_down"))
	return kb


func _process(delta: float) -> void:
	_time += delta
	if fighter != null:
		queue_redraw()


# ---------------------------------------------------------------------------------------------
# Desenho
# ---------------------------------------------------------------------------------------------
func _draw() -> void:
	if _btn_pos.size() < BIT_ORDER.size():
		_layout()
	var s := scale_factor
	# joystick
	var r := STICK_RADIUS * s
	var active := _stick_touch != -1
	draw_texture_rect(_tex_base, Rect2(_stick_center - Vector2(r, r), Vector2(r, r) * 2.0), false,
			Color(1, 1, 1, 1.0 if active else 0.8))
	var dir := InputUtils.quantize(get_stick())
	if dir != Vector2i.ZERO:
		var dv := Vector2(dir).normalized()
		draw_circle(_stick_center + dv * r * 0.8, 16.0 * s, Color(1.0, 0.8, 0.35, 0.85))
	var kr := KNOB_RADIUS * s
	var kp := _stick_center + get_stick().limit_length(1.0) * r
	draw_texture_rect(_tex_knob, Rect2(kp - Vector2(kr, kr), Vector2(kr, kr) * 2.0), false)

	# botões
	var held := get_buttons()
	var special_ready := fighter != null and fighter.special_conditions_met()
	for bit in BIT_ORDER:
		var c := _btn_pos[bit] as Vector2
		var pressed := (held & bit) != 0
		var br := BTN_RADIUS * s * (0.9 if pressed else 1.0)
		var tint := Color(1.35, 1.35, 1.35, 1.0) if pressed else Color.WHITE
		if bit == InputUtils.BTN_C and fighter != null and fighter.energy < fighter.data.strong_magic.energy_cost:
			tint = Color(0.55, 0.55, 0.6, 1.0)
		draw_texture_rect(_tex_btn[bit] as Texture2D, Rect2(c - Vector2(br, br), Vector2(br, br) * 2.0), false, tint)
		draw_string(_font, c + Vector2(-60.0 * s, BTN_RADIUS * s + 20.0 * s), String(BTN_CAPTIONS[bit]),
				HORIZONTAL_ALIGNMENT_CENTER, 120.0 * s, int(16.0 * s), Color(1, 1, 1, 0.85))
		if fighter == null:
			continue
		if bit == InputUtils.BTN_B and fighter.weak_cooldown > 0.0:
			var frac := clampf(fighter.weak_cooldown / maxf(fighter.data.weak_magic.cooldown, 0.01), 0.0, 1.0)
			_draw_pie(c, br * 0.92, frac, Color(0.0, 0.0, 0.0, 0.6))
		if bit == InputUtils.BTN_C:
			var ef := clampf(fighter.energy / fighter.data.strong_magic.energy_cost, 0.0, 1.0)
			draw_arc(c, br + 6.0 * s, -PI * 0.5, -PI * 0.5 + TAU * ef, 40,
					Color(0.4, 0.8, 1.0, 0.9) if ef >= 1.0 else Color(0.6, 0.6, 0.7, 0.8), 5.0 * s, true)
	# zona do Especial (C+B)
	var cr := CHORD_RADIUS * s
	var chord_on := (held & (InputUtils.BTN_B | InputUtils.BTN_C)) == (InputUtils.BTN_B | InputUtils.BTN_C)
	var zone_col := Color(1.0, 0.82, 0.3, 0.95) if special_ready else Color(0.35, 0.3, 0.4, 0.75)
	if special_ready:
		var pulse := 0.5 + 0.5 * sin(_time * 8.0)
		draw_circle(_chord_pos, cr * (1.35 + 0.15 * pulse), Color(1.0, 0.7, 0.2, 0.25 + 0.25 * pulse))
		draw_arc(_btn_pos[InputUtils.BTN_C] as Vector2, BTN_RADIUS * s + 12.0 * s, 0.0, TAU, 48,
				Color(1.0, 0.85, 0.3, 0.4 + 0.4 * pulse), 4.0 * s, true)
		draw_arc(_btn_pos[InputUtils.BTN_B] as Vector2, BTN_RADIUS * s + 12.0 * s, 0.0, TAU, 48,
				Color(1.0, 0.85, 0.3, 0.4 + 0.4 * pulse), 4.0 * s, true)
	draw_circle(_chord_pos, cr * (0.9 if chord_on else 1.0), zone_col)
	draw_arc(_chord_pos, cr, 0.0, TAU, 32, Color(0.1, 0.05, 0.0, 0.9), 3.0 * s, true)
	draw_string(_font, _chord_pos + Vector2(-cr, 7.0 * s), "C+B", HORIZONTAL_ALIGNMENT_CENTER, cr * 2.0,
			int(18.0 * s), Color(0.15, 0.05, 0.0) if special_ready else Color(0.9, 0.9, 0.95))


func _draw_pie(c: Vector2, radius: float, frac: float, color: Color) -> void:
	if frac <= 0.0:
		return
	var pts := PackedVector2Array([c])
	var steps := maxi(3, int(36.0 * frac))
	for i in steps + 1:
		var a := -PI * 0.5 + TAU * frac * float(i) / float(steps)
		pts.append(c + Vector2(cos(a), sin(a)) * radius)
	draw_colored_polygon(pts, color)
