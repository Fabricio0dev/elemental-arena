extends ScreenBase
## Seleção / votação de cenário (layout responsivo em 3 zonas).
## VS CPU: o jogador toca no cenário e em CONFIRMAR CENÁRIO; a batalha começa em seguida.
## LAN: cada jogador confirma o seu voto (motor StageVote). A luta só começa quando os DOIS
## votaram: maioria vence; empate = sorteio determinístico com a semente do host, que apura e
## envia o resultado ("stage_result") ao cliente.

const CARD_WIDTH := 600.0
const PREVIEW_SIZE := Vector2(556, 262)
const START_DELAY := 1.4

## Botão primário da barra de ação (público para os testes de layout/fluxo).
var confirm_button: Button
## Resultado da última apuração (para testes e feedback).
var decided_stage: String = ""
var decided_tie: bool = false

var _stages: Array[StageData] = []
var _available := PackedStringArray()
var _cards: Array[PanelContainer] = []
var _vote_labels: Array[Label] = []
var _votes: Dictionary = {}
var _selected: int = 0
var _my_vote: String = ""
var _decided: bool = false


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.55)
	_stages = ContentRegistry.stages()
	for s in _stages:
		_available.append(String(s.id))
	_selected = maxi(0, _available.find(String(GameManager.stage_id)))

	var lan := GameManager.is_lan()
	var subtitle := ""
	if lan:
		var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "Adversário"
		subtitle = "WI-FI LOCAL\nvs %s" % rn
	else:
		subtitle = "VS CPU\n%s" % GameManager.difficulty_name().to_upper()
	build_layout("VOTE NO CENÁRIO" if lan else "ESCOLHA O CENÁRIO", subtitle, _go_back)

	var row := UIKit.hbox(36, BoxContainer.ALIGNMENT_CENTER)
	for i in _stages.size():
		row.add_child(_make_card(i))
	add_content(row)

	confirm_button = UIKit.primary_button("CONFIRMAR CENÁRIO", UIKit.FIRE)
	confirm_button.pressed.connect(_on_confirm)
	set_primary_action(confirm_button)

	if lan:
		watch_lan_session()
		NetworkManager.message_received.connect(_on_message)
		for kind in ["vote", "stage_result"]:
			if NetworkManager.lobby_state.has(kind):
				_on_message(kind, NetworkManager.lobby_state[kind] as Dictionary)
	_refresh()


func _make_card(i: int) -> PanelContainer:
	var s := _stages[i]
	var card := UIKit.panel(Vector2(CARD_WIDTH, 0))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_card_input.bind(i))
	var v := UIKit.vbox(6, BoxContainer.ALIGNMENT_BEGIN)
	card.add_child(v)

	# prévia em moldura dourada, proporção preservada
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fsb := UIKit.box(Color(0, 0, 0, 0.6), UIKit.GOLD.darkened(0.2), 3, 12)
	fsb.content_margin_left = 3
	fsb.content_margin_right = 3
	fsb.content_margin_top = 3
	fsb.content_margin_bottom = 3
	frame.add_theme_stylebox_override("panel", fsb)
	var prev := UIKit.texture_rect(s.preview.resource_path if s.preview != null else "res://icon.png",
			PREVIEW_SIZE, TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	frame.add_child(prev)
	v.add_child(frame)

	v.add_child(UIKit.label(s.display_name.to_upper(), 34, UIKit.GOLD))
	var d := UIKit.label(s.description, 17, UIKit.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(CARD_WIDTH - 44.0, 0)
	d.max_lines_visible = 3
	v.add_child(d)
	var votes_l := UIKit.label("", 22, UIKit.TEXT)
	votes_l.custom_minimum_size = Vector2(0, 30)
	v.add_child(votes_l)
	_vote_labels.append(votes_l)
	_cards.append(card)
	return card


func _on_card_input(ev: InputEvent, i: int) -> void:
	var tap := (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) \
			or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed)
	if tap:
		select_stage(i)


## Seleciona o cenário `i` (antes de confirmar o voto).
func select_stage(i: int) -> void:
	if _decided or _my_vote != "" or i < 0 or i >= _stages.size() or i == _selected:
		return
	_selected = i
	AudioManager.play_sfx(&"ui_click", -3.0)
	_refresh()


func is_decided() -> bool:
	return _decided


func _my_key() -> String:
	if GameManager.is_lan():
		return "host" if NetworkManager.is_host else "client"
	return "player"


func _remote_key() -> String:
	return "client" if NetworkManager.is_host else "host"


func _refresh() -> void:
	for i in _stages.size():
		var id := String(_stages[i].id)
		var n := 0
		for k in _votes.keys():
			if String(_votes[k]) == id:
				n += 1
		var txt := "%d voto(s)" % n if GameManager.is_lan() else ""
		if _my_vote == id:
			txt = (txt + "  |  " if txt != "" else "") + "SEU VOTO"
		elif i == _selected and _my_vote == "":
			txt = (txt + "  |  " if txt != "" else "") + "SELECIONADO"
		if _decided and decided_stage == id:
			txt = "ESCOLHIDO!"
		_vote_labels[i].text = txt
		var sel := (_my_vote == id) if _my_vote != "" else (i == _selected)
		var sb := UIKit.box(Color(0.2, 0.09, 0.05, 0.96) if sel else Color(0.08, 0.05, 0.12, 0.92),
				UIKit.GOLD if sel else Color(0.4, 0.35, 0.45), 5 if sel else 2, 22, 18 if sel else 8)
		if sel:
			sb.shadow_color = Color(1.0, 0.55, 0.15, 0.5)
		_cards[i].add_theme_stylebox_override("panel", sb)

	var rn := NetworkManager.remote_name if NetworkManager.remote_name != "" else "Adversário"
	if _decided:
		confirm_button.text = "INICIANDO BATALHA..."
		confirm_button.disabled = true
	elif _my_vote != "":
		confirm_button.text = "VOTO CONFIRMADO - AGUARDANDO ADVERSÁRIO..."
		confirm_button.disabled = true
		action_status.text = "Aguardando o voto de %s..." % rn
	else:
		confirm_button.text = "CONFIRMAR CENÁRIO"
		confirm_button.disabled = false
		if GameManager.is_lan() and _votes.has(_remote_key()):
			action_status.text = "%s já votou! Confirme o seu voto." % rn
		else:
			action_status.text = "Toque em um cenário e confirme."
	confirm_button.add_theme_font_size_override("font_size", 21 if confirm_button.text.length() > 24 else 26)
	UIKit.set_pulse(confirm_button, not confirm_button.disabled)


func _on_confirm() -> void:
	if _decided or _my_vote != "":
		return
	var stage := String(_stages[_selected].id)
	_my_vote = stage
	_votes[_my_key()] = stage
	AudioManager.play_sfx(&"ui_confirm", -2.0)
	UIKit.vibrate(25)
	if GameManager.is_lan():
		NetworkManager.send_msg("vote", {"voter": _my_key(), "stage": stage})
		_refresh()
		_try_decide()
	else:
		_refresh()
		_show_result(stage, false)


## Host: apura somente quando os dois jogadores confirmaram o voto.
func _try_decide() -> void:
	if not GameManager.is_lan() or not NetworkManager.is_host or _decided:
		return
	if not (_votes.has("host") and _votes.has("client")):
		return
	var stage := StageVote.tally(_votes, GameManager.match_seed, _available)
	var tie := StageVote.is_tie(_votes)
	NetworkManager.send_msg("stage_result", {"stage": stage, "seed": GameManager.match_seed,
			"tie": tie, "votes": _votes})
	_show_result(stage, tie)


func _on_message(kind: String, data: Dictionary) -> void:
	match kind:
		"vote":
			var voter := String(data.get("voter", ""))
			if (voter == "host" or voter == "client") and voter != _my_key():
				_votes[voter] = String(data.get("stage", ""))
				_refresh()
				_try_decide()
		"stage_result":
			if not NetworkManager.is_host and not _decided:
				GameManager.match_seed = int(data.get("seed", GameManager.match_seed))
				var votes_in: Variant = data.get("votes", {})
				if votes_in is Dictionary:
					_votes = (votes_in as Dictionary).duplicate()
				_show_result(String(data.get("stage", _available[0])), bool(data.get("tie", false)))


func _show_result(stage: String, tie: bool) -> void:
	if _decided:
		return
	_decided = true
	if not _available.has(stage):
		stage = _available[0]
	decided_stage = stage
	decided_tie = tie
	GameManager.stage_id = StringName(stage)
	var s := ContentRegistry.get_stage(GameManager.stage_id)
	var stage_name := s.display_name.to_upper() if s != null else stage
	_refresh()
	if tie:
		action_status.text = "Empate! Sorteio do host: %s" % stage_name
	else:
		action_status.text = "Cenário confirmado: %s" % stage_name
	action_status.add_theme_color_override("font_color", UIKit.GOLD)
	AudioManager.play_sfx(&"go", -4.0)
	NetworkManager.lobby_state.erase("vote")
	NetworkManager.lobby_state.erase("stage_result")
	await get_tree().create_timer(START_DELAY).timeout
	if is_inside_tree():
		GameManager.change_scene(GameManager.SCENE_BATTLE)


func _go_back() -> void:
	if _decided:
		return
	if GameManager.is_lan():
		NetworkManager.end_session("%s saiu da votação." % SettingsManager.player_name())
		GameManager.change_scene(GameManager.SCENE_LAN_LOBBY)
	else:
		GameManager.change_scene(GameManager.SCENE_CHARACTER_SELECT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
