class_name StageData
extends Resource
## Configuração completa de uma arena. Adicionar uma arena = novo .tres + registro no ContentRegistry.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var preview: Texture2D
## Lista de StageLayerData (do fundo para a frente).
@export var layers: Array = []
@export_group("Limites")
@export var ground_y: float = 610.0
@export var x_min: float = -880.0
@export var x_max: float = 880.0
@export var camera_limit_left: int = -960
@export var camera_limit_right: int = 960
@export var camera_limit_top: int = -120
@export var camera_limit_bottom: int = 760
@export var camera_rest_center: Vector2 = Vector2(0.0, 360.0)
@export var spawn_offset: float = 260.0
@export_group("Atmosfera")
@export var background_color: Color = Color(0.09, 0.05, 0.16)
@export var ambient_tint: Color = Color(1.0, 1.0, 1.0)
@export var light_color: Color = Color(1.0, 0.55, 0.3, 0.35)
@export var ambient_particles: PackedStringArray = PackedStringArray(["embers", "ash", "leaves", "smoke"])
@export var lightning: bool = true
@export var music: StringName = &"battle_theme"


func get_layers() -> Array[StageLayerData]:
	var out: Array[StageLayerData] = []
	for l in layers:
		var layer := l as StageLayerData
		if layer != null:
			out.append(layer)
	return out
