class_name InputUtils
extends RefCounted
## Constantes e utilidades de entrada compartilhadas por toque, teclado, IA e rede.

const DEADZONE := 0.22

## Máscara de botões (layout em diamante).
const BTN_A := 1  ## Chute (inferior)
const BTN_B := 2  ## Magia Fraca (direita)
const BTN_C := 4  ## Magia Forte (superior)
const BTN_D := 8  ## Soco (esquerda)


## Converte um vetor analógico em uma das 8 direções (setores de 45°) ou ZERO dentro da zona morta.
## Eixo Y positivo = para baixo (convenção de tela do Godot).
static func quantize(v: Vector2, deadzone: float = DEADZONE) -> Vector2i:
	if v.length() < deadzone:
		return Vector2i.ZERO
	var sector: int = posmod(int(round(atan2(v.y, v.x) / (PI / 4.0))), 8)
	match sector:
		0:
			return Vector2i(1, 0)
		1:
			return Vector2i(1, 1)
		2:
			return Vector2i(0, 1)
		3:
			return Vector2i(-1, 1)
		4:
			return Vector2i(-1, 0)
		5:
			return Vector2i(-1, -1)
		6:
			return Vector2i(0, -1)
		_:
			return Vector2i(1, -1)


static func buttons_to_string(mask: int) -> String:
	var s := ""
	if mask & BTN_A:
		s += "A"
	if mask & BTN_B:
		s += "B"
	if mask & BTN_C:
		s += "C"
	if mask & BTN_D:
		s += "D"
	return s
