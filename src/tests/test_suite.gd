extends SceneTree
## Ponto de entrada da suíte automatizada (headless):
##   godot --headless --path . --script res://src/tests/test_suite.gd
## Os autoloads só existem depois que este script é compilado, por isso os casos ficam em
## test_cases.gd, carregado com load() após o primeiro quadro (tipagem estática completa lá).
## Código de saída: 0 = todos os testes passaram; 1 = houve falhas.


func _initialize() -> void:
	print("ELEMENTAL ARENA - suíte de testes automatizados")
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame
	var script := load("res://src/tests/test_cases.gd") as GDScript
	if script == null:
		push_error("Não foi possível carregar test_cases.gd")
		quit(1)
		return
	var cases = script.new()
	var failures: int = await cases.run_all(self)
	await process_frame
	quit(1 if failures > 0 else 0)
