class_name Hurtbox
extends Area2D
## Área de vulnerabilidade (camada "hurtboxes") com i-frames e memória de IDs de ataque já processados.

const MAX_REMEMBERED := 64

var invulnerable: bool = false
var local_rect: Rect2 = Rect2(-30.0, -230.0, 60.0, 230.0)
var _processed: Dictionary = {}
var _order: Array[int] = []
var _shape: CollisionShape2D
var _rect_shape: RectangleShape2D


func _init() -> void:
	collision_layer = 1 << 4
	collision_mask = 0
	monitoring = false
	monitorable = true
	_rect_shape = RectangleShape2D.new()
	_shape = CollisionShape2D.new()
	_shape.shape = _rect_shape
	add_child(_shape)
	set_local_rect(local_rect)


func set_local_rect(rect: Rect2) -> void:
	if rect == local_rect and _rect_shape.size == rect.size:
		return
	local_rect = rect
	_rect_shape.size = rect.size
	_shape.position = rect.get_center()


func world_rect() -> Rect2:
	return Rect2(global_position + local_rect.position, local_rect.size)


func has_processed(id: int) -> bool:
	return _processed.has(id)


## Registra o ID; retorna false se ele já tinha sido processado (dano duplicado bloqueado).
func register_hit(id: int) -> bool:
	if _processed.has(id):
		return false
	_processed[id] = true
	_order.append(id)
	while _order.size() > MAX_REMEMBERED:
		var old: int = _order.pop_front()
		_processed.erase(old)
	return true


func clear_history() -> void:
	_processed.clear()
	_order.clear()
