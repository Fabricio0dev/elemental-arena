class_name Modal
extends Control
## Janela modal genérica: véu escuro em tela cheia + painel central animado.
## Usada por convites LAN, desconexão, configurações e confirmações.

signal closed

var panel: PanelContainer
var content: VBoxContainer
var _veil: ColorRect


func _init(min_size: Vector2 = Vector2(620, 0)) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_veil = ColorRect.new()
	_veil.color = Color(0.0, 0.0, 0.0, 0.62)
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_veil)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = UIKit.panel(min_size)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	content = UIKit.vbox(16)
	margin.add_child(content)
	visible = false


func open() -> void:
	visible = true
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2.ONE * 0.85
	panel.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, 0.14)


func close() -> void:
	if not visible:
		return
	var tw := create_tween()
	tw.tween_property(panel, "modulate:a", 0.0, 0.1)
	await tw.finished
	visible = false
	closed.emit()


func clear_content() -> void:
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()


## Atalho: modal de mensagem simples com botões. buttons = [[texto, Callable], ...]
func show_message(title_text: String, body: String, buttons: Array) -> void:
	clear_content()
	content.add_child(UIKit.title(title_text, 40))
	var b := UIKit.label(body, 26)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(560, 0)
	content.add_child(b)
	var row := UIKit.hbox(18)
	for entry in buttons:
		var pair := entry as Array
		var btn := UIKit.button(String(pair[0]), Vector2(240, 70))
		var cb := pair[1] as Callable
		btn.pressed.connect(func() -> void: cb.call())
		row.add_child(btn)
	content.add_child(row)
	open()
