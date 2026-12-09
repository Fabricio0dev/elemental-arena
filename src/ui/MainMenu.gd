extends ScreenBase
## Menu principal: logotipo animado, Jogar, Configurações e Sair.

var _logo: TextureRect
var _settings: SettingsModal
var _t: float = 0.0
var _embers: CPUParticles2D
var _footer: Label


func _ready() -> void:
	setup_screen("res://assets/sprites/ui/menu_bg.png", 0.15)
	if NetworkManager.is_session_active():
		NetworkManager.end_session("Partida encerrada")
	NetworkManager.stop_discovery()
	AudioManager.play_music(&"menu_theme")

	_embers = CPUParticles2D.new()
	_embers.texture = load("res://assets/sprites/vfx/particle.png") as Texture2D
	_embers.amount = maxi(8, int(40.0 * SettingsManager.particle_multiplier()))
	_embers.lifetime = 6.0
	_embers.preprocess = 6.0
	_embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_embers.emission_rect_extents = Vector2(800, 10)
	_embers.position = Vector2(640, 760)
	_embers.direction = Vector2(0, -1)
	_embers.spread = 20.0
	_embers.gravity = Vector2(8, -10)
	_embers.initial_velocity_min = 50.0
	_embers.initial_velocity_max = 120.0
	_embers.scale_amount_min = 0.2
	_embers.scale_amount_max = 0.6
	_embers.color = Color(1.0, 0.6, 0.25, 0.85)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_embers.material = mat
	add_child(_embers)
	move_child(_embers, 2)

	var col := UIKit.vbox(18)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	safe.add_child(col)

	_logo = UIKit.texture_rect("res://assets/sprites/ui/logo.png", Vector2(760, 300))
	col.add_child(_logo)

	var play := UIKit.button("JOGAR", Vector2(400, 84), UIKit.FIRE)
	play.add_theme_font_size_override("font_size", 34)
	play.pressed.connect(func() -> void:
		AudioManager.play_sfx(&"ui_confirm", -2.0)
		GameManager.change_scene(GameManager.SCENE_MODE_SELECT))
	col.add_child(play)

	var settings := UIKit.button("CONFIGURAÇÕES", Vector2(400, 72))
	settings.pressed.connect(func() -> void: _settings.open())
	col.add_child(settings)

	var quit := UIKit.button("SAIR", Vector2(400, 72))
	quit.pressed.connect(_confirm_quit)
	col.add_child(quit)

	var footer := UIKit.label(_footer_text(), 20, UIKit.TEXT_DIM)
	add_child(footer)
	pin_bottom(footer, 40.0, 30.0)
	_footer = footer
	EventBus.settings_changed.connect(_on_settings_changed)

	_settings = SettingsModal.new()
	add_child(_settings)
	move_child(modal, -1)

	# entrada animada
	col.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(col, "modulate:a", 1.0, 0.5)


func _footer_text() -> String:
	return "Jogador: %s   |   v%s" % [SettingsManager.player_name(),
			String(ProjectSettings.get_setting("application/config/version", "1.0.0"))]


func _on_settings_changed(key: String) -> void:
	if key == "player_name" and _footer != null:
		_footer.text = _footer_text()


func _process(delta: float) -> void:
	_t += delta
	if _logo != null:
		_logo.pivot_offset = _logo.size * 0.5
		_logo.scale = Vector2.ONE * (1.0 + 0.02 * sin(_t * 2.2))


func _confirm_quit() -> void:
	modal.show_message("SAIR DO JOGO", "Deseja realmente sair de Elemental Arena?", [
		["CANCELAR", func() -> void: modal.close()],
		["SAIR", func() -> void: get_tree().quit()],
	])


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if modal.visible:
			modal.close()
		elif _settings != null and _settings.visible:
			_settings.close()
		else:
			_confirm_quit()
