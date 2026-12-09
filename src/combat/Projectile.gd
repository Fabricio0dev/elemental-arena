class_name Projectile
extends Node2D
## Projétil elemental reutilizável (pool). Colisão circular contra hurtboxes e outros projéteis.

var owner_index: int = 0
var attack: AttackData
var element: StringName = &"fire"
var velocity: Vector2 = Vector2.ZERO
var radius: float = 20.0
var heavy: bool = false
var instance_id: int = 0
var net_id: int = 0
var alive: bool = false
var lifetime: float = 0.0
var anim: SheetAnimData
var impact_anim: SheetAnimData
var anim_time: float = 0.0
var target_position: Vector2 = Vector2.ZERO

var sprite: Sprite2D
var trail: CPUParticles2D
var glow: Sprite2D


func _init() -> void:
	z_index = 20
	glow = Sprite2D.new()
	glow.texture = load("res://assets/sprites/vfx/glow.png") as Texture2D
	glow.modulate = Color(1, 0.6, 0.2, 0.45)
	add_child(glow)
	trail = CPUParticles2D.new()
	trail.texture = load("res://assets/sprites/vfx/particle.png") as Texture2D
	trail.local_coords = false
	trail.emitting = false
	trail.amount = 16
	trail.lifetime = 0.35
	trail.direction = Vector2(-1, 0)
	trail.spread = 25.0
	trail.gravity = Vector2.ZERO
	trail.initial_velocity_min = 20.0
	trail.initial_velocity_max = 60.0
	trail.scale_amount_min = 0.3
	trail.scale_amount_max = 0.8
	add_child(trail)
	sprite = Sprite2D.new()
	add_child(sprite)


func launch(p_owner: int, p_attack: AttackData, p_element: StringName, p_anim: SheetAnimData,
		p_impact: SheetAnimData, pos: Vector2, dir: int, p_net_id: int, p_instance_id: int,
		particle_mult: float = 1.0) -> void:
	owner_index = p_owner
	attack = p_attack
	element = p_element
	anim = p_anim
	impact_anim = p_impact
	position = pos
	target_position = pos
	heavy = p_attack.projectile_heavy
	radius = p_attack.projectile_radius
	velocity = Vector2(p_attack.projectile_speed * float(dir), 0.0)
	net_id = p_net_id
	instance_id = p_instance_id
	lifetime = 0.0
	anim_time = 0.0
	alive = true
	_setup_visuals(dir, particle_mult)


## Configuração visual (também usada pelo cliente LAN ao espelhar projéteis do host).
func _setup_visuals(dir: int, particle_mult: float = 1.0) -> void:
	var col := Color(1.0, 0.55, 0.15) if element == &"fire" else Color(0.45, 0.85, 1.0)
	if anim != null:
		sprite.texture = anim.texture
		sprite.hframes = maxi(anim.hframes, 1)
		sprite.vframes = maxi(anim.vframes, 1)
		sprite.frame = 0
		sprite.scale = Vector2.ONE * anim.scale
	sprite.flip_h = dir < 0
	glow.modulate = Color(col.r, col.g, col.b, 0.55 if heavy else 0.4)
	glow.scale = Vector2.ONE * (2.6 if heavy else 1.1)
	trail.color = col
	trail.amount = maxi(4, int((26 if heavy else 14) * particle_mult))
	trail.scale_amount_min = 0.6 if heavy else 0.3
	trail.scale_amount_max = 1.6 if heavy else 0.8
	trail.direction = Vector2(-float(dir), 0.0)
	trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = radius * 0.6
	trail.restart()
	trail.emitting = true


func setup_puppet(p_owner: int, p_heavy: bool, p_element: StringName, p_anim: SheetAnimData, pos: Vector2,
		dir: int, p_net_id: int, particle_mult: float) -> void:
	owner_index = p_owner
	heavy = p_heavy
	element = p_element
	anim = p_anim
	position = pos
	target_position = pos
	net_id = p_net_id
	alive = true
	anim_time = 0.0
	radius = 56.0 if p_heavy else 22.0
	_setup_visuals(dir, particle_mult)


func step(delta: float) -> void:
	position += velocity * delta
	target_position = position
	lifetime += delta


func _process(delta: float) -> void:
	if not alive:
		return
	anim_time += delta
	if anim != null:
		sprite.frame = clampi(anim.frame_at(anim_time), 0, sprite.hframes * sprite.vframes - 1)
	glow.scale = Vector2.ONE * ((2.6 if heavy else 1.1) * (1.0 + 0.08 * sin(anim_time * 18.0)))


func puppet_follow(delta: float) -> void:
	position = position.lerp(target_position, 1.0 - exp(-30.0 * delta))


func deactivate() -> void:
	alive = false
	trail.emitting = false


func to_snapshot() -> Array:
	return [net_id, owner_index, 1 if heavy else 0, snappedf(position.x, 0.1), snappedf(position.y, 0.1), 1 if velocity.x >= 0.0 else -1]
