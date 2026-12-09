class_name StageLayerData
extends Resource
## Uma camada de profundidade (Parallax2D) de uma arena.

@export var texture: Texture2D
## 1.0 = acompanha o mundo; < 1.0 = mais distante; > 1.0 = primeiro plano.
@export var scroll_scale: Vector2 = Vector2.ONE
## Centro da textura em coordenadas de mundo quando a câmera está na posição de repouso.
@export var center: Vector2 = Vector2(0.0, 360.0)
@export var z_index: int = 0
@export var modulate: Color = Color.WHITE
## Camadas de primeiro plano são desenhadas na frente dos lutadores.
@export var foreground: bool = false
