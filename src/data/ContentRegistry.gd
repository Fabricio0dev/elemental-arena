class_name ContentRegistry
extends RefCounted
## Registro central e escalável de lutadores e arenas.
## Para adicionar conteúdo basta incluir o caminho do novo .tres nas listas abaixo.

const FIGHTER_PATHS = [
	"res://src/data/resources/fighter_fabricio.tres",
	"res://src/data/resources/fighter_fabio.tres",
]

const STAGE_PATHS = [
	"res://src/data/resources/stage_destroyed_forest.tres",
]

static var _fighters: Array[FighterData] = []
static var _stages: Array[StageData] = []


## Libera os recursos em cache (usado ao encerrar a suíte de testes).
static func clear_cache() -> void:
	_fighters.clear()
	_stages.clear()


static func fighters() -> Array[FighterData]:
	if _fighters.is_empty():
		for p: String in FIGHTER_PATHS:
			var f := load(p) as FighterData
			if f != null:
				_fighters.append(f)
			else:
				push_error("ContentRegistry: falha ao carregar lutador %s" % p)
	return _fighters


static func stages() -> Array[StageData]:
	if _stages.is_empty():
		for p: String in STAGE_PATHS:
			var s := load(p) as StageData
			if s != null:
				_stages.append(s)
			else:
				push_error("ContentRegistry: falha ao carregar arena %s" % p)
	return _stages


static func get_fighter(fighter_id: StringName) -> FighterData:
	for f in fighters():
		if f.id == fighter_id:
			return f
	return null


static func get_stage(stage_id: StringName) -> StageData:
	for s in stages():
		if s.id == stage_id:
			return s
	return null


static func fighter_index(fighter_id: StringName) -> int:
	var list := fighters()
	for i in list.size():
		if list[i].id == fighter_id:
			return i
	return -1


static func default_opponent(fighter_id: StringName) -> StringName:
	for f in fighters():
		if f.id != fighter_id:
			return f.id
	return fighter_id
