class_name SafeArea
extends MarginContainer
## Container de tela cheia que respeita a área segura do aparelho (entalhes, cantos arredondados,
## barras do sistema), convertendo os pixels físicos para o espaço lógico 1280x720 (canvas_items).

@export var base_margin: int = 16

## Margens atuais em coordenadas lógicas (esquerda, topo, direita, base).
var insets: Vector4 = Vector4.ZERO


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().root.size_changed.connect(_update_margins)
	_update_margins()


static func compute_insets(viewport_size: Vector2) -> Vector4:
	var win := Vector2(DisplayServer.window_get_size())
	if win.x <= 0.0 or win.y <= 0.0:
		return Vector4.ZERO
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var win_pos := Vector2(DisplayServer.window_get_position())
	var sx := viewport_size.x / win.x
	var sy := viewport_size.y / win.y
	var left := maxf(0.0, float(safe.position.x) - win_pos.x) * sx
	var top := maxf(0.0, float(safe.position.y) - win_pos.y) * sy
	var right := maxf(0.0, (win_pos.x + win.x) - float(safe.end.x)) * sx
	var bottom := maxf(0.0, (win_pos.y + win.y) - float(safe.end.y)) * sy
	# ignora valores absurdos (janelas em desktop podem ficar parcialmente fora da tela)
	if left > viewport_size.x * 0.2 or right > viewport_size.x * 0.2:
		left = 0.0
		right = 0.0
	if top > viewport_size.y * 0.2 or bottom > viewport_size.y * 0.2:
		top = 0.0
		bottom = 0.0
	return Vector4(left, top, right, bottom)


func _update_margins() -> void:
	if not is_inside_tree():
		return
	insets = compute_insets(get_viewport().get_visible_rect().size)
	add_theme_constant_override("margin_left", base_margin + int(insets.x))
	add_theme_constant_override("margin_top", base_margin + int(insets.y))
	add_theme_constant_override("margin_right", base_margin + int(insets.z))
	add_theme_constant_override("margin_bottom", base_margin + int(insets.w))
