class_name SettingsModal
extends Modal
## Configurações persistentes (user://settings.cfg): volumes, qualidade, limite de FPS,
## tamanho/opacidade dos controles, vibração e nome do jogador na rede local.

var _name_edit: LineEdit


func _init() -> void:
	super(Vector2(860, 0))


func _ready() -> void:
	_build()


func _build() -> void:
	clear_content()
	content.add_child(UIKit.title("CONFIGURAÇÕES", 42))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(800, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var list := UIKit.vbox(10, BoxContainer.ALIGNMENT_BEGIN)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var pct := func(v: float) -> String: return "%d%%" % int(round(v * 100.0))
	_add_slider(list, "Volume geral", "master_volume", 0.0, 1.0, 0.05, pct)
	_add_slider(list, "Música", "music_volume", 0.0, 1.0, 0.05, pct)
	_add_slider(list, "Efeitos", "sfx_volume", 0.0, 1.0, 0.05, pct)

	list.add_child(_section_row("Qualidade gráfica", UIKit.segmented(PackedStringArray(["Baixa", "Média", "Alta"]),
			int(SettingsManager.get_value("quality")),
			func(i: int) -> void: SettingsManager.set_value("quality", i))))
	list.add_child(_section_row("Limite de FPS", UIKit.segmented(PackedStringArray(["30 FPS", "60 FPS"]),
			0 if int(SettingsManager.get_value("fps_limit")) == 30 else 1,
			func(i: int) -> void: SettingsManager.set_value("fps_limit", 30 if i == 0 else 60))))

	_add_slider(list, "Tamanho dos controles", "controls_scale", 0.8, 1.3, 0.05, pct)
	_add_slider(list, "Opacidade dos controles", "controls_opacity", 0.25, 1.0, 0.05, pct)

	var vib := CheckButton.new()
	vib.text = "Ligada"
	vib.button_pressed = bool(SettingsManager.get_value("vibration"))
	vib.focus_mode = Control.FOCUS_NONE
	vib.toggled.connect(func(on: bool) -> void:
		SettingsManager.set_value("vibration", on)
		AudioManager.play_sfx(&"ui_click", -4.0))
	list.add_child(_section_row("Vibração", vib))

	_name_edit = LineEdit.new()
	_name_edit.text = SettingsManager.player_name()
	_name_edit.max_length = LanProtocol.MAX_NAME_LENGTH
	_name_edit.placeholder_text = "Seu nome na rede local"
	_name_edit.custom_minimum_size = Vector2(380, 54)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	_name_edit.focus_exited.connect(_commit_name)
	list.add_child(_section_row("Nome do jogador", _name_edit))

	var close_btn := UIKit.button("FECHAR", Vector2(300, 72))
	close_btn.pressed.connect(func() -> void:
		_commit_name()
		AudioManager.play_sfx(&"ui_back", -2.0)
		close())
	content.add_child(close_btn)


func _section_row(text: String, control: Control) -> HBoxContainer:
	var row := UIKit.hbox(18, BoxContainer.ALIGNMENT_BEGIN)
	var l := UIKit.label(text, 24, UIKit.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	l.custom_minimum_size = Vector2(250, 56)
	row.add_child(l)
	row.add_child(control)
	return row


func _add_slider(list: VBoxContainer, text: String, key: String, min_v: float, max_v: float, step_v: float,
		fmt: Callable) -> void:
	var r := UIKit.slider_row(text, min_v, max_v, step_v, float(SettingsManager.get_value(key)), fmt)
	var s := r["slider"] as HSlider
	# aplica em tempo real; grava no disco ao soltar o slider
	s.value_changed.connect(func(v: float) -> void: SettingsManager.set_value(key, v, false))
	s.drag_ended.connect(func(_changed: bool) -> void: SettingsManager.save_settings())
	list.add_child(r["row"] as Control)


func _commit_name() -> void:
	if _name_edit == null:
		return
	var clean := LanProtocol.sanitize_name(_name_edit.text)
	if clean.is_empty():
		_name_edit.text = SettingsManager.player_name()
		return
	if clean != SettingsManager.player_name():
		SettingsManager.set_value("player_name", clean)
	_name_edit.text = clean
