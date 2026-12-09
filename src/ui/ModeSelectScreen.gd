extends ScreenBase
## Seleção de modo: VS CPU (com escolha de dificuldade) ou Multiplayer Wi-Fi local.

const DIFF_INFO := [
	["FÁCIL", "Reações lentas, defende pouco. Ideal para aprender os golpes.", Color(0.45, 0.85, 0.45)],
	["MÉDIO", "Reage rápido, defende metade dos ataques e encaixa combos de 2 golpes.", Color(1.0, 0.75, 0.3)],
	["DIFÍCIL", "Reflexos afiados, rola através de magias, combos D > A > C e guarda energia para o Especial.",
			Color(1.0, 0.35, 0.3)],
]


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.45)
	AudioManager.play_music(&"menu_theme")
	add_back_button(func() -> void: GameManager.change_scene(GameManager.SCENE_MAIN_MENU))

	var col := UIKit.vbox(20)
	safe.add_child(col)
	col.add_child(UIKit.title("ESCOLHA O MODO", 52))

	var row := UIKit.hbox(36)
	col.add_child(row)

	# --- VS CPU ---
	var cpu := UIKit.panel(Vector2(560, 440))
	row.add_child(cpu)
	var cpu_col := UIKit.vbox(12)
	cpu.add_child(cpu_col)
	cpu_col.add_child(UIKit.label("VS CPU", 38, UIKit.GOLD))
	cpu_col.add_child(UIKit.label("Enfrente a inteligência artificial.", 22, UIKit.TEXT_DIM))
	var desc := UIKit.label(String(DIFF_INFO[1][1]), 20, UIKit.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(500, 64)
	for i in 3:
		var info: Array = DIFF_INFO[i]
		var b := UIKit.button(String(info[0]), Vector2(460, 70), info[2] as Color)
		var diff := i
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx(&"ui_confirm", -2.0)
			GameManager.setup_vs_ai(diff)
			GameManager.change_scene(GameManager.SCENE_CHARACTER_SELECT))
		b.mouse_entered.connect(func() -> void: desc.text = String(info[1]))
		b.button_down.connect(func() -> void: desc.text = String(info[1]))
		cpu_col.add_child(b)
	cpu_col.add_child(desc)

	# --- LAN ---
	var lan := UIKit.panel(Vector2(560, 440))
	row.add_child(lan)
	var lan_col := UIKit.vbox(16)
	lan.add_child(lan_col)
	lan_col.add_child(UIKit.label("WI-FI LOCAL", 38, UIKit.ICE))
	var lan_desc := UIKit.label("Jogue contra um amigo na mesma rede Wi-Fi, sem internet. "
			+ "Os aparelhos se encontram automaticamente, ou conecte pelo IP.", 22, UIKit.TEXT)
	lan_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lan_desc.custom_minimum_size = Vector2(500, 150)
	lan_col.add_child(lan_desc)
	var lan_btn := UIKit.button("BUSCAR JOGADORES", Vector2(460, 80), UIKit.ICE)
	lan_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx(&"ui_confirm", -2.0)
		GameManager.change_scene(GameManager.SCENE_LAN_LOBBY))
	lan_col.add_child(lan_btn)
	lan_col.add_child(UIKit.label("Nome: %s" % SettingsManager.player_name(), 22, UIKit.TEXT_DIM))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		GameManager.change_scene(GameManager.SCENE_MAIN_MENU)
