class_name FitCenter
extends Container
## Zona central expansível das telas: centraliza cada filho no espaço disponível e, se o
## conteúdo for maior que a área (aparelhos baixos, área segura grande), reduz a escala de forma
## uniforme até caber. Como o tamanho mínimo informado ao pai é zero, o conteúdo NUNCA empurra
## o cabeçalho ou a barra de ação para fora da tela.

## Escala mínima aplicada antes de aceitar corte (abaixo disso o texto ficaria ilegível).
@export var min_scale: float = 0.5

## Escala efetivamente aplicada ao último layout (1.0 = tamanho natural).
var applied_scale: float = 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _get_minimum_size() -> Vector2:
	return Vector2.ZERO


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_fit_children()


func _fit_children() -> void:
	var avail := size
	for node in get_children():
		var c := node as Control
		if c == null or not c.visible or c.top_level:
			continue
		var natural := c.get_combined_minimum_size()
		var s := 1.0
		if natural.x > 0.0 and natural.y > 0.0 and avail.x > 0.0 and avail.y > 0.0:
			s = clampf(minf(avail.x / natural.x, avail.y / natural.y), min_scale, 1.0)
		var shown := natural * s
		var pos := ((avail - shown) * 0.5).floor()
		c.pivot_offset = Vector2.ZERO
		fit_child_in_rect(c, Rect2(pos, natural))
		c.scale = Vector2(s, s)
		applied_scale = s
