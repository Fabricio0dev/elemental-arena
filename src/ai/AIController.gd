class_name AIController
extends RefCounted
## IA de luta com três dificuldades. A dificuldade altera SOMENTE percepção e decisão
## (tempo de reação, chance de defesa, agressividade, rotas de combo e uso de energia);
## atributos do lutador (vida, dano, velocidade) nunca são modificados.
##
## Percepção: a IA observa o mundo através de um histórico atrasado pelo seu tempo de reação,
## como um jogador humano. Saída: o mesmo par (direcional, máscara de botões) que o toque gera.

const HOLD_TICKS := 3
const MELEE_RANGE := 168.0
const HISTORY_SECONDS := 0.8


class Profile:
	extends RefCounted
	var name: String = ""
	var reaction_min: float = 0.2
	var reaction_max: float = 0.28
	var block_chance: float = 0.5
	var aggression: float = 0.5
	var combo_route: PackedInt32Array = PackedInt32Array()
	var projectile_evade: float = 0.0
	var save_energy_for_special: bool = false
	var special_eagerness: float = 0.5
	var anti_air: float = 0.2
	var preferred_range: float = 260.0
	var zoning: float = 0.4
	var decision_min: float = 0.14
	var decision_max: float = 0.3


static func make_profile(difficulty: int) -> Profile:
	var p := Profile.new()
	match difficulty:
		0:
			p.name = "Fácil"
			p.reaction_min = 0.38
			p.reaction_max = 0.52
			p.block_chance = 0.15
			p.aggression = 0.28
			p.combo_route = PackedInt32Array([InputUtils.BTN_D])
			p.projectile_evade = 0.1
			p.special_eagerness = 0.25
			p.anti_air = 0.05
			p.preferred_range = 300.0
			p.zoning = 0.25
			p.decision_min = 0.32
			p.decision_max = 0.6
		1:
			p.name = "Médio"
			p.reaction_min = 0.2
			p.reaction_max = 0.28
			p.block_chance = 0.5
			p.aggression = 0.5
			p.combo_route = PackedInt32Array([InputUtils.BTN_D, InputUtils.BTN_A])
			p.projectile_evade = 0.4
			p.special_eagerness = 0.6
			p.anti_air = 0.3
			p.preferred_range = 240.0
			p.zoning = 0.45
			p.decision_min = 0.16
			p.decision_max = 0.32
		_:
			p.name = "Difícil"
			p.reaction_min = 0.095
			p.reaction_max = 0.145
			p.block_chance = 0.8
			p.aggression = 0.7
			p.combo_route = PackedInt32Array([InputUtils.BTN_D, InputUtils.BTN_A, InputUtils.BTN_C])
			p.projectile_evade = 0.9
			p.save_energy_for_special = true
			p.special_eagerness = 1.0
			p.anti_air = 0.65
			p.preferred_range = 200.0
			p.zoning = 0.55
			p.decision_min = 0.08
			p.decision_max = 0.18
	return p


var profile: Profile
var difficulty: int = 1
var me: FighterController
var world: CombatWorld
var rng := RandomNumberGenerator.new()

var _time: float = 0.0
var _history: Array[Dictionary] = []
var _reaction: float = 0.25
var _stick: Vector2 = Vector2.ZERO
var _stick_timer: float = 0.0
var _press_mask: int = 0
var _press_ticks: int = 0
var _release_ticks: int = 0
var _next_decision: float = 0.0
var _combo_step: int = -1
var _combo_wait: float = 0.0
var _defending_until: float = 0.0
var _handled_threats: Dictionary = {}
var _scheduled_roll_at: float = -1.0
var _scheduled_roll_dir: float = 1.0
## Estatísticas de decisão (expostas para testes e depuração).
var decisions: Dictionary = {"blocks": 0, "block_rolls": 0, "evades": 0, "combos": 0, "specials": 0, "zoning": 0}


func setup(p_me: FighterController, p_world: CombatWorld, p_difficulty: int, seed_value: int) -> void:
	me = p_me
	world = p_world
	difficulty = clampi(p_difficulty, 0, 2)
	profile = make_profile(difficulty)
	rng.seed = seed_value
	reset()


func reset() -> void:
	_time = 0.0
	_history.clear()
	_stick = Vector2.ZERO
	_stick_timer = 0.0
	_press_mask = 0
	_press_ticks = 0
	_release_ticks = 0
	_next_decision = 0.3
	_combo_step = -1
	_defending_until = 0.0
	_handled_threats.clear()
	_scheduled_roll_at = -1.0
	_reaction = sample_reaction()


func sample_reaction() -> float:
	return rng.randf_range(profile.reaction_min, profile.reaction_max)


## Sorteio de defesa contra uma ameaça percebida (usa a chance do perfil).
func roll_block() -> bool:
	return rng.randf() < profile.block_chance


# =============================================================================================
# Laço principal (chamado a cada tick de simulação, antes de CombatWorld.step)
# =============================================================================================
func update(delta: float) -> void:
	_time += delta
	_record()
	_update_outputs(delta)
	if me.health <= 0 or not me.controls_enabled or world.is_frozen():
		_stick = Vector2.ZERO
		_combo_step = -1
		me.set_input(Vector2.ZERO, 0)
		return
	if _scheduled_roll_at > 0.0 and _time >= _scheduled_roll_at:
		_scheduled_roll_at = -1.0
		_hold(Vector2(_scheduled_roll_dir, 1.0), 0.12)
	var seen := _perceive()
	if not seen.is_empty():
		_react(seen)
		if _combo_step >= 0:
			_continue_combo(delta)
		elif _time >= _next_decision and _time >= _defending_until:
			_decide(seen)
	me.set_input(_stick, _current_buttons())


func _record() -> void:
	var o := me.opponent
	var proj_dist := 99999.0
	var proj_heavy := false
	var proj_id := -1
	for p in world.active_projectiles():
		if p.owner_index == me.player_index or not p.alive:
			continue
		var dx := me.position.x - p.position.x
		if signf(dx) != signf(p.velocity.x):
			continue
		if absf(dx) < proj_dist:
			proj_dist = absf(dx)
			proj_heavy = p.heavy
			proj_id = p.net_id
	_history.append({
		"t": _time,
		"ox": o.position.x,
		"oy": o.position.y,
		"o_state": o.sm.current,
		"o_attacking": o.is_attacking(),
		"o_recovering": o.is_recovering(),
		"o_air": not o.on_ground(),
		"o_frame_key": "%d:%d" % [o.sm.current, o.sm.transitions],
		"proj_dist": proj_dist,
		"proj_heavy": proj_heavy,
		"proj_id": proj_id,
		"meteor": world.active_meteor_count() > 0 and o.sm.current == FighterController.State.SPECIAL_EXECUTE,
	})
	while not _history.is_empty() and _time - float(_history[0]["t"]) > HISTORY_SECONDS:
		_history.pop_front()


## Retorna o estado do mundo como era há `_reaction` segundos (percepção atrasada).
func _perceive() -> Dictionary:
	var target_t := _time - _reaction
	var best: Dictionary = {}
	for e in _history:
		if float(e["t"]) <= target_t:
			best = e
		else:
			break
	return best


func _update_outputs(delta: float) -> void:
	if _stick_timer > 0.0:
		_stick_timer -= delta
		if _stick_timer <= 0.0:
			_stick = Vector2.ZERO
	if _press_ticks > 0:
		_press_ticks -= 1
		if _press_ticks == 0:
			_release_ticks = 1
	elif _release_ticks > 0:
		_release_ticks -= 1


func _current_buttons() -> int:
	return _press_mask if _press_ticks > 0 else 0


func _press(mask: int) -> bool:
	if _press_ticks > 0 or _release_ticks > 0:
		return false
	_press_mask = mask
	_press_ticks = HOLD_TICKS
	return true


func _hold(stick: Vector2, duration: float) -> void:
	_stick = stick
	_stick_timer = duration


func _toward() -> float:
	var dx := me.opponent.position.x - me.position.x
	if absf(dx) < 1.0:
		return float(me.facing)
	return signf(dx)


## A dificuldade Difícil guarda energia para o Especial quando a vida chega a 50 ou menos.
func is_saving_energy() -> bool:
	return profile.save_energy_for_special and me.health <= FighterController.SPECIAL_HEALTH_THRESHOLD


func wants_to_spend_strong() -> bool:
	return not is_saving_energy() and me.energy >= me.data.strong_magic.energy_cost


func _in_neutral() -> bool:
	return me.sm.current in [FighterController.State.IDLE, FighterController.State.WALK_FORWARD,
			FighterController.State.WALK_BACKWARD, FighterController.State.RUN, FighterController.State.CROUCH,
			FighterController.State.BLOCK]


# =============================================================================================
# Reações defensivas (sobre a percepção atrasada)
# =============================================================================================
func _react(seen: Dictionary) -> void:
	var dx := absf(float(seen["ox"]) - me.position.x)
	var key := ""
	var kind := ""
	if bool(seen["meteor"]):
		key = "meteor:%s" % seen["o_frame_key"]
		kind = "meteor"
	elif float(seen["proj_dist"]) < 300.0:
		key = "proj:%d" % int(seen["proj_id"])
		kind = "proj"
	elif bool(seen["o_attacking"]) and not bool(seen["o_recovering"]) and dx < 260.0:
		key = "melee:%s" % seen["o_frame_key"]
		kind = "melee"
	if key == "" or _handled_threats.has(key):
		return
	if not _in_neutral() and me.sm.current != FighterController.State.BLOCKSTUN:
		return
	_handled_threats[key] = true
	if _handled_threats.size() > 64:
		_handled_threats.clear()
	_combo_step = -1
	var back := -_toward()
	match kind:
		"proj":
			if rng.randf() < profile.projectile_evade:
				decisions["evades"] = int(decisions["evades"]) + 1
				if difficulty == 2 or bool(seen["proj_heavy"]):
					# rolamento para frente: os i-frames atravessam o projétil
					_hold(Vector2(_toward(), 1.0), 0.12)
					_defending_until = _time + 0.45
				else:
					# agachar: a magia fraca passa por cima da hurtbox agachada
					_hold(Vector2(0.0, 1.0), 0.5)
					_defending_until = _time + 0.5
			elif roll_block():
				decisions["blocks"] = int(decisions["blocks"]) + 1
				_hold(Vector2(back, 0.0), 0.45)
				_defending_until = _time + 0.45
		"meteor":
			if difficulty == 2 and rng.randf() < 0.5:
				# rolamento cronometrado para que a explosão caia dentro dos i-frames
				decisions["evades"] = int(decisions["evades"]) + 1
				var spawn_t := _time - _reaction
				_scheduled_roll_at = spawn_t + SpecialMeteor.DESCENT_TIME - 0.2
				_scheduled_roll_dir = back
				_defending_until = _scheduled_roll_at + 0.45
			elif roll_block():
				decisions["blocks"] = int(decisions["blocks"]) + 1
				_hold(Vector2(back, 0.0), 1.0)
				_defending_until = _time + 1.0
		"melee":
			if roll_block():
				decisions["blocks"] = int(decisions["blocks"]) + 1
				_hold(Vector2(back, 0.0), 0.4)
				_defending_until = _time + 0.4
			elif difficulty == 2 and rng.randf() < 0.35:
				decisions["block_rolls"] = int(decisions["block_rolls"]) + 1
				_hold(Vector2(back, 1.0), 0.12)
				_defending_until = _time + 0.45


# =============================================================================================
# Decisões ofensivas e neutras
# =============================================================================================
func _decide(seen: Dictionary) -> void:
	_next_decision = _time + rng.randf_range(profile.decision_min, profile.decision_max)
	_reaction = sample_reaction()
	if not _in_neutral():
		return
	var toward := _toward()
	var dist := absf(float(seen["ox"]) - me.position.x)

	# 1) Especial: Fúria Elemental quando as três condições estão satisfeitas
	if me.special_conditions_met() and rng.randf() < profile.special_eagerness:
		if not bool(seen["o_air"]) or difficulty < 2:
			if _press(InputUtils.BTN_B | InputUtils.BTN_C):
				decisions["specials"] = int(decisions["specials"]) + 1
				return

	# 2) Antiaéreo
	if bool(seen["o_air"]) and dist < 220.0 and rng.randf() < profile.anti_air:
		_press(InputUtils.BTN_D)
		return

	# 3) Punir recuperação / iniciar combo de perto
	if dist <= MELEE_RANGE:
		var punish := bool(seen["o_recovering"])
		if punish or rng.randf() < profile.aggression:
			_start_combo()
			return
		if rng.randf() < 0.35:
			_hold(Vector2(-toward, 0.0), rng.randf_range(0.15, 0.3))
		return

	# 4) Zoneamento à distância
	if dist > 360.0 and rng.randf() < profile.zoning:
		if wants_to_spend_strong() and rng.randf() < 0.35:
			if _press(InputUtils.BTN_C):
				decisions["zoning"] = int(decisions["zoning"]) + 1
				return
		if me.weak_cooldown <= 0.0 and _press(InputUtils.BTN_B):
			decisions["zoning"] = int(decisions["zoning"]) + 1
			return

	# 5) Movimento: aproximação com eventual pulo, ou ajuste de espaçamento
	if dist > profile.preferred_range + 40.0:
		if rng.randf() < profile.aggression * 0.12:
			_hold(Vector2(toward, -1.0), 0.08)
		else:
			_hold(Vector2(toward, 0.0), rng.randf_range(0.2, 0.45))
	elif dist < profile.preferred_range - 80.0 and rng.randf() > profile.aggression:
		_hold(Vector2(-toward, 0.0), rng.randf_range(0.15, 0.3))
	else:
		_hold(Vector2(toward, 0.0), rng.randf_range(0.1, 0.25))


func _start_combo() -> void:
	if profile.combo_route.is_empty():
		return
	var first := profile.combo_route[0]
	if difficulty == 0 and rng.randf() < 0.5:
		first = InputUtils.BTN_A
	if _press(first):
		_combo_step = 0
		_combo_wait = 0.0
		decisions["combos"] = int(decisions["combos"]) + 1


## Encadeia o próximo golpe da rota somente após o anterior conectar (cancelamento real).
func _continue_combo(delta: float) -> void:
	_combo_wait += delta
	var st := me.sm.current
	var attacking := st == FighterController.State.ATTACK
	if not attacking and _combo_wait > 0.12:
		_combo_step = -1
		return
	if _combo_wait > 0.9:
		_combo_step = -1
		return
	if not attacking or not me.attack_hit_confirmed:
		return
	var next := _combo_step + 1
	if next >= profile.combo_route.size():
		_combo_step = -1
		return
	var btn := profile.combo_route[next]
	if btn == InputUtils.BTN_C and not wants_to_spend_strong():
		btn = InputUtils.BTN_B if me.weak_cooldown <= 0.0 else InputUtils.BTN_A
	if me.special_conditions_met() and profile.special_eagerness >= 1.0:
		btn = InputUtils.BTN_B | InputUtils.BTN_C
	if _press(btn):
		_combo_step = next
		_combo_wait = 0.0
		if next >= profile.combo_route.size() - 1:
			_combo_step = -1
