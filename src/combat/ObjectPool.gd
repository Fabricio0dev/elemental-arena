class_name ObjectPool
extends RefCounted
## Pool genérico reutilizável: evita instanciar/destruir nós (queue_free) no meio do combate,
## prevenindo picos de alocação. Os nós permanecem na árvore, ocultos e sem processamento.

var _factory: Callable
var _parent: Node
var _free: Array[Node] = []
var _active: Array[Node] = []
var created: int = 0


func _init(factory: Callable, parent: Node, prewarm: int = 0) -> void:
	_factory = factory
	_parent = parent
	for i in prewarm:
		_free.append(_create())


func _create() -> Node:
	var n: Node = _factory.call()
	created += 1
	_park(n)
	if _parent != null and n.get_parent() == null:
		_parent.add_child(n)
	return n


func _park(n: Node) -> void:
	n.process_mode = Node.PROCESS_MODE_DISABLED
	var ci := n as CanvasItem
	if ci != null:
		ci.visible = false


func acquire() -> Node:
	var n: Node = _free.pop_back() if not _free.is_empty() else _create()
	n.process_mode = Node.PROCESS_MODE_INHERIT
	var ci := n as CanvasItem
	if ci != null:
		ci.visible = true
	_active.append(n)
	return n


func release(n: Node) -> void:
	var idx := _active.find(n)
	if idx == -1:
		return
	_active.remove_at(idx)
	_park(n)
	_free.append(n)


func release_all() -> void:
	for n in _active.duplicate():
		release(n)


func active_nodes() -> Array[Node]:
	return _active


func active_count() -> int:
	return _active.size()


func free_count() -> int:
	return _free.size()


## Libera definitivamente todos os nós (troca de cena).
func clear() -> void:
	for n in _active + _free:
		if is_instance_valid(n):
			n.queue_free()
	_active.clear()
	_free.clear()
