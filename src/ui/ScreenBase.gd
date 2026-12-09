class_name ScreenBase
extends Control
## Base das telas de menu: fundo, área segura, layout responsivo, botão voltar, avisos rápidos
## (toast) e tratamento de queda da sessão LAN (volta ao lobby com mensagem).
##
## Layout em 3 zonas (build_layout):
##   1. cabeçalho fixo e compacto: < VOLTAR | título centralizado | subtítulo de modo/status
##   2. conteúdo central expansível (FitCenter): sempre centralizado e reduzido se não couber
##   3. barra de ação fixa (>= 80 px): status da seleção + botão primário de confirmação
## Telas sem barra de ação usam add_content() para o conteúdo centralizado.

const HEADER_HEIGHT := 72.0
const ACTION_BAR_HEIGHT := 80.0
const SIDE_SLOT_WIDTH := 250.0

var safe: SafeArea
var modal: Modal
var header_title: Label
var header_subtitle: Label
var back_button: Button
var content: FitCenter
var action_bar: HBoxContainer
var action_status: Label
var action_extra: HBoxContainer
var _layout_root: VBoxContainer
var _toast: Label
var _toast_tween: Tween


func setup_screen(bg_path: String = "res://assets/sprites/ui/menu_bg.png", veil: float = 0.3) -> void:
	# o nó raiz já está na árvore: âncoras E offsets de tela cheia (Full Rect, grow both)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	UIKit.fullscreen_background(self, bg_path, veil)
	safe = SafeArea.new()
	add_child(safe)
	_toast = UIKit.label("", 26, UIKit.TEXT)
	_toast.modulate.a = 0.0
	add_child(_toast)
	pin_bottom(_toast, 140.0, 40.0)
	modal = Modal.new()
	add_child(modal)


## Monta o layout em 3 zonas dentro da área segura. `back_action` vazio = sem botão voltar.
func build_layout(title_text: String, subtitle_text: String = "", back_action: Callable = Callable(),
		with_action_bar: bool = true) -> void:
	_layout_root = UIKit.vbox(10, BoxContainer.ALIGNMENT_BEGIN)
	safe.add_child(_layout_root)

	# 1) cabeçalho
	var header := UIKit.hbox(12, BoxContainer.ALIGNMENT_BEGIN)
	header.custom_minimum_size = Vector2(0, HEADER_HEIGHT)
	_layout_root.add_child(header)
	var left := UIKit.hbox(0, BoxContainer.ALIGNMENT_BEGIN)
	left.custom_minimum_size = Vector2(SIDE_SLOT_WIDTH, 0)
	header.add_child(left)
	if back_action.is_valid():
		back_button = _make_back_button(back_action)
		back_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		left.add_child(back_button)
	header_title = UIKit.title(title_text, 44)
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_title.clip_text = true
	header.add_child(header_title)
	header_subtitle = UIKit.label(subtitle_text, 20, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	header_subtitle.custom_minimum_size = Vector2(SIDE_SLOT_WIDTH, 0)
	header_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_subtitle.max_lines_visible = 2
	header.add_child(header_subtitle)

	# 2) conteúdo central expansível
	content = FitCenter.new()
	_layout_root.add_child(content)

	# 3) barra de ação fixa: [status (direita)] [botão primário] [extras (esquerda)]
	if with_action_bar:
		action_bar = UIKit.hbox(18, BoxContainer.ALIGNMENT_CENTER)
		action_bar.custom_minimum_size = Vector2(0, ACTION_BAR_HEIGHT)
		_layout_root.add_child(action_bar)
		action_status = UIKit.label("", 22, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
		action_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_status.size_flags_stretch_ratio = 1.0
		action_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		action_status.max_lines_visible = 2
		action_status.custom_minimum_size = Vector2(160, 0)
		action_bar.add_child(action_status)
		action_extra = UIKit.hbox(12, BoxContainer.ALIGNMENT_BEGIN)
		action_extra.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_extra.custom_minimum_size = Vector2(160, 0)
		action_bar.add_child(action_extra)


## Coloca o botão primário no centro da barra de ação.
func set_primary_action(b: Button) -> void:
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_bar.add_child(b)
	action_bar.move_child(b, 1)


## Conteúdo centralizado (telas sem o layout de 3 zonas): nunca ultrapassa a área segura.
func add_content(c: Control) -> void:
	if content == null:
		content = FitCenter.new()
		safe.add_child(content)
	content.add_child(c)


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


## Cria o botão "voltar" no canto superior esquerdo (telas sem build_layout).
func add_back_button(action: Callable) -> Button:
	var holder := UIKit.hbox(0, BoxContainer.ALIGNMENT_BEGIN)
	holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	holder.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	safe.add_child(holder)
	back_button = _make_back_button(action)
	holder.add_child(back_button)
	return back_button


func _make_back_button(action: Callable) -> Button:
	var b := UIKit.button("< VOLTAR", Vector2(210, 60))
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(func() -> void:
		AudioManager.play_sfx(&"ui_back", -2.0)
		action.call())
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
