class_name FighterController
extends CharacterBody2D
## Núcleo do lutador: física cinemática determinística, HFSM, buffer de entrada, acordes,
## combos com cancelamento, defesa direcional, hitstop, i-frames e geração de energia.
## A simulação é avançada explicitamente por CombatWorld.step() (tick fixo de 60 Hz).

signal projectile_requested(fighter: FighterController, attack: AttackData)
signal special_started(fighter: FighterController)
signal special_meteor_requested(fighter: FighterController)
signal knocked_out(fighter: FighterController)
signal action_denied(fighter: FighterController, reason: String)

enum State {
	ROOT, GROUNDED, AIRBORNE, ACTION, REACTION, TERMINAL,
	IDLE, WALK_FORWARD, WALK_BACKWARD, RUN, CROUCH, BLOCK,
	JUMP, AIR_ATTACK,
	ATTACK, CAST_WEAK, CHARGE_STRONG, CAST_STRONG, SPECIAL_STARTUP, SPECIAL_EXECUTE, ROLL,
	HURT, BLOCKSTUN, KNOCKDOWN, GETUP,
	KO, VICTORY, INTRO,
}

enum Action { NONE, PUNCH, KICK, WEAK, STRONG, CHORD }
enum HitResult { IGNORED, HIT, BLOCKED }

const ANIMS: Array[StringName] = [
	&"idle", &"walk_forward", &"walk_backward", &"run", &"crouch", &"jump_neutral", &"jump_forward",
	&"jump_backward", &"roll_forward", &"roll_backward", &"punch", &"kick", &"hurt", &"block",
	&"weak_magic_cast", &"strong_magic_charge", &"strong_magic_cast", &"special_startup", &"special_execute",
	&"victory", &"defeat", &"knockdown", &"getup",
]

const SPECIAL_HEALTH_THRESHOLD := 50
const INPUT_BUFFER_TIME := 0.1
const ENERGY_REGEN := 2.0
const ENERGY_ON_MELEE_HIT := 5.0
const ENERGY_ON_BLOCK := 3.0
const ENERGY_ON_DAMAGED := 4.0
const COMBO_KNOCKDOWN_HITS := 4
const PUSHBOX_HALF_WIDTH := 32.0
const FRICTION := 1700.0
const ROLL_IFRAME_START := 0.05
const ROLL_IFRAME_END := 0.36
const ROLL_COOLDOWN := 0.18
const KNOCKDOWN_LIE_TIME := 0.55
const GETUP_TIME := 0.33
const GETUP_INVULN := 0.25
const RUN_DOUBLE_TAP := 0.25
const LAND_RECOVERY := 0.05

const HURTBOX_STAND := Rect2(-30.0, -232.0, 60.0, 232.0)
const HURTBOX_CROUCH := Rect2(-34.0, -150.0, 68.0, 150.0)
const HURTBOX_AIR := Rect2(-30.0, -228.0, 60.0, 200.0)
const HURTBOX_ROLL := Rect2(-42.0, -118.0, 84.0, 118.0)
const HURTBOX_LYING := Rect2(-100.0, -60.0, 200.0, 60.0)

# --- configuração ----------------------------------------------------------------------------
var data: FighterData
var player_index: int = 0
var opponent: FighterController
var ground_y: float = 610.0
var x_min: float = -880.0
var x_max: float = 880.0
var puppet: bool = false
var particle_mult: float = 1.0

# --- estado de simulação ---------------------------------------------------------------------
var sm := FighterStateMachine.new()
var chord := ChordInputResolver.new()
var facing: int = 1
var health: int = 100
var energy: float = 100.0
var stick: Vector2 = Vector2.ZERO
var buttons: int = 0
var dir8: Vector2i = Vector2i.ZERO
var controls_enabled: bool = false
var threat_nearby: bool = false
var current_attack: AttackData
var attack_hit_confirmed: bool = false
var combo_taken: int = 0
var hitstop_timer: float = 0.0
var stun_timer: float = 0.0
var invuln_timer: float = 0.0
var weak_cooldown: float = 0.0
var roll_cooldown: float = 0.0
var roll_dir: int = 1
var jump_kind: int = 0
var sim_time: float = 0.0
var last_damage_taken: int = 0
var last_hit_result: int = HitResult.IGNORED
var stats: Dictionary = {}

var _prev_buttons: int = 0
var _prev_dir8: Vector2i = Vector2i.ZERO
var _buffer: Array[Dictionary] = []
var _last_forward_tap: float = -10.0
var _run_requested: bool = false
var _air_attack_used: bool = false
var _kd_phase: int = 0
var _kd_timer: float = 0.0
var _knock_velocity: Vector2 = Vector2.ZERO
var _land_lock: float = 0.0
var _on_ground: bool = true

# --- visual ----------------------------------------------------------------------------------
var visual: Node2D
var sprite: AnimatedSprite2D
var shield: Sprite2D
var shadow: Sprite2D
var aura: CPUParticles2D
var hurtbox: Hurtbox
var hitbox: Hitbox
var pushbox: CollisionShape2D
var anim_name: StringName = &"idle"
var anim_frame: int = 0
var _anim_time: float = 0.0
var _flash_timer: float = 0.0
var _shake_timer: float = 0.0
var _puppet_target: Vector2 = Vector2.ZERO
var _puppet_state: int = -1


func _init() -> void:
	set_physics_process(false)
	collision_layer = 1 << 1
	collision_mask = 1


# =============================================================================================
# Configuração
# =============================================================================================
func setup(p_data: FighterData, p_index: int, stage: StageData, p_puppet: bool = false) -> void:
	data = p_data
	player_index = p_index
	puppet = p_puppet
	if stage != null:
		ground_y = stage.ground_y
		x_min = stage.x_min
		x_max = stage.x_max
	particle_mult = _particle_mult()
	_build_nodes()
	_setup_states()
	reset_stats()
	reset_for_round(Vector2(0.0, ground_y), 1)


func _particle_mult() -> float:
	var sm_node := get_node_or_null("/root/SettingsManager")
	if sm_node != null:
		return float(sm_node.call("particle_multiplier"))
	return 1.0


func _build_nodes() -> void:
	z_index = 10
	pushbox = CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(PUSHBOX_HALF_WIDTH * 2.0, 200.0)
	pushbox.shape = rs
	pushbox.position = Vector2(0.0, -100.0)
	add_child(pushbox)

	shadow = Sprite2D.new()
	shadow.texture = load("res://assets/sprites/vfx/glow.png") as Texture2D
	shadow.modulate = Color(0, 0, 0, 0.5)
	shadow.scale = Vector2(1.5, 0.32)
	shadow.z_index = -1
	add_child(shadow)

	aura = CPUParticles2D.new()
	aura.texture = data.particle_texture
	aura.amount = maxi(4, int(14 * particle_mult))
	aura.lifetime = 1.1
	aura.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	aura.emission_rect_extents = Vector2(40, 90)
	aura.position = Vector2(0, -120)
	aura.local_coords = false
	aura.color = data.element_color
	if data.element == &"fire":
		aura.gravity = Vector2(0, -140)
		aura.scale_amount_min = 0.15
		aura.scale_amount_max = 0.45
		aura.initial_velocity_min = 5.0
		aura.initial_velocity_max = 30.0
	else:
		aura.gravity = Vector2(0, 30)
		aura.scale_amount_min = 0.25
		aura.scale_amount_max = 0.5
		aura.angular_velocity_min = -90.0
		aura.angular_velocity_max = 90.0
		aura.initial_velocity_min = 5.0
		aura.initial_velocity_max = 20.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	aura.color_ramp = grad
	add_child(aura)

	visual = Node2D.new()
	add_child(visual)
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = data.sprite_frames
	sprite.centered = true
	sprite.offset = Vector2(128.0, 128.0) - data.sprite_origin
	sprite.animation = &"idle"
	visual.add_child(sprite)
	shield = Sprite2D.new()
	shield.texture = data.shield_texture
	shield.position = Vector2(46.0, -128.0)
	shield.scale = Vector2(1.1, 1.3)
	shield.visible = false
	visual.add_child(shield)

	hurtbox = Hurtbox.new()
	hurtbox.name = "Hurtbox"
	add_child(hurtbox)
	hitbox = Hitbox.new()
	hitbox.name = "Hitbox"
	add_child(hitbox)


func _setup_states() -> void:
	sm.add_state(State.ROOT, &"root")
	sm.add_state(State.GROUNDED, &"grounded", State.ROOT, _grounded_enter, _grounded_update)
	sm.add_state(State.AIRBORNE, &"airborne", State.ROOT, Callable(), _airborne_update)
	sm.add_state(State.ACTION, &"action", State.ROOT)
	sm.add_state(State.REACTION, &"reaction", State.ROOT, Callable(), _reaction_update)
	sm.add_state(State.TERMINAL, &"terminal", State.ROOT)
	for st: int in [State.IDLE, State.WALK_FORWARD, State.WALK_BACKWARD, State.RUN, State.CROUCH, State.BLOCK]:
		sm.add_state(st, StringName(State.keys()[st].to_lower()), State.GROUNDED)
	sm.add_state(State.JUMP, &"jump", State.AIRBORNE, _jump_enter, _jump_update)
	sm.add_state(State.AIR_ATTACK, &"air_attack", State.AIRBORNE, _attack_enter, _air_attack_update, _attack_exit)
	sm.add_state(State.ATTACK, &"attack", State.ACTION, _attack_enter, _attack_update, _attack_exit)
	sm.add_state(State.CAST_WEAK, &"cast_weak", State.ACTION, _halt_enter, _cast_weak_update)
	sm.add_state(State.CHARGE_STRONG, &"charge_strong", State.ACTION, _charge_enter, _charge_update)
	sm.add_state(State.CAST_STRONG, &"cast_strong", State.ACTION, _halt_enter, _cast_strong_update)
	sm.add_state(State.SPECIAL_STARTUP, &"special_startup", State.ACTION, _special_startup_enter, _special_startup_update)
	sm.add_state(State.SPECIAL_EXECUTE, &"special_execute", State.ACTION, _special_execute_enter, _special_execute_update)
	sm.add_state(State.ROLL, &"roll", State.ACTION, _roll_enter, _roll_update, _roll_exit)
	sm.add_state(State.HURT, &"hurt", State.REACTION, Callable(), _hurt_update)
	sm.add_state(State.BLOCKSTUN, &"blockstun", State.REACTION, Callable(), _blockstun_update)
	sm.add_state(State.KNOCKDOWN, &"knockdown", State.REACTION, _knockdown_enter, _knockdown_update)
	sm.add_state(State.GETUP, &"getup", State.REACTION, Callable(), _getup_update)
	sm.add_state(State.KO, &"ko", State.TERMINAL, _ko_enter, _ko_update)
	sm.add_state(State.VICTORY, &"victory", State.TERMINAL, _halt_enter)
	sm.add_state(State.INTRO, &"intro", State.TERMINAL, _halt_enter)
	sm.state_changed.connect(_on_state_changed)


func reset_stats() -> void:
	stats = {"damage_dealt": 0, "hits": 0, "max_combo": 0, "specials": 0, "blocks": 0, "projectiles": 0}


func reset_for_round(pos: Vector2, face: int) -> void:
	position = pos
	velocity = Vector2.ZERO
	facing = face
	health = data.max_health
	energy = data.max_energy
	combo_taken = 0
	hitstop_timer = 0.0
	stun_timer = 0.0
	invuln_timer = 0.0
	weak_cooldown = 0.0
	roll_cooldown = 0.0
	current_attack = null
	attack_hit_confirmed = false
	stick = Vector2.ZERO
	buttons = 0
	_prev_buttons = 0
	dir8 = Vector2i.ZERO
	_prev_dir8 = Vector2i.ZERO
	_buffer.clear()
	chord.reset()
	hurtbox.clear_history()
	hitbox.deactivate()
	_on_ground = true
	controls_enabled = false
	sm.start(State.INTRO)
	_puppet_target = pos
	_update_boxes()
	_update_visual(0.0)


# =============================================================================================
# Entrada
# =============================================================================================
func set_input(p_stick: Vector2, p_buttons: int) -> void:
	stick = p_stick
	buttons = p_buttons & 15


func set_input_dir(p_dir: Vector2i, p_buttons: int) -> void:
	stick = Vector2(p_dir)
	buttons = p_buttons & 15


func _process_input(delta: float) -> void:
	dir8 = InputUtils.quantize(stick) if controls_enabled else Vector2i.ZERO
	var held := buttons if controls_enabled else 0
	var pressed := held & ~_prev_buttons
	_prev_buttons = held
	if (pressed & InputUtils.BTN_D) != 0:
		_push_action(Action.PUNCH)
	if (pressed & InputUtils.BTN_A) != 0:
		_push_action(Action.KICK)
	var r := chord.update(pressed, delta)
	match r:
		ChordInputResolver.Result.WEAK:
			_push_action(Action.WEAK)
		ChordInputResolver.Result.STRONG:
			_push_action(Action.STRONG)
		ChordInputResolver.Result.CHORD:
			# o acorde substitui qualquer magia isolada pendente no buffer
			var kept: Array[Dictionary] = []
			for e in _buffer:
				var ea := int(e["action"])
				if ea != Action.WEAK and ea != Action.STRONG:
					kept.append(e)
			_buffer = kept
			_push_action(Action.CHORD)
	# corrida: toque duplo para frente
	if dir8.x == facing and dir8.y == 0 and _prev_dir8.x != facing:
		if sim_time - _last_forward_tap <= RUN_DOUBLE_TAP:
			_run_requested = true
		_last_forward_tap = sim_time
	if dir8.x != facing:
		_run_requested = false


func _push_action(a: int) -> void:
	_buffer.append({"action": a, "ttl": INPUT_BUFFER_TIME})


func _age_buffer(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for e in _buffer:
		e["ttl"] = float(e["ttl"]) - delta
		if float(e["ttl"]) > 0.0:
			kept.append(e)
	_buffer = kept


func peek_action() -> int:
	if _buffer.is_empty():
		return Action.NONE
	return int(_buffer[0]["action"])


func _consume_action() -> void:
	if not _buffer.is_empty():
		_buffer.pop_front()


func is_holding_back() -> bool:
	if dir8.x == 0:
		return false
	var dx := opponent.position.x - position.x if opponent != null else float(facing)
	var toward := int(signf(dx)) if absf(dx) > 0.5 else facing
	return dir8.x != toward


# =============================================================================================
# Tick de simulação
# =============================================================================================
func tick(delta: float) -> void:
	sim_time += delta
	_process_input(delta)
	if hitstop_timer > 0.0:
		hitstop_timer -= delta
		_shake_timer = hitstop_timer
		_update_visual(0.0)
		return
	_age_buffer(delta)
	weak_cooldown = maxf(0.0, weak_cooldown - delta)
	roll_cooldown = maxf(0.0, roll_cooldown - delta)
	invuln_timer = maxf(0.0, invuln_timer - delta)
	_land_lock = maxf(0.0, _land_lock - delta)
	if health > 0 and not sm.is_in(State.TERMINAL):
		_gain_energy(ENERGY_REGEN * delta)
	sm.update(delta)
	_integrate(delta)
	_update_boxes()
	_update_visual(delta)
	_prev_dir8 = dir8


func _integrate(delta: float) -> void:
	var was_on_ground := _on_ground
	var airborne := position.y < ground_y - 0.5 or velocity.y < 0.0
	if airborne:
		velocity.y += data.gravity * delta
	position += velocity * delta
	if position.y >= ground_y:
		position.y = ground_y
		if velocity.y > 0.0:
			velocity.y = 0.0
		_on_ground = true
		if not was_on_ground:
			_on_landed()
	else:
		_on_ground = false
	position.x = clampf(position.x, x_min, x_max)


func _on_landed() -> void:
	match sm.current:
		State.JUMP, State.AIR_ATTACK:
			_land_lock = LAND_RECOVERY
			velocity.x = 0.0
			AudioManager.play_sfx(&"land", -4.0)
			sm.change(State.IDLE)
		State.KNOCKDOWN, State.KO:
			velocity.x *= 0.3
			AudioManager.play_sfx(&"land")


func on_ground() -> bool:
	return _on_ground and position.y >= ground_y - 0.5


func passthrough() -> bool:
	return not on_ground() or sm.current in [State.ROLL, State.KNOCKDOWN, State.KO, State.GETUP]


func is_invulnerable() -> bool:
	if invuln_timer > 0.0:
		return true
	match sm.current:
		State.SPECIAL_STARTUP, State.SPECIAL_EXECUTE, State.KNOCKDOWN, State.GETUP, State.KO, State.VICTORY, State.INTRO:
			return true
		State.ROLL:
			return sm.time_in_state >= ROLL_IFRAME_START and sm.time_in_state <= ROLL_IFRAME_END
	return false


func is_attacking() -> bool:
	return sm.current in [State.ATTACK, State.AIR_ATTACK, State.CAST_WEAK, State.CHARGE_STRONG, State.CAST_STRONG,
			State.SPECIAL_STARTUP, State.SPECIAL_EXECUTE]


func is_recovering() -> bool:
	if sm.current == State.ATTACK or sm.current == State.AIR_ATTACK:
		return current_attack != null and sm.frames_in_state > current_attack.startup_frames + current_attack.active_frames
	if sm.current == State.CAST_STRONG or sm.current == State.CAST_WEAK:
		return true
	return sm.current == State.GETUP


func special_conditions_met() -> bool:
	return health <= SPECIAL_HEALTH_THRESHOLD and health > 0 and energy >= data.max_energy


func can_special() -> bool:
	return special_conditions_met() and on_ground() and controls_enabled


func _gain_energy(amount: float) -> void:
	energy = minf(data.max_energy, energy + amount)


func _spend_energy(amount: float) -> void:
	energy = maxf(0.0, energy - amount)


func _face_opponent() -> void:
	if opponent == null:
		return
	var dx := opponent.position.x - position.x
	if absf(dx) > 2.0:
		facing = 1 if dx > 0.0 else -1


func _mirror(r: Rect2) -> Rect2:
	if facing > 0:
		return r
	return Rect2(-(r.position.x + r.size.x), r.position.y, r.size.x, r.size.y)


func _update_boxes() -> void:
	var r := HURTBOX_STAND
	match sm.current:
		State.CROUCH:
			r = HURTBOX_CROUCH
		State.ROLL:
			r = HURTBOX_ROLL
		State.KNOCKDOWN, State.KO, State.GETUP:
			r = HURTBOX_LYING if on_ground() else HURTBOX_AIR
		State.JUMP, State.AIR_ATTACK:
			r = HURTBOX_AIR
		State.BLOCK, State.BLOCKSTUN:
			r = HURTBOX_CROUCH if dir8.y > 0 else HURTBOX_STAND
	hurtbox.set_local_rect(r)
	hurtbox.invulnerable = is_invulnerable()
	if hitbox.active and current_attack != null:
		hitbox.set_local_rect(_mirror(current_attack.hitbox))


# =============================================================================================
# Estados - GROUNDED
# =============================================================================================
func _grounded_enter(_prev: int) -> void:
	if combo_taken > 0:
		combo_taken = 0
	_air_attack_used = false
	current_attack = null


func _grounded_update(delta: float) -> void:
	_face_opponent()
	if not controls_enabled or _land_lock > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)
		if sm.current != State.IDLE and not controls_enabled:
			sm.change(State.IDLE)
		return
	var act := peek_action()
	if act != Action.NONE and start_action(act):
		return
	if dir8.y < 0:
		_start_jump(dir8.x)
		return
	if dir8.y > 0 and dir8.x != 0 and dir8 != _prev_dir8 and roll_cooldown <= 0.0:
		_start_roll(dir8.x)
		return
	var target := State.IDLE
	if dir8.y > 0:
		target = State.CROUCH
	elif dir8.x == facing:
		target = State.RUN if (_run_requested or sm.current == State.RUN) else State.WALK_FORWARD
	elif dir8.x == -facing:
		target = State.BLOCK if threat_nearby else State.WALK_BACKWARD
	match target:
		State.WALK_FORWARD:
			velocity.x = float(facing) * data.walk_speed
		State.RUN:
			velocity.x = float(facing) * data.run_speed
		State.WALK_BACKWARD:
			velocity.x = -float(facing) * data.back_speed
		_:
			velocity.x = move_toward(velocity.x, 0.0, FRICTION * 2.0 * delta)
	if target != sm.current:
		sm.change(target)


## Inicia uma ação a partir do neutro (ou cancelamento). Retorna true se a ação começou.
func start_action(act: int) -> bool:
	match act:
		Action.PUNCH:
			_consume_action()
			_start_attack(data.punch)
			return true
		Action.KICK:
			_consume_action()
			_start_attack(data.kick)
			return true
		Action.WEAK:
			_consume_action()
			if weak_cooldown > 0.0:
				_deny("cooldown")
				return false
			sm.change(State.CAST_WEAK)
			return true
		Action.STRONG:
			_consume_action()
			if energy < data.strong_magic.energy_cost:
				_deny("energy")
				return false
			_spend_energy(data.strong_magic.energy_cost)
			sm.change(State.CHARGE_STRONG)
			return true
		Action.CHORD:
			_consume_action()
			if can_special():
				sm.change(State.SPECIAL_STARTUP)
				return true
			if energy >= data.strong_magic.energy_cost:
				_spend_energy(data.strong_magic.energy_cost)
				sm.change(State.CHARGE_STRONG)
				return true
			if weak_cooldown <= 0.0:
				sm.change(State.CAST_WEAK)
				return true
			_deny("special")
			return false
	return false


func _deny(reason: String) -> void:
	action_denied.emit(self, reason)


func _start_attack(atk: AttackData) -> void:
	current_attack = atk
	if on_ground():
		sm.change(State.ATTACK)
	else:
		_air_attack_used = true
		sm.change(State.AIR_ATTACK)


func _start_jump(dx: int) -> void:
	jump_kind = 0 if dx == 0 else (1 if dx == facing else 2)
	velocity = Vector2(float(dx) * data.jump_forward_speed, -data.jump_velocity)
	_on_ground = false
	AudioManager.play_sfx(&"jump", -6.0)
	sm.change(State.JUMP)


func _start_roll(dx: int) -> void:
	roll_dir = dx
	sm.change(State.ROLL)


# =============================================================================================
# Estados - AIRBORNE
# =============================================================================================
func _airborne_update(_delta: float) -> void:
	if sm.current != State.JUMP or _air_attack_used or not controls_enabled:
		return
	var act := peek_action()
	if act == Action.PUNCH or act == Action.KICK:
		_consume_action()
		_start_attack(data.punch if act == Action.PUNCH else data.kick)


func _jump_enter(_prev: int) -> void:
	_air_attack_used = false


func _jump_update(_delta: float) -> void:
	pass


func _air_attack_update(delta: float) -> void:
	_run_attack_frames(delta, false)


# =============================================================================================
# Estados - ACTION
# =============================================================================================
func _halt_enter(_prev: int) -> void:
	velocity.x = 0.0
	hitbox.deactivate()


func _attack_enter(_prev: int) -> void:
	attack_hit_confirmed = false
	if on_ground():
		velocity.x *= 0.25
	hitbox.deactivate()
	if current_attack != null:
		AudioManager.play_sfx(current_attack.sfx_start, -6.0, 0.12)


func _attack_exit(_next: int) -> void:
	hitbox.deactivate()


func _attack_update(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)
	_run_attack_frames(delta, true)


func _run_attack_frames(_delta: float, grounded: bool) -> void:
	var a := current_attack
	if a == null:
		sm.change(State.IDLE)
		return
	var f := sm.frames_in_state
	if f == a.startup_frames:
		hitbox.activate(a, _mirror(a.hitbox))
	elif f == a.startup_frames + a.active_frames:
		hitbox.deactivate()
	# cancelamento em combo (somente após conectar)
	if grounded and attack_hit_confirmed and f >= a.startup_frames:
		var act := peek_action()
		if act != Action.NONE and _can_cancel(a, act):
			hitbox.deactivate()
			if start_action(act):
				return
	if f >= a.total_frames() - 1:
		if grounded:
			sm.change(State.IDLE)
		elif sm.current == State.AIR_ATTACK:
			sm.change(State.JUMP)


func _can_cancel(a: AttackData, act: int) -> bool:
	match act:
		Action.PUNCH:
			return a.can_cancel_into(&"punch")
		Action.KICK:
			return a.can_cancel_into(&"kick")
		Action.WEAK:
			return a.can_cancel_into(&"weak_magic")
		Action.STRONG:
			return a.can_cancel_into(&"strong_magic")
		Action.CHORD:
			return a.can_cancel_into(&"special") or a.can_cancel_into(&"strong_magic")
	return false


func _cast_weak_update(_delta: float) -> void:
	var a := data.weak_magic
	var f := sm.frames_in_state
	if f == a.startup_frames:
		weak_cooldown = a.cooldown
		stats["projectiles"] = int(stats["projectiles"]) + 1
		projectile_requested.emit(self, a)
	if f >= a.total_frames() - 1:
		sm.change(State.IDLE)


func _charge_enter(_prev: int) -> void:
	velocity.x = 0.0
	AudioManager.play_sfx(data.sfx_charge, -4.0)


func _charge_update(_delta: float) -> void:
	if sm.time_in_state >= data.strong_magic.charge_time:
		sm.change(State.CAST_STRONG)


func _cast_strong_update(_delta: float) -> void:
	var a := data.strong_magic
	var f := sm.frames_in_state
	if f == a.startup_frames:
		stats["projectiles"] = int(stats["projectiles"]) + 1
		projectile_requested.emit(self, a)
	if f >= a.total_frames() - 1:
		sm.change(State.IDLE)


func _special_startup_enter(_prev: int) -> void:
	velocity = Vector2.ZERO
	_spend_energy(data.special.energy_cost)
	stats["specials"] = int(stats["specials"]) + 1
	special_started.emit(self)


func _special_startup_update(_delta: float) -> void:
	if sm.frames_in_state >= data.special.startup_frames:
		sm.change(State.SPECIAL_EXECUTE)


func _special_execute_enter(_prev: int) -> void:
	special_meteor_requested.emit(self)


func _special_execute_update(_delta: float) -> void:
	if sm.frames_in_state >= data.special.recovery_frames:
		sm.change(State.IDLE)


func _roll_enter(_prev: int) -> void:
	velocity.x = float(roll_dir) * data.roll_speed
	AudioManager.play_sfx(&"roll", -4.0)


func _roll_update(_delta: float) -> void:
	var t := sm.time_in_state / data.roll_duration
	velocity.x = float(roll_dir) * data.roll_speed * (1.0 - 0.55 * t)
	if sm.time_in_state >= data.roll_duration:
		sm.change(State.IDLE)


func _roll_exit(_next: int) -> void:
	roll_cooldown = ROLL_COOLDOWN
	velocity.x = 0.0


# =============================================================================================
# Estados - REACTION / TERMINAL
# =============================================================================================
func _reaction_update(delta: float) -> void:
	if on_ground() and sm.current != State.KNOCKDOWN:
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)


func _hurt_update(delta: float) -> void:
	stun_timer -= delta
	if stun_timer <= 0.0:
		sm.change(State.IDLE)


func _blockstun_update(delta: float) -> void:
	stun_timer -= delta
	if stun_timer <= 0.0:
		sm.change(State.BLOCK if (is_holding_back() and threat_nearby) else State.IDLE)


func _knockdown_enter(_prev: int) -> void:
	_kd_phase = 0
	_kd_timer = 0.0
	velocity = _knock_velocity
	_on_ground = false
	hitbox.deactivate()


func _knockdown_update(delta: float) -> void:
	if _kd_phase == 0:
		if on_ground() and velocity.y >= 0.0 and sm.time_in_state > 0.05:
			_kd_phase = 1
			_kd_timer = 0.0
			velocity.x = 0.0
	else:
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)
		_kd_timer += delta
		if _kd_timer >= KNOCKDOWN_LIE_TIME:
			sm.change(State.GETUP)


func _getup_update(_delta: float) -> void:
	if sm.time_in_state >= GETUP_TIME:
		invuln_timer = GETUP_INVULN
		sm.change(State.IDLE)


func _ko_enter(_prev: int) -> void:
	velocity = _knock_velocity
	_on_ground = false
	controls_enabled = false
	hitbox.deactivate()
	knocked_out.emit(self)


func _ko_update(delta: float) -> void:
	if on_ground():
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)


func set_victory() -> void:
	controls_enabled = false
	if health > 0:
		sm.change(State.VICTORY)


func set_controls(enabled: bool) -> void:
	controls_enabled = enabled
	if enabled and sm.current == State.INTRO:
		sm.change(State.IDLE)


# =============================================================================================
# Dano e defesa
# =============================================================================================
func can_block_now() -> bool:
	if not on_ground() or not controls_enabled:
		return false
	if sm.current not in [State.IDLE, State.WALK_BACKWARD, State.CROUCH, State.BLOCK, State.BLOCKSTUN]:
		return false
	return is_holding_back()


## Aplica um golpe recebido. attack_dir = sentido horizontal do empurrão (+1 direita / -1 esquerda).
func receive_hit(attack: AttackData, attacker: FighterController, instance_id: int, attack_dir: int) -> int:
	if health <= 0 or attack == null:
		return HitResult.IGNORED
	if hurtbox.has_processed(instance_id):
		return HitResult.IGNORED
	if is_invulnerable():
		return HitResult.IGNORED
	hurtbox.register_hit(instance_id)
	var dir := attack_dir if attack_dir != 0 else -facing
	if can_block_now():
		var chip := int(round(float(attack.damage) * attack.block_damage_ratio))
		last_damage_taken = chip
		last_hit_result = HitResult.BLOCKED
		health = maxi(0, health - chip)
		_gain_energy(ENERGY_ON_BLOCK)
		stats["blocks"] = int(stats["blocks"]) + 1
		if attacker != null:
			attacker.stats["damage_dealt"] = int(attacker.stats["damage_dealt"]) + chip
		hitstop_timer = attack.hitstop * 0.7
		if health <= 0:
			_knock_velocity = Vector2(float(dir) * 300.0, -420.0)
			sm.change(State.KO)
			return HitResult.BLOCKED
		stun_timer = float(attack.blockstun_frames) / 60.0
		velocity = Vector2(float(dir) * attack.knockback.x * 0.55, 0.0)
		_face_opponent()
		sm.change(State.BLOCKSTUN)
		return HitResult.BLOCKED
	last_damage_taken = attack.damage
	last_hit_result = HitResult.HIT
	health = maxi(0, health - attack.damage)
	_gain_energy(ENERGY_ON_DAMAGED)
	combo_taken += 1
	if attacker != null:
		attacker.stats["damage_dealt"] = int(attacker.stats["damage_dealt"]) + attack.damage
		attacker.stats["hits"] = int(attacker.stats["hits"]) + 1
		attacker.stats["max_combo"] = maxi(int(attacker.stats["max_combo"]), combo_taken)
	hitstop_timer = attack.hitstop
	flash()
	chord.reset()
	_buffer.clear()
	if health <= 0:
		_knock_velocity = Vector2(float(dir) * maxf(attack.knockback.x, 320.0), minf(attack.knockback.y, -480.0))
		sm.change(State.KO)
	elif attack.causes_knockdown or combo_taken >= COMBO_KNOCKDOWN_HITS or not on_ground():
		_knock_velocity = Vector2(float(dir) * maxf(attack.knockback.x, 260.0), minf(attack.knockback.y, -380.0))
		sm.change(State.KNOCKDOWN)
	else:
		stun_timer = float(attack.hitstun_frames) / 60.0
		velocity = Vector2(float(dir) * attack.knockback.x, 0.0)
		sm.change(State.HURT)
	return HitResult.HIT


## Chamado no atacante quando seu golpe conecta (acerto ou defesa).
func on_attack_result(result: int, attack: AttackData) -> void:
	if result == HitResult.IGNORED:
		return
	attack_hit_confirmed = true
	if attack.kind == AttackData.Kind.MELEE:
		hitstop_timer = attack.hitstop * (1.0 if result == HitResult.HIT else 0.7)
		if result == HitResult.HIT:
			_gain_energy(attack.energy_gain_on_hit)


func flash() -> void:
	_flash_timer = 0.08


# =============================================================================================
# Visual / animação
# =============================================================================================
func _on_state_changed(_from: int, to: int) -> void:
	_anim_time = 0.0
	if to == State.VICTORY:
		AudioManager.play_sfx(&"victory", -3.0)


func _anim_for_state() -> StringName:
	match sm.current:
		State.WALK_FORWARD:
			return &"walk_forward"
		State.WALK_BACKWARD:
			return &"walk_backward"
		State.RUN:
			return &"run"
		State.CROUCH:
			return &"crouch"
		State.BLOCK, State.BLOCKSTUN:
			return &"block"
		State.JUMP:
			if jump_kind == 1:
				return &"jump_forward"
			if jump_kind == 2:
				return &"jump_backward"
			return &"jump_neutral"
		State.ATTACK, State.AIR_ATTACK:
			return current_attack.animation if current_attack != null else &"idle"
		State.CAST_WEAK:
			return &"weak_magic_cast"
		State.CHARGE_STRONG:
			return &"strong_magic_charge"
		State.CAST_STRONG:
			return &"strong_magic_cast"
		State.SPECIAL_STARTUP:
			return &"special_startup"
		State.SPECIAL_EXECUTE:
			return &"special_execute"
		State.ROLL:
			return &"roll_forward" if roll_dir == facing else &"roll_backward"
		State.HURT:
			return &"hurt"
		State.KNOCKDOWN:
			return &"knockdown"
		State.GETUP:
			return &"getup"
		State.KO:
			return &"defeat"
		State.VICTORY:
			return &"victory"
	return &"idle"


func _frame_for(anim: StringName, count: int) -> int:
	var fps := data.sprite_frames.get_animation_speed(anim)
	var looped := data.sprite_frames.get_animation_loop(anim)
	match sm.current:
		State.ATTACK, State.AIR_ATTACK:
			return _attack_frame(current_attack, sm.frames_in_state, count)
		State.CAST_WEAK:
			return _attack_frame(data.weak_magic, sm.frames_in_state, count)
		State.CAST_STRONG:
			return _attack_frame(data.strong_magic, sm.frames_in_state, count)
		State.JUMP:
			if sm.time_in_state < 0.05:
				return 0
			var k := clampf((velocity.y + data.jump_velocity) / (2.0 * data.jump_velocity), 0.0, 0.999)
			return 1 + int(k * float(count - 1))
		State.ROLL:
			return clampi(int(sm.time_in_state / data.roll_duration * float(count)), 0, count - 1)
		State.SPECIAL_STARTUP:
			return clampi(int(float(sm.frames_in_state) / float(data.special.startup_frames) * float(count)), 0, count - 1)
		State.SPECIAL_EXECUTE:
			return clampi(int(float(sm.frames_in_state) / float(data.special.recovery_frames) * float(count)), 0, count - 1)
		State.KNOCKDOWN:
			if _kd_phase == 1:
				return count - 1
			return clampi(int(sm.time_in_state * fps), 0, count - 2)
	if looped:
		return posmod(int(_anim_time * fps), count)
	return clampi(int(_anim_time * fps), 0, count - 1)


func _attack_frame(a: AttackData, f: int, count: int) -> int:
	if a == null:
		return 0
	var hit := clampi(a.anim_hit_frame, 0, count - 1)
	if f < a.startup_frames:
		return clampi(int(float(f) / float(maxi(a.startup_frames, 1)) * float(hit)), 0, maxi(hit - 1, 0)) if hit > 0 else 0
	var after := f - a.startup_frames
	var rest := maxi(a.active_frames + a.recovery_frames, 1)
	return clampi(hit + int(float(after) / float(rest) * float(count - hit)), hit, count - 1)


func _update_visual(delta: float) -> void:
	if sprite == null:
		return
	_anim_time += delta
	var a := _anim_for_state()
	var count := data.sprite_frames.get_frame_count(a)
	_set_anim(a, _frame_for(a, count))
	_apply_visual_extras(delta)


func _set_anim(a: StringName, frame: int) -> void:
	anim_name = a
	anim_frame = frame
	if sprite.animation != a:
		sprite.animation = a
	sprite.frame = frame


func _apply_visual_extras(delta: float) -> void:
	visual.scale = Vector2(float(facing) * data.sprite_scale, data.sprite_scale)
	shield.visible = sm.current == State.BLOCK or sm.current == State.BLOCKSTUN
	if shield.visible:
		shield.modulate = Color(1, 1, 1, 0.55 + 0.25 * sin(sim_time * 20.0))
	if _shake_timer > 0.0:
		visual.position = Vector2(randf_range(-3.0, 3.0), 0.0)
		_shake_timer -= delta
	else:
		visual.position = Vector2.ZERO
	if _flash_timer > 0.0:
		_flash_timer -= maxf(delta, 1.0 / 60.0)
		sprite.self_modulate = Color(2.2, 2.2, 2.2, 1.0)
	elif is_invulnerable() and sm.current == State.GETUP or invuln_timer > 0.0:
		sprite.self_modulate = Color(1, 1, 1, 0.65 + 0.35 * sin(sim_time * 40.0))
	else:
		sprite.self_modulate = Color.WHITE
	var h := maxf(0.0, ground_y - position.y)
	shadow.position = Vector2(0.0, h)
	var s := clampf(1.0 - h / 500.0, 0.4, 1.0)
	shadow.scale = Vector2(1.5 * s, 0.32 * s)
	aura.emitting = health > 0


# =============================================================================================
# Rede (snapshot autoritativo do host -> cliente)
# =============================================================================================
func to_snapshot() -> Array:
	var flags := 0
	if is_invulnerable():
		flags |= 1
	if hitstop_timer > 0.0:
		flags |= 2
	if _flash_timer > 0.0:
		flags |= 4
	return [snappedf(position.x, 0.1), snappedf(position.y, 0.1), facing, sm.current, ANIMS.find(anim_name), anim_frame,
			health, snappedf(energy, 0.01), flags, combo_taken, snappedf(weak_cooldown, 0.01), int(stats["damage_dealt"]),
			int(stats["max_combo"]), int(stats["specials"])]


func apply_snapshot(s: Array) -> void:
	if s.size() < 14:
		return
	_puppet_target = Vector2(float(s[0]), float(s[1]))
	if position.distance_to(_puppet_target) > 220.0:
		position = _puppet_target
	facing = int(s[2])
	var st := int(s[3])
	if st != _puppet_state:
		_puppet_state = st
		sm.current = st
		sm.time_in_state = 0.0
		_anim_time = 0.0
		_puppet_state_sfx(st)
	var ai := int(s[4])
	if ai >= 0 and ai < ANIMS.size():
		_set_anim(ANIMS[ai], int(s[5]))
	health = int(s[6])
	energy = float(s[7])
	var flags := int(s[8])
	if (flags & 4) != 0 and _flash_timer <= 0.0:
		_flash_timer = 0.08
	_shake_timer = 0.05 if (flags & 2) != 0 else 0.0
	combo_taken = int(s[9])
	weak_cooldown = float(s[10])
	stats["damage_dealt"] = int(s[11])
	stats["max_combo"] = int(s[12])
	stats["specials"] = int(s[13])


func _puppet_state_sfx(st: int) -> void:
	match st:
		State.JUMP:
			AudioManager.play_sfx(&"jump", -6.0)
		State.ROLL:
			AudioManager.play_sfx(&"roll", -4.0)
		State.ATTACK, State.AIR_ATTACK:
			AudioManager.play_sfx(&"whoosh", -6.0, 0.12)
		State.CHARGE_STRONG:
			AudioManager.play_sfx(data.sfx_charge, -4.0)
		State.VICTORY:
			AudioManager.play_sfx(&"victory", -3.0)


func puppet_process(delta: float) -> void:
	sim_time += delta
	sm.time_in_state += delta
	position = position.lerp(_puppet_target, 1.0 - exp(-24.0 * delta))
	_apply_visual_extras(delta)
