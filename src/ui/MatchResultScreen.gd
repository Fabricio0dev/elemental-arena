extends ScreenBase
## Resultado da partida: vencedor, placar de rounds, estatísticas e revanche.
## LAN: a revanche é bilateral (os dois precisam pedir); o host sorteia a nova semente.

var _result: Dictionary
var _rematch_btn: Button
var _status: Label
var _want_local: bool = false
var _want_remote: bool = false


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.6)
	_result = GameManager.last_result
	if _result.is_empty():
		_result = {"winner": 0, "lan": false, "p1": "fabricio", "p2": "fabio", "wins": [0, 0],
				"stats": [{}, {}], "difficulty": 1}
	var winner := int(_result.get("winner", 0))
	var local := GameManager.local_player if bool(_result.get("lan", false)) else 0
	var won := winner == local
	var ids := [StringName(String(_result.get("p1", "fabricio"))), StringName(String(_result.get("p2", "fabio")))]
	var wdata := ContentRegistry.get_fighter(ids[winner])

	AudioManager.play_music(&"menu_theme", 1.2)
	AudioManager.play_sfx(&"victory" if won else &"defeat", 0.0, 0.0)

	var row := UIKit.hbox(30)
	safe.add_child(row)

	# arte do vencedor
	var left := UIKit.vbox(6)
	row.add_child(left)
	var art := TextureRect.new()
	art.texture = wdata.full_art if wdata != null else null
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(470, 470)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(art)
	if wdata != null:
		left.add_child(UIKit.label("%s VENCE!" % wdata.display_name.to_upper(), 40, wdata.element_color.lightened(0.3)))

	# painel de resultado
	var panel := UIKit.panel(Vector2(640, 560))
	row.add_child(panel)
	var col := UIKit.vbox(12)
	panel.add_child(col)
	col.add_child(UIKit.title("VITÓRIA!" if won else "DERROTA", 64))
	var wins: Array = _result.get("wins", [0, 0])
	col.add_child(UIKit.label("Rounds  %d  x  %d" % [int(wins[0]), int(wins[1])], 30, UIKit.TEXT))
	if not bool(_result.get("lan", false)):
		col.add_child(UIKit.label("VS CPU - %s" % GameManager.difficulty_name(int(_result.get("difficulty", 1))), 22,
				UIKit.TEXT_DIM))
	col.add_child(_stats_grid(ids))

	_status = UIKit.label("", 22, UIKit.TEXT_DIM)
	col.add_child(_status)
	var buttons := UIKit.hbox(16)
	col.add_child(buttons)
	_rematch_btn = UIKit.button("REVANCHE", Vector2(270, 76), UIKit.FIRE)
	_rematch_btn.pressed.connect(_on_rematch)
	buttons.add_child(_rematch_btn)
	if not bool(_result.get("lan", false)):
		var change := UIKit.button("LUTADORES", Vector2(250, 76))
		change.pressed.connect(func() -> void: GameManager.change_scene(GameManager.SCENE_CHARACTER_SELECT))
		buttons.add_child(change)
	var menu := UIKit.button("MENU", Vector2(200, 76))
	menu.pressed.connect(func() -> void: GameManager.go_main_menu())
	buttons.add_child(menu)

	if GameManager.is_lan():
		if not NetworkManager.is_session_active():
			_rematch_btn.disabled = true
			_status.text = "O adversário não está mais conectado."
		else:
			watch_lan_session()
			NetworkManager.message_received.connect(_on_message)
			if NetworkManager.lobby_state.has("rematch"):
				_on_message("rematch", NetworkManager.lobby_state["rematch"] as Dictionary)


func _stats_grid(ids: Array) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 6)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stats: Array = _result.get("stats", [{}, {}])
	var names := ["", "", ""]
	for i in 2:
		var d := ContentRegistry.get_fighter(ids[i] as StringName)
		names[i + 1] = d.display_name.to_upper() if d != null else "P%d" % (i + 1)
	var rows := [
		["", names[1], names[2]],
		["Dano causado", "damage_dealt"],
		["Golpes acertados", "hits"],
		["Maior combo", "max_combo"],
		["Especiais", "specials"],
		["Defesas", "blocks"],
		["Magias lançadas", "projectiles"],
	]
	for r_i in rows.size():
		var r: Array = rows[r_i]
		if r_i == 0:
			for c in 3:
				grid.add_child(UIKit.label(String(r[c]), 22, UIKit.GOLD))
			continue
		grid.add_child(UIKit.label(String(r[0]), 22, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT))
		for i in 2:
			var sd: Dictionary = stats[i] if i < stats.size() and stats[i] is Dictionary else {}
			grid.add_child(UIKit.label(str(int(sd.get(String(r[1]), 0))), 24, UIKit.TEXT))
	return grid


func _on_rematch() -> void:
	if not GameManager.is_lan():
		GameManager.match_seed = randi()
		GameManager.change_scene(GameManager.SCENE_BATTLE)
		return
	if _want_local:
		return
	_want_local = true
	_rematch_btn.disabled = true
	NetworkManager.send_msg("rematch", {"want": true})
	_status.text = "Aguardando %s aceitar a revanche..." % NetworkManager.remote_name
	_try_start()


func _on_message(kind: String, data: Dictionary) -> void:
	match kind:
		"rematch":
			_want_remote = bool(data.get("want", false))
			if _want_remote and not _want_local:
				_status.text = "%s quer revanche!" % NetworkManager.remote_name
				_status.add_theme_color_override("font_color", UIKit.GOLD)
			_try_start()
		"rematch_go":
			GameManager.match_seed = int(data.get("seed", GameManager.match_seed))
			_start_rematch()


func _try_start() -> void:
	if NetworkManager.is_host and _want_local and _want_remote:
		GameManager.match_seed = randi()
		NetworkManager.send_msg("rematch_go", {"seed": GameManager.match_seed})
		_start_rematch()


func _start_rematch() -> void:
	NetworkManager.lobby_state.erase("rematch")
	NetworkManager.lobby_state.erase("rematch_go")
	GameManager.change_scene(GameManager.SCENE_BATTLE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		GameManager.go_main_menu()
