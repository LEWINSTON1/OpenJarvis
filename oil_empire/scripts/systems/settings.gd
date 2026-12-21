extends Node
## Autoload "Settings": player preferences, stored separately from game
## progress so a progress reset never touches them.

signal changed(key: String)

const PATH := "user://settings.cfg"

## "" = not chosen yet (LocalizationManager then follows the device locale).
var language := ""


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		language = str(cfg.get_value("general", "language", ""))


func set_language(code: String) -> void:
	if code == language:
		return
	language = code
	_store()
	changed.emit("language")


func _store() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "language", language)
	var err := cfg.save(PATH)
	if err != OK:
		push_warning("Settings: could not save (%d)" % err)
