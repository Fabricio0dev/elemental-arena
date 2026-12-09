class_name StageVote
extends RefCounted
## Motor de votação multi-cenário. Vence o mais votado; empate = sorteio determinístico
## a partir de uma semente sincronizada pelo Host (todos os dispositivos chegam ao mesmo resultado).


## votes: Dictionary { voter_id(String) : stage_id(String/StringName) }
## available: ids de arenas válidas (votos inválidos são descartados).
static func tally(votes: Dictionary, seed_value: int, available: PackedStringArray = PackedStringArray()) -> String:
	var counts: Dictionary = {}
	for voter in votes.keys():
		var stage := String(votes[voter])
		if stage.is_empty():
			continue
		if not available.is_empty() and not available.has(stage):
			continue
		counts[stage] = int(counts.get(stage, 0)) + 1
	if counts.is_empty():
		if available.is_empty():
			return ""
		return _pick(available, seed_value)
	var best := 0
	for stage in counts.keys():
		best = maxi(best, int(counts[stage]))
	var candidates := PackedStringArray()
	for stage in counts.keys():
		if int(counts[stage]) == best:
			candidates.append(String(stage))
	if candidates.size() == 1:
		return candidates[0]
	return _pick(candidates, seed_value)


static func _pick(candidates: PackedStringArray, seed_value: int) -> String:
	var sorted := candidates.duplicate()
	sorted.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return sorted[rng.randi_range(0, sorted.size() - 1)]


static func is_tie(votes: Dictionary) -> bool:
	var counts: Dictionary = {}
	for voter in votes.keys():
		var stage := String(votes[voter])
		counts[stage] = int(counts.get(stage, 0)) + 1
	var best := 0
	var n_best := 0
	for stage in counts.keys():
		var c := int(counts[stage])
		if c > best:
			best = c
			n_best = 1
		elif c == best:
			n_best += 1
	return n_best > 1
