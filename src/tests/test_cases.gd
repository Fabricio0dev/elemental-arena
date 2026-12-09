extends RefCounted
## Casos de teste da suíte (9 categorias). Executados por test_suite.gd em modo headless.

const TICK := 1.0 / 60.0
const SCENES := [
	"res://src/ui/MainMenu.tscn",
	"res://src/ui/ModeSelectScreen.tscn",
	"res://src/ui/LanLobbyScreen.tscn",
	"res://src/ui/CharacterSelectScreen.tscn",
	"res://src/ui/StageVoteScreen.tscn",
	"res://src/ui/BattleScene.tscn",
	"res://src/ui/MatchResultScreen.tscn",
]
const SFX := [
	"punch", "kick", "hit_light", "hit_heavy", "block", "fire_cast", "fire_explode", "ice_cast", "ice_shatter",
	"charge", "meteor_fire_summon", "meteor_fire_impact", "meteor_ice_summon", "meteor_ice_impact", "count_3",
	"count_2", "count_1", "go", "victory", "defeat", "ui_click", "ui_back", "ui_confirm", "roll", "jump", "land",
	"whoosh", "ko", "super_flash", "invite",
]

var tree: SceneTree
var passed: int = 0
var failed: int = 0
var failures := PackedStringArray()
var _category: String = ""


func run_all(p_tree: SceneTree) -> int:
	tree = p_tree
	var categories: Array = [
		["1. Carregamento de recursos e cenas", test_loading],
		["2. Tabela de dano", test_damage_table],
		["3. Sistema de energia", test_energy],
		["4. Especial: condição tripla e janela do acorde", test_special_conditions],
		["5. Prevenção de dano duplicado", test_double_damage],
		["6. Defesa direcional", test_directional_block],
		["7. IA nas três dificuldades", test_ai],
		["8. Pacotes LAN, snapshots e desempate da votação", test_lan_and_vote],
		["9. Persistência de configurações", test_settings],
	]
	for c in categories:
		_category = String(c[0])
		print("\n=== %s ===" % _category)
		await (c[1] as Callable).call()
	print("\n==============================================")
	print("RESULTADO: %d passaram, %d falharam" % [passed, failed])
	for f in failures:
		print("  FALHA: " + f)
	print("==============================================")
	ContentRegistry.clear_cache()
	UIKit.clear_cache()
	return failed


# =============================================================================================
# Utilidades
# =============================================================================================
func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  [OK] " + label)
	else:
		failed += 1
		failures.append("%s :: %s" % [_category, label])
		print("  [FALHOU] " + label)


func approx(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol


func make_world(p1: StringName = &"fabricio", p2: StringName = &"fabio") -> CombatWorld:
	var w := CombatWorld.new()
	tree.root.add_child(w)
	w.setup(ContentRegistry.get_stage(&"destroyed_forest"), ContentRegistry.get_fighter(p1),
			ContentRegistry.get_fighter(p2), false)
	w.set_controls(true)
	return w


func make_puppet_world() -> CombatWorld:
	var w := CombatWorld.new()
	tree.root.add_child(w)
	w.setup(ContentRegistry.get_stage(&"destroyed_forest"), ContentRegistry.get_fighter(&"fabricio"),
			ContentRegistry.get_fighter(&"fabio"), true)
	return w


func free_world(w: CombatWorld) -> void:
	if w.get_parent() != null:
		w.get_parent().remove_child(w)
	w.free()


func reset(w: CombatWorld, x0: float = -60.0, x1: float = 60.0) -> void:
	w.reset_round()
	w.set_controls(true)
	var gy := w.stage.ground_y
	w.fighters[0].position = Vector2(x0, gy)
	w.fighters[1].position = Vector2(x1, gy)
	w.fighters[0].facing = 1 if x0 < x1 else -1
	w.fighters[1].facing = -w.fighters[0].facing


func steps(w: CombatWorld, n: int) -> void:
	for i in n:
		w.step(TICK)


## Pressiona `mask` por um tick (borda de subida) mantendo o direcional, depois solta os botões.
func tap(w: CombatWorld, f: FighterController, mask: int, stick: Vector2 = Vector2.ZERO) -> void:
	f.set_input(stick, mask)
	w.step(TICK)
	f.set_input(stick, 0)


func back_dir(f: FighterController) -> Vector2:
	var dx := f.opponent.position.x - f.position.x
	return Vector2(-signf(dx), 0.0)


# =============================================================================================
# 1. Carregamento
# =============================================================================================
func test_loading() -> void:
	var fighters := ContentRegistry.fighters()
	check(fighters.size() == 2, "Dois lutadores registrados (Fabrício e Fábio)")
	var ids: Array[StringName] = []
	for f in fighters:
		ids.append(f.id)
	check(ids.has(&"fabricio") and ids.has(&"fabio"), "IDs fabricio e fabio presentes")
	for f in fighters:
		check(f.sprite_frames != null, "%s: SpriteFrames carregado" % f.display_name)
		var missing := PackedStringArray()
		for a in FighterController.ANIMS:
			if not f.sprite_frames.has_animation(a) or f.sprite_frames.get_frame_count(a) <= 0:
				missing.append(String(a))
		check(missing.is_empty(), "%s: todas as %d animações possuem quadros %s" % [f.display_name,
				FighterController.ANIMS.size(), str(missing) if not missing.is_empty() else ""])
		check(f.portrait != null and f.full_art != null and f.emblem != null, "%s: retrato, arte e emblema" % f.display_name)
		check(f.weak_projectile_anim != null and f.weak_projectile_anim.texture != null, "%s: sprite da Magia Fraca" % f.display_name)
		check(f.strong_projectile_anim != null and f.meteor_anim != null and f.meteor_explosion_anim != null,
				"%s: sprites da Magia Forte, meteoro e explosão" % f.display_name)
		check(f.all_attacks().size() == 5 and not f.all_attacks().has(null), "%s: 5 golpes configurados" % f.display_name)
	var stage := ContentRegistry.get_stage(&"destroyed_forest")
	check(stage != null, "Arena Floresta Destruída carregada via StageData .tres")
	if stage != null:
		check(stage.get_layers().size() >= 5, "Arena com %d camadas Parallax2D (>= 5)" % stage.get_layers().size())
		var all_tex := true
		for l in stage.get_layers():
			all_tex = all_tex and l.texture != null
		check(all_tex, "Todas as camadas da arena possuem textura")
	var missing_sfx := PackedStringArray()
	for s in SFX:
		if load("res://assets/audio/sfx/%s.wav" % s) == null:
			missing_sfx.append(s)
	check(missing_sfx.is_empty(), "%d efeitos sonoros carregados %s" % [SFX.size(), str(missing_sfx) if not missing_sfx.is_empty() else ""])
	check(load("res://assets/audio/music/menu_theme.wav") != null and load("res://assets/audio/music/battle_theme.wav") != null,
			"Músicas do menu e da batalha carregadas")
	for p in ["EventBus", "SettingsManager", "AudioManager", "GameManager", "NetworkManager"]:
		check(tree.root.get_node_or_null(p) != null, "Autoload %s ativo" % p)

	# cenas: carregam, instanciam e rodam alguns quadros sem erro
	GameManager.setup_vs_ai(GameManager.Difficulty.MEDIUM)
	GameManager.p1_fighter = &"fabricio"
	GameManager.p2_fighter = &"fabio"
	GameManager.stage_id = &"destroyed_forest"
	GameManager.last_result = {}
	for path in SCENES:
		var ps := load(path) as PackedScene
		check(ps != null and ps.can_instantiate(), "Cena %s carrega" % String(path).get_file())
		if ps == null:
			continue
		var node := ps.instantiate()
		tree.root.add_child(node)
		var frames := 90 if String(path).ends_with("BattleScene.tscn") else 3
		for i in frames:
			await tree.physics_frame
		check(is_instance_valid(node) and node.is_inside_tree(), "Cena %s executa %d quadros" % [String(path).get_file(), frames])
		if String(path).ends_with("BattleScene.tscn"):
			var w := node.get_node_or_null("CombatWorld") as CombatWorld
			check(w != null and w.fighters.size() == 2, "BattleScene monta CombatWorld com 2 lutadores")
			check(node.get_node_or_null("Stage") != null, "BattleScene monta a arena")
		node.queue_free()
		await tree.process_frame
	tree.paused = false
	NetworkManager.stop_discovery()
	AudioManager.stop_music(0.0)


# =============================================================================================
# 2. Tabela de dano
# =============================================================================================
func test_damage_table() -> void:
	for f in ContentRegistry.fighters():
		var n := f.display_name
		check(f.punch.damage == 5 and f.punch.startup_frames == 4, "%s: Soco (D) = 5 de dano, startup 4f" % n)
		check(f.kick.damage == 5 and f.kick.startup_frames == 6, "%s: Chute (A) = 5 de dano, startup 6f" % n)
		check(f.weak_magic.damage == 25 and approx(f.weak_magic.energy_cost, 0.0) and approx(f.weak_magic.cooldown, 0.85),
				"%s: Magia Fraca (B) = 25, custo 0, recarga 0,85 s" % n)
		check(f.strong_magic.damage == 50 and approx(f.strong_magic.energy_cost, 50.0) and approx(f.strong_magic.charge_time, 0.42),
				"%s: Magia Forte (C) = 50, custo 50, carga 0,42 s" % n)
		check(f.special.damage == 75 and approx(f.special.energy_cost, 100.0), "%s: Especial (C+B) = 75, custo 100" % n)
		check(approx(f.punch.hitstop, 0.045) and approx(f.weak_magic.hitstop, 0.075) and approx(f.strong_magic.hitstop, 0.11)
				and approx(f.special.hitstop, 0.16), "%s: hitstop 45/75/110/160 ms" % n)

	var w := make_world()
	var a := w.fighters[0]
	var v := w.fighters[1]
	reset(w)
	tap(w, a, InputUtils.BTN_D)
	steps(w, 25)
	check(v.health == 95, "Simulação: Soco acerta e tira 5 (vida %d)" % v.health)

	reset(w)
	tap(w, a, InputUtils.BTN_A)
	steps(w, 25)
	check(v.health == 95, "Simulação: Chute acerta e tira 5 (vida %d)" % v.health)

	reset(w, -300.0, 300.0)
	tap(w, a, InputUtils.BTN_B)
	steps(w, 14)
	check(a.weak_cooldown > 0.0, "Magia Fraca entra em recarga após o disparo")
	var before := w.active_projectiles().size()
	tap(w, a, InputUtils.BTN_B)
	steps(w, 10)
	check(w.active_projectiles().size() == before, "Magia Fraca não dispara durante a recarga")
	steps(w, 80)
	check(v.health == 75, "Simulação: Magia Fraca acerta e tira 25 (vida %d)" % v.health)

	reset(w, -300.0, 300.0)
	tap(w, a, InputUtils.BTN_C)
	steps(w, 6)
	check(a.sm.current == FighterController.State.CHARGE_STRONG, "Magia Forte inicia a carga")
	check(a.energy < 52.0, "Magia Forte consome 50 de energia (energia %.1f)" % a.energy)
	steps(w, 150)
	check(v.health == 50, "Simulação: Magia Forte acerta e tira 50 (vida %d)" % v.health)

	reset(w, -300.0, 300.0)
	a.energy = 40.0
	tap(w, a, InputUtils.BTN_C)
	steps(w, 6)
	check(a.sm.current != FighterController.State.CHARGE_STRONG, "Magia Forte bloqueada com menos de 50 de energia")

	reset(w)
	a.health = 50
	a.energy = 100.0
	tap(w, a, InputUtils.BTN_B | InputUtils.BTN_C)
	if a.sm.current != FighterController.State.SPECIAL_STARTUP:
		w.step(TICK)
	check(a.sm.current == FighterController.State.SPECIAL_STARTUP, "Especial inicia com C+B")
	check(a.energy < 1.0, "Especial consome 100 de energia")
	steps(w, 160)
	check(v.health == 25, "Simulação: Especial (meteoro) tira 75 (vida %d)" % v.health)
	free_world(w)


# =============================================================================================
# 3. Energia
# =============================================================================================
func test_energy() -> void:
	var w := make_world()
	var a := w.fighters[0]
	var v := w.fighters[1]
	check(a.health == 100 and approx(a.energy, 100.0) and v.health == 100 and approx(v.energy, 100.0),
			"Partida começa com 100 de vida e 100 de energia")

	reset(w, -300.0, 300.0)
	a.energy = 0.0
	steps(w, 60)
	check(approx(a.energy, 2.0, 0.05), "Regeneração de +2/s (energia após 1 s = %.2f)" % a.energy)

	reset(w)
	a.energy = 20.0
	v.energy = 20.0
	tap(w, a, InputUtils.BTN_D)
	steps(w, 20)
	# 21 ticks de regeneração (+0,7) somados ao ganho do evento
	check(a.energy >= 25.0 and a.energy < 26.0, "Acerto corpo a corpo: +5 (energia %.2f)" % a.energy)
	check(v.energy >= 24.0 and v.energy < 25.0, "Receber dano: +4 (energia %.2f)" % v.energy)

	reset(w)
	v.energy = 20.0
	var hold := back_dir(v)
	v.set_input(hold, 0)
	tap(w, a, InputUtils.BTN_D)
	for i in 20:
		v.set_input(hold, 0)
		w.step(TICK)
	check(v.health == 100, "Soco defendido não causa dano")
	check(v.energy >= 23.0 and v.energy < 24.0, "Defender: +3 (energia %.2f)" % v.energy)

	reset(w, -300.0, 300.0)
	a.energy = 99.5
	steps(w, 60)
	check(approx(a.energy, 100.0, 0.0001), "Energia limitada a 100 (regeneração)")
	reset(w)
	a.energy = 98.0
	tap(w, a, InputUtils.BTN_D)
	steps(w, 20)
	check(a.energy <= 100.0, "Energia limitada a 100 (ganho por acerto)")
	free_world(w)


# =============================================================================================
# 4. Especial
# =============================================================================================
## Retorna true se o Especial foi iniciado. gap = ticks entre B e C (0 = mesmo tick).
func try_special(w: CombatWorld, health: int, energy: float, gap: int) -> bool:
	reset(w)
	var a := w.fighters[0]
	a.health = health
	a.energy = energy
	if gap == 0:
		a.set_input(Vector2.ZERO, InputUtils.BTN_B | InputUtils.BTN_C)
		w.step(TICK)
	else:
		a.set_input(Vector2.ZERO, InputUtils.BTN_B)
		w.step(TICK)
		for i in gap - 1:
			a.set_input(Vector2.ZERO, 0)
			w.step(TICK)
		a.set_input(Vector2.ZERO, InputUtils.BTN_C)
		w.step(TICK)
	a.set_input(Vector2.ZERO, 0)
	var started := a.sm.current == FighterController.State.SPECIAL_STARTUP
	for i in 12:
		w.step(TICK)
		started = started or a.sm.current == FighterController.State.SPECIAL_STARTUP
	return started


func test_special_conditions() -> void:
	var w := make_world()
	var a := w.fighters[0]
	reset(w)
	a.health = 50
	a.energy = 100.0
	check(a.special_conditions_met(), "Condições: vida 50 e energia 100 -> liberado")
	a.health = 51
	check(not a.special_conditions_met(), "Condições: vida 51 -> bloqueado")
	a.health = 50
	a.energy = 99.0
	check(not a.special_conditions_met(), "Condições: energia 99 -> bloqueado")

	check(try_special(w, 50, 100.0, 0), "Acorde simultâneo com vida 50 e energia 100 inicia o Especial")
	check(not try_special(w, 51, 100.0, 0), "Vida 51 NÃO inicia o Especial")
	check(not try_special(w, 50, 99.0, 0), "Energia 99 NÃO inicia o Especial")
	check(not try_special(w, 100, 100.0, 0), "Vida cheia NÃO inicia o Especial")
	check(try_special(w, 50, 100.0, 2), "Acorde com 33 ms de diferença conta (janela de 55 ms)")
	check(try_special(w, 50, 100.0, 3), "Acorde com 50 ms de diferença conta (janela de 55 ms)")
	check(not try_special(w, 50, 100.0, 5), "Botões com 83 ms de diferença NÃO formam acorde")

	# acorde sem condição do especial vira Magia Forte (com energia) e nunca duas magias
	reset(w, -300.0, 300.0)
	a.health = 100
	a.energy = 100.0
	tap(w, a, InputUtils.BTN_B | InputUtils.BTN_C)
	if a.sm.current != FighterController.State.CHARGE_STRONG:
		w.step(TICK)
	check(a.sm.current == FighterController.State.CHARGE_STRONG, "Acorde sem condição do Especial executa a Magia Forte")
	free_world(w)


# =============================================================================================
# 5. Dano duplicado
# =============================================================================================
func test_double_damage() -> void:
	var w := make_world()
	var a := w.fighters[0]
	var v := w.fighters[1]
	reset(w)
	var id := Hitbox.new_instance_id()
	var r1 := v.receive_hit(a.data.punch, a, id, 1)
	var r2 := v.receive_hit(a.data.punch, a, id, 1)
	check(r1 == FighterController.HitResult.HIT, "Primeiro registro do attack_instance_id aplica dano")
	check(r2 == FighterController.HitResult.IGNORED and v.health == 95, "Mesmo attack_instance_id é ignorado (vida %d)" % v.health)
	var r3 := v.receive_hit(a.data.punch, a, Hitbox.new_instance_id(), 1)
	check(r3 == FighterController.HitResult.HIT and v.health == 90, "Novo attack_instance_id aplica dano normalmente")
	check(Hitbox.new_instance_id() != Hitbox.new_instance_id(), "IDs de instância de ataque são únicos")

	reset(w)
	var hits_before := int(a.stats["hits"])
	tap(w, a, InputUtils.BTN_D)
	steps(w, 30)
	check(v.health == 95 and int(a.stats["hits"]) - hits_before == 1, "Soco com 3 quadros ativos sobrepostos acerta uma única vez")

	var hb := Hurtbox.new()
	for i in 70:
		hb.register_hit(1000 + i)
	check(not hb.has_processed(1000) and hb.has_processed(1069), "Histórico de IDs limitado (memória constante)")
	hb.free()
	free_world(w)


# =============================================================================================
# 6. Defesa direcional
# =============================================================================================
func _blocked_damage(w: CombatWorld, setup: Callable, attack_ticks: int, hold_back: bool) -> int:
	var v := w.fighters[1]
	setup.call()
	var hold := back_dir(v) if hold_back else -back_dir(v)
	for i in attack_ticks:
		v.set_input(hold, 0)
		w.step(TICK)
	return 100 - v.health


func test_directional_block() -> void:
	var w := make_world()
	var a := w.fighters[0]
	var v := w.fighters[1]

	var setup_melee := func() -> void:
		reset(w)
		v.set_input(back_dir(v), 0)
		w.step(TICK)
		tap(w, a, InputUtils.BTN_D)
	var setup_weak := func() -> void:
		reset(w, -300.0, 300.0)
		tap(w, a, InputUtils.BTN_B)
	var setup_strong := func() -> void:
		reset(w, -300.0, 300.0)
		tap(w, a, InputUtils.BTN_C)
	var setup_special := func() -> void:
		reset(w)
		a.health = 50
		a.energy = 100.0
		tap(w, a, InputUtils.BTN_B | InputUtils.BTN_C)
	var setup_toward := func() -> void:
		reset(w)
		tap(w, a, InputUtils.BTN_D)

	var dmg := _blocked_damage(w, setup_melee, 25, true)
	check(dmg == 0, "Corpo a corpo defendido: 100%% bloqueado (dano %d)" % dmg)
	dmg = _blocked_damage(w, setup_weak, 110, true)
	check(dmg == 0, "Magia Fraca defendida: 100%% bloqueada (dano %d)" % dmg)
	dmg = _blocked_damage(w, setup_strong, 200, true)
	check(dmg == 10, "Magia Forte defendida: 80%% bloqueada (dano %d)" % dmg)
	dmg = _blocked_damage(w, setup_special, 170, true)
	check(dmg == 15, "Especial defendido: 80%% bloqueado (dano %d)" % dmg)
	dmg = _blocked_damage(w, setup_toward, 25, false)
	check(dmg == 5, "Segurando PARA FRENTE não defende (dano %d)" % dmg)

	# nunca defende durante ataques, pulos ou rolamentos
	reset(w)
	v.set_input(back_dir(v), InputUtils.BTN_D)
	w.step(TICK)
	v.set_input(back_dir(v), 0)
	w.step(TICK)
	check(v.sm.current == FighterController.State.ATTACK and not v.can_block_now(), "Sem defesa durante um ataque")
	var res := v.receive_hit(a.data.punch, a, Hitbox.new_instance_id(), 1)
	check(res == FighterController.HitResult.HIT, "Golpe durante ataque conecta mesmo segurando para trás")

	reset(w)
	v.set_input(Vector2(0.0, -1.0), 0)
	w.step(TICK)
	for i in 4:
		v.set_input(back_dir(v), 0)
		w.step(TICK)
	check(v.sm.current == FighterController.State.JUMP and not v.can_block_now(), "Sem defesa durante o pulo")

	reset(w)
	v.set_input(Vector2.ZERO, 0)
	w.step(TICK)
	v.set_input(back_dir(v) + Vector2(0.0, 1.0), 0)
	w.step(TICK)
	w.step(TICK)
	check(v.sm.current == FighterController.State.ROLL and not v.can_block_now(), "Sem defesa durante o rolamento")
	free_world(w)


# =============================================================================================
# 7. IA
# =============================================================================================
func test_ai() -> void:
	var expected := [
		[0.38, 0.52, 0.15, 0.28],
		[0.2, 0.28, 0.5, 0.5],
		[0.095, 0.145, 0.8, 0.7],
	]
	for d in 3:
		var p := AIController.make_profile(d)
		var e: Array = expected[d]
		check(approx(p.reaction_min, float(e[0]), 0.0001) and approx(p.reaction_max, float(e[1]), 0.0001),
				"%s: reação %d-%d ms" % [p.name, int(float(e[0]) * 1000.0), int(float(e[1]) * 1000.0)])
		check(approx(p.block_chance, float(e[2]), 0.0001), "%s: chance de defesa %d%%" % [p.name, int(float(e[2]) * 100.0)])
		check(approx(p.aggression, float(e[3]), 0.0001), "%s: agressividade %d%%" % [p.name, int(float(e[3]) * 100.0)])
	check(AIController.make_profile(1).combo_route.size() == 2, "Médio: combos de 2 golpes")
	var hard := AIController.make_profile(2)
	check(hard.combo_route == PackedInt32Array([InputUtils.BTN_D, InputUtils.BTN_A, InputUtils.BTN_C]), "Difícil: combo D -> A -> C")
	check(hard.save_energy_for_special and hard.projectile_evade >= 0.8, "Difícil: guarda energia e rola através de magias")

	var w := make_world()
	var me := w.fighters[1]
	var data_before := [me.data.walk_speed, me.data.run_speed, me.data.max_health, me.data.punch.damage,
			me.data.strong_magic.damage, me.data.special.damage]
	var damage_by_diff: Array[int] = []
	for d in 3:
		var ai := AIController.new()
		ai.setup(me, w, d, 1234 + d)
		var ok := true
		for i in 400:
			var r := ai.sample_reaction()
			ok = ok and r >= ai.profile.reaction_min and r <= ai.profile.reaction_max
		check(ok, "%s: tempos de reação sorteados dentro da faixa" % ai.profile.name)
		var blocks := 0
		for i in 4000:
			if ai.roll_block():
				blocks += 1
		var rate := float(blocks) / 4000.0
		check(absf(rate - ai.profile.block_chance) < 0.04, "%s: taxa de defesa observada %.2f" % [ai.profile.name, rate])

		# luta de 25 s contra um boneco parado: a IA precisa agir e causar dano
		reset(w, -260.0, 260.0)
		w.fighters[0].health = 10000
		ai.reset()
		for i in 1500:
			w.fighters[0].set_input(Vector2.ZERO, 0)
			ai.update(TICK)
			w.step(TICK)
		var dealt := 10000 - w.fighters[0].health
		damage_by_diff.append(dealt)
		check(dealt > 0, "%s: IA ataca e causa dano (%d em 25 s)" % [ai.profile.name, dealt])
	var data_after := [me.data.walk_speed, me.data.run_speed, me.data.max_health, me.data.punch.damage,
			me.data.strong_magic.damage, me.data.special.damage]
	check(data_before == data_after, "Dificuldade não altera atributos (velocidade, vida, dano)")

	# guarda energia para o Especial (somente Difícil, vida <= 50)
	var ai_h := AIController.new()
	ai_h.setup(me, w, 2, 7)
	var ai_m := AIController.new()
	ai_m.setup(me, w, 1, 7)
	reset(w)
	me.health = 50
	me.energy = 60.0
	check(not ai_h.wants_to_spend_strong() and ai_m.wants_to_spend_strong(),
			"Difícil guarda energia com vida <= 50; Médio não")
	me.health = 80
	check(ai_h.wants_to_spend_strong(), "Difícil usa a Magia Forte normalmente com vida > 50")

	# defesa contra projéteis: Difícil evita bem mais dano que Fácil
	var taken: Array[int] = []
	for d in [0, 2]:
		var ai := AIController.new()
		ai.setup(me, w, d, 99)
		var total := 0
		for trial in 10:
			reset(w, -320.0, 320.0)
			me.health = 1000
			w.fighters[0].health = 1000
			ai.reset()
			for i in 20:
				ai.update(TICK)
				w.step(TICK)
			w.fighters[0].position.x = -320.0
			me.position.x = 320.0
			w.spawn_projectile_for(w.fighters[0], w.fighters[0].data.weak_magic)
			for i in 75:
				w.fighters[0].set_input(Vector2.ZERO, 0)
				ai.update(TICK)
				w.step(TICK)
			total += 1000 - me.health
		taken.append(total)
	print("    dano de projéteis recebido: Fácil=%d, Difícil=%d" % [taken[0], taken[1]])
	check(taken[1] < taken[0], "Difícil evita projéteis melhor que Fácil")
	free_world(w)


# =============================================================================================
# 8. LAN e votação
# =============================================================================================
func test_lan_and_vote() -> void:
	var pkt := LanProtocol.make_announce("abc-123", "Fabricio", LanProtocol.STATUS_AVAILABLE, 42778)
	var msg := LanProtocol.parse(pkt)
	check(String(msg.get("type", "")) == LanProtocol.TYPE_ANNOUNCE and String(msg.get("id", "")) == "abc-123"
			and String(msg.get("name", "")) == "Fabricio" and int(msg.get("port", 0)) == 42778,
			"ANNOUNCE serializa e desserializa (JSON)")
	check(LanProtocol.DISCOVERY_PORT == 42777 and LanProtocol.GAME_PORT == 42778, "Portas 42777 (UDP) e 42778 (ENet)")
	check(approx(LanProtocol.ANNOUNCE_INTERVAL, 1.0) and approx(LanProtocol.PEER_TIMEOUT, 4.0) and approx(LanProtocol.INVITE_TIMEOUT, 20.0),
			"Anúncio 1 s, expiração 4 s, convite 20 s")
	var inv := LanProtocol.parse(LanProtocol.make_invite("id1", "Fabio", "inv-9", 42778))
	check(String(inv.get("type", "")) == LanProtocol.TYPE_INVITE and String(inv.get("invite_id", "")) == "inv-9", "MATCH_INVITE ida e volta")
	var resp := LanProtocol.parse(LanProtocol.make_invite_response("id2", "inv-9", true))
	check(String(resp.get("type", "")) == LanProtocol.TYPE_INVITE_RESPONSE and bool(resp.get("accepted", false)), "INVITE_RESPONSE ida e volta")
	var cancel := LanProtocol.parse(LanProtocol.make_invite_cancel("id1", "inv-9"))
	check(String(cancel.get("type", "")) == LanProtocol.TYPE_INVITE_CANCEL, "INVITE_CANCEL ida e volta")
	check(LanProtocol.parse("lixo".to_utf8_buffer()).is_empty(), "Pacote inválido é rejeitado")
	check(LanProtocol.parse(JSON.stringify({"magic": "OUTRO", "type": "ANNOUNCE", "id": "x", "name": "a", "status": "AVAILABLE"}).to_utf8_buffer()).is_empty(),
			"Pacote com assinatura errada é rejeitado")
	check(LanProtocol.parse(LanProtocol.encode({"type": "ANNOUNCE", "id": "x"})).is_empty(), "Pacote com campos faltando é rejeitado")
	var big := PackedByteArray()
	big.resize(4096)
	check(LanProtocol.parse(big).is_empty(), "Pacote grande demais é rejeitado")
	check(LanProtocol.sanitize_name("  NomeMuitoGrandeParaCaber  ").length() == LanProtocol.MAX_NAME_LENGTH, "Nome limitado a 16 caracteres")
	var bc := LanProtocol.broadcast_addresses(PackedStringArray(["192.168.1.23", "8.8.8.8"]))
	check(bc.has("255.255.255.255") and bc.has("192.168.1.255") and not bc.has("8.8.8.255"),
			"Broadcast global + sub-rede /24 privada")
	check(LanProtocol.is_valid_ipv4("10.0.0.7") and not LanProtocol.is_valid_ipv4("300.1.1.1") and not LanProtocol.is_valid_ipv4("abc"),
			"Validação de IP para conexão direta")

	# snapshot autoritativo: serializa (como no ENet) e reproduz no cliente
	var host := make_world()
	reset(host, -300.0, 300.0)
	tap(host, host.fighters[0], InputUtils.BTN_B)
	steps(host, 20)
	host.fighters[1].health = 63
	host.fighters[1].energy = 41.5
	host.step(TICK)
	var snap := host.make_snapshot()
	var wire := var_to_bytes(snap)
	var back: Variant = bytes_to_var(wire)
	check(back is Array and (back as Array).size() == 5, "Snapshot serializado em %d bytes" % wire.size())
	var client := make_puppet_world()
	client.apply_snapshot(back as Array)
	check(client.fighters[1].health == 63 and approx(client.fighters[1].energy, host.fighters[1].energy, 0.011),
			"Cliente reproduz vida e energia do host")
	check(client.fighters[0].sm.current == host.fighters[0].sm.current, "Cliente reproduz o estado do lutador")
	check(client.active_projectiles().size() == host.active_projectiles().size() and host.active_projectiles().size() == 1,
			"Cliente espelha os projéteis ativos")
	free_world(client)
	free_world(host)

	# motor de votação
	var stages := PackedStringArray(["destroyed_forest", "volcano", "glacier"])
	check(StageVote.tally({"a": "volcano", "b": "volcano", "c": "glacier"}, 5, stages) == "volcano", "Maioria vence a votação")
	var tie1 := StageVote.tally({"host": "volcano", "client": "glacier"}, 777, stages)
	var tie2 := StageVote.tally({"client": "glacier", "host": "volcano"}, 777, stages)
	check(tie1 == tie2 and (tie1 == "volcano" or tie1 == "glacier"), "Empate: sorteio determinístico, independe da ordem (%s)" % tie1)
	check(StageVote.is_tie({"host": "volcano", "client": "glacier"}), "Empate detectado")
	var outcomes := {}
	for s in 64:
		outcomes[StageVote.tally({"host": "volcano", "client": "glacier"}, s, stages)] = true
	check(outcomes.size() == 2, "Sementes diferentes cobrem os dois candidatos empatados")
	check(StageVote.tally({"a": "inexistente"}, 3, stages) == StageVote.tally({}, 3, stages), "Votos inválidos são descartados")
	check(StageVote.tally({}, 11, stages) == StageVote.tally({}, 11, stages), "Sem votos: sorteio determinístico entre as arenas")


# =============================================================================================
# 9. Configurações
# =============================================================================================
func test_settings() -> void:
	var original := SettingsManager.config_path
	var path := "user://test_settings_%d.cfg" % (randi() % 100000)
	SettingsManager.load_settings(path)
	check(FileAccess.file_exists(path), "Arquivo de configurações criado (%s)" % path)
	SettingsManager.set_value("master_volume", 0.3)
	SettingsManager.set_value("music_volume", 0.45)
	SettingsManager.set_value("quality", 2)
	SettingsManager.set_value("fps_limit", 30)
	SettingsManager.set_value("controls_scale", 1.25)
	SettingsManager.set_value("controls_opacity", 0.6)
	SettingsManager.set_value("player_name", "Testador")
	var pid := SettingsManager.player_id()
	SettingsManager.values = {}
	SettingsManager.load_settings(path)
	check(approx(float(SettingsManager.get_value("master_volume")), 0.3), "Volume geral persistido")
	check(approx(float(SettingsManager.get_value("music_volume")), 0.45), "Volume da música persistido")
	check(int(SettingsManager.get_value("quality")) == 2, "Qualidade Alta persistida")
	check(int(SettingsManager.get_value("fps_limit")) == 30 and Engine.max_fps == 30, "Limite de 30 FPS persistido e aplicado")
	check(approx(float(SettingsManager.get_value("controls_scale")), 1.25), "Tamanho dos controles persistido (125%)")
	check(approx(float(SettingsManager.get_value("controls_opacity")), 0.6), "Opacidade dos controles persistida")
	check(SettingsManager.player_name() == "Testador", "Nome do jogador persistido")
	check(SettingsManager.player_id() == pid and not pid.is_empty(), "ID do jogador estável entre execuções")
	SettingsManager.set_value("controls_scale", 5.0)
	check(approx(float(SettingsManager.get_value("controls_scale")), 1.3), "Tamanho dos controles limitado a 130%")
	SettingsManager.set_value("controls_scale", 0.1)
	check(approx(float(SettingsManager.get_value("controls_scale")), 0.8), "Tamanho dos controles limitado a 80%")
	SettingsManager.set_value("fps_limit", 45)
	check(int(SettingsManager.get_value("fps_limit")) == 60, "FPS aceita apenas 30 ou 60")
	SettingsManager.set_value("quality", 9)
	check(int(SettingsManager.get_value("quality")) == 2, "Qualidade limitada a Baixa/Média/Alta")
	check(approx(SettingsManager.particle_multiplier(), 1.0), "Alta = 100% das partículas")
	SettingsManager.set_value("quality", 0)
	check(approx(SettingsManager.particle_multiplier(), 0.4), "Baixa = 40% das partículas")
	SettingsManager.set_value("quality", 1)
	check(approx(SettingsManager.particle_multiplier(), 0.75), "Média = 75% das partículas")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SettingsManager.load_settings(original)
	SettingsManager.apply_all()
