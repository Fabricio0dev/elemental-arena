extends Node
## Estado global: modo de jogo, lutadores, arena, placar, transições de tela e tema visual.

enum Mode { VS_AI, LAN }
enum Difficulty { EASY, MEDIUM, HARD }

const SCENE_MAIN_MENU := "res://src/ui/MainMenu.tscn"
const SCENE_MODE_SELECT := "res://src/ui/ModeSelectScreen.tscn"
const SCENE_LAN_LOBBY := "res://src/ui/LanLobbyScreen.tscn"
const SCENE_CHARACTER_SELECT := "res://src/ui/CharacterSelectScreen.tscn"
const SCENE_STAGE_VOTE := "res://src/ui/StageVoteScreen.tscn"
const SCENE_BATTLE := "res://src/ui/BattleScene.tscn"
const SCENE_RESULT := "res://src/ui/MatchResultScreen.tscn"

const ROUNDS_TO_WIN := 2
const ROUND_TIME := 99.0

var mode: Mode = Mode.VS_AI
var difficulty: Difficulty = Difficulty.MEDIUM
var p1_fighter: StringName = &"fabricio"
var p2_fighter: StringName = &"fabio"
var stage_id: StringName = &"destroyed_forest"
var match_seed: int = 0
## Índice do jogador controlado neste dispositivo (0 = P1/Host, 1 = P2/Client).
var local_player: int = 0
var last_result: Dictionary = {}
var transitioning: bool = false

var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var theme: Theme


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	_setup_input_map()
	theme = UIKit.build_theme()
	get_tree().root.theme = theme
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 128
	add_child(_fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0.02, 0.01, 0.03, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade_rect)
	get_tree().root.size_changed.connect(_on_root_resized)
	_on_root_resized()


func _on_root_resized() -> void:
	if _fade_rect:
		_fade_rect.size = get_viewport().get_visible_rect().size


func is_lan() -> bool:
	return mode == Mode.LAN


func setup_vs_ai(diff: int) -> void:
	mode = Mode.VS_AI
	difficulty = clampi(diff, Difficulty.EASY, Difficulty.HARD) as Difficulty
	local_player = 0
	match_seed = randi()


func setup_lan(as_host: bool) -> void:
	mode = Mode.LAN
	local_player = 0 if as_host else 1
	if as_host:
		match_seed = randi()


func difficulty_name(d: int = -1) -> String:
	var dd := difficulty if d < 0 else d
	match dd:
		Difficulty.EASY:
			return "Fácil"
		Difficulty.HARD:
			return "Difícil"
	return "Médio"


## Troca de cena com fade (bloqueia cliques durante a transição).
func change_scene(path: String, fade_time: float = 0.28) -> void:
	if transitioning:
		return
	transitioning = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_fade_rect, "color:a", 1.0, fade_time)
	await tw.finished
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("GameManager: falha ao carregar cena %s (%s)" % [path, error_string(err)])
	await get_tree().process_frame
	await get_tree().process_frame
	var tw2 := create_tween()
	tw2.tween_property(_fade_rect, "color:a", 0.0, fade_time)
	await tw2.finished
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transitioning = false


func go_main_menu() -> void:
	if NetworkManager.is_session_active():
		NetworkManager.end_session("Partida encerrada")
	change_scene(SCENE_MAIN_MENU)


func _setup_input_map() -> void:
	# Teclado para testes no PC (o toque é tratado por VirtualControls).
	var map := {
		"ea_left": [KEY_A, KEY_LEFT],
		"ea_right": [KEY_D, KEY_RIGHT],
		"ea_up": [KEY_W, KEY_UP],
		"ea_down": [KEY_S, KEY_DOWN],
		"ea_punch": [KEY_J],
		"ea_kick": [KEY_K],
		"ea_weak": [KEY_L],
		"ea_strong": [KEY_I],
		"ea_special": [KEY_U],
		"ea_pause": [KEY_ESCAPE, KEY_P],
	}
	for action: String in map.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		var keys: Array = map[action]
		for k in keys:
			var ev := InputEventKey.new()
			ev.physical_keycode = int(k)
			InputMap.action_add_event(action, ev)
