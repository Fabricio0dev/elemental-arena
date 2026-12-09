class_name SheetAnimData
extends Resource
## Animação em spritesheet (grade hframes x vframes) usada por projéteis e VFX.

@export var texture: Texture2D
@export var hframes: int = 1
@export var vframes: int = 1
@export var frame_count: int = 1
@export var fps: float = 12.0
@export var loop: bool = true
@export var scale: float = 1.0


func duration() -> float:
	return float(frame_count) / maxf(fps, 0.001)


func frame_at(time: float) -> int:
	var f: int = int(floor(time * fps))
	if loop:
		return posmod(f, maxi(frame_count, 1))
	return clampi(f, 0, frame_count - 1)
