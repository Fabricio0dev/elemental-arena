class_name BattleCamera
extends Camera2D
## Câmera de luta: acompanha o ponto médio dos lutadores, aproxima (zoom 1.0–1.15) quando estão
## perto, respeita os limites da arena e aplica tremor por "trauma" (golpes fortes, Especial).

const ZOOM_MIN := 1.0
const ZOOM_MAX := 1.15
const FOLLOW_SPEED := 7.0
const ZOOM_SPEED := 3.0
const MAX_SHAKE := Vector2(18.0, 12.0)
const TRAUMA_DECAY := 1.6

var stage: StageData
var fighters: Array[FighterController] = []
var trauma: float = 0.0
var shake_enabled: bool = true

var _focus_pos: Vector2 = Vector2.ZERO
var _focus_timer: float = 0.0
var _focus_zoom: float = ZOOM_MAX
var _noise := FastNoiseLite.new()
var _noise_t: float = 0.0
var _zoom_value: float = ZOOM_MIN


func _init() -> void:
	_noise.seed = 1337
	_noise.frequency = 0.9
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	position_smoothing_enabled = false
	ignore_rotation = true


func setup(p_stage: StageData, p_fighters: Array[FighterController]) -> void:
	stage = p_stage
	fighters = p_fighters
	limit_left = stage.camera_limit_left
	limit_right = stage.camera_limit_right
	limit_top = 0
	limit_bottom = 720
	snap_to_target()


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## Enquadra um ponto por alguns instantes (início do Especial, nocaute).
func focus_on(pos: Vector2, duration: float, zoom_level: float = ZOOM_MAX) -> void:
	_focus_pos = pos
	_focus_timer = duration
	_focus_zoom = clampf(zoom_level, ZOOM_MIN, ZOOM_MAX + 0.1)


func snap_to_target() -> void:
	_zoom_value = _target_zoom()
	zoom = Vector2.ONE * _zoom_value
	position = _clamp_center(_target_center(), _zoom_value)
	reset_smoothing()


func _view_size() -> Vector2:
	return get_viewport_rect().size


func _target_zoom() -> float:
	if _focus_timer > 0.0:
		return _focus_zoom
	if fighters.size() < 2:
		return ZOOM_MIN
	var sep := absf(fighters[0].position.x - fighters[1].position.x)
	var vw := _view_size().x
	return clampf(vw * 0.9 / (sep + 460.0), ZOOM_MIN, ZOOM_MAX)


func _target_center() -> Vector2:
	if stage == null:
		return Vector2(0.0, 360.0)
	if _focus_timer > 0.0:
		return _focus_pos
	if fighters.size() < 2:
		return stage.camera_rest_center
	var mid := (fighters[0].position.x + fighters[1].position.x) * 0.5
	var highest := minf(fighters[0].position.y, fighters[1].position.y)
	var raise := clampf((stage.ground_y - highest) * 0.3, 0.0, 60.0)
	# base da visão alinhada ao rodapé da arte; sobe um pouco quando alguém pula (se houver zoom)
	var half_h := _view_size().y / (2.0 * _zoom_value)
	return Vector2(mid, 720.0 - half_h - raise)


## Mantém a visão dentro da arte da arena (horizontal pelos limites, vertical 0..720).
func _clamp_center(c: Vector2, z: float) -> Vector2:
	var half := _view_size() / (2.0 * z)
	var left := float(stage.camera_limit_left) + half.x if stage != null else -INF
	var right := float(stage.camera_limit_right) - half.x if stage != null else INF
	var out := c
	out.x = clampf(c.x, left, right) if left <= right else (left + right) * 0.5
	out.y = clampf(c.y, half.y, 720.0 - half.y) if half.y <= 360.0 else 360.0
	return out


func _process(delta: float) -> void:
	if stage == null:
		return
	_focus_timer = maxf(0.0, _focus_timer - delta)
	_zoom_value = lerpf(_zoom_value, _target_zoom(), 1.0 - exp(-ZOOM_SPEED * delta))
	zoom = Vector2.ONE * _zoom_value
	var target := _clamp_center(_target_center(), _zoom_value)
	position = position.lerp(target, 1.0 - exp(-FOLLOW_SPEED * delta))
	position = _clamp_center(position, _zoom_value)
	_noise_t += delta * 60.0
	if trauma > 0.0 and shake_enabled:
		var k := trauma * trauma
		offset = Vector2(MAX_SHAKE.x * k * _noise.get_noise_2d(_noise_t, 0.0),
				MAX_SHAKE.y * k * _noise.get_noise_2d(0.0, _noise_t))
		trauma = maxf(0.0, trauma - TRAUMA_DECAY * delta)
	else:
		offset = Vector2.ZERO


## Centro efetivo da tela (inclui tremor) usado pelas camadas de parallax.
func view_center() -> Vector2:
	return position + offset
