class_name PauseMenu
extends CanvasLayer
## Menu de pausa. VS CPU: congela a árvore (get_tree().paused). LAN: a partida em tempo real
## continua; o menu serve para ajustes rápidos ou para sair (notificando o adversário).

signal resume_requested
signal quit_requested

var _root: Control
var _panel_modal: Modal
var _settings: SettingsModal
var _confirm: Modal
var is_open: bool = false


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_panel_modal = Modal.new(Vector2(560, 0))
	_root.add_child(_panel_modal)
	var c := _panel_modal.content
	c.add_child(UIKit.title("PAUSA" if not GameManager.is_lan() else "MENU", 50))
	if GameManager.is_lan():
		var note := UIKit.label("A partida continua em tempo real na rede local.", 20, UIKit.TEXT_DIM)
		c.add_child(note)
	var resume := UIKit.button("CONTINUAR", Vector2(420, 76), UIKit.FIRE)
	resume.pressed.connect(func() -> void: resume_requested.emit())
	c.add_child(resume)
	var settings := UIKit.button("CONFIGURAÇÕES", Vector2(420, 70))
	settings.pressed.connect(func() -> void: _settings.open())
	c.add_child(settings)
	c.add_child(_controls_help())
	var quit := UIKit.button("SAIR DA PARTIDA", Vector2(420, 70), UIKit.DANGER)
	quit.pressed.connect(_ask_quit)
	c.add_child(quit)

	_settings = SettingsModal.new()
	_root.add_child(_settings)
	_confirm = Modal.new()
	_root.add_child(_confirm)
	visible = false


func _controls_help() -> Label:
	var l := UIKit.label("D Soco 5  |  A Chute 5  |  B Magia Fraca 25  |  C Magia Forte 50 (50 energia)\n"
			+ "C+B Especial 75 (vida <= 50 e energia 100)  |  Segure para trás: defender", 17, UIKit.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(500, 0)
	return l


func open() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	_panel_modal.open()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_settings.visible = false
	_confirm.visible = false
	await _panel_modal.close()
	if not is_open:
		visible = false


func _ask_quit() -> void:
	var body := "Sair agora encerra a partida." if not GameManager.is_lan() \
			else "Sair agora encerra a partida para os dois jogadores."
	_confirm.show_message("SAIR DA PARTIDA?", body, [
		["CANCELAR", func() -> void: _confirm.close()],
		["SAIR", func() -> void: quit_requested.emit()],
	])
