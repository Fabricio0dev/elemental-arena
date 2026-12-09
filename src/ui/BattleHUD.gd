class_name BattleHUD
extends CanvasLayer
## HUD da luta: barras de vida (rastro atrasado, vermelho pulsante <= 50), barras de energia
## (marcador 50, aura em 100), retratos, rounds vencidos, cronômetro, contador de combo,
## indicador "ESPECIAL PRONTO!", botão de pausa, anúncios (3-2-1-GO!, K.O.) e intro "VS".

signal pause_pressed

var world: CombatWorld
var local_player: int = 0

var _safe: SafeArea
var _root: Control
var _health: Array[HealthBar] = []
var _energy: Array[EnergyBar] = []
var _names: Array[Label] = []
var _portraits: Array[TextureRect] = []
var _pips: Array[Array] = []
var _special: Array[Label] = []
var _combo: Array[Label] = []
var _combo_value: Array[int] = [0, 0]
var _combo_timer: Array[float] = [0.0, 0.0]
var _timer_label: Label
var _round_label: Label
var _pause_btn: TextureButton
var _announcer: Label
var _announce_tween: Tween
var _banner: Label
var _hint: Label
var _hint_tween: Tween
var _versus: Control
var _t: float = 0.0


func _init() -> void:
	layer = 10


func setup(p_world: CombatWorld, p_local: int) -> void:
	world = p_world
	local_player = p_local
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_safe = SafeArea.new()
	_safe.margin_horizontal = 10
	_safe.margin_vertical = 10
	_root.add_child(_safe)
	var top := Control.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(top)
	top.resized.connect(func() -> void: _layout(top))

	for i in 2:
		var f := world.fighters[i]
		var portrait := TextureRect.new()
		portrait.texture = f.data.portrait
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		portrait.flip_h = i == 1
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(portrait)
		_portraits.append(portrait)

		var hb := HealthBar.new()
		hb.mirrored = i == 1
		hb.max_value = float(f.data.max_health)
		hb.element_color = f.data.element_color
		hb.set_value(float(f.health), true)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(hb)
		_health.append(hb)

		var eb := EnergyBar.new()
		eb.mirrored = i == 1
		eb.max_value = f.data.max_energy
		eb.element_color = f.data.element_color
		eb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(eb)
		_energy.append(eb)

		var who := ""
		if GameManager.is_lan():
			who = "  (VOCÊ)" if i == local_player else ""
		elif i == 1:
			who = "  (CPU)"
		var nl := UIKit.label(f.data.display_name.to_upper() + who, 24, f.data.element_color.lightened(0.35),
				HORIZONTAL_ALIGNMENT_RIGHT if i == 1 else HORIZONTAL_ALIGNMENT_LEFT)
		top.add_child(nl)
		_names.append(nl)

		var pips: Array = []
		for k in GameManager.ROUNDS_TO_WIN:
			var pip := ColorRect.new()
			pip.size = Vector2(18, 18)
			pip.color = Color(0.2, 0.2, 0.25, 0.9)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			top.add_child(pip)
			pips.append(pip)
		_pips.append(pips)

		var sp := UIKit.label("ESPECIAL PRONTO!", 22, Color(1.0, 0.9, 0.4),
				HORIZONTAL_ALIGNMENT_RIGHT if i == 1 else HORIZONTAL_ALIGNMENT_LEFT)
		sp.visible = false
		top.add_child(sp)
		_special.append(sp)

		var cl := UIKit.label("", 54, f.data.element_color.lightened(0.4))
		cl.add_theme_constant_override("outline_size", 10)
		cl.modulate.a = 0.0
		top.add_child(cl)
		_combo.append(cl)

	_timer_label = UIKit.label("99", 52, Color.WHITE)
	_timer_label.add_theme_constant_override("outline_size", 10)
	top.add_child(_timer_label)
	_round_label = UIKit.label("ROUND 1", 18, UIKit.GOLD)
	top.add_child(_round_label)

	_pause_btn = TextureButton.new()
	_pause_btn.texture_normal = load("res://assets/sprites/ui/pause.png") as Texture2D
	_pause_btn.ignore_texture_size = true
	_pause_btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_pause_btn.size = Vector2(64, 64)
	_pause_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.add_press_feedback(_pause_btn)
	_pause_btn.pressed.connect(func() -> void: pause_pressed.emit())
	top.add_child(_pause_btn)

	_announcer = UIKit.label("", 110, UIKit.GOLD)
	_announcer.add_theme_constant_override("outline_size", 16)
	_announcer.add_theme_color_override("font_outline_color", Color(0.3, 0.04, 0.0, 1.0))
	_announcer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_announcer.modulate.a = 0.0
	_root.add_child(_announcer)

	_banner = UIKit.label("", 30, Color.WHITE)
	_banner.visible = false
	_root.add_child(_banner)
	ScreenBase.pin_bottom(_banner, 420.0, 50.0)
	var banner_bg := StyleBoxFlat.new()
	banner_bg.bg_color = Color(0, 0, 0, 0.6)
	_banner.add_theme_stylebox_override("normal", banner_bg)

	_hint = UIKit.label("", 24, Color(1.0, 0.6, 0.5))
	_hint.modulate.a = 0.0
	_root.add_child(_hint)
	ScreenBase.pin_bottom(_hint, 300.0, 36.0)

	EventBus.action_denied.connect(_on_action_denied)
	EventBus.hit_landed.connect(_on_hit_landed)


func _layout(top: Control) -> void:
	var w := top.size.x
	var half := w * 0.5
	var bar_w := maxf(200.0, half - 96.0 - 60.0)
	for i in 2:
		var left := i == 0
		var px := 0.0 if left else w - 84.0
		_portraits[i].position = Vector2(px, 0)
		_portraits[i].size = Vector2(84, 84)
		var bx := 96.0 if left else w - 96.0 - bar_w
		_health[i].position = Vector2(bx, 28)
		_health[i].size = Vector2(bar_w, 34)
		var ew := bar_w * 0.72
		_energy[i].position = Vector2(bx if left else bx + bar_w - ew, 68)
		_energy[i].size = Vector2(ew, 16)
		_names[i].position = Vector2(bx, -2)
		_names[i].size = Vector2(bar_w, 28)
		for k in _pips[i].size():
			var pip := _pips[i][k] as ColorRect
			# P1: após a barra de energia (à direita); P2: antes dela (à esquerda)
			var off := float(k) * 24.0
			pip.position = Vector2(bx + bar_w - 18.0 - off if left else bx + off, 70)
		_special[i].position = Vector2(bx, 88)
		_special[i].size = Vector2(bar_w, 30)
		_combo[i].size = Vector2(320, 70)
		_combo[i].position = Vector2(40.0 if left else w - 360.0, 190)
		_combo[i].pivot_offset = _combo[i].size * 0.5
	_timer_label.position = Vector2(half - 60.0, 0)
	_timer_label.size = Vector2(120, 60)
	_round_label.position = Vector2(half - 60.0, 54)
	_round_label.size = Vector2(120, 22)
	_pause_btn.position = Vector2(half - 32.0, 82)
	_pause_btn.pivot_offset = _pause_btn.size * 0.5


func _process(delta: float) -> void:
	if world == null:
		return
	_t += delta
	for i in 2:
		var f := world.fighters[i]
		if absf(_health[i].value - float(f.health)) > 0.01:
			_health[i].set_value(float(f.health))
		_energy[i].set_value(f.energy)
		var sp_ready := f.special_conditions_met()
		_special[i].visible = sp_ready
		if sp_ready:
			_special[i].modulate.a = 0.6 + 0.4 * sin(_t * 8.0)
			_special[i].scale = Vector2.ONE * (1.0 + 0.04 * sin(_t * 8.0))
		# combo: contagem do adversário atingido aparece do lado do atacante
		var hits := world.fighters[1 - i].combo_taken
		if hits >= 2 and hits != _combo_value[i]:
			_combo_value[i] = hits
			_combo_timer[i] = 1.3
			_combo[i].text = "%d HITS" % hits
			_combo[i].modulate.a = 1.0
			_combo[i].scale = Vector2.ONE * 1.4
		if _combo_timer[i] > 0.0:
			_combo_timer[i] -= delta
			_combo[i].scale = _combo[i].scale.lerp(Vector2.ONE, 1.0 - exp(-12.0 * delta))
			if _combo_timer[i] <= 0.4:
				_combo[i].modulate.a = maxf(0.0, _combo_timer[i] / 0.4)
		if hits == 0:
			_combo_value[i] = 0


func update_match_state(timer: float, round_number: int, wins: Array[int]) -> void:
	_timer_label.text = str(clampi(int(ceil(timer)), 0, 99))
	_timer_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3) if timer <= 10.0 else Color.WHITE)
	_round_label.text = "ROUND %d" % round_number
	for i in 2:
		for k in _pips[i].size():
			var pip := _pips[i][k] as ColorRect
			pip.color = UIKit.GOLD if k < wins[i] else Color(0.2, 0.2, 0.25, 0.9)


func set_pause_visible(v: bool) -> void:
	_pause_btn.visible = v


## Anúncio central animado (ROUND 1, 3, 2, 1, GO!, K.O., TEMPO!, VITÓRIA).
func announce(text: String, color: Color = UIKit.GOLD, hold: float = 0.6, size_px: int = 110) -> void:
	_announcer.text = text
	_announcer.add_theme_color_override("font_color", color)
	_announcer.add_theme_font_size_override("font_size", size_px)
	_announcer.pivot_offset = _announcer.size * 0.5
	if _announce_tween != null:
		_announce_tween.kill()
	_announcer.scale = Vector2.ONE * 1.8
	_announcer.modulate.a = 0.0
	_announce_tween = create_tween()
	_announce_tween.set_parallel(true)
	_announce_tween.tween_property(_announcer, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_announce_tween.tween_property(_announcer, "modulate:a", 1.0, 0.12)
	_announce_tween.chain().tween_interval(hold)
	_announce_tween.chain().tween_property(_announcer, "modulate:a", 0.0, 0.2)


func show_banner(text: String) -> void:
	_banner.text = text
	_banner.visible = true


func hide_banner() -> void:
	_banner.visible = false


func _on_action_denied(player: int, reason: String) -> void:
	if player != local_player:
		return
	var msg := ""
	match reason:
		"energy":
			msg = "Energia insuficiente (Magia Forte custa 50)"
		"cooldown":
			msg = "Magia Fraca recarregando..."
		"special":
			msg = "Especial: vida <= 50 e energia 100"
	if msg.is_empty():
		return
	_hint.text = msg
	if _hint_tween != null:
		_hint_tween.kill()
	_hint.modulate.a = 1.0
	_hint_tween = create_tween()
	_hint_tween.tween_interval(1.0)
	_hint_tween.tween_property(_hint, "modulate:a", 0.0, 0.3)


func _on_hit_landed(_attacker: int, victim: int, _attack_id: StringName, _damage: int, blocked: bool,
		_pos: Vector2, heavy: bool) -> void:
	if victim == local_player and not blocked:
		UIKit.vibrate(60 if heavy else 25)


## Introdução "VERSUS" com as artes dos lutadores deslizando.
func show_versus(p1: FighterData, p2: FighterData, duration: float = 2.4) -> void:
	if _versus != null:
		_versus.queue_free()
	_versus = Control.new()
	_versus.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_versus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_versus)
	var vsize := _root.get_viewport_rect().size
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.55)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_versus.add_child(veil)
	var arts: Array[TextureRect] = []
	for i in 2:
		var d := p1 if i == 0 else p2
		var art := TextureRect.new()
		art.texture = d.full_art
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.size = Vector2(560, 560)
		art.flip_h = i == 1
		art.position = Vector2(-600.0 if i == 0 else vsize.x + 40.0, vsize.y * 0.5 - 300.0)
		_versus.add_child(art)
		arts.append(art)
		var nl := UIKit.label(d.display_name.to_upper(), 56, d.element_color.lightened(0.3))
		nl.add_theme_constant_override("outline_size", 12)
		nl.size = Vector2(560, 70)
		nl.position = Vector2(vsize.x * 0.25 - 280.0 if i == 0 else vsize.x * 0.75 - 280.0, vsize.y - 150.0)
		_versus.add_child(nl)
	var vs := TextureRect.new()
	vs.texture = load("res://assets/sprites/ui/vs.png") as Texture2D
	vs.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vs.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vs.size = Vector2(300, 300)
	vs.position = vsize * 0.5 - vs.size * 0.5
	vs.pivot_offset = vs.size * 0.5
	vs.scale = Vector2.ONE * 3.0
	vs.modulate.a = 0.0
	_versus.add_child(vs)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(arts[0], "position:x", vsize.x * 0.25 - 280.0, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(arts[1], "position:x", vsize.x * 0.75 - 280.0, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(vs, "scale", Vector2.ONE, 0.35).set_delay(0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(vs, "modulate:a", 1.0, 0.2).set_delay(0.35)
	tw.chain().tween_interval(maxf(0.2, duration - 1.0))
	tw.chain().tween_property(_versus, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(_versus):
			_versus.queue_free()
			_versus = null)
	AudioManager.play_sfx(&"whoosh", 0.0, 0.0)
