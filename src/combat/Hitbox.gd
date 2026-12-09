class_name Hitbox
extends Area2D
## Área de ataque (camada "hitboxes"). Cada ativação recebe um attack_instance_id único,
## usado pela Hurtbox para impedir que o mesmo golpe aplique dano duas vezes.
## A interseção é resolvida no tick determinístico do CombatWorld (AABB), sem depender
## do atraso de um frame do servidor de física.

static var _next_id: int = 1

var attack: AttackData
var instance_id: int = 0
var active: bool = false
var local_rect: Rect2 = Rect2()
var _shape: CollisionShape2D
var _rect_shape: RectangleShape2D


func _init() -> void:
	collision_layer = 1 << 3
	collision_mask = 1 << 4
	monitoring = false
	monitorable = false
	_rect_shape = RectangleShape2D.new()
	_shape = CollisionShape2D.new()
	_shape.shape = _rect_shape
	_shape.disabled = true
	add_child(_shape)


static func new_instance_id() -> int:
	var id := _next_id
	_next_id += 1
	return id


func activate(atk: AttackData, rect: Rect2, id: int = -1) -> void:
	attack = atk
	instance_id = id if id > 0 else new_instance_id()
	active = true
	set_local_rect(rect)
	_shape.set_deferred("disabled", false)


func set_local_rect(rect: Rect2) -> void:
	local_rect = rect
	_rect_shape.size = rect.size
	_shape.position = rect.get_center()


func deactivate() -> void:
	if not active:
		return
	active = false
	_shape.set_deferred("disabled", true)


func world_rect() -> Rect2:
	return Rect2(global_position + local_rect.position, local_rect.size)
