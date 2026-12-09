class_name SpecialMeteor
extends Node2D
## Meteoro do Especial (Flamejante / Congelante): surge no topo da tela, desce em diagonal
## acompanhando o adversário nos primeiros 60% da queda e explode em área ao tocar o solo.

const DESCENT_TIME := 0.75
const HOMING_PORTION := 0.6

var caster_index: int = 0
var caster_facing: int = 1
var element: StringName = &"fire"
var attack: AttackData
var anim: SheetAnimData
var instance_id: int = 0
var net_id: int = 0
var alive: bool = false
var exploded: bool = false
var t: float = 0.0
var start_pos: Vector2
var end_pos: Vector2
var ground_y: float = 610.0
var target: Node2D
var target_position: Vector2

var sprite: Sprite2D
var glow: Sprite2D
var trail: CPUParticles2D


func _init() -> void:
	z_index = 25
	glow = Sprite2D.new()
	glow.texture = load("res://assets/sprites/vfx/glow.png") as Texture2D
	glow.scale = Vector2.ONE * 5.0
	add_child(glow)
	trail = CPUParticles2D.new()
	trail.texture = load("res://assets/sprites/vfx/particle.png") as Texture2D
	trail.local_coords = false
	trail.amount = 40
	trail.lifetime = 0.6
	trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 60.0
	trail.gravity = Vector2(0, -120)
	trail.initial_velocity_min = 20.0
	trail.initial_velocity_max = 90.0
	trail.spread = 180.0
	trail.scale_amount_min = 0.8
	trail.scale_amount_max = 2.2
	trail.emitting = false
	add_child(trail)
	sprite = Sprite2D.new()
	add_child(sprite)


func launch(p_caster: int, p_facing: int, p_element: StringName, p_attack: AttackData, p_anim: SheetAnimData,
		p_target: Node2D, p_ground_y: float, p_instance_id: int, p_net_id: int, particle_mult: float = 1.0) -> void:
	caster_index = p_caster
	caster_facing = p_facing
	element = p_element
	attack = p_attack
	anim = p_anim
	target = p_target
	ground_y = p_ground_y
	instance_id = p_instance_id
	net_id = p_net_id
	t = 0.0
	alive = true
	exploded = false
	var tx := p_target.global_position.x
	end_pos = Vector2(tx, ground_y - 40.0)
	start_pos = Vector2(tx - float(p_facing) * 520.0, ground_y - 980.0)
	position = start_pos
	target_position = position
	_setup_visuals(particle_mult)


func _setup_visuals(particle_mult: float) -> void:
	var col := Color(1.0, 0.5, 0.15) if element == &"fire" else Color(0.5, 0.85, 1.0)
	glow.modulate = Color(col.r, col.g, col.b, 0.6)
	trail.color = col
	trail.amount = maxi(10, int(40 * particle_mult))
	trail.restart()
	trail.emitting = true
	if anim != null:
		sprite.texture = anim.texture
		sprite.hframes = maxi(anim.hframes, 1)
		sprite.vframes = maxi(anim.vframes, 1)
		sprite.scale = Vector2.ONE * anim.scale
	_orient()


func setup_puppet(p_caster: int, p_facing: int, p_element: StringName, p_anim: SheetAnimData, pos: Vector2,
		p_net_id: int, particle_mult: float) -> void:
	caster_index = p_caster
	caster_facing = p_facing
	element = p_element
	anim = p_anim
	position = pos
	target_position = pos
	net_id = p_net_id
	alive = true
	exploded = false
	_setup_visuals(particle_mult)


func _orient() -> void:
	# a arte do meteoro viaja para baixo/direita; espelha quando desce para a esquerda
	sprite.flip_h = caster_facing < 0
	sprite.offset = Vector2(-40.0 if caster_facing > 0 else 40.0, -40.0)


## Avança a simulação. Retorna true exatamente no tick do impacto.
func step(delta: float) -> bool:
	if not alive or exploded:
		return false
	t += delta
	var k := clampf(t / DESCENT_TIME, 0.0, 1.0)
	if k < HOMING_PORTION and target != null and is_instance_valid(target):
		end_pos.x = lerpf(end_pos.x, target.global_position.x, 0.12)
		start_pos.x = end_pos.x - float(caster_facing) * 520.0
	position = start_pos.lerp(end_pos, k * k)
	target_position = position
	if k >= 1.0:
		exploded = true
		trail.emitting = false
		return true
	return false


func impact_position() -> Vector2:
	return Vector2(end_pos.x, ground_y)


func hit_rect() -> Rect2:
	var r := attack.hitbox if attack != null else Rect2(-190, -300, 380, 300)
	var p := impact_position()
	return Rect2(p + r.position, r.size)


func _process(delta: float) -> void:
	if not alive:
		return
	if anim != null:
		sprite.frame = clampi(anim.frame_at(t + delta), 0, sprite.hframes * sprite.vframes - 1)
	glow.scale = Vector2.ONE * (5.0 + sin(Time.get_ticks_msec() * 0.02) * 0.4)


func puppet_follow(delta: float) -> void:
	t += delta
	position = position.lerp(target_position, 1.0 - exp(-30.0 * delta))


func deactivate() -> void:
	alive = false
	trail.emitting = false
	target = null


func to_snapshot() -> Array:
	return [net_id, caster_index, caster_facing, snappedf(position.x, 0.1), snappedf(position.y, 0.1)]
