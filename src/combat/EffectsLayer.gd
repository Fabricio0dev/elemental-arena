class_name EffectsLayer
extends Node2D
## Camada de efeitos visuais com pooling de sprites animados (faíscas, explosões, ondas de choque).

const SHARED := {
	"hit_spark": ["res://assets/sprites/vfx/hit_spark.png", 6, 1, 6, 30.0],
	"block_spark": ["res://assets/sprites/vfx/block_spark.png", 6, 1, 6, 28.0],
	"shockwave": ["res://assets/sprites/vfx/shockwave.png", 3, 2, 6, 18.0],
	"dust": ["res://assets/sprites/vfx/dust.png", 6, 1, 6, 16.0],
}

var _pool: ObjectPool
var _shared: Dictionary = {}


class Vfx:
	extends Sprite2D
	var anim: SheetAnimData
	var t: float = 0.0
	var speed: float = 1.0


func _ready() -> void:
	_pool = ObjectPool.new(func() -> Node: return Vfx.new(), self, 10)
	for key: String in SHARED.keys():
		var def: Array = SHARED[key]
		var a := SheetAnimData.new()
		a.texture = load(String(def[0])) as Texture2D
		a.hframes = int(def[1])
		a.vframes = int(def[2])
		a.frame_count = int(def[3])
		a.fps = float(def[4])
		a.loop = false
		_shared[key] = a


func shared(key: String) -> SheetAnimData:
	return _shared.get(key) as SheetAnimData


func spawn(anim: SheetAnimData, pos: Vector2, flip: bool = false, scl: float = 1.0, tint: Color = Color.WHITE,
		z: int = 0, rot: float = 0.0, speed: float = 1.0) -> void:
	if anim == null or anim.texture == null:
		return
	var v := _pool.acquire() as Vfx
	v.anim = anim
	v.t = 0.0
	v.speed = speed
	v.texture = anim.texture
	v.hframes = maxi(anim.hframes, 1)
	v.vframes = maxi(anim.vframes, 1)
	v.frame = 0
	v.position = pos
	v.flip_h = flip
	v.rotation = rot
	v.scale = Vector2.ONE * anim.scale * scl
	v.modulate = tint
	v.z_index = z
	v.centered = true


func spawn_shared(key: String, pos: Vector2, scl: float = 1.0, tint: Color = Color.WHITE, flip: bool = false) -> void:
	spawn(shared(key), pos, flip, scl, tint, 5)


func _process(delta: float) -> void:
	for n in _pool.active_nodes().duplicate():
		var v := n as Vfx
		v.t += delta * v.speed
		var f := int(floor(v.t * v.anim.fps))
		if f >= v.anim.frame_count:
			if v.anim.loop:
				f = posmod(f, v.anim.frame_count)
			else:
				_pool.release(v)
				continue
		v.frame = clampi(f, 0, v.hframes * v.vframes - 1)


func clear_all() -> void:
	_pool.release_all()


func active_count() -> int:
	return _pool.active_count()
