extends Node
## Autoload "LocalizationManager": selects the active language.
##
## Strings live in data/localization/strings.csv (keys,en,ru) and are
## imported by Godot into Translation resources registered in
## project.godot. Controls whose text is a translation key update
## automatically; formatted text listens to NOTIFICATION_TRANSLATION_CHANGED.

signal language_changed(code: String)

const SUPPORTED: Array[String] = ["en", "ru"]
const DEFAULT := "en"


func _ready() -> void:
	var code: String = Settings.language
	if not SUPPORTED.has(code):
		code = detect_device_language()
	TranslationServer.set_locale(code)


func detect_device_language() -> String:
	var lang := OS.get_locale_language()
	return lang if SUPPORTED.has(lang) else DEFAULT


func current() -> String:
	var lang := TranslationServer.get_locale().substr(0, 2)
	return lang if SUPPORTED.has(lang) else DEFAULT


## Switches language at runtime (no restart needed) and remembers the choice.
func set_language(code: String) -> void:
	if not SUPPORTED.has(code):
		push_warning("LocalizationManager: unsupported language '%s'" % code)
		return
	TranslationServer.set_locale(code)
	Settings.set_language(code)
	language_changed.emit(code)
