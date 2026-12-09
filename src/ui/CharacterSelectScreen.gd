extends ScreenBase
## Seleção de lutador. VS CPU: a CPU usa o outro elemento. LAN: cada jogador escolhe o seu,
## as escolhas são sincronizadas ("pick") e o host avança quando os dois confirmam.

var _fighters: Array[FighterData] = []
var _cards: Array[PanelContainer] = []
var _tags: Array[Label] = []
var _selected: int = 0
var _ready_local: bool = false
var _remote_pick: StringName = &""
var _remote_ready: bool = false
var _status: Label
var _confirm: Button
var _t: float = 0.0
var _previews: Array[AnimatedSprite2D] = []


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.5)
	AudioManager.play_music(&"menu_theme")
	add_back_button(_go_back)
	_fighters = ContentRegistry.fighters()

	var col := UIKit.vbox(14)
	safe.add_child(col)
	col.add_child(UIKit.title("ESCOLHA SEU LUTADOR", 48))
	var row := UIKit.hbox(40)
	col.add_child(row)
	for i in _fighters.size():
		row.add_child(_make_card(i))
	_status = UIKit.label("", 24, UIKit.TEXT_DIM)
	col.add_child(_status)
	_confirm = UIKit.button("CONFIRMAR", Vector2(380, 80), UIKit.FIRE)
	_confirm.pressed.connect(_on_confirm)
	col.add_child(_confirm)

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


func _make_card(i: int) -> Control:
	var f := _fighters[i]
	var holder := UIKit.vbox(6)
	var tag := UIKit.label("", 22, UIKit.GOLD)
	tag.custom_minimum_size = Vector2(0, 30)
	holder.add_child(tag)
	_tags.append(tag)

	var card := UIKit.panel(Vector2(470, 440))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(func(ev: InputEvent) -> void:
		var tap := (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) \
				or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed)
		if tap and not _ready_local:
			_select(i))
	holder.add_child(card)
	_cards.append(card)

	var v := UIKit.vbox(4)
	card.add_child(v)
	var art_box := Control.new()
	art_box.custom_minimum_size = Vector2(420, 250)
	art_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art_box)
	var art := UIKit.texture_rect(f.full_art.resource_path if f.full_art != null else "res://icon.png", Vector2(250, 250))
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color(1, 1, 1, 0.35)
	art_box.add_child(art)
	var preview := AnimatedSprite2D.new()
	preview.sprite_frames = f.sprite_frames
	preview.animation = &"idle"
	preview.position = Vector2(210, 250) + (Vector2(128, 128) - f.sprite_origin) * 1.0
	preview.flip_h = i == 1
	preview.play(&"idle")
	art_box.add_child(preview)
	_previews.append(preview)

	var name_l := UIKit.label(f.display_name.to_upper(), 40, f.element_color.lightened(0.2))
	v.add_child(name_l)
	v.add_child(UIKit.label("Elemento: %s" % f.element_name, 22, UIKit.TEXT_DIM))
	var powers := UIKit.label(" | ".join(f.power_list), 18, UIKit.TEXT)
	powers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	powers.custom_minimum_size = Vector2(430, 48)
	v.add_child(powers)
	return holder


func _select(i: int) -> void:
	if i == _selected:
		return
	_selected = i
	AudioManager.play_sfx(&"ui_click", -3.0)
	_previews[i].play(&"victory")
	_send_pick()
	_refresh()


func _refresh() -> void:
	for i in _cards.size():
		var f := _fighters[i]
		var sel := i == _selected
		var sb := UIKit.box(Color(0.1, 0.05, 0.14, 0.94) if not sel else Color(f.element_color.r * 0.25,
				f.element_color.g * 0.15, f.element_color.b * 0.25, 0.96),
				f.element_color if sel else Color(0.4, 0.35, 0.45), 5 if sel else 2, 22, 16 if sel else 8)
		_cards[i].add_theme_stylebox_override("panel", sb)
		var tag := ""
		if sel:
			tag = "VOCÊ" + (" (PRONTO)" if _ready_local else "")
		if GameManager.is_lan() and _remote_pick == f.id:
			var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "ADVERSÁRIO"
			var rt := rn.to_upper() + (" (PRONTO)" if _remote_ready else "")
			tag = rt if tag == "" else tag + "  +  " + rt
		elif not GameManager.is_lan() and not sel:
			tag = "CPU (%s)" % GameManager.difficulty_name().to_upper()
		_tags[i].text = tag
	if GameManager.is_lan():
		if _ready_local and not _remote_ready:
			_status.text = "Aguardando %s confirmar..." % NetworkManager.remote_name
		elif _remote_pick == &"":
			_status.text = "%s está escolhendo..." % NetworkManager.remote_name
		else:
			_status.text = "Toque em um lutador e confirme."
		_confirm.text = "CANCELAR" if _ready_local else "CONFIRMAR"
	else:
		_status.text = "Modo VS CPU - dificuldade %s" % GameManager.difficulty_name()


func _process(delta: float) -> void:
	_t += delta
	for i in _cards.size():
		var c := _cards[i]
		c.pivot_offset = c.size * 0.5
		var target := 1.04 + 0.01 * sin(_t * 4.0) if i == _selected else 0.96
		c.scale = c.scale.lerp(Vector2.ONE * target, 1.0 - exp(-10.0 * delta))
	for p in _previews:
		if p.animation == &"victory" and not p.is_playing():
			p.play(&"idle")


func _on_confirm() -> void:
	if not GameManager.is_lan():
		AudioManager.play_sfx(&"ui_confirm", -2.0)
		GameManager.p1_fighter = _fighters[_selected].id
		GameManager.p2_fighter = ContentRegistry.default_opponent(GameManager.p1_fighter)
		GameManager.change_scene(GameManager.SCENE_STAGE_VOTE)
		return
	_ready_local = not _ready_local
	AudioManager.play_sfx(&"ui_confirm" if _ready_local else &"ui_back", -2.0)
	_send_pick()
	_refresh()
	_try_advance()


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
