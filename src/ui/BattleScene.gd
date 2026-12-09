extends Node2D

## Emitido a cada anúncio central (ROUND, 3, 2, 1, GO!, K.O. ...).
signal announced(text: String)
## Cena de batalha: monta arena, mundo de combate, câmera, HUD, controles e pausa; conduz as
## fases (intro VS, 3-2-1-GO!, luta, fim de round, fim de partida) em melhor de 3 rounds de 99 s.
## LAN: o host simula e envia snapshots (60 Hz, não confiável) + eventos (confiáveis);
## o cliente envia apenas entradas e interpola o estado recebido.

enum Phase { INTRO, COUNTDOWN, FIGHT, ROUND_END, MATCH_END }

const TICK := 1.0 / 60.0
const INTRO_FIRST := 3.4
const INTRO_NEXT := 1.4
const COUNT_STEP := 0.7
const ROUND_END_TIME := 3.0
const MATCH_END_TIME := 2.4
const SNAPSHOT_STALE := 1.2

var stage_data: StageData
var p1_data: FighterData
var p2_data: FighterData
var stage: BattleStage
var world: CombatWorld
var camera: BattleCamera
var hud: BattleHUD
var controls: VirtualControls
var pause_menu: PauseMenu
var ai: AIController

var lan: bool = false
var is_host: bool = true
var local_idx: int = 0
var phase: int = Phase.INTRO
var phase_time: float = 0.0
var round_number: int = 1
var wins: Array[int] = [0, 0]
var round_timer: float = GameManager.ROUND_TIME
var round_winner: int = -1

var _intro_len: float = INTRO_FIRST
var _round_announced: bool = false
var _victory_done: bool = false
var _count_step: int = -1
var _remote_dir: Vector2i = Vector2i.ZERO
var _remote_buttons: int = 0
var _remote_frame: int = -1
var _input_frame: int = 0
var _remote_paused: bool = false
var _last_snapshot_ms: int = 0
var _ended: bool = false
var _modal: Modal
var _ko_pending: bool = false
var _relay_links: Array = []


func _ready() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	lan = GameManager.is_lan()
	is_host = not lan or NetworkManager.is_host
	local_idx = GameManager.local_player if lan else 0

	stage_data = ContentRegistry.get_stage(GameManager.stage_id)
	if stage_data == null:
		stage_data = ContentRegistry.stages()[0]
	p1_data = ContentRegistry.get_fighter(GameManager.p1_fighter)
	p2_data = ContentRegistry.get_fighter(GameManager.p2_fighter)
	if p1_data == null:
		p1_data = ContentRegistry.fighters()[0]
	if p2_data == null:
		p2_data = ContentRegistry.fighters()[1]

	stage = BattleStage.new()
	stage.name = "Stage"
	add_child(stage)
	stage.setup(stage_data, GameManager.match_seed)

	world = CombatWorld.new()
	world.name = "CombatWorld"
	add_child(world)
	world.setup(stage_data, p1_data, p2_data, lan and not is_host)
	var vw := get_viewport_rect().size.x
	world.max_separation = clampf(vw - 230.0, 900.0, 1500.0)
	world.ko.connect(_on_ko)

	camera = BattleCamera.new()
	add_child(camera)
	camera.setup(stage_data, world.fighters)
	camera.make_current()

	hud = BattleHUD.new()
	add_child(hud)
	hud.setup(world, local_idx)
	hud.pause_pressed.connect(_toggle_pause)

	var controls_layer := CanvasLayer.new()
	controls_layer.layer = 15
	add_child(controls_layer)
	controls = VirtualControls.new()
	controls_layer.add_child(controls)
	controls.fighter = world.fighters[local_idx]

	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.resume_requested.connect(_resume)
	pause_menu.quit_requested.connect(_quit_match)

	var modal_layer := CanvasLayer.new()
	modal_layer.layer = 30
	modal_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(modal_layer)
	_modal = Modal.new()
	modal_layer.add_child(_modal)

	if not lan:
		ai = AIController.new()
		ai.setup(world.fighters[1], world, GameManager.difficulty, GameManager.match_seed)

	EventBus.hit_landed.connect(_on_hit_camera)
	EventBus.special_started.connect(_on_special_camera)
	EventBus.special_impact.connect(_on_special_impact_camera)
	EventBus.projectile_clash.connect(_on_clash_camera)

	if lan:
		NetworkManager.session_ended.connect(_on_session_ended)
		NetworkManager.message_received.connect(_on_net_message)
		if is_host:
			NetworkManager.input_received.connect(_on_remote_input)
			_connect_relay()
		else:
			NetworkManager.snapshot_received.connect(_on_snapshot)
			NetworkManager.game_event_received.connect(_on_game_event)
			_last_snapshot_ms = Time.get_ticks_msec()

	AudioManager.play_music(stage_data.music)
	if is_host:
		_begin_round(true)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	_disconnect_relay()


# =============================================================================================
# Laço principal
# =============================================================================================
func _physics_process(_delta: float) -> void:
	if _ended:
		return
	if lan and not is_host:
		_client_tick()
		return
	if _remote_paused:
		return
	_gather_inputs()
	world.step(TICK)
	if _ko_pending:
		_ko_pending = false
		_resolve_ko()
	_update_phase(TICK)
	if lan:
		NetworkManager.send_snapshot([world.make_snapshot(), phase, snappedf(round_timer, 0.01), round_number,
				wins[0], wins[1]])


func _process(_delta: float) -> void:
	stage.update_parallax(camera.view_center())
	hud.update_match_state(round_timer, round_number, wins)
	if lan and not is_host and not _ended:
		var stale := Time.get_ticks_msec() - _last_snapshot_ms > int(SNAPSHOT_STALE * 1000.0)
		if stale:
			hud.show_banner("Conexão instável - aguardando o host...")
		elif not _remote_paused:
			hud.hide_banner()


func _local_input() -> Array:
	if pause_menu.is_open or _ended:
		return [Vector2.ZERO, 0]
	return [controls.get_stick(), controls.get_buttons()]


func _gather_inputs() -> void:
	var li := _local_input()
	world.fighters[local_idx].set_input(li[0] as Vector2, int(li[1]))
	if lan:
		world.fighters[1 - local_idx].set_input_dir(_remote_dir, _remote_buttons)
	else:
		ai.update(TICK)


func _client_tick() -> void:
	_input_frame += 1
	var li := _local_input()
	NetworkManager.send_input(_input_frame, InputUtils.quantize(li[0] as Vector2), int(li[1]))


# =============================================================================================
# Fases da partida (host / offline)
# =============================================================================================
func _set_phase(p: int) -> void:
	phase = p
	phase_time = 0.0


func _begin_round(first: bool) -> void:
	round_timer = GameManager.ROUND_TIME
	round_winner = -1
	_count_step = -1
	_round_announced = false
	_victory_done = false
	world.reset_round()
	camera.snap_to_target()
	if ai != null:
		ai.reset()
	_intro_len = INTRO_FIRST if first else INTRO_NEXT
	_set_phase(Phase.INTRO)
	if first:
		hud.show_versus(p1_data, p2_data, 2.4)
		_relay("versus", [])
	EventBus.round_started.emit(round_number)


func _update_phase(dt: float) -> void:
	phase_time += dt
	match phase:
		Phase.INTRO:
			if not _round_announced and phase_time >= _intro_len - 1.1:
				_round_announced = true
				var final := wins[0] == GameManager.ROUNDS_TO_WIN - 1 and wins[1] == GameManager.ROUNDS_TO_WIN - 1
				_announce("ROUND FINAL" if final else "ROUND %d" % round_number, UIKit.GOLD, 0.6, 96, &"whoosh")
			if phase_time >= _intro_len:
				_set_phase(Phase.COUNTDOWN)
		Phase.COUNTDOWN:
			var step := int(phase_time / COUNT_STEP)
			if step != _count_step:
				_count_step = step
				if step < 3:
					_announce(str(3 - step), Color.WHITE, 0.35, 140, StringName("count_%d" % (3 - step)))
				else:
					_announce("GO!", UIKit.FIRE, 0.5, 130, &"go")
					world.set_controls(true)
					_set_phase(Phase.FIGHT)
		Phase.FIGHT:
			round_timer = maxf(0.0, round_timer - dt)
			if round_timer <= 0.0:
				_time_up()
		Phase.ROUND_END:
			if not _victory_done and phase_time >= 1.1:
				_victory_done = true
				if round_winner >= 0:
					world.fighters[round_winner].set_victory()
					var name_w := world.fighters[round_winner].data.display_name.to_upper()
					_announce("%s VENCE!" % name_w, world.fighters[round_winner].data.element_color.lightened(0.3),
							1.1, 84, &"")
				else:
					_announce("EMPATE!", Color.WHITE, 1.1, 96, &"")
			if phase_time >= ROUND_END_TIME:
				if wins[0] >= GameManager.ROUNDS_TO_WIN or wins[1] >= GameManager.ROUNDS_TO_WIN:
					_set_phase(Phase.MATCH_END)
				else:
					round_number += 1
					_begin_round(false)
		Phase.MATCH_END:
			if phase_time >= MATCH_END_TIME:
				_finish_match()


func _on_ko(_loser: int) -> void:
	# resolvido após o tick para detectar nocaute duplo (troca de golpes letal)
	_ko_pending = true


func _resolve_ko() -> void:
	if phase != Phase.FIGHT:
		return
	var h0 := world.fighters[0].health
	var h1 := world.fighters[1].health
	var winner := -1
	if h0 <= 0 and h1 > 0:
		winner = 1
	elif h1 <= 0 and h0 > 0:
		winner = 0
	_end_round(winner, "K.O.!" if winner >= 0 else "DUPLO K.O.!", true)


func _time_up() -> void:
	var h0 := world.fighters[0].health
	var h1 := world.fighters[1].health
	var winner := -1
	if h0 > h1:
		winner = 0
	elif h1 > h0:
		winner = 1
	_end_round(winner, "TEMPO!", false)


func _end_round(winner: int, title_text: String, ko: bool) -> void:
	round_winner = winner
	world.set_controls(false)
	if winner >= 0:
		wins[winner] += 1
	_set_phase(Phase.ROUND_END)
	_announce(title_text, UIKit.DANGER if ko else UIKit.GOLD, 0.9, 130, &"ko" if ko else &"go")
	EventBus.round_ended.emit(winner)
	if ko:
		camera.add_trauma(0.6)
		Engine.time_scale = 0.35
		get_tree().create_timer(0.55, true, false, true).timeout.connect(func() -> void: Engine.time_scale = 1.0)


func _finish_match() -> void:
	if _ended:
		return
	_ended = true
	var winner := 0 if wins[0] > wins[1] else 1
	var result := {
		"winner": winner,
		"lan": lan,
		"p1": String(p1_data.id),
		"p2": String(p2_data.id),
		"wins": [wins[0], wins[1]],
		"stats": [world.fighters[0].stats.duplicate(), world.fighters[1].stats.duplicate()],
		"difficulty": int(GameManager.difficulty),
		"stage": String(stage_data.id),
	}
	GameManager.last_result = result
	if lan:
		NetworkManager.send_event("match_end", [result])
	_go_result()


func _go_result() -> void:
	AudioManager.stop_music(0.8)
	GameManager.change_scene(GameManager.SCENE_RESULT)


func _announce(text: String, color: Color, hold: float, size_px: int, sfx: StringName) -> void:
	hud.announce(text, color, hold, size_px)
	announced.emit(text)
	if sfx != &"":
		AudioManager.play_sfx(sfx, 0.0, 0.0)
	_relay("announce", [text, color.to_html(), hold, size_px, String(sfx)])


# =============================================================================================
# Câmera reagindo aos eventos (host e cliente)
# =============================================================================================
func _on_hit_camera(_a: int, _v: int, _id: StringName, _dmg: int, blocked: bool, _pos: Vector2, heavy: bool) -> void:
	if heavy:
		camera.add_trauma(0.4 if not blocked else 0.2)
	else:
		camera.add_trauma(0.1 if not blocked else 0.05)


func _on_special_camera(player: int) -> void:
	var f := world.fighters[clampi(player, 0, 1)]
	camera.focus_on(f.position + Vector2(0.0, -160.0), CombatWorld.SPECIAL_FREEZE, BattleCamera.ZOOM_MAX)


func _on_special_impact_camera(_pos: Vector2, _player: int) -> void:
	camera.add_trauma(1.0)
	UIKit.vibrate(140)


func _on_clash_camera(_pos: Vector2, _a: int, _b: int, heavy: bool) -> void:
	camera.add_trauma(0.3 if heavy else 0.12)


# =============================================================================================
# Pausa e saída
# =============================================================================================
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ea_pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_toggle_pause()
		NOTIFICATION_APPLICATION_PAUSED:
			if not lan and not _ended:
				_pause()


func _toggle_pause() -> void:
	if _ended:
		return
	if pause_menu.is_open:
		_resume()
	else:
		_pause()


func _pause() -> void:
	if pause_menu.is_open:
		return
	controls.release_all()
	controls.visible = false
	hud.set_pause_visible(false)
	pause_menu.open()
	if not lan:
		get_tree().paused = true


func _resume() -> void:
	get_tree().paused = false
	controls.visible = true
	hud.set_pause_visible(true)
	pause_menu.close()


func _quit_match() -> void:
	_ended = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	if lan and NetworkManager.is_session_active():
		NetworkManager.end_session("%s saiu da partida." % SettingsManager.player_name())
	GameManager.go_main_menu()


func _on_session_ended(reason: String) -> void:
	if _ended or not is_inside_tree():
		return
	_ended = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	world.set_controls(false)
	controls.visible = false
	hud.hide_banner()
	_modal.show_message("CONEXÃO PERDIDA", reason, [
		["LOBBY", func() -> void: GameManager.change_scene(GameManager.SCENE_LAN_LOBBY)],
		["MENU", func() -> void: GameManager.go_main_menu()],
	])


# =============================================================================================
# Rede
# =============================================================================================
func _on_net_message(kind: String, _data: Dictionary) -> void:
	match kind:
		"peer_paused":
			_remote_paused = true
			hud.show_banner("%s saiu do app - aguardando retorno..." % NetworkManager.remote_name)
		"peer_resumed":
			_remote_paused = false
			hud.hide_banner()


func _on_remote_input(frame: int, dir: Vector2i, buttons: int) -> void:
	# pacotes fora de ordem são descartados (canal unreliable_ordered + número de quadro)
	if frame <= _remote_frame and _remote_frame - frame < 100000:
		return
	_remote_frame = frame
	_remote_dir = dir
	_remote_buttons = buttons


func _on_snapshot(snap: Array) -> void:
	if snap.size() < 6:
		return
	_last_snapshot_ms = Time.get_ticks_msec()
	world.apply_snapshot(snap[0] as Array)
	phase = int(snap[1])
	round_timer = float(snap[2])
	round_number = int(snap[3])
	wins[0] = int(snap[4])
	wins[1] = int(snap[5])


## Host: retransmite os eventos de combate do EventBus para o cliente (canal confiável).
func _connect_relay() -> void:
	_relay_links = [
		[EventBus.hit_landed, func(a: int, v: int, id: StringName, dmg: int, blocked: bool, pos: Vector2, heavy: bool) -> void:
			_relay("hit", [a, v, String(id), dmg, blocked, pos, heavy])],
		[EventBus.projectile_launched, func(o: int, id: StringName, pos: Vector2) -> void:
			_relay("plaunch", [o, String(id), pos])],
		[EventBus.projectile_clash, func(pos: Vector2, a: int, b: int, heavy: bool) -> void:
			_relay("clash", [pos, a, b, heavy])],
		[EventBus.projectile_impact, func(pos: Vector2, o: int, strong: bool, blocked: bool) -> void:
			_relay("pimpact", [pos, o, strong, blocked])],
		[EventBus.special_started, func(p: int) -> void: _relay("sstart", [p])],
		[EventBus.special_meteor_spawned, func(p: int) -> void: _relay("smeteor", [p])],
		[EventBus.special_impact, func(pos: Vector2, p: int) -> void: _relay("simpact", [pos, p])],
		[EventBus.fighter_ko, func(p: int) -> void: _relay("ko", [p])],
		[EventBus.action_denied, func(p: int, reason: String) -> void: _relay("denied", [p, reason])],
	]
	for link in _relay_links:
		(link[0] as Signal).connect(link[1] as Callable)


func _disconnect_relay() -> void:
	for link in _relay_links:
		var sig := link[0] as Signal
		var cb := link[1] as Callable
		if sig.is_connected(cb):
			sig.disconnect(cb)
	_relay_links.clear()


func _relay(kind: String, data: Array) -> void:
	if lan and is_host and is_inside_tree():
		NetworkManager.send_event(kind, data)


## Cliente: reproduz os eventos do host (VFX/SFX/câmera/HUD) via EventBus.
func _on_game_event(kind: String, d: Array) -> void:
	match kind:
		"hit":
			if d.size() >= 7:
				EventBus.hit_landed.emit(int(d[0]), int(d[1]), StringName(String(d[2])), int(d[3]), bool(d[4]),
						d[5] as Vector2, bool(d[6]))
		"plaunch":
			if d.size() >= 3:
				EventBus.projectile_launched.emit(int(d[0]), StringName(String(d[1])), d[2] as Vector2)
		"clash":
			if d.size() >= 4:
				EventBus.projectile_clash.emit(d[0] as Vector2, int(d[1]), int(d[2]), bool(d[3]))
		"pimpact":
			if d.size() >= 4:
				EventBus.projectile_impact.emit(d[0] as Vector2, int(d[1]), bool(d[2]), bool(d[3]))
		"sstart":
			if d.size() >= 1:
				EventBus.special_started.emit(int(d[0]))
		"smeteor":
			if d.size() >= 1:
				EventBus.special_meteor_spawned.emit(int(d[0]))
		"simpact":
			if d.size() >= 2:
				EventBus.special_impact.emit(d[0] as Vector2, int(d[1]))
		"ko":
			if d.size() >= 1:
				EventBus.fighter_ko.emit(int(d[0]))
		"denied":
			if d.size() >= 2:
				EventBus.action_denied.emit(int(d[0]), String(d[1]))
		"announce":
			if d.size() >= 5:
				hud.announce(String(d[0]), Color.html(String(d[1])), float(d[2]), int(d[3]))
				announced.emit(String(d[0]))
				if String(d[4]) != "":
					AudioManager.play_sfx(StringName(String(d[4])), 0.0, 0.0)
		"versus":
			hud.show_versus(p1_data, p2_data, 2.4)
		"match_end":
			if d.size() >= 1 and d[0] is Dictionary:
				_ended = true
				GameManager.last_result = d[0] as Dictionary
				_go_result()
