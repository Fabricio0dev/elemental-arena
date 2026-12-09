class_name ChordInputResolver
extends RefCounted
## Resolve o acorde C + B (Especial) com janela de simultaneidade de 55 ms.
## Um toque isolado em B ou C fica pendente por até 55 ms aguardando o outro botão;
## assim nunca são disparadas duas magias por engano.

enum Result { NONE, WEAK, STRONG, CHORD }

const WINDOW := 0.055

var _pending: int = 0
var _elapsed: float = 0.0


func reset() -> void:
	_pending = 0
	_elapsed = 0.0


func is_pending() -> bool:
	return _pending != 0


## pressed_mask: botões que passaram de solto para pressionado neste tick.
func update(pressed_mask: int, delta: float) -> int:
	var b := (pressed_mask & InputUtils.BTN_B) != 0
	var c := (pressed_mask & InputUtils.BTN_C) != 0
	if b and c:
		reset()
		return Result.CHORD
	if _pending != 0:
		_elapsed += delta
		var other_pressed := (_pending == InputUtils.BTN_B and c) or (_pending == InputUtils.BTN_C and b)
		if _elapsed <= WINDOW + 0.0001:
			if other_pressed:
				reset()
				return Result.CHORD
			return Result.NONE
		# janela expirou: resolve o botão pendente isolado
		var resolved: int = Result.WEAK if _pending == InputUtils.BTN_B else Result.STRONG
		reset()
		if b:
			_pending = InputUtils.BTN_B
		elif c:
			_pending = InputUtils.BTN_C
		return resolved
	if b:
		_pending = InputUtils.BTN_B
		_elapsed = 0.0
	elif c:
		_pending = InputUtils.BTN_C
		_elapsed = 0.0
	return Result.NONE
