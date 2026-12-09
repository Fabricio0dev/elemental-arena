extends Node
## Barramento de sinais globais desacoplados (gameplay, UI, áudio, câmera).

signal settings_changed(key: String)

# Combate
signal hit_landed(attacker: int, victim: int, attack_id: StringName, damage: int, blocked: bool, pos: Vector2, heavy: bool)
signal projectile_launched(owner: int, attack_id: StringName, pos: Vector2)
signal projectile_clash(pos: Vector2, owner_a: int, owner_b: int, heavy: bool)
signal projectile_impact(pos: Vector2, owner: int, strong: bool, blocked: bool)
signal special_started(player: int)
signal special_meteor_spawned(player: int)
signal special_impact(pos: Vector2, player: int)
signal combo_changed(attacker: int, hits: int)
signal fighter_ko(player: int)
signal action_denied(player: int, reason: String)

# Fluxo de partida
signal round_started(round_number: int)
signal round_ended(winner: int)
signal match_finished(winner: int)
