class_name HealthBar
extends Control
## Barra de vida com rastro atrasado (dano recente em amarelo que "escorre"), cor vermelha
## pulsante quando a vida está em 50 ou menos, e espelhamento para o lado do P2.

const TRAIL_DELAY := 0.45
const TRAIL_SPEED := 0.55
const LOW_THRESHOLD := 0.5

var max_value: float = 100.0
var value: float = 100.0
var mirrored: bool = false
var element_color: Color = Color(1.0, 0.5, 0.15)

var _trail: float = 100.0
var _trail_wait: float = 0.0
var _t: float = 0.0
var _flash: float = 0.0


func set_value(v: float, instant: bool = false) -> void:
	if v < value:
		_trail_wait = TRAIL_DELAY
		_flash = 0.15
	value = clampf(v, 0.0, max_value)
	if instant or value > _trail:
		_trail = value
	queue_redraw()


func is_low() -> bool:
	return value <= max_value * LOW_THRESHOLD


func _process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta)
	if _trail_wait > 0.0:
		_trail_wait -= delta
	elif _trail > value:
		_trail = maxf(value, _trail - max_value * TRAIL_SPEED * delta)
	queue_redraw()


func _fill_rect(frac: float) -> Rect2:
	var inner := Rect2(Vector2(4, 4), size - Vector2(8, 8))
	var w := inner.size.x * clampf(frac, 0.0, 1.0)
	if mirrored:
		return Rect2(inner.position.x + inner.size.x - w, inner.position.y, w, inner.size.y)
	return Rect2(inner.position, Vector2(w, inner.size.y))


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	# moldura
	draw_rect(r, Color(0.05, 0.02, 0.06, 0.92))
	draw_rect(r, Color(1.0, 0.82, 0.45, 0.9), false, 3.0)
	var inner := Rect2(Vector2(4, 4), size - Vector2(8, 8))
	draw_rect(inner, Color(0.18, 0.05, 0.07, 1.0))
	# rastro de dano
	draw_rect(_fill_rect(_trail / max_value), Color(1.0, 0.88, 0.35, 0.95))
	# vida atual
	var low := is_low()
	var base := Color(0.25, 0.9, 0.35) if not low else Color(0.95, 0.12, 0.12)
	if low:
		var pulse := 0.5 + 0.5 * sin(_t * 9.0)
		base = base.lerp(Color(1.0, 0.45, 0.35), pulse * 0.45)
	var fr := _fill_rect(value / max_value)
	draw_rect(fr, base)
	# brilho superior + faixa do elemento
	draw_rect(Rect2(fr.position, Vector2(fr.size.x, fr.size.y * 0.38)), Color(1, 1, 1, 0.22))
	draw_rect(Rect2(fr.position.x, fr.end.y - 4.0, fr.size.x, 4.0), Color(element_color, 0.85))
	if _flash > 0.0:
		draw_rect(fr, Color(1, 1, 1, _flash * 3.0))
	# divisões a cada 10%
	for i in range(1, 10):
		var x := inner.position.x + inner.size.x * float(i) / 10.0
		draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), Color(0, 0, 0, 0.25), 1.0)
	if low:
		var a := 0.35 + 0.35 * sin(_t * 9.0)
		draw_rect(r.grow(2.0), Color(1.0, 0.15, 0.1, a), false, 3.0)
