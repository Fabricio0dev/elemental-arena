class_name BattleStage
extends Node2D
## Monta uma arena a partir de um StageData (.tres): camadas Parallax2D, partículas ambientes
## escaladas pela qualidade gráfica, relâmpagos, luzes de brasas e paredes invisíveis.

const FIRE_LIGHTS: Array[Vector2] = [Vector2(-640, 560), Vector2(-260, 590), Vector2(310, 575), Vector2(700, 555)]

var data: StageData
var parallax_layers: Array[Parallax2D] = []
var walls: Array[StaticBody2D] = []
var _bg_layer: CanvasLayer
var _flash_value: float = 0.0
var _lights: Array[Sprite2D] = []
var _lightning_timer: float = 8.0
var _lightning_seq: Array[float] = []
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_data: StageData, seed_value: int = 0) -> void:
	data = p_data
	_rng.seed = seed_value if seed_value != 0 else 7
	_build_background()
	_build_layers()
	_build_particles()
	_build_lights()
	_build_walls()
	_build_lightning()


func _quality() -> int:
	return int(SettingsManager.quality())


func _build_background() -> void:
	_bg_layer = CanvasLayer.new()
	_bg_layer.layer = -10
	add_child(_bg_layer)
	var bg := ColorRect.new()
	bg.color = data.background_color
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_layer.add_child(bg)


func _build_layers() -> void:
	for layer in data.get_layers():
		var px := Parallax2D.new()
		px.scroll_scale = layer.scroll_scale
		px.ignore_camera_scroll = true
		px.z_index = layer.z_index
		px.name = "Layer_%s" % layer.texture.resource_path.get_file().get_basename()
		var spr := Sprite2D.new()
		spr.texture = layer.texture
		spr.centered = true
		spr.position = layer.center
		spr.modulate = layer.modulate * data.ambient_tint
		px.add_child(spr)
		add_child(px)
		parallax_layers.append(px)


## Atualiza o deslocamento das camadas a partir do centro atual da câmera.
func update_parallax(view_center: Vector2) -> void:
	var off := view_center - data.camera_rest_center
	for px in parallax_layers:
		px.screen_offset = off


func _particles(tex_path: String, amount: int) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = load(tex_path) as Texture2D
	p.amount = maxi(2, int(round(float(amount) * float(SettingsManager.particle_multiplier()))))
	p.local_coords = false
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.preprocess = 4.0
	add_child(p)
	return p


func _fade_ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(c.r, c.g, c.b, 0.0))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	g.add_point(0.15, c)
	g.add_point(0.75, Color(c.r, c.g, c.b, c.a * 0.7))
	return g


func _build_particles() -> void:
	var kinds := data.ambient_particles
	if kinds.has("embers"):
		var e := _particles("res://assets/sprites/vfx/particle.png", 70)
		e.position = Vector2(0, 640)
		e.emission_rect_extents = Vector2(1000, 30)
		e.lifetime = 4.5
		e.direction = Vector2(0, -1)
		e.spread = 25.0
		e.gravity = Vector2(18, -25)
		e.initial_velocity_min = 40.0
		e.initial_velocity_max = 110.0
		e.scale_amount_min = 0.15
		e.scale_amount_max = 0.45
		e.color_ramp = _fade_ramp(Color(1.0, 0.6, 0.2, 1.0))
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		e.material = mat
		e.z_index = 15
	if kinds.has("ash"):
		var a := _particles("res://assets/sprites/vfx/particle.png", 60)
		a.position = Vector2(0, -20)
		a.emission_rect_extents = Vector2(1100, 20)
		a.lifetime = 9.0
		a.direction = Vector2(0.3, 1)
		a.spread = 20.0
		a.gravity = Vector2(10, 20)
		a.initial_velocity_min = 15.0
		a.initial_velocity_max = 40.0
		a.scale_amount_min = 0.1
		a.scale_amount_max = 0.3
		a.color_ramp = _fade_ramp(Color(0.75, 0.72, 0.7, 0.8))
		a.z_index = -5
	if kinds.has("leaves"):
		var l := _particles("res://assets/sprites/vfx/leaf.png", 18)
		l.position = Vector2(0, -30)
		l.emission_rect_extents = Vector2(1100, 20)
		l.lifetime = 8.0
		l.direction = Vector2(0.5, 1)
		l.spread = 30.0
		l.gravity = Vector2(14, 28)
		l.initial_velocity_min = 20.0
		l.initial_velocity_max = 50.0
		l.angular_velocity_min = -120.0
		l.angular_velocity_max = 120.0
		l.angle_min = 0.0
		l.angle_max = 360.0
		l.scale_amount_min = 0.6
		l.scale_amount_max = 1.1
		l.color_ramp = _fade_ramp(Color(0.95, 0.8, 0.6, 1.0))
		l.z_index = 12
	if kinds.has("smoke") and _quality() >= 1:
		var s := _particles("res://assets/sprites/vfx/glow.png", 14)
		s.position = Vector2(0, 600)
		s.emission_rect_extents = Vector2(1000, 20)
		s.lifetime = 7.0
		s.direction = Vector2(0.2, -1)
		s.spread = 15.0
		s.gravity = Vector2(6, -6)
		s.initial_velocity_min = 10.0
		s.initial_velocity_max = 28.0
		s.scale_amount_min = 2.5
		s.scale_amount_max = 4.5
		s.color_ramp = _fade_ramp(Color(0.18, 0.15, 0.16, 0.45))
		s.z_index = -8


func _build_lights() -> void:
	if _quality() < 2:
		return
	var tex := load("res://assets/sprites/vfx/glow.png") as Texture2D
	for pos in FIRE_LIGHTS:
		var l := Sprite2D.new()
		l.texture = tex
		l.position = pos
		l.scale = Vector2(3.4, 2.2)
		l.modulate = data.light_color
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		l.material = mat
		l.z_index = -9
		add_child(l)
		_lights.append(l)


func _build_walls() -> void:
	var specs: Array = [
		[Vector2(data.x_min - 34.0, 0.0), Vector2.RIGHT],
		[Vector2(data.x_max + 34.0, 0.0), Vector2.LEFT],
		[Vector2(0.0, data.ground_y), Vector2.UP],
	]
	for spec in specs:
		var body := StaticBody2D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = spec[0] as Vector2
		var shape := CollisionShape2D.new()
		var wb := WorldBoundaryShape2D.new()
		wb.normal = spec[1] as Vector2
		shape.shape = wb
		body.add_child(shape)
		add_child(body)
		walls.append(body)


func _build_lightning() -> void:
	_lightning_timer = _rng.randf_range(5.0, 10.0)


func _process(delta: float) -> void:
	if data == null:
		return
	_time += delta
	for i in _lights.size():
		var l := _lights[i]
		var f := 0.82 + 0.12 * sin(_time * 7.0 + float(i) * 1.7) + 0.06 * sin(_time * 17.0 + float(i))
		l.modulate.a = data.light_color.a * f
	if not data.lightning or _quality() < 1:
		return
	_lightning_timer -= delta
	if _lightning_timer <= 0.0:
		_lightning_timer = _rng.randf_range(7.0, 15.0)
		_lightning_seq = [0.0, 0.09, 0.2]
	if not _lightning_seq.is_empty():
		_lightning_seq[0] -= delta
		if _lightning_seq[0] <= 0.0:
			_lightning_seq.pop_front()
			_flash_value = _rng.randf_range(0.5, 1.0)
	_flash_value = move_toward(_flash_value, 0.0, delta * 3.0)
	# o relâmpago ilumina apenas as camadas mais distantes (céu e montanhas)
	for i in mini(2, parallax_layers.size()):
		var k := _flash_value * (1.0 if i == 0 else 0.6)
		parallax_layers[i].modulate = Color(1.0 + 1.4 * k, 1.0 + 1.4 * k, 1.0 + 1.9 * k)
