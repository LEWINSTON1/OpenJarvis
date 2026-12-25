extends Node
## Autoload "Settings": player preferences, stored separately from game
## progress so a progress reset never touches them.

signal changed(key: String)

const PATH := "user://settings.cfg"
const DEFAULTS := {
	"language": "",            # "" = follow the device language
	"master_volume": 1.0,      # 0..1
	"music_volume": 0.7,       # 0..1
	"sfx_volume": 0.8,         # 0..1
	"music_on": true,
	"sfx_on": true,
	"vibration": true,
	"analytics_consent": false,
	"home_camera": [],         # where the map was left: pan, pan, zoom
	"graphics_high": true,     # shadows and smooth edges in the 3D world
}

var path := PATH
var _values: Dictionary = DEFAULTS.duplicate()

## Kept for existing callers: the chosen language code.
var language: String:
	get: return str(_values["language"])


func _ready() -> void:
	load_from_disk()


func load_from_disk() -> void:
	_values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for key in DEFAULTS:
		var v: Variant = cfg.get_value("general", key, DEFAULTS[key])
		if typeof(v) == typeof(DEFAULTS[key]) or (DEFAULTS[key] is float and v is int):
			_values[key] = v
	# Before 1.3 the tune was mixed for a default of 0.5: whoever never moved
	# the slider gets the new default.
	if not cfg.has_section_key("general", "music_on") and is_equal_approx(float(_values["music_volume"]), 0.5):
		_values["music_volume"] = DEFAULTS["music_volume"]
	for key in ["master_volume", "music_volume", "sfx_volume"]:
		_values[key] = clampf(float(_values[key]), 0.0, 1.0)


func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key) or _values[key] == value:
		return
	if DEFAULTS[key] is float:
		value = clampf(float(value), 0.0, 1.0)
	_values[key] = value
	_store()
	changed.emit(key)


func set_language(code: String) -> void:
	set_value("language", code)


func _store() -> void:
	var cfg := ConfigFile.new()
	for key in _values:
		cfg.set_value("general", key, _values[key])
	var err := cfg.save(path)
	if err != OK:
		push_warning("Settings: could not save (%d)" % err)
