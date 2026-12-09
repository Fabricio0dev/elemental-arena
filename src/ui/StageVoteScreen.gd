extends ScreenBase
## Votação de arena (motor StageVote): maioria vence; empate = sorteio determinístico com a
## semente do host. VS CPU: a CPU também vota. LAN: o host apura e envia o resultado.

const VOTE_TIME := 10.0

var _stages: Array[StageData] = []
var _available := PackedStringArray()
var _cards: Array[PanelContainer] = []
var _vote_labels: Array[Label] = []
var _votes: Dictionary = {}
var _my_vote: String = ""
var _time_left: float = VOTE_TIME
var _decided: bool = false
var _timer_label: Label
var _status: Label
var _result_box: VBoxContainer


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.55)
	_stages = ContentRegistry.stages()
	for s in _stages:
		_available.append(String(s.id))

	var col := UIKit.vbox(14)
	safe.add_child(col)
	col.add_child(UIKit.title("VOTE NA ARENA", 48))
	_timer_label = UIKit.label("10", 40, UIKit.GOLD)
	col.add_child(_timer_label)
	var row := UIKit.hbox(30)
	col.add_child(row)
	for i in _stages.size():
		row.add_child(_make_card(i))
	_status = UIKit.label("Toque em uma arena para votar.", 24, UIKit.TEXT_DIM)
	col.add_child(_status)
	_result_box = UIKit.vbox(6)
	_result_box.visible = false
	col.add_child(_result_box)

	if GameManager.is_lan():
		watch_lan_session()
		NetworkManager.message_received.connect(_on_message)
		for kind in ["vote", "stage_result"]:
			if NetworkManager.lobby_state.has(kind):
				_on_message(kind, NetworkManager.lobby_state[kind] as Dictionary)
	else:
		# a CPU vota de forma determinística a partir da semente da partida
		var rng := RandomNumberGenerator.new()
		rng.seed = GameManager.match_seed
		_votes["cpu"] = _available[rng.randi_range(0, _available.size() - 1)]
	_refresh()


func _make_card(i: int) -> Control:
	var s := _stages[i]
	var card := UIKit.panel(Vector2(520, 380))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(func(ev: InputEvent) -> void:
		var tap := (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) \
				or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed)
		if tap:
			_vote(String(s.id)))
	var v := UIKit.vbox(8)
	card.add_child(v)
	var prev := UIKit.texture_rect(s.preview.resource_path if s.preview != null else "res://icon.png",
			Vector2(480, 240), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	v.add_child(prev)
	v.add_child(UIKit.label(s.display_name.to_upper(), 32, UIKit.GOLD))
	var d := UIKit.label(s.description, 18, UIKit.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(480, 44)
	v.add_child(d)
	var votes_l := UIKit.label("", 22, UIKit.TEXT)
	v.add_child(votes_l)
	_vote_labels.append(votes_l)
	_cards.append(card)
	return card


func _vote(stage: String) -> void:
	if _decided or _my_vote == stage:
		return
	_my_vote = stage
	AudioManager.play_sfx(&"ui_confirm", -3.0)
	if GameManager.is_lan():
		var me := "host" if NetworkManager.is_host else "client"
		_votes[me] = stage
		NetworkManager.send_msg("vote", {"voter": me, "stage": stage})
		_try_decide()
	else:
		_votes["player"] = stage
		_decide()
	_refresh()


func _refresh() -> void:
	for i in _stages.size():
		var id := String(_stages[i].id)
		var n := 0
		for k in _votes.keys():
			if String(_votes[k]) == id:
				n += 1
		_vote_labels[i].text = "%d voto(s)" % n + ("  - SEU VOTO" if _my_vote == id else "")
		var sel := _my_vote == id
		_cards[i].add_theme_stylebox_override("panel", UIKit.box(
				Color(0.18, 0.08, 0.06, 0.95) if sel else Color(0.08, 0.05, 0.12, 0.92),
				UIKit.GOLD if sel else Color(0.4, 0.35, 0.45), 5 if sel else 2, 22, 12))


func _process(delta: float) -> void:
	if _decided:
		return
	_time_left = maxf(0.0, _time_left - delta)
	_timer_label.text = str(int(ceil(_time_left)))
	if _time_left <= 0.0:
		if not GameManager.is_lan():
			_decide()
		elif NetworkManager.is_host:
			_host_publish()


func _try_decide() -> void:
	if NetworkManager.is_host and _votes.has("host") and _votes.has("client"):
		_host_publish()


func _host_publish() -> void:
	if _decided:
		return
	var stage := StageVote.tally(_votes, GameManager.match_seed, _available)
	NetworkManager.send_msg("stage_result", {"stage": stage, "seed": GameManager.match_seed,
			"tie": StageVote.is_tie(_votes), "votes": _votes})
	_show_result(stage, StageVote.is_tie(_votes))


func _decide() -> void:
	if _decided:
		return
	if not _votes.has("player"):
		_status.text = "Tempo esgotado: voto automático."
	var stage := StageVote.tally(_votes, GameManager.match_seed, _available)
	_show_result(stage, StageVote.is_tie(_votes))


func _on_message(kind: String, data: Dictionary) -> void:
	match kind:
		"vote":
			var voter := String(data.get("voter", ""))
			if voter == "host" or voter == "client":
				_votes[voter] = String(data.get("stage", ""))
				_refresh()
				_try_decide()
		"stage_result":
			if not NetworkManager.is_host:
				GameManager.match_seed = int(data.get("seed", GameManager.match_seed))
				var votes_in: Variant = data.get("votes", {})
				if votes_in is Dictionary:
					_votes = votes_in as Dictionary
				_refresh()
				_show_result(String(data.get("stage", _available[0])), bool(data.get("tie", false)))


func _show_result(stage: String, tie: bool) -> void:
	_decided = true
	if not _available.has(stage):
		stage = _available[0]
	GameManager.stage_id = StringName(stage)
	var s := ContentRegistry.get_stage(GameManager.stage_id)
	_timer_label.text = ""
	_status.text = "Empate! Sorteio pela semente da partida..." if tie else "Arena escolhida!"
	_result_box.visible = true
	_result_box.add_child(UIKit.label(s.display_name.to_upper() if s != null else stage, 40, UIKit.FIRE))
	AudioManager.play_sfx(&"go", -4.0)
	NetworkManager.lobby_state.erase("vote")
	NetworkManager.lobby_state.erase("stage_result")
	await get_tree().create_timer(1.8).timeout
	if is_inside_tree():
		GameManager.change_scene(GameManager.SCENE_BATTLE)
