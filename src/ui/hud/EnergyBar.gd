class_name EnergyBar
extends Control
## Barra de energia com marcador de 50 (custo da Magia Forte) e aura pulsante ao atingir 100.

var max_value: float = 100.0
var value: float = 100.0
var mirrored: bool = false
var element_color: Color = Color(1.0, 0.5, 0.15)
var marker: float = 50.0

var _shown: float = 100.0
var _t: float = 0.0


func set_value(v: float) -> void:
	value = clampf(v, 0.0, max_value)


func is_full() -> bool:
	return value >= max_value - 0.001


func _process(delta: float) -> void:
	_t += delta
	_shown = lerpf(_shown, value, 1.0 - exp(-14.0 * delta))
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var inner := Rect2(Vector2(3, 3), size - Vector2(6, 6))
	if is_full():
		var a := 0.35 + 0.3 * sin(_t * 7.0)
		for i in 3:
			draw_rect(r.grow(2.0 + float(i) * 3.0), Color(element_color, a / float(i + 1)), false, 3.0)
	draw_rect(r, Color(0.04, 0.02, 0.06, 0.9))
	draw_rect(r, Color(0.85, 0.85, 1.0, 0.7), false, 2.0)
	draw_rect(inner, Color(0.08, 0.08, 0.16, 1.0))
	var frac := clampf(_shown / max_value, 0.0, 1.0)
	var w := inner.size.x * frac
	var fr := Rect2(inner.position, Vector2(w, inner.size.y))
	if mirrored:
		fr = Rect2(inner.end.x - w, inner.position.y, w, inner.size.y)
	var col := element_color.lightened(0.15) if value >= marker else element_color.darkened(0.25)
	if is_full():
		col = col.lerp(Color.WHITE, 0.25 + 0.2 * sin(_t * 10.0))
	draw_rect(fr, col)
	draw_rect(Rect2(fr.position, Vector2(fr.size.x, fr.size.y * 0.4)), Color(1, 1, 1, 0.25))
	# marcador do custo da Magia Forte (50)
	var mf := marker / max_value
	var mx := inner.position.x + inner.size.x * (1.0 - mf if mirrored else mf)
	draw_line(Vector2(mx, r.position.y - 3.0), Vector2(mx, r.end.y + 3.0), Color(1, 1, 1, 0.95), 2.0)
