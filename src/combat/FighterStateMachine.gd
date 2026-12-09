class_name FighterStateMachine
extends RefCounted
## Máquina de estados hierárquica (HFSM) genérica.
## - Cada estado pode ter um pai; a atualização percorre a cadeia do ancestral mais alto até a folha.
## - Se um estado (pai ou filho) provocar uma transição, o restante da cadeia é ignorado neste tick.
## - Transições executam exit() até o ancestral comum e enter() descendo até o novo estado.

signal state_changed(from_state: int, to_state: int)


class StateDef:
	extends RefCounted
	var id: int = -1
	var name: StringName = &""
	var parent: int = -1
	var on_enter: Callable
	var on_update: Callable
	var on_exit: Callable


var states: Dictionary = {}
var current: int = -1
var previous: int = -1
var time_in_state: float = 0.0
var frames_in_state: int = 0
var transitions: int = 0
var _changed_this_tick: bool = false


func add_state(id: int, state_name: StringName, parent: int = -1, on_enter: Callable = Callable(),
		on_update: Callable = Callable(), on_exit: Callable = Callable()) -> void:
	var s := StateDef.new()
	s.id = id
	s.name = state_name
	s.parent = parent
	s.on_enter = on_enter
	s.on_update = on_update
	s.on_exit = on_exit
	states[id] = s


func start(id: int) -> void:
	current = -1
	change(id)


func parent_of(id: int) -> int:
	if not states.has(id):
		return -1
	return (states[id] as StateDef).parent


func ancestors(id: int) -> Array[int]:
	var out: Array[int] = []
	var s := parent_of(id)
	while s != -1:
		out.append(s)
		s = parent_of(s)
	return out


func is_in(id: int) -> bool:
	var s := current
	while s != -1:
		if s == id:
			return true
		s = parent_of(s)
	return false


func state_name(id: int = -2) -> StringName:
	var sid := current if id == -2 else id
	if states.has(sid):
		return (states[sid] as StateDef).name
	return &"<none>"


func _common_ancestor(a: int, b: int) -> int:
	if a == -1 or b == -1:
		return -1
	var chain_a: Array[int] = [a]
	chain_a.append_array(ancestors(a))
	var s := b
	while s != -1:
		if chain_a.has(s):
			return s
		s = parent_of(s)
	return -1


func change(id: int) -> void:
	if not states.has(id):
		push_error("FighterStateMachine: estado inexistente %d" % id)
		return
	var from := current
	var common := -1
	if from == id:
		# reentrada: sai e entra novamente apenas da folha
		common = parent_of(id)
	else:
		common = _common_ancestor(from, id)
	var s := from
	while s != -1 and s != common:
		var def := states[s] as StateDef
		if def.on_exit.is_valid():
			def.on_exit.call(id)
		s = def.parent
	previous = from
	current = id
	time_in_state = 0.0
	frames_in_state = 0
	transitions += 1
	_changed_this_tick = true
	var chain: Array[int] = []
	s = id
	while s != -1 and s != common:
		chain.push_front(s)
		s = parent_of(s)
	for c in chain:
		var cdef := states[c] as StateDef
		if cdef.on_enter.is_valid():
			cdef.on_enter.call(from)
	state_changed.emit(from, id)


func update(delta: float) -> void:
	if current == -1:
		return
	_changed_this_tick = false
	var chain: Array[int] = ancestors(current)
	chain.reverse()
	chain.append(current)
	for sid in chain:
		var def := states[sid] as StateDef
		if def.on_update.is_valid():
			def.on_update.call(delta)
		if _changed_this_tick:
			return
	time_in_state += delta
	frames_in_state += 1
