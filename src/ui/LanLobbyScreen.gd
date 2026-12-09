extends ScreenBase
## Lobby Wi-Fi local: lista de jogadores descobertos por broadcast UDP, convite com contagem
## regressiva de 20 s (Aceitar/Recusar), conexão direta por IP e tratamento de erros de rede.

var _list: VBoxContainer
var _empty_label: Label
var _ip_edit: LineEdit
var _my_info: Label
var _invite_modal: Modal
var _invite_countdown: Label
var _invite_mode: String = ""
var _t: float = 0.0


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.55)
	AudioManager.play_music(&"menu_theme")
	if NetworkManager.is_session_active():
		NetworkManager.end_session("Voltou ao lobby")
	add_back_button(_leave)

	var col := UIKit.vbox(16)
	safe.add_child(col)
	col.add_child(UIKit.title("WI-FI LOCAL", 50))

	var row := UIKit.hbox(28)
	col.add_child(row)

	# --- jogadores encontrados ---
	var left := UIKit.panel(Vector2(640, 470))
	row.add_child(left)
	var lcol := UIKit.vbox(12, BoxContainer.ALIGNMENT_BEGIN)
	left.add_child(lcol)
	lcol.add_child(UIKit.label("JOGADORES NA REDE", 30, UIKit.GOLD))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(590, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lcol.add_child(scroll)
	_list = UIKit.vbox(10, BoxContainer.ALIGNMENT_BEGIN)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_empty_label = UIKit.label("Procurando jogadores", 24, UIKit.TEXT_DIM)
	_empty_label.custom_minimum_size = Vector2(580, 120)
	_list.add_child(_empty_label)

	# --- este aparelho / IP direto ---
	var right := UIKit.panel(Vector2(500, 470))
	row.add_child(right)
	var rcol := UIKit.vbox(14, BoxContainer.ALIGNMENT_BEGIN)
	right.add_child(rcol)
	rcol.add_child(UIKit.label("SEU APARELHO", 30, UIKit.GOLD))
	_my_info = UIKit.label("", 22, UIKit.TEXT)
	_my_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_my_info.custom_minimum_size = Vector2(450, 90)
	rcol.add_child(_my_info)
	rcol.add_child(UIKit.label("CONEXÃO DIRETA POR IP", 24, UIKit.ICE))
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Ex.: 192.168.0.15"
	_ip_edit.custom_minimum_size = Vector2(440, 60)
	_ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_ip_edit.max_length = 15
	_ip_edit.text_submitted.connect(func(_t2: String) -> void: _invite_ip())
	rcol.add_child(_ip_edit)
	var ip_btn := UIKit.button("CONVIDAR POR IP", Vector2(440, 66), UIKit.ICE)
	ip_btn.pressed.connect(_invite_ip)
	rcol.add_child(ip_btn)
	var help := UIKit.label("Os dois aparelhos precisam estar na mesma rede Wi-Fi ou hotspot. "
			+ "Quem convida hospeda a partida.", 18, UIKit.TEXT_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(450, 70)
	rcol.add_child(help)

	_invite_modal = Modal.new()
	add_child(_invite_modal)
	move_child(modal, -1)

	NetworkManager.peers_updated.connect(_refresh_list)
	NetworkManager.invite_received.connect(_on_invite_received)
	NetworkManager.invite_closed.connect(_on_invite_closed)
	NetworkManager.invite_answered.connect(_on_invite_answered)
	NetworkManager.session_started.connect(_on_session_started)
	NetworkManager.session_failed.connect(_on_session_failed)

	if not NetworkManager.start_discovery():
		modal.show_message("REDE INDISPONÍVEL", NetworkManager.last_error
				+ "\nVerifique se o Wi-Fi está ligado. Você ainda pode tentar conectar por IP.",
				[["OK", func() -> void: modal.close()]])
	_update_my_info()
	_refresh_list()


func _update_my_info() -> void:
	var ips := NetworkManager.local_addresses
	var ip_text := ", ".join(ips) if not ips.is_empty() else "sem rede Wi-Fi"
	_my_info.text = "Nome: %s\nIP: %s" % [SettingsManager.player_name(), ip_text]


func _refresh_list() -> void:
	for c in _list.get_children():
		if c != _empty_label:
			_list.remove_child(c)
			c.queue_free()
	var peers := NetworkManager.get_peer_list()
	_empty_label.visible = peers.is_empty()
	for p in peers:
		var row := UIKit.panel(Vector2(570, 84))
		var h := UIKit.hbox(14, BoxContainer.ALIGNMENT_BEGIN)
		row.add_child(h)
		var info := UIKit.vbox(2, BoxContainer.ALIGNMENT_CENTER)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info)
		info.add_child(UIKit.label(String(p["name"]), 26, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
		var available := String(p["status"]) == LanProtocol.STATUS_AVAILABLE
		var st := "%s  -  %s" % [String(p["ip"]), "Disponível" if available else "Em partida"]
		info.add_child(UIKit.label(st, 18, Color(0.55, 0.95, 0.6) if available else UIKit.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_LEFT))
		var b := UIKit.button("CONVIDAR", Vector2(190, 62), UIKit.FIRE)
		b.add_theme_font_size_override("font_size", 22)
		b.disabled = not available
		var pid := String(p["id"])
		b.pressed.connect(func() -> void: _invite_peer(pid))
		h.add_child(b)
		_list.add_child(row)


func _process(delta: float) -> void:
	_t += delta
	if _empty_label.visible:
		_empty_label.text = "Procurando jogadores" + ".".repeat(int(_t * 2.0) % 4)
	if _invite_modal.visible and _invite_countdown != null:
		var left := 0.0
		if _invite_mode == "incoming":
			left = NetworkManager.incoming_invite_time_left()
		elif _invite_mode == "outgoing":
			left = NetworkManager.outgoing_invite_time_left()
		if _invite_mode != "connecting":
			_invite_countdown.text = "%d s" % int(ceil(left))
	if int(_t * 10.0) % 30 == 0:
		_update_my_info()


# ---------------------------------------------------------------------------------------------
# Convites
# ---------------------------------------------------------------------------------------------
func _invite_peer(peer_id: String) -> void:
	if NetworkManager.send_invite(peer_id):
		var label := String(NetworkManager.peers.get(peer_id, {}).get("name", "jogador"))
		_show_outgoing(label)
	else:
		toast(NetworkManager.last_error, UIKit.DANGER)


func _invite_ip() -> void:
	var ip := _ip_edit.text.strip_edges()
	if NetworkManager.send_invite_to_ip(ip):
		_show_outgoing(ip)
	else:
		toast(NetworkManager.last_error, UIKit.DANGER)


func _show_outgoing(label: String) -> void:
	_invite_mode = "outgoing"
	_invite_modal.clear_content()
	_invite_modal.content.add_child(UIKit.title("CONVITE ENVIADO", 40))
	_invite_modal.content.add_child(UIKit.label("Aguardando %s aceitar..." % label, 26))
	_invite_countdown = UIKit.label("20 s", 46, UIKit.GOLD)
	_invite_modal.content.add_child(_invite_countdown)
	var cancel := UIKit.button("CANCELAR", Vector2(260, 70))
	cancel.pressed.connect(func() -> void:
		NetworkManager.cancel_invite()
		_invite_modal.close())
	_invite_modal.content.add_child(cancel)
	_invite_modal.open()


func _on_invite_received(invite: Dictionary) -> void:
	_invite_mode = "incoming"
	UIKit.vibrate(120)
	_invite_modal.clear_content()
	_invite_modal.content.add_child(UIKit.title("CONVITE RECEBIDO!", 40))
	var body := UIKit.label("%s convidou você para uma partida." % String(invite.get("name", "Alguém")), 26)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(560, 0)
	_invite_modal.content.add_child(body)
	_invite_countdown = UIKit.label("20 s", 46, UIKit.GOLD)
	_invite_modal.content.add_child(_invite_countdown)
	var row := UIKit.hbox(20)
	var accept := UIKit.button("ACEITAR", Vector2(240, 74), Color(0.4, 0.9, 0.45))
	accept.pressed.connect(func() -> void:
		AudioManager.play_sfx(&"ui_confirm", -2.0)
		NetworkManager.respond_invite(true)
		_show_connecting())
	var decline := UIKit.button("RECUSAR", Vector2(240, 74), UIKit.DANGER)
	decline.pressed.connect(func() -> void:
		NetworkManager.respond_invite(false)
		_invite_modal.close())
	row.add_child(accept)
	row.add_child(decline)
	_invite_modal.content.add_child(row)
	_invite_modal.open()


func _show_connecting() -> void:
	_invite_mode = "connecting"
	_invite_modal.clear_content()
	_invite_modal.content.add_child(UIKit.title("CONECTANDO...", 40))
	_invite_countdown = UIKit.label("Estabelecendo conexão com o host", 24, UIKit.TEXT_DIM)
	_invite_modal.content.add_child(_invite_countdown)
	_invite_modal.open()


func _on_invite_closed(_invite_id: String, reason: String) -> void:
	_invite_modal.close()
	toast(reason, UIKit.TEXT_DIM)


func _on_invite_answered(accepted: bool, reason: String) -> void:
	if accepted:
		_show_connecting()
	else:
		_invite_modal.close()
		modal.show_message("CONVITE", reason, [["OK", func() -> void: modal.close()]])


func _on_session_started(_as_host: bool) -> void:
	_invite_modal.close()
	AudioManager.play_sfx(&"ui_confirm")
	GameManager.change_scene(GameManager.SCENE_CHARACTER_SELECT)


func _on_session_failed(reason: String) -> void:
	_invite_modal.close()
	modal.show_message("FALHA NA CONEXÃO", reason, [["OK", func() -> void: modal.close()]])


func _leave() -> void:
	NetworkManager.cancel_invite()
	if NetworkManager.status == NetworkManager.Status.INVITED:
		NetworkManager.respond_invite(false)
	NetworkManager.stop_discovery()
	GameManager.change_scene(GameManager.SCENE_MODE_SELECT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_leave()
