extends ScreenBase
## Seleção de lutador (layout responsivo em 3 zonas).
## VS CPU: o jogador escolhe, toca em CONFIRMAR LUTADOR e a CPU usa o outro elemento.
## LAN: cada jogador escolhe e confirma o seu; as escolhas são sincronizadas ("pick") e o host
## avança os dois aparelhos para a votação de cenário quando ambos confirmam.

const CARD_WIDTH := 450.0
const ART_HEIGHT := 180.0
const CARD_GAP := 56

## Botão primário da barra de ação (público para os testes de layout/fluxo).
var confirm_button: Button
var change_button: Button

var _fighters: Array[FighterData] = []
var _cards: Array[PanelContainer] = []
var _tags: Array[Label] = []
var _previews: Array[AnimatedSprite2D] = []
var _selected: int = 0
var _confirmed: bool = false
var _ready_local: bool = false
var _remote_pick: StringName = &""
var _remote_ready: bool = false


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.5)
	AudioManager.play_music(&"menu_theme")
	_fighters = ContentRegistry.fighters()

	var subtitle := ""
	if GameManager.is_lan():
		var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "Adversário"
		subtitle = "WI-FI LOCAL\nvs %s" % rn
	else:
		subtitle = "VS CPU\n%s" % GameManager.difficulty_name().to_upper()
	build_layout("ESCOLHA SEU LUTADOR", subtitle, _go_back)

	var row := UIKit.hbox(CARD_GAP, BoxContainer.ALIGNMENT_CENTER)
	for i in _fighters.size():
		row.add_child(_make_card(i))
	add_content(row)

	confirm_button = UIKit.primary_button("CONFIRMAR LUTADOR")
	confirm_button.pressed.connect(_on_confirm)
	set_primary_action(confirm_button)
	change_button = UIKit.button("ALTERAR", Vector2(170, 56))
	change_button.add_theme_font_size_override("font_size", 22)
	change_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	change_button.pressed.connect(_on_change)
	change_button.visible = false
	action_extra.add_child(change_button)

	if GameManager.is_lan():
		watch_lan_session()
		NetworkManager.message_received.connect(_on_message)
		var current := GameManager.p1_fighter if GameManager.local_player == 0 else GameManager.p2_fighter
		_selected = maxi(0, ContentRegistry.fighter_index(current))
		if NetworkManager.lobby_state.has("pick"):
			_on_message("pick", NetworkManager.lobby_state["pick"] as Dictionary)
		_send_pick()
	else:
		_selected = maxi(0, ContentRegistry.fighter_index(GameManager.p1_fighter))
	_refresh()


# ---------------------------------------------------------------------------------------------
# Cards
# ---------------------------------------------------------------------------------------------
func _make_card(i: int) -> PanelContainer:
	var f := _fighters[i]
	var card := UIKit.panel(Vector2(CARD_WIDTH, 0))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_card_input.bind(i))
	_cards.append(card)

	var v := UIKit.vbox(4, BoxContainer.ALIGNMENT_BEGIN)
	card.add_child(v)

	# cabeçalho do card: quem está com este lutador (VOCÊ / CPU / adversário)
	var tag := UIKit.label("", 22, UIKit.GOLD)
	tag.custom_minimum_size = Vector2(0, 30)
	v.add_child(tag)
	_tags.append(tag)

	# ilustração + sprite animado com altura controlada
	var art_box := Control.new()
	art_box.custom_minimum_size = Vector2(CARD_WIDTH - 44.0, ART_HEIGHT)
	art_box.clip_contents = true
	art_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art_box)
	var art := UIKit.texture_rect(f.full_art.resource_path if f.full_art != null else "res://icon.png", Vector2.ZERO)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color(1, 1, 1, 0.32)
	art_box.add_child(art)
	var preview := AnimatedSprite2D.new()
	preview.sprite_frames = f.sprite_frames
	preview.centered = false
	var frame_size := Vector2(224.0, 256.0)
	if f.sprite_frames != null and f.sprite_frames.has_animation(&"idle"):
		var tex := f.sprite_frames.get_frame_texture(&"idle", 0)
		if tex != null:
			frame_size = tex.get_size()
	preview.flip_h = i == 1
	preview.offset = Vector2(-(frame_size.x - f.sprite_origin.x) if preview.flip_h else -f.sprite_origin.x,
			-f.sprite_origin.y)
	preview.scale = Vector2.ONE * minf(1.0, (ART_HEIGHT - 8.0) / maxf(f.sprite_origin.y, 1.0))
	art_box.add_child(preview)
	preview.play(&"idle")
	_previews.append(preview)
	art_box.resized.connect(func() -> void:
		preview.position = Vector2(art_box.size.x * 0.5, art_box.size.y - 4.0))

	# nome + elemento
	v.add_child(UIKit.label(f.display_name.to_upper(), 34, f.element_color.lightened(0.25)))
	v.add_child(UIKit.label("Elemento: %s" % f.element_name, 20, f.element_color_secondary))

	# golpes em tabela compacta: botão | golpe | dano | energia
	var grid := GridContainer.new()
	grid.columns = 4
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	for h in ["BOTÃO", "GOLPE", "DANO", "ENERGIA"]:
		grid.add_child(_cell(String(h), 13, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT if h == "GOLPE" else HORIZONTAL_ALIGNMENT_CENTER))
	var moves := [["D", f.punch], ["A", f.kick], ["B", f.weak_magic], ["C", f.strong_magic], ["C+B", f.special]]
	for m in moves:
		var atk := m[1] as AttackData
		if atk == null:
			continue
		grid.add_child(_cell(String(m[0]), 16, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		grid.add_child(_cell(atk.display_name, 16, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		grid.add_child(_cell(str(atk.damage), 16, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		grid.add_child(_cell(str(int(atk.energy_cost)) if atk.energy_cost > 0.0 else "-", 16, UIKit.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_CENTER))
	var grid_center := CenterContainer.new()
	grid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_center.add_child(grid)
	v.add_child(grid_center)
	v.add_child(UIKit.label("Especial: vida 50 ou menos e energia 100", 14, UIKit.TEXT_DIM))
	return card


func _cell(text: String, size_px: int, color: Color, align: HorizontalAlignment) -> Label:
	var l := UIKit.label(text, size_px, color, align)
	l.add_theme_constant_override("outline_size", 3)
	return l


func _on_card_input(ev: InputEvent, i: int) -> void:
	var tap := (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) \
			or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed)
	if tap:
		select_fighter(i)


## Seleciona o lutador `i` (toque no card). Ignorado depois de confirmar.
func select_fighter(i: int) -> void:
	if _confirmed or _ready_local or i < 0 or i >= _fighters.size():
		return
	if i == _selected:
		return
	_selected = i
	AudioManager.play_sfx(&"ui_click", -3.0)
	_previews[i].play(&"victory")
	_send_pick()
	_refresh()


func selected_fighter() -> StringName:
	return _fighters[_selected].id


func _refresh() -> void:
	for i in _cards.size():
		var f := _fighters[i]
		var sel := i == _selected
		var sb: StyleBoxFlat
		if sel:
			sb = UIKit.box(Color(f.element_color.r * 0.26, f.element_color.g * 0.16, f.element_color.b * 0.26, 0.97),
					f.element_color, 5, 22, 18)
			sb.shadow_color = Color(f.element_color_secondary.r, f.element_color_secondary.g,
					f.element_color_secondary.b, 0.55)
		else:
			sb = UIKit.box(Color(0.09, 0.05, 0.13, 0.92), Color(0.4, 0.35, 0.45), 2, 22, 8)
		_cards[i].add_theme_stylebox_override("panel", sb)
		var tag := ""
		if sel:
			tag = "VOCÊ (P%d)" % (GameManager.local_player + 1)
			if _ready_local or _confirmed:
				tag += " - PRONTO"
		if GameManager.is_lan() and _remote_pick == f.id:
			var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "ADVERSÁRIO"
			var rt := rn.to_upper() + (" - PRONTO" if _remote_ready else "")
			tag = rt if tag == "" else tag + "  +  " + rt
		elif not GameManager.is_lan() and not sel:
			tag = "CPU (%s) - P2" % GameManager.difficulty_name().to_upper()
		_tags[i].text = tag

	UIKit.style_primary(confirm_button, _fighters[_selected].element_color)
	if GameManager.is_lan():
		var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "Adversário"
		if _ready_local:
			confirm_button.text = "AGUARDANDO ADVERSÁRIO..." if not _remote_ready else "SINCRONIZANDO..."
			confirm_button.disabled = true
			action_status.text = "%s confirmado." % _fighters[_selected].display_name
		else:
			confirm_button.text = "CONFIRMAR LUTADOR"
			confirm_button.disabled = false
			if _remote_ready:
				action_status.text = "%s já confirmou!" % rn
			elif _remote_pick == &"":
				action_status.text = "%s está escolhendo..." % rn
			else:
				action_status.text = "Toque em um lutador e confirme."
		change_button.visible = _ready_local and not _remote_ready
	else:
		confirm_button.text = "CONFIRMAR LUTADOR"
		confirm_button.disabled = _confirmed
		action_status.text = "Modo VS CPU - dificuldade %s" % GameManager.difficulty_name()
		change_button.visible = false
	UIKit.set_pulse(confirm_button, not confirm_button.disabled)


func _process(delta: float) -> void:
	for i in _cards.size():
		var c := _cards[i]
		c.pivot_offset = c.size * 0.5
		var target := 1.03 if i == _selected else 0.97
		c.scale = c.scale.lerp(Vector2.ONE * target, 1.0 - exp(-12.0 * delta))
	for p in _previews:
		if p.animation == &"victory" and not p.is_playing():
			p.play(&"idle")


# ---------------------------------------------------------------------------------------------
# Confirmação
# ---------------------------------------------------------------------------------------------
func _on_confirm() -> void:
	if _confirmed or _ready_local:
		return
	AudioManager.play_sfx(&"ui_confirm", -2.0)
	UIKit.vibrate(25)
	if not GameManager.is_lan():
		_confirmed = true
		GameManager.p1_fighter = _fighters[_selected].id
		GameManager.p2_fighter = ContentRegistry.default_opponent(GameManager.p1_fighter)
		_refresh()
		action_status.text = "%s confirmado! CPU: %s" % [_fighters[_selected].display_name,
				ContentRegistry.get_fighter(GameManager.p2_fighter).display_name]
		GameManager.change_scene(GameManager.SCENE_STAGE_VOTE)
		return
	_ready_local = true
	_send_pick()
	_refresh()
	_try_advance()


func _on_change() -> void:
	if not _ready_local or _remote_ready:
		return
	_ready_local = false
	AudioManager.play_sfx(&"ui_back", -2.0)
	_send_pick()
	_refresh()


func _send_pick() -> void:
	if GameManager.is_lan():
		NetworkManager.send_msg("pick", {"fighter": String(_fighters[_selected].id), "ready": _ready_local})


func _on_message(kind: String, data: Dictionary) -> void:
	match kind:
		"pick":
			_remote_pick = StringName(String(data.get("fighter", "")))
			if ContentRegistry.get_fighter(_remote_pick) == null:
				_remote_pick = &""
			_remote_ready = bool(data.get("ready", false)) and _remote_pick != &""
			_refresh()
			_try_advance()
		"to_stage_vote":
			GameManager.p1_fighter = StringName(String(data.get("p1", "fabricio")))
			GameManager.p2_fighter = StringName(String(data.get("p2", "fabio")))
			_leave_to_vote()
		"hello":
			_send_pick()
			_refresh()


func _try_advance() -> void:
	if not NetworkManager.is_host or not _ready_local or not _remote_ready:
		return
	GameManager.p1_fighter = _fighters[_selected].id
	GameManager.p2_fighter = _remote_pick
	NetworkManager.send_msg("to_stage_vote", {"p1": String(GameManager.p1_fighter), "p2": String(GameManager.p2_fighter)})
	_leave_to_vote()


func _leave_to_vote() -> void:
	if _confirmed:
		return
	_confirmed = true
	confirm_button.disabled = true
	UIKit.set_pulse(confirm_button, false)
	NetworkManager.lobby_state.erase("pick")
	NetworkManager.lobby_state.erase("to_stage_vote")
	GameManager.change_scene(GameManager.SCENE_STAGE_VOTE)


func _go_back() -> void:
	if GameManager.is_lan():
		NetworkManager.end_session("%s saiu da seleção." % SettingsManager.player_name())
		GameManager.change_scene(GameManager.SCENE_LAN_LOBBY)
	else:
		GameManager.change_scene(GameManager.SCENE_MODE_SELECT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
