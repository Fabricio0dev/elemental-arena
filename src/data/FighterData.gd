class_name FighterData
extends Resource
## Dados completos de um lutador. Adicionar um novo personagem = criar um novo .tres
## com este script e registrá-lo em ContentRegistry.FIGHTER_PATHS.

@export var id: StringName = &""
@export var display_name: String = ""
@export var element: StringName = &"fire"
@export var element_name: String = "Fogo"
@export var element_color: Color = Color(1.0, 0.45, 0.1)
@export var element_color_secondary: Color = Color(1.0, 0.85, 0.35)
@export_multiline var description: String = ""
@export var power_list: PackedStringArray = PackedStringArray()

@export_group("Atributos")
@export var max_health: int = 100
@export var max_energy: float = 100.0
@export var walk_speed: float = 230.0
@export var back_speed: float = 190.0
@export var run_speed: float = 430.0
@export var jump_velocity: float = 980.0
@export var jump_forward_speed: float = 300.0
@export var gravity: float = 2600.0
@export var roll_speed: float = 440.0
@export var roll_duration: float = 0.42

@export_group("Visual")
@export var sprite_frames: SpriteFrames
@export var sprite_scale: float = 1.2
## Ponto (em pixels do frame 256x256) que corresponde aos pés do lutador.
@export var sprite_origin: Vector2 = Vector2(112.0, 240.0)
@export var portrait: Texture2D
@export var full_art: Texture2D
@export var emblem: Texture2D
@export var shield_texture: Texture2D
@export var particle_texture: Texture2D

@export_group("Golpes")
@export var punch: AttackData
@export var kick: AttackData
@export var weak_magic: AttackData
@export var strong_magic: AttackData
@export var special: AttackData

@export_group("VFX")
@export var weak_projectile_anim: SheetAnimData
@export var weak_impact_anim: SheetAnimData
@export var strong_projectile_anim: SheetAnimData
@export var strong_impact_anim: SheetAnimData
@export var meteor_anim: SheetAnimData
@export var meteor_explosion_anim: SheetAnimData

@export_group("Áudio")
@export var sfx_cast_weak: StringName = &"fire_cast"
@export var sfx_impact_weak: StringName = &"fire_explode"
@export var sfx_cast_strong: StringName = &"fire_cast"
@export var sfx_impact_strong: StringName = &"fire_explode"
@export var sfx_charge: StringName = &"charge"
@export var sfx_special_summon: StringName = &"meteor_fire_summon"
@export var sfx_special_impact: StringName = &"meteor_fire_impact"


func get_attack(attack_id: StringName) -> AttackData:
	match attack_id:
		&"punch":
			return punch
		&"kick":
			return kick
		&"weak_magic":
			return weak_magic
		&"strong_magic":
			return strong_magic
		&"special":
			return special
	return null


func all_attacks() -> Array[AttackData]:
	var list: Array[AttackData] = [punch, kick, weak_magic, strong_magic, special]
	return list
