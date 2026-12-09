class_name SafeArea
extends MarginContainer
## Container de tela cheia que respeita a área segura do aparelho (entalhes, cantos arredondados,
## barras de gesto), convertendo os pixels físicos para o espaço lógico (canvas_items + expand).
## As margens laterais são simétricas para o conteúdo continuar centralizado em telas 20:9.

## Padding confortável além da área segura.
@export var margin_horizontal: int = 24
@export var margin_vertical: int = 16

## Margens atuais da área segura em coordenadas lógicas (esquerda, topo, direita, base).
var insets: Vector4 = Vector4.ZERO


func _ready() -> void:
	# set_anchors_AND_OFFSETS: com o nó já na árvore, set_anchors_preset() sozinho preservaria o
	# retângulo atual (tamanho zero) e o container ficaria preso no canto superior esquerdo.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().root.size_changed.connect(_update_margins)
	_update_margins()


func _exit_tree() -> void:
	if get_tree().root.size_changed.is_connected(_update_margins):
		get_tree().root.size_changed.disconnect(_update_margins)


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
	# ignora valores absurdos (janelas em desktop parcialmente fora da tela, área segura em outra
	# orientação etc.)
	if left > viewport_size.x * 0.12 or right > viewport_size.x * 0.12:
		left = 0.0
		right = 0.0
	if top > viewport_size.y * 0.12 or bottom > viewport_size.y * 0.12:
		top = 0.0
		bottom = 0.0
	return Vector4(left, top, right, bottom)


func _update_margins() -> void:
	if not is_inside_tree():
		return
	insets = compute_insets(get_viewport().get_visible_rect().size)
	var side := margin_horizontal + int(maxf(insets.x, insets.z))
	add_theme_constant_override("margin_left", side)
	add_theme_constant_override("margin_right", side)
	add_theme_constant_override("margin_top", margin_vertical + int(insets.y))
	add_theme_constant_override("margin_bottom", margin_vertical + int(insets.w))
