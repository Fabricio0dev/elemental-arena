extends Node
## Persistência de configurações em user://settings.cfg (áudio, gráficos, FPS, controles, nome LAN).

const DEFAULT_PATH := "user://settings.cfg"
const SECTION := "settings"

enum Quality { LOW, MEDIUM, HIGH }

const DEFAULTS := {
	"master_volume": 0.9,
	"music_volume": 0.75,
	"sfx_volume": 0.9,
	"quality": 1,
	"fps_limit": 60,
	"controls_scale": 1.0,
	"controls_opacity": 0.75,
	"player_name": "",
	"player_id": "",
	"vibration": true,
}

var config_path: String = DEFAULT_PATH
var values: Dictionary = {}


func _ready() -> void:
	load_settings()
	apply_all()


func load_settings(path: String = "") -> void:
	if not path.is_empty():
		config_path = path
	values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	var err := cfg.load(config_path)
	if err == OK:
		for key: String in DEFAULTS.keys():
			if cfg.has_section_key(SECTION, key):
				values[key] = cfg.get_value(SECTION, key)
	_sanitize()
	var dirty := false
	if String(values["player_id"]).is_empty():
		values["player_id"] = LanProtocol.generate_uuid()
		dirty = true
	if String(values["player_name"]).is_empty():
		values["player_name"] = "Lutador%d" % (randi() % 900 + 100)
		dirty = true
	if dirty or err != OK:
		save_settings()


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	for key: String in values.keys():
		cfg.set_value(SECTION, key, values[key])
	var err := cfg.save(config_path)
	if err != OK:
		push_warning("SettingsManager: não foi possível salvar %s (%s)" % [config_path, error_string(err)])
	return err


func get_value(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant, persist: bool = true) -> void:
	if not DEFAULTS.has(key):
		push_warning("SettingsManager: chave desconhecida %s" % key)
		return
	values[key] = value
	_sanitize()
	apply_key(key)
	if persist:
		save_settings()
	EventBus.settings_changed.emit(key)


func _sanitize() -> void:
	values["master_volume"] = clampf(float(values["master_volume"]), 0.0, 1.0)
	values["music_volume"] = clampf(float(values["music_volume"]), 0.0, 1.0)
	values["sfx_volume"] = clampf(float(values["sfx_volume"]), 0.0, 1.0)
	values["quality"] = clampi(int(values["quality"]), Quality.LOW, Quality.HIGH)
	values["fps_limit"] = 30 if int(values["fps_limit"]) <= 30 else 60
	values["controls_scale"] = clampf(float(values["controls_scale"]), 0.8, 1.3)
	values["controls_opacity"] = clampf(float(values["controls_opacity"]), 0.25, 1.0)
	values["player_name"] = LanProtocol.sanitize_name(String(values["player_name"])) if not String(values["player_name"]).is_empty() else ""
	values["vibration"] = bool(values["vibration"])


func apply_all() -> void:
	for key: String in values.keys():
		apply_key(key)


func apply_key(key: String) -> void:
	match key:
		"fps_limit":
			Engine.max_fps = int(values["fps_limit"])
		"master_volume", "music_volume", "sfx_volume":
			var am := get_node_or_null("/root/AudioManager")
			if am != null:
				am.call("apply_volumes")


# Atalhos ---------------------------------------------------------------------------------------
func quality() -> int:
	return int(values.get("quality", Quality.MEDIUM))


func particle_multiplier() -> float:
	match quality():
		Quality.LOW:
			return 0.4
		Quality.MEDIUM:
			return 0.75
	return 1.0


func glow_enabled() -> bool:
	return quality() >= Quality.MEDIUM


func full_lighting() -> bool:
	return quality() == Quality.HIGH


func player_name() -> String:
	return String(values.get("player_name", "Jogador"))


func player_id() -> String:
	return String(values.get("player_id", ""))
