class_name AttackData
extends Resource
## Definição imutável de um golpe (corpo a corpo, projétil ou especial).
## Todos os valores de frame consideram a simulação a 60 ticks/s.

enum Kind { MELEE, PROJECTILE, SPECIAL }

@export var id: StringName = &""
@export var display_name: String = ""
@export var kind: Kind = Kind.MELEE
@export var damage: int = 0
@export var energy_cost: float = 0.0
@export_group("Frame data")
@export var startup_frames: int = 4
@export var active_frames: int = 3
@export var recovery_frames: int = 10
@export var cooldown: float = 0.0
@export var charge_time: float = 0.0
@export_group("Impacto")
@export var hitstop: float = 0.045
@export var hitstun_frames: int = 18
@export var blockstun_frames: int = 12
@export var knockback: Vector2 = Vector2(140.0, 0.0)
## Fração do dano que atravessa a defesa (0.0 = bloqueio total, 0.2 = reduz 80%).
@export var block_damage_ratio: float = 0.0
@export var causes_knockdown: bool = false
@export var energy_gain_on_hit: float = 0.0
@export var camera_trauma: float = 0.15
@export_group("Geometria")
## Retângulo relativo à origem (pés) do lutador olhando para a direita. Y negativo = para cima.
@export var hitbox: Rect2 = Rect2(70.0, -205.0, 60.0, 36.0)
@export var projectile_speed: float = 0.0
@export var projectile_radius: float = 0.0
@export var projectile_heavy: bool = false
@export var projectile_spawn: Vector2 = Vector2(92.0, -176.0)
@export_group("Apresentação")
@export var animation: StringName = &"punch"
@export var anim_hit_frame: int = 2
@export var cancel_into: PackedStringArray = PackedStringArray()
@export var sfx_start: StringName = &""
@export var sfx_hit: StringName = &""


func total_frames() -> int:
	return startup_frames + active_frames + recovery_frames


func can_cancel_into(attack_id: StringName) -> bool:
	return cancel_into.has(String(attack_id))


func is_strong_hit() -> bool:
	return block_damage_ratio > 0.0
