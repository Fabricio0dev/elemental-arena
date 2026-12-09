class_name CombatWorld
extends Node2D
## Mundo de combate determinístico (tick fixo de 60 Hz):
## - avança os dois lutadores, resolve pushbox, limite de separação da câmera e paredes;
## - coleta TODOS os acertos corpo a corpo do tick antes de aplicá-los (trocas simultâneas);
## - simula projéteis (pool) com regras de choque: fraca+fraca cancelam, forte atravessa fraca,
##   forte+forte cancelam; e o meteoro do Especial com dano em área;
## - congela o adversário por 0,7 s no início do Especial (o conjurador continua);
## - publica eventos no EventBus e os apresenta (VFX/SFX) — no cliente LAN os mesmos eventos
##   chegam pela rede, então a apresentação é idêntica nos dois aparelhos.

signal ko(loser: int)

const TICK := 1.0 / 60.0
const SPECIAL_FREEZE := 0.7
const PROJECTILE_MAX_LIFETIME := 4.0
const THREAT_MELEE_RANGE := 430.0
const THREAT_PROJECTILE_RANGE := 560.0
const DIM_ALPHA := 0.58

var stage: StageData
var fighters: Array[FighterController] = []
var effects: EffectsLayer
var puppet: bool = false
var sim_frame: int = 0
var frozen_timer: float = 0.0
var freeze_caster: int = -1
var max_separation: float = 1100.0
var particle_mult: float = 1.0

var _proj_pool: ObjectPool
var _meteor_pool: ObjectPool
var _next_net_id: int = 1
var _prev_x: Array[float] = [0.0, 0.0]
var _dim: ColorRect
var _dim_timer: float = 0.0
var _flash_sprite: Sprite2D
var _flash_timer: float = 0.0
var _pending_hits: Array[Dictionary] = []


func _ready() -> void:
	EventBus.hit_landed.connect(_on_hit_landed)
	EventBus.projectile_launched.connect(_on_projectile_launched)
	EventBus.projectile_clash.connect(_on_projectile_clash)
	EventBus.projectile_impact.connect(_on_projectile_impact)
	EventBus.special_started.connect(_on_special_started)
	EventBus.special_meteor_spawned.connect(_on_special_meteor_spawned)
	EventBus.special_impact.connect(_on_special_impact)
	EventBus.fighter_ko.connect(_on_fighter_ko)


func _exit_tree() -> void:
	if _proj_pool != null:
		_proj_pool.clear()
	if _meteor_pool != null:
		_meteor_pool.clear()


## Monta o mundo. Deve ser chamado com o nó já dentro da árvore.
func setup(p_stage: StageData, p1: FighterData, p2: FighterData, p_puppet: bool = false) -> void:
	stage = p_stage
	puppet = p_puppet
	particle_mult = float(SettingsManager.particle_multiplier())

	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.0, 0.05, 0.0)
	_dim.position = Vector2(-4000.0, -2000.0)
	_dim.size = Vector2(8000.0, 4000.0)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.z_index = 5
	add_child(_dim)

	for i in 2:
		var f := FighterController.new()
		f.name = "Fighter%d" % (i + 1)
		add_child(f)
		f.setup(p1 if i == 0 else p2, i, stage, puppet)
		fighters.append(f)
	fighters[0].opponent = fighters[1]
	fighters[1].opponent = fighters[0]
	for f in fighters:
		f.projectile_requested.connect(_on_projectile_requested)
		f.special_meteor_requested.connect(_on_special_meteor_requested)
		f.special_started.connect(_on_fighter_special_started)
		f.knocked_out.connect(_on_fighter_knocked_out)
		f.action_denied.connect(_on_fighter_action_denied)

	_proj_pool = ObjectPool.new(func() -> Node: return Projectile.new(), self, 6)
	_meteor_pool = ObjectPool.new(func() -> Node: return SpecialMeteor.new(), self, 2)

	_flash_sprite = Sprite2D.new()
	_flash_sprite.texture = load("res://assets/sprites/vfx/super_flash.png") as Texture2D
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_flash_sprite.material = add_mat
	_flash_sprite.visible = false
	_flash_sprite.z_index = 28
	add_child(_flash_sprite)

	effects = EffectsLayer.new()
	effects.name = "Effects"
	effects.z_index = 30
	add_child(effects)
	reset_round()


func fighter(i: int) -> FighterController:
	return fighters[i]


## Reposiciona os lutadores e limpa projéteis/efeitos para um novo round.
func reset_round() -> void:
	var c := stage.camera_rest_center.x
	fighters[0].reset_for_round(Vector2(c - stage.spawn_offset, stage.ground_y), 1)
	fighters[1].reset_for_round(Vector2(c + stage.spawn_offset, stage.ground_y), -1)
	for p in _proj_pool.active_nodes().duplicate():
		_kill_projectile(p as Projectile)
	for m in _meteor_pool.active_nodes().duplicate():
		_kill_meteor(m as SpecialMeteor)
	effects.clear_all()
	frozen_timer = 0.0
	freeze_caster = -1
	_dim_timer = 0.0
	_flash_timer = 0.0
	_flash_sprite.visible = false
	_dim.color.a = 0.0
	_pending_hits.clear()


func set_controls(enabled: bool) -> void:
	for f in fighters:
		if f.health > 0:
			f.set_controls(enabled)


func is_frozen() -> bool:
	return frozen_timer > 0.0


# =============================================================================================
# Simulação
# =============================================================================================
func step(delta: float = TICK) -> void:
	if puppet:
		return
	sim_frame += 1
	if frozen_timer > 0.0:
		frozen_timer -= delta
		if freeze_caster >= 0:
			fighters[freeze_caster].tick(delta)
		if frozen_timer <= 0.0:
			frozen_timer = 0.0
			freeze_caster = -1
		return
	_compute_threats()
	for i in 2:
		_prev_x[i] = fighters[i].position.x
	for f in fighters:
		f.tick(delta)
	_resolve_pushboxes()
	_clamp_separation()
	_collect_melee_hits()
	_apply_pending_hits()
	_step_projectiles(delta)
	_step_meteors(delta)


func _process(delta: float) -> void:
	if puppet:
		for f in fighters:
			f.puppet_process(delta)
		for p in _proj_pool.active_nodes():
			(p as Projectile).puppet_follow(delta)
		for m in _meteor_pool.active_nodes():
			(m as SpecialMeteor).puppet_follow(delta)
	_update_presentation(delta)


func _compute_threats() -> void:
	for f in fighters:
		var o := f.opponent
		var threat := false
		if o.is_attacking() and absf(o.position.x - f.position.x) <= THREAT_MELEE_RANGE:
			threat = true
		if not threat:
			for n in _proj_pool.active_nodes():
				var p := n as Projectile
				if p.owner_index == f.player_index or not p.alive:
					continue
				var dx := f.position.x - p.position.x
				if absf(dx) <= THREAT_PROJECTILE_RANGE and signf(dx) == signf(p.velocity.x):
					threat = true
					break
		if not threat and _meteor_pool.active_count() > 0:
			for n in _meteor_pool.active_nodes():
				if (n as SpecialMeteor).caster_index != f.player_index:
					threat = true
		f.threat_nearby = threat


func _resolve_pushboxes() -> void:
	var a := fighters[0]
	var b := fighters[1]
	if a.passthrough() or b.passthrough() or a.health <= 0 or b.health <= 0:
		return
	var min_d := FighterController.PUSHBOX_HALF_WIDTH * 2.0
	var dx := b.position.x - a.position.x
	if absf(dx) >= min_d:
		return
	var s := signf(dx)
	if absf(dx) < 0.01:
		s = 1.0 if a.facing > 0 else -1.0
	var push := (min_d - absf(dx)) * 0.5
	a.position.x -= s * push
	b.position.x += s * push
	_wall_transfer(a, b)
	_wall_transfer(b, a)


## Se a separação empurrou alguém para dentro da parede invisível, o restante vai para o outro.
func _wall_transfer(f: FighterController, other: FighterController) -> void:
	if f.position.x < f.x_min:
		other.position.x = minf(other.position.x + (f.x_min - f.position.x), other.x_max)
		f.position.x = f.x_min
	elif f.position.x > f.x_max:
		other.position.x = maxf(other.position.x - (f.position.x - f.x_max), other.x_min)
		f.position.x = f.x_max


## Os dois lutadores nunca podem se afastar além do que a câmera consegue enquadrar.
func _clamp_separation() -> void:
	var li := 0 if fighters[0].position.x <= fighters[1].position.x else 1
	var ri := 1 - li
	var left := fighters[li]
	var right := fighters[ri]
	var excess := (right.position.x - left.position.x) - max_separation
	if excess <= 0.0:
		return
	var lo := maxf(0.0, _prev_x[li] - left.position.x)
	var ro := maxf(0.0, right.position.x - _prev_x[ri])
	var total := lo + ro
	var lshare := 0.5 if total <= 0.001 else lo / total
	left.position.x += excess * lshare
	right.position.x -= excess * (1.0 - lshare)


# =============================================================================================
# Corpo a corpo
# =============================================================================================
func _collect_melee_hits() -> void:
	for attacker in fighters:
		var hb := attacker.hitbox
		if not hb.active or hb.attack == null:
			continue
		var victim := attacker.opponent
		if victim.hurtbox.has_processed(hb.instance_id):
			continue
		var r_hit := hb.world_rect()
		var r_hurt := victim.hurtbox.world_rect()
		if not r_hit.intersects(r_hurt):
			continue
		var dx := victim.position.x - attacker.position.x
		var dir := int(signf(dx)) if absf(dx) > 0.5 else attacker.facing
		_pending_hits.append({
			"attacker": attacker, "victim": victim, "attack": hb.attack, "id": hb.instance_id,
			"dir": dir, "pos": r_hit.intersection(r_hurt).get_center(),
		})


func _apply_pending_hits() -> void:
	# todos os acertos do tick foram coletados antes: golpes simultâneos resultam em troca
	for h in _pending_hits:
		var attacker := h["attacker"] as FighterController
		var victim := h["victim"] as FighterController
		var atk := h["attack"] as AttackData
		var result := victim.receive_hit(atk, attacker, int(h["id"]), int(h["dir"]))
		attacker.on_attack_result(result, atk)
		if result != FighterController.HitResult.IGNORED:
			_publish_hit(attacker, victim, atk, result, h["pos"] as Vector2)
	_pending_hits.clear()


func _publish_hit(attacker: FighterController, victim: FighterController, atk: AttackData, result: int,
		pos: Vector2) -> void:
	var blocked := result == FighterController.HitResult.BLOCKED
	EventBus.hit_landed.emit(attacker.player_index, victim.player_index, atk.id, victim.last_damage_taken,
			blocked, pos, atk.is_strong_hit())
	if not blocked:
		EventBus.combo_changed.emit(attacker.player_index, victim.combo_taken)


# =============================================================================================
# Projéteis
# =============================================================================================
func _on_projectile_requested(f: FighterController, atk: AttackData) -> void:
	var p := _proj_pool.acquire() as Projectile
	var spawn := f.position + Vector2(atk.projectile_spawn.x * float(f.facing), atk.projectile_spawn.y)
	var anim := f.data.strong_projectile_anim if atk.projectile_heavy else f.data.weak_projectile_anim
	var impact := f.data.strong_impact_anim if atk.projectile_heavy else f.data.weak_impact_anim
	p.launch(f.player_index, atk, f.data.element, anim, impact, spawn, f.facing, _next_net_id,
			Hitbox.new_instance_id(), particle_mult)
	_next_net_id += 1
	EventBus.projectile_launched.emit(f.player_index, atk.id, spawn)


func _step_projectiles(delta: float) -> void:
	var list: Array[Projectile] = []
	for n in _proj_pool.active_nodes():
		var p := n as Projectile
		p.step(delta)
		list.append(p)
	# choque entre projéteis de donos diferentes
	for i in list.size():
		var a := list[i]
		if not a.alive:
			continue
		for j in range(i + 1, list.size()):
			var b := list[j]
			if not b.alive or not a.alive or a.owner_index == b.owner_index:
				continue
			if a.position.distance_to(b.position) > a.radius + b.radius:
				continue
			var mid := (a.position + b.position) * 0.5
			if a.heavy == b.heavy:
				# fraca+fraca e forte+forte se anulam
				EventBus.projectile_clash.emit(mid, a.owner_index, b.owner_index, a.heavy)
				a.alive = false
				b.alive = false
			elif a.heavy:
				# forte atravessa a fraca
				EventBus.projectile_clash.emit(b.position, b.owner_index, b.owner_index, false)
				b.alive = false
			else:
				EventBus.projectile_clash.emit(a.position, a.owner_index, a.owner_index, false)
				a.alive = false
	# acerto nos lutadores
	for p in list:
		if not p.alive:
			continue
		var victim := fighters[1 - p.owner_index]
		var caster := fighters[p.owner_index]
		if _circle_hits_rect(p.position, p.radius, victim.hurtbox.world_rect()):
			if victim.is_invulnerable() or victim.health <= 0:
				continue
			var dir := 1 if p.velocity.x >= 0.0 else -1
			var result := victim.receive_hit(p.attack, caster, p.instance_id, dir)
			caster.on_attack_result(result, p.attack)
			if result != FighterController.HitResult.IGNORED:
				var blocked := result == FighterController.HitResult.BLOCKED
				_publish_hit(caster, victim, p.attack, result, p.position)
				EventBus.projectile_impact.emit(p.position, p.owner_index, p.heavy, blocked)
				p.alive = false
	# limpeza: destruídos, fora da arena ou expirados
	for p in list:
		var out := p.position.x < float(stage.camera_limit_left) - 160.0 \
				or p.position.x > float(stage.camera_limit_right) + 160.0
		if not p.alive or out or p.lifetime > PROJECTILE_MAX_LIFETIME:
			_kill_projectile(p)


static func _circle_hits_rect(c: Vector2, r: float, rect: Rect2) -> bool:
	var px := clampf(c.x, rect.position.x, rect.end.x)
	var py := clampf(c.y, rect.position.y, rect.end.y)
	return c.distance_squared_to(Vector2(px, py)) <= r * r


func _kill_projectile(p: Projectile) -> void:
	p.deactivate()
	_proj_pool.release(p)


func active_projectiles() -> Array[Projectile]:
	var out: Array[Projectile] = []
	for n in _proj_pool.active_nodes():
		out.append(n as Projectile)
	return out


## Lança um projétil diretamente (usado pelos testes automatizados e pela IA de treino).
func spawn_projectile_for(f: FighterController, atk: AttackData) -> Projectile:
	_on_projectile_requested(f, atk)
	return _proj_pool.active_nodes().back() as Projectile


# =============================================================================================
# Especial
# =============================================================================================
func _on_fighter_special_started(f: FighterController) -> void:
	frozen_timer = SPECIAL_FREEZE
	freeze_caster = f.player_index
	for n in _proj_pool.active_nodes():
		(n as Projectile).trail.speed_scale = 0.0
	EventBus.special_started.emit(f.player_index)


func _on_special_meteor_requested(f: FighterController) -> void:
	for n in _proj_pool.active_nodes():
		(n as Projectile).trail.speed_scale = 1.0
	var m := _meteor_pool.acquire() as SpecialMeteor
	m.launch(f.player_index, f.facing, f.data.element, f.data.special, f.data.meteor_anim, f.opponent,
			stage.ground_y, Hitbox.new_instance_id(), _next_net_id, particle_mult)
	_next_net_id += 1
	EventBus.special_meteor_spawned.emit(f.player_index)


func _step_meteors(delta: float) -> void:
	for n in _meteor_pool.active_nodes().duplicate():
		var m := n as SpecialMeteor
		if not m.step(delta):
			continue
		var caster := fighters[m.caster_index]
		var victim := fighters[1 - m.caster_index]
		var ip := m.impact_position()
		if m.hit_rect().intersects(victim.hurtbox.world_rect()):
			var dx := victim.position.x - ip.x
			var dir := int(signf(dx)) if absf(dx) > 1.0 else m.caster_facing
			var result := victim.receive_hit(m.attack, caster, m.instance_id, dir)
			caster.on_attack_result(result, m.attack)
			if result != FighterController.HitResult.IGNORED:
				_publish_hit(caster, victim, m.attack, result, victim.position + Vector2(0.0, -120.0))
		EventBus.special_impact.emit(ip, m.caster_index)
		_kill_meteor(m)


func _kill_meteor(m: SpecialMeteor) -> void:
	m.deactivate()
	_meteor_pool.release(m)


func active_meteor_count() -> int:
	return _meteor_pool.active_count()


func _on_fighter_knocked_out(f: FighterController) -> void:
	EventBus.fighter_ko.emit(f.player_index)
	ko.emit(f.player_index)


func _on_fighter_action_denied(f: FighterController, reason: String) -> void:
	EventBus.action_denied.emit(f.player_index, reason)


# =============================================================================================
# Apresentação (VFX/SFX) — conectada ao EventBus; roda igual no host e no cliente
# =============================================================================================
func _valid_player(i: int) -> bool:
	return i >= 0 and i < fighters.size()


func _on_hit_landed(attacker: int, victim: int, attack_id: StringName, _damage: int, blocked: bool,
		pos: Vector2, heavy: bool) -> void:
	if not _valid_player(attacker) or not _valid_player(victim):
		return
	var adata := fighters[attacker].data
	var vdata := fighters[victim].data
	var flip := fighters[attacker].facing < 0
	if blocked:
		effects.spawn_shared("block_spark", pos, 1.1, vdata.element_color.lightened(0.35), flip)
		AudioManager.play_sfx(&"block", -2.0)
		return
	effects.spawn_shared("hit_spark", pos, 1.35 if heavy else 1.0, adata.element_color.lightened(0.25), flip)
	var atk := adata.get_attack(attack_id)
	if atk != null and atk.kind == AttackData.Kind.MELEE:
		AudioManager.play_sfx(atk.sfx_hit if atk.sfx_hit != &"" else &"hit_light", -1.0, 0.1)
	if heavy:
		AudioManager.play_sfx(&"hit_heavy", 0.0, 0.06)
		effects.spawn_shared("dust", fighters[victim].position, 1.4, Color(0.85, 0.8, 0.75, 0.9))
	else:
		AudioManager.play_sfx(&"hit_light", -3.0, 0.1)


func _on_projectile_launched(owner_idx: int, attack_id: StringName, _pos: Vector2) -> void:
	if not _valid_player(owner_idx):
		return
	var d := fighters[owner_idx].data
	AudioManager.play_sfx(d.sfx_cast_strong if attack_id == &"strong_magic" else d.sfx_cast_weak, -2.0, 0.08)


func _impact_anim(owner_idx: int, strong: bool) -> SheetAnimData:
	var d := fighters[owner_idx].data
	return d.strong_impact_anim if strong else d.weak_impact_anim


func _on_projectile_impact(pos: Vector2, owner_idx: int, strong: bool, blocked: bool) -> void:
	if not _valid_player(owner_idx):
		return
	var d := fighters[owner_idx].data
	effects.spawn(_impact_anim(owner_idx, strong), pos, false, 0.8 if blocked else 1.0, Color.WHITE, 2)
	AudioManager.play_sfx(d.sfx_impact_strong if strong else d.sfx_impact_weak, -1.0 if strong else -3.0, 0.08)


func _on_projectile_clash(pos: Vector2, owner_a: int, owner_b: int, heavy: bool) -> void:
	if not _valid_player(owner_a) or not _valid_player(owner_b):
		return
	effects.spawn(_impact_anim(owner_a, heavy), pos + Vector2(-10.0, 0.0), false, 0.9, Color.WHITE, 2)
	if owner_b != owner_a:
		effects.spawn(_impact_anim(owner_b, heavy), pos + Vector2(10.0, 0.0), true, 0.9, Color.WHITE, 3)
		effects.spawn_shared("shockwave", pos + Vector2(0.0, 30.0), 0.7 if heavy else 0.45)
	AudioManager.play_sfx(fighters[owner_a].data.sfx_impact_weak, -3.0, 0.1)
	if owner_b != owner_a:
		AudioManager.play_sfx(fighters[owner_b].data.sfx_impact_weak, -3.0, 0.1)


func _on_special_started(player: int) -> void:
	if not _valid_player(player):
		return
	_dim_timer = SPECIAL_FREEZE + 0.25
	_flash_timer = 0.5
	var f := fighters[player]
	_flash_sprite.position = f.position + Vector2(0.0, -150.0)
	_flash_sprite.modulate = f.data.element_color.lightened(0.3)
	_flash_sprite.visible = true
	AudioManager.play_sfx(&"super_flash", 0.0, 0.0)


func _on_special_meteor_spawned(player: int) -> void:
	if not _valid_player(player):
		return
	AudioManager.play_sfx(fighters[player].data.sfx_special_summon, 0.0, 0.0)


func _on_special_impact(pos: Vector2, player: int) -> void:
	if not _valid_player(player):
		return
	var d := fighters[player].data
	effects.spawn(d.meteor_explosion_anim, pos + Vector2(0.0, -110.0), false, 1.0, Color.WHITE, 4)
	effects.spawn_shared("shockwave", pos + Vector2(0.0, -20.0), 1.6, d.element_color.lightened(0.4))
	effects.spawn_shared("dust", pos + Vector2(-120.0, 0.0), 1.8, Color(0.8, 0.75, 0.7, 0.9), true)
	effects.spawn_shared("dust", pos + Vector2(120.0, 0.0), 1.8, Color(0.8, 0.75, 0.7, 0.9))
	AudioManager.play_sfx(d.sfx_special_impact, 2.0, 0.0)


func _on_fighter_ko(_player: int) -> void:
	AudioManager.play_sfx(&"ko", 0.0, 0.0)


func _update_presentation(delta: float) -> void:
	if _dim_timer > 0.0:
		_dim_timer -= delta
		_dim.color.a = move_toward(_dim.color.a, DIM_ALPHA, delta * 4.0)
	else:
		_dim.color.a = move_toward(_dim.color.a, 0.0, delta * 2.5)
	if _flash_timer > 0.0:
		_flash_timer -= delta
		var k := clampf(_flash_timer / 0.5, 0.0, 1.0)
		_flash_sprite.scale = Vector2.ONE * lerpf(2.6, 0.6, k)
		_flash_sprite.modulate.a = k
		if _flash_timer <= 0.0:
			_flash_sprite.visible = false


# =============================================================================================
# Rede: snapshot autoritativo (host) e espelhamento (cliente)
# =============================================================================================
func make_snapshot() -> Array:
	var projs: Array = []
	for n in _proj_pool.active_nodes():
		projs.append((n as Projectile).to_snapshot())
	var mets: Array = []
	for n in _meteor_pool.active_nodes():
		mets.append((n as SpecialMeteor).to_snapshot())
	return [sim_frame, fighters[0].to_snapshot(), fighters[1].to_snapshot(), projs, mets]


func apply_snapshot(snap: Array) -> void:
	if snap.size() < 5:
		return
	sim_frame = int(snap[0])
	fighters[0].apply_snapshot(snap[1] as Array)
	fighters[1].apply_snapshot(snap[2] as Array)
	_sync_projectiles(snap[3] as Array)
	_sync_meteors(snap[4] as Array)


func _sync_projectiles(list: Array) -> void:
	var existing: Dictionary = {}
	for n in _proj_pool.active_nodes():
		existing[(n as Projectile).net_id] = n
	var seen: Dictionary = {}
	for e in list:
		var a := e as Array
		if a.size() < 6:
			continue
		var nid := int(a[0])
		var owner_idx := clampi(int(a[1]), 0, 1)
		var heavy := int(a[2]) == 1
		var pos := Vector2(float(a[3]), float(a[4]))
		seen[nid] = true
		if existing.has(nid):
			(existing[nid] as Projectile).target_position = pos
		else:
			var d := fighters[owner_idx].data
			var p := _proj_pool.acquire() as Projectile
			p.setup_puppet(owner_idx, heavy, d.element, d.strong_projectile_anim if heavy else d.weak_projectile_anim,
					pos, int(a[5]), nid, particle_mult)
	for nid in existing.keys():
		if not seen.has(nid):
			_kill_projectile(existing[nid] as Projectile)


func _sync_meteors(list: Array) -> void:
	var existing: Dictionary = {}
	for n in _meteor_pool.active_nodes():
		existing[(n as SpecialMeteor).net_id] = n
	var seen: Dictionary = {}
	for e in list:
		var a := e as Array
		if a.size() < 5:
			continue
		var nid := int(a[0])
		var caster := clampi(int(a[1]), 0, 1)
		var pos := Vector2(float(a[3]), float(a[4]))
		seen[nid] = true
		if existing.has(nid):
			(existing[nid] as SpecialMeteor).target_position = pos
		else:
			var m := _meteor_pool.acquire() as SpecialMeteor
			m.setup_puppet(caster, int(a[2]), fighters[caster].data.element, fighters[caster].data.meteor_anim, pos,
					nid, particle_mult)
	for nid in existing.keys():
		if not seen.has(nid):
			_kill_meteor(existing[nid] as SpecialMeteor)
