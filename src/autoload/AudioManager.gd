extends Node
## Pool de SFX de baixa latência + música com crossfade em loop perfeito.

const SFX_DIR := "res://assets/audio/sfx/%s.wav"
const MUSIC_DIR := "res://assets/audio/music/%s.wav"
const POOL_SIZE := 14

var _sfx_players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _cache: Dictionary = {}
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _active_music: AudioStreamPlayer
var _current_music: StringName = &""
var _music_tween: Tween
var _last_play_time: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_sfx_players.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m: AudioStreamPlayer in [_music_a, _music_b]:
		m.bus = &"Music"
		m.volume_db = -80.0
		add_child(m)
		m.finished.connect(_on_music_finished.bind(m))
	_active_music = _music_a
	apply_volumes()


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, &"Master")


func apply_volumes() -> void:
	var sm := get_node_or_null("/root/SettingsManager")
	if sm == null:
		return
	_set_bus_volume("Master", float(sm.call("get_value", "master_volume")))
	_set_bus_volume("Music", float(sm.call("get_value", "music_volume")))
	_set_bus_volume("SFX", float(sm.call("get_value", "sfx_volume")))


func _set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.001)))


func _load(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		push_warning("AudioManager: áudio ausente %s" % path)
		_cache[path] = null
		return null
	var s := load(path) as AudioStream
	_cache[path] = s
	return s


func preload_sfx(names: Array[StringName]) -> void:
	for n in names:
		_load(SFX_DIR % String(n))


## Toca um efeito sonoro sem latência usando o pool (round-robin, sem alocação).
func play_sfx(sfx_name: StringName, volume_db: float = 0.0, pitch_variation: float = 0.05) -> void:
	if sfx_name == &"":
		return
	var now := Time.get_ticks_msec()
	# evita empilhar o mesmo som no mesmo frame
	if _last_play_time.has(sfx_name) and now - int(_last_play_time[sfx_name]) < 25:
		return
	_last_play_time[sfx_name] = now
	var stream := _load(SFX_DIR % String(sfx_name))
	if stream == null:
		return
	var p := _sfx_players[_next_player]
	_next_player = (_next_player + 1) % _sfx_players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	p.play()


func play_music(music_name: StringName, fade: float = 0.8) -> void:
	if music_name == _current_music and _active_music.playing:
		return
	var stream := _load(MUSIC_DIR % String(music_name))
	if stream == null:
		return
	_make_looping(stream)
	_current_music = music_name
	var old := _active_music
	var new_player := _music_b if _active_music == _music_a else _music_a
	_active_music = new_player
	new_player.stream = stream
	new_player.volume_db = -40.0
	new_player.play()
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween().set_parallel(true)
	_music_tween.tween_property(new_player, "volume_db", 0.0, fade)
	if old.playing:
		_music_tween.tween_property(old, "volume_db", -60.0, fade)
		_music_tween.chain().tween_callback(old.stop)


func stop_music(fade: float = 0.6) -> void:
	_current_music = &""
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(_active_music, "volume_db", -60.0, fade)
	_music_tween.tween_callback(_active_music.stop)


func _make_looping(stream: AudioStream) -> void:
	var wav := stream as AudioStreamWAV
	if wav == null:
		return
	if wav.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * float(wav.mix_rate))


func _on_music_finished(player: AudioStreamPlayer) -> void:
	# Fallback de loop caso o stream não suporte loop nativo.
	if player == _active_music and _current_music != &"":
		player.play()
