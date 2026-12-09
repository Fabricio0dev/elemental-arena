class_name ScreenBase
extends Control
## Base das telas de menu: fundo, área segura, botão voltar, avisos rápidos (toast) e
## tratamento de queda da sessão LAN (volta ao lobby com mensagem).

var safe: SafeArea
var modal: Modal
var _toast: Label
var _toast_tween: Tween


func setup_screen(bg_path: String = "res://assets/sprites/ui/menu_bg.png", veil: float = 0.3) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UIKit.fullscreen_background(self, bg_path, veil)
	safe = SafeArea.new()
	add_child(safe)
	_toast = UIKit.label("", 26, UIKit.TEXT)
	_toast.modulate.a = 0.0
	add_child(_toast)
	pin_bottom(_toast, 120.0, 40.0)
	modal = Modal.new()
	add_child(modal)


## Ancora um controle como faixa de largura total a `from_bottom` pixels da base da tela.
static func pin_bottom(c: Control, from_bottom: float, height: float) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = -from_bottom
	c.offset_bottom = -from_bottom + height


## Cria o botão "voltar" no canto superior esquerdo (dentro da área segura).
func add_back_button(action: Callable) -> Button:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(holder)
	var b := UIKit.button("< VOLTAR", Vector2(210, 64))
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(func() -> void:
		AudioManager.play_sfx(&"ui_back", -2.0)
		action.call())
	holder.add_child(b)
	return b


func toast(text: String, color: Color = UIKit.TEXT) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.4)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


## Telas da sessão LAN chamam isto para reagir a desconexões.
func watch_lan_session() -> void:
	if not NetworkManager.session_ended.is_connected(_on_lan_session_ended):
		NetworkManager.session_ended.connect(_on_lan_session_ended)


func _on_lan_session_ended(reason: String) -> void:
	if not is_inside_tree():
		return
	modal.show_message("CONEXÃO ENCERRADA", reason, [
		["LOBBY", func() -> void: GameManager.change_scene(GameManager.SCENE_LAN_LOBBY)],
		["MENU", func() -> void: GameManager.go_main_menu()],
	])
