extends Node
## Dev tool (not shipped): PNG screenshots of the version 1.0 screens.
##   xvfb-run godot --path . --rendering-driver opengl3 res://tools/screenshot_empire.tscn -- --out=/abs/dir [--part=1|2|3]
## Parts can run at the same time (each with its own XDG_DATA_HOME).

var out := "user://screenshots"
var main: Control


func _ready() -> void:
	var part := "0"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--part="):
			part = a.substr(7)
	DirAccess.make_dir_recursive_absolute(out)
	SaveManager.save_dir = "user://shots_empire_%s" % part
	for f in ["oil_empire_save.json", "oil_empire_save.json.bak"]:
		DirAccess.remove_absolute(SaveManager.save_dir.path_join(f))
	TranslationServer.set_locale("ru")
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _settle(20)
	main.menu.continue_button.pressed.emit()
	if part in ["0", "1"]:
		await _start()
	else:
		await _settle(5)
	await _grow()
	if part in ["0", "2"]:
		await _company()
	if part in ["0", "3"]:
		await _world()
	if part in ["0", "4"]:
		await _home()
	get_tree().quit()


func _start() -> void:
	await _settle(160)
	await _shot("30_intro_ru")
	var intro := main.top_dialog() as IntroOverlay
	for i in 6:
		if is_instance_valid(intro) and not intro.is_queued_for_deletion():
			intro.buy_button.pressed.emit()
			await _settle(6)
	await _settle(30)
	await _shot("31_home_level1_ru")
	main.nav_buttons["industry"].pressed.emit()
	await _settle(20)
	await _shot("32_locked_tab_ru")
	_close_all()
	GameManager.state.player["bonus_xp"] = Player.xp_for(GameManager.config, 5) + 5.0
	GameManager._periodic_checks()
	await _settle(80)
	await _shot("33_level_up_ru")
	_close_all()
	main.open_dialog(RoadmapSheet.new())
	await _settle(30)
	await _shot("34_roadmap_ru")
	_close_all()


## A company at stage 6 with a bit of everything.
func _grow() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.player["intro_done"] = true
	st.player["level"] = 20
	st.player["points"] = 6
	st.player["tokens"] = 4
	st.stage = 6
	st.cash = 4e7
	st.brand["reputation"] = 78.0
	for u in [["dispenser_speed", 8], ["tank_capacity", 6], ["customer_traffic", 5], ["fuel_attendant", 1], ["parking", 2], ["modern_equipment", 2], ["auto_checkout", 2]]:
		st.upgrade_levels[u[0]] = u[1]
	st.fuel_l = 400.0
	for t in ["roadside", "highway"]:
		GameManager.buy_station(t)
	GameManager.buy_field("prairie")
	for i in 3:
		GameManager.drill_well(0)
	GameManager.build_refinery()
	GameManager.buy_truck()
	for i in 3:
		GameManager.upgrade_cafe()
	GameManager.fill_cafe()
	for r in ["barista", "cashier", "cook", "engineer", "accountant"]:
		GameManager.hire_staff(r, 0)
	for p in ["greenhill", "ironford", "northgate"]:
		GameManager.open_city(p)
		GameManager.buy_land(p)
		GameManager.build_in_city(p, "station")
	GameManager.state.world["t"] = 100.0
	st.player["bonus_xp"] = Player.xp_for(cfg, 17)
	GameManager.stage_unlocked.emit(6)
	GameManager.advance(20.0)
	st.player["level"] = 19  # as if every level window had been seen
	st.player["bonus_xp"] = Player.xp_for(cfg, 19) + 30.0 - (Player.xp(st, cfg) - float(st.player["bonus_xp"]))
	_close_all()
	await _settle(10)
	_close_all()


func _company() -> void:
	main.show_screen("company")
	var i := 40
	for p in ["enterprises", "staff", "skills", "market", "brand", "lab"]:
		main.company_screen.show_page(p)
		await _settle(20)
		var scroll: ScrollContainer = main.company_screen.get_child(0)
		scroll.scroll_vertical = 330
		await _settle(10)
		await _shot("%d_company_%s_ru" % [i, p])
		scroll.scroll_vertical = 0
		i += 1
	main.open_dialog(DealSheet.new("blue"))
	await _settle(30)
	await _shot("46_deal_ru")
	_close_all()


func _world() -> void:
	main.show_screen("map")
	await _settle(30)
	await _shot("50_map_ru")
	main.map_screen.pick("ironford")
	main.map_screen.scroll.scroll_vertical = 700
	await _settle(20)
	await _shot("51_city_ru")
	Events.start(GameManager.state, GameManager.config, "special_order" if not Events.get_def(GameManager.config, "special_order").is_empty() else str(Events.all(GameManager.config).filter(func(e: Dictionary) -> bool: return e.has("options"))[0]["id"]))
	main.open_dialog(EventDialog.new())
	await _settle(20)
	await _shot("52_event_ru")
	_close_all()
	main.show_screen("industry")
	await _settle(20)
	main.industry_screen.get_child(0).scroll_vertical = 330
	await _settle(10)
	await _shot("53_chain_ru")
	main.show_screen("home")
	main.go_to("cafe")
	await _settle(30)
	await _shot("54_cafe_ru")
	(main.top_dialog() as Sheet).scroll.scroll_vertical = 1500
	await _settle(10)
	await _shot("55_cafe_menu_ru")
	_close_all()


func _home() -> void:
	main.show_screen("home")
	await _settle(80)
	await _shot("60_home_day_ru")
	main.game_screen._scroll.scroll_vertical = 480
	await _settle(10)
	await _shot("61_home_cards_ru")
	main.game_screen._scroll.scroll_vertical = 0
	for s in Sites.all(GameManager.config):
		GameManager.upgrade_site(s["id"])
	GameManager.upgrade_cafe()
	GameManager.upgrade_cafe()
	_close_all()
	await _settle(150)
	await _shot("62_home_all_objects_ru")
	var cfg: GameConfig = GameManager.config
	var want := {"night": 0, "rain": 0, "snow": 0, "fog": 0}
	for k in 600:
		var t := 480.0 + k * 40.0 + 3.0
		var w: String = Clockwork.weather_at(cfg, t)["id"]
		var phase := Clockwork.day_phase(cfg, t)
		var hour := "night" if phase > 0.78 and phase < 0.9 and w == "sunny" else w
		if phase > 0.5 and hour != "night":
			continue
		if want.has(hour) and typeof(want[hour]) == TYPE_INT:
			want[hour] = t
	for id in want:
		GameManager.state.world["t"] = float(want[id])
		for i in 60:
			main.world.sky.tick(0.2, false)
		await _settle(12)
		await _shot("63_%s_ru" % id)


func _close_all() -> void:
	main._waiting.clear()
	while main.top_dialog():
		main.top_dialog().free()


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(shot: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(shot + ".png"))
	print("saved ", shot)
