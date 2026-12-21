extends Node
## Dev tool (not shipped): renders the real UI and saves PNG screenshots.
##   xvfb-run godot --path . --rendering-driver opengl3 res://tools/screenshot.tscn -- --out=/abs/dir
## Uses an isolated save dir so it never touches real progress.

func _ready() -> void:
	var out := "user://screenshots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	SaveManager.save_dir = "user://screenshot_saves"
	for f in ["oil_empire_save.json", "oil_empire_save.json.bak"]:
		DirAccess.remove_absolute(SaveManager.save_dir.path_join(f))
	TranslationServer.set_locale("en")
	var main: Control = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _settle(40)
	await _shot(out, "01_menu_en")
	main.menu.continue_button.pressed.emit()
	GameManager.advance(28.0)
	await _settle(50)
	await _shot(out, "02_garage_en")
	GameManager.state.cash = 400.0
	GameManager.purchase_upgrade("dispenser_speed")
	GameManager.buy_fuel_batch()
	GameManager.advance(70.0)
	await _settle(30)
	await _shot(out, "03_garage_progress_en")
	main.game_screen.get_child(0).get_child(2).scroll_vertical = 600
	await _settle(10)
	await _shot(out, "04_garage_scrolled_en")
	LocalizationManager.set_language("ru")
	await _settle(10)
	main.game_screen.get_child(0).get_child(2).scroll_vertical = 0
	await _settle(10)
	await _shot(out, "05_garage_ru")
	main.notify("NOTIFY_NEWER_VERSION")
	await _settle(15)
	await _shot(out, "05b_toast_long_ru")
	main.notify("NOTIFY_NO_CASH")
	await _settle(15)
	await _shot(out, "05c_toast_short_ru")
	main.nav_buttons["settings"].pressed.emit()
	await _settle(20)
	await _shot(out, "06_settings_ru")
	main.settings_screen.reset_button.pressed.emit()
	await _settle(20)
	await _shot(out, "07_reset_dialog_ru")
	LocalizationManager.set_language("en")
	get_tree().quit()


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("saved ", name)
