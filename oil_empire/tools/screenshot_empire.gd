extends Node
## Dev tool (not shipped): PNG screenshots of the version 1.0 screens.
##   xvfb-run godot --path . --rendering-driver opengl3 res://tools/screenshot_empire.tscn -- --out=/abs/dir [--part=1..5]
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
	if part == "1":
		await _settle(60)
		await _shot("27_title_ru")
	main.menu.continue_button.pressed.emit()
	if part in ["0", "1"]:
		await _start()
	else:
		await _settle(5)
	if part != "map1":
		await _grow()
	if part in ["0", "2"]:
		await _company()
	if part in ["0", "3"]:
		await _world()
	if part in ["0", "4"]:
		await _home()
	if part == "6":
		await _missions()
	if part in ["0", "5"]:
		await _pages()
	if part in ["0", "7"]:
		await _v2()
	if OS.get_cmdline_user_args().has("--low"):
		Settings.set_value("graphics_high", false)
	if OS.get_cmdline_user_args().has("--en"):
		TranslationServer.set_locale("en")
	if part in ["map1", "map2", "map3"]:
		await _map_story(int(part.trim_prefix("map")))
	if part.begins_with("store"):
		await _store(part.trim_prefix("store_"))
	get_tree().quit()


func _start() -> void:
	await _settle(60)
	var w := main.top_dialog() as WelcomeOverlay
	w.editor.name_field.text = "Нефтяник"
	w.editor.pick("07_woman_entrepreneur")
	await _settle(30)
	await _shot("29_welcome_ru")
	w.start_button.pressed.emit()
	await _settle(160)
	await _shot("30_intro_ru")
	var intro := main.top_dialog() as IntroOverlay
	for i in 6:
		if is_instance_valid(intro) and not intro.is_queued_for_deletion():
			intro.buy_button.pressed.emit()
			await _settle(6)
	await _settle(30)
	await _shot("31_home_level1_ru")
	main.guide._next()
	await _settle(20)
	await _shot("35_guide_ru")
	main.guide.finish()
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
	st.profile["done"] = true
	st.profile["name"] = "Нефтяник"
	st.profile["avatar"] = "07_woman_entrepreneur"
	st.player["seen_features"] = ["guide"]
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


## The screens of version 2.0.
func _v2() -> void:
	var st: GameState = GameManager.state
	for k in 24:
		st.corp["history"].append({"t": k * 480.0, "worth": 4e5 * pow(1.22, k) * (0.9 if k % 5 == 4 else 1.0), "profit": 900.0 * (k + 1), "n": 2 + k / 3})
	st.max_seen_unix = int(Time.get_unix_time_from_datetime_string("2026-12-24T12:00:00"))
	Season.ensure(st, GameManager.config, 0)
	GameManager.hire_station_manager(0)
	GameManager.set_station_auto(0, true)
	GameManager.set_brand("Северный баррель", "tower", "#1F4E9C")
	GameManager.set_logo("shield", "#FFB321" if "#FFB321" in Brand.data(GameManager.config)["colors"] else Brand.data(GameManager.config)["colors"][0])
	var n := 90
	for make in [func() -> Control: return InvestSheet.new(), func() -> Control: return StrategySheet.new(), func() -> Control: return GrowthSheet.new(), func() -> Control: return BonusSheet.new()]:
		main.open_dialog(make.call())
		await _settle(40)
		await _shot("%d_v2_ru" % n)
		n += 1
		if n == 94:
			(main.top_dialog() as Sheet).scroll.scroll_vertical = 900
			await _settle(10)
			await _shot("94_v2_ru")
		_close_all()
	main.show_screen("company")
	main.company_screen.show_page("enterprises")
	main.company_screen.get_child(0).scroll_vertical = 330
	await _settle(20)
	await _shot("95_v2_ru")
	main.show_screen("map")
	n = 96
	for m in ["profit", "rivals", "invest"]:
		main.map_screen.set_mode(m)
		await _settle(10)
		await _shot("%d_v2_ru" % n)
		n += 1
	main.show_screen("stations")
	main.stations_screen.get_child(0).scroll_vertical = 330
	await _settle(20)
	await _shot("99_v2_ru")


## Pictures for the store page: --part=store_en | store_ru, at 1080x1920.
func _store(lang: String) -> void:
	LocalizationManager.set_language(lang)
	GameManager.state.profile["name"] = "Oil King" if lang == "en" else "Нефтебарон"
	GameManager.state.profile["avatar"] = "13_energy_magnate"
	GameManager.state.world["t"] = 100.0
	for s in Sites.all(GameManager.config):
		GameManager.upgrade_site(s["id"])
	GameManager.upgrade_cafe()
	GameManager.fill_cafe()
	for id in ["buy_fuel"]:
		GameManager.claim_mission(id)
	GameManager.fill_tank()
	_close_all()
	for c in main.get_children():
		if c is UnlockBanner:
			c.free()
	main.toast.scale = Vector2.ZERO
	main.show_screen("home")
	main.game_screen.refresh()
	await _settle(60)
	await _shot("1_home")
	if lang == "en":  # the world alone, for the feature graphic
		for c in main.game_screen.get_children():
			c.visible = c == main.game_screen.world_view
		main.game_screen.world_view.markers = [] as Array[Dictionary]
		GameManager.running = false
		main.nav_bar.visible = false
		await _settle(5)
		main.game_screen.world_view.markers = [] as Array[Dictionary]
		await _shot("_scene")
		for c in main.game_screen.get_children():
			c.visible = true
		main.nav_bar.visible = true
		GameManager.running = true
	main.game_screen.open_tab("upgrades")
	await _settle(30)
	await _shot("2_upgrades")
	main.game_screen.close_drawer()
	await _settle(30)
	var cut := StageCutscene.new(4, {"xp": 120, "tokens": 2})
	main.open_dialog(cut)
	cut.skip()
	await _settle(40)
	await _shot("3_refinery")
	_close_all()
	main.show_screen("map")
	await _settle(20)
	await _shot("4_map")
	main.show_screen("home")
	main.go_to("cafe")
	await _settle(30)
	await _shot("5_cafe")
	_close_all()
	main.open_dialog(ProfileSheet.new())
	await _settle(40)
	await _shot("6_profile")
	_close_all()
	main.show_screen("company")
	main.company_screen.show_page("staff")
	main.company_screen.get_child(0).scroll_vertical = 330
	await _settle(20)
	await _shot("7_company")
	main.open_dialog(FinanceSheet.new())
	await _settle(40)
	await _shot("8_finance")
	_close_all()


func _pages() -> void:
	main.show_screen("home")
	var i := 70
	for make in [func() -> Control: return ProfileSheet.new(), func() -> Control: return ProfileEditSheet.new(), func() -> Control: return LevelSheet.new(),
			func() -> Control: return FinanceSheet.new(), func() -> Control: return HistorySheet.new(), func() -> Control: return BonusSheet.new()]:
		main.open_dialog(make.call())
		await _settle(80)
		await _shot("%d_page_ru" % i)
		_close_all()
		i += 1
	var cut := StageCutscene.new(4, {"xp": 120, "tokens": 2})
	main.open_dialog(cut)
	for at in [0.55, 0.9]:
		while cut.cover < at and not cut._world.visible:
			await get_tree().process_frame
		await _shot("76_cut_%d_ru" % int(at * 100))
	cut.skip()
	await _settle(40)
	await _shot("77_cut_end_ru")
	_close_all()
	main.show_screen("home")
	main.add_child(UnlockBanner.new("cafe", "FEAT_CAFE", tr("FEAT_CAFE_DESC"), "cafe"))
	main._on_reward({"cash": 100.0, "xp": 20, "tokens": 1})
	await _settle(30)
	await _shot("78_unlock_ru")
	var now: int = GameManager.clock.call()
	GameManager.clock = func() -> int: return now + 7200
	GameManager._credit_time_away(-1.0)
	await _settle(40)
	await _shot("80_offline_ru")
	_close_all()
	for scr in ["stations", "settings", "missions", "industry"]:
		main.show_screen(scr)
		await _settle(20)
		await _shot("79_%s_ru" % scr)


## The land beside the motorway from the first day to the last plot.
func _map_story(act: int) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.player["intro_done"] = true
	st.brand["reputation"] = 80.0
	st.world["t"] = 200.0
	_close_all()
	main.show_screen("home")
	var home: GameScreen = main.game_screen
	if act == 1:
		await _settle(150)
		await _shot("m10_start_ru")
		home.world_view.zoom_by(1.7)
		await _settle(60)
		await _shot("m11_start_far_ru")
		home.world_view.reset_camera()
		st.player["level"] = 6
		GameManager.empire_changed.emit("land")
		st.cash = 30000.0
		_close_all()
		home.open_plot("a2")
		await _settle(90)
		await _shot("m12_plot_offer_ru")
		GameManager.buy_plot("a2")
		_close_all()
		await _settle(150)
		await _shot("m13_plot_choice_ru")
		home.plot_box._choose("cafe")
		await _settle(60)
		await _shot("m14_plot_preview_ru")
		home.plot_box.build_button.pressed.emit()
		_close_all()
		await _settle(200)
		await _shot("m15_plot_cafe_ru")
		home.close_drawer()
		await _settle(150)
		await _shot("m16_home_cafe_ru")
		return
	GameManager.upgrade_cafe()
	var want: Array = ["shop", "wash", "rest"] if act == 2 else Land.buildings(cfg).slice(1)
	for b in want:
		GameManager.upgrade_site(b)
		if act == 3:
			for i in 4:
				GameManager.upgrade_site(b)
				GameManager.hire_site_worker(b)
	if act == 3:
		for id in ["d4", "c1", "d3"]:
			GameManager.buy_plot(id)
	_close_all()
	await _settle(300)
	_close_all()
	await _settle(150)
	_close_all()
	await _settle(12)
	await _shot("m%d0_home_ru" % act)
	home.world_view.zoom_by(0.55)
	await _settle(60)
	_close_all()
	await _settle(12)
	await _shot("m%d1_close_ru" % act)
	home.world_view.reset_camera()
	home.world_view._pan_target = -34.0
	await _settle(60)
	_close_all()
	await _settle(12)
	await _shot("m%d2_west_ru" % act)
	home.world_view.reset_camera()
	for w in [["night", 0.82], ["evening", 0.54]] if act == 3 else [["rain", -1.0]]:
		for k in 600:
			var t := 480.0 + k * 40.0 + 3.0
			var id: String = Clockwork.weather_at(cfg, t)["id"]
			var phase := Clockwork.day_phase(cfg, t)
			if (w[1] < 0.0 and id == "rain" and phase < 0.4) or (absf(phase - w[1]) < 0.03 and id == "sunny"):
				st.world["t"] = t
				break
		for i in 60:
			main.world.sky.tick(0.2, false)
		await _settle(40)
		_close_all()
		await _settle(12)
		await _shot("m%d3_%s_ru" % [act, w[0]])


## Achievements in every state, the sound settings and the profile editor.
func _missions() -> void:
	var st: GameState = GameManager.state
	st.player["level"] = 6
	st.stage = 2
	st.sites = {"shop": {"level": 1, "workers": 1, "open": true}, "wash": {"level": 1, "workers": 1, "open": true}}
	st.stats["customers_served"] = 700.0
	st.stats["lifetime_revenue"] = 6400.0
	st.stats["staff_hired"] = 1.0
	Missions.claim(st, GameManager.config, "a_rev_1k")
	GameManager.running = false
	for c in main.get_children():
		if c is UnlockBanner:
			c.queue_free()
	GameManager.resources_changed.emit()
	main.show_screen("missions")
	await _settle(30)
	var scroll: TouchScroll = main.missions_screen.get_child(0)
	scroll.scroll_vertical = int(main.missions_screen._achievement_box.position.y)
	await _settle(10)
	await _shot("90_achievements_ru")
	scroll.scroll_vertical += 1100
	await _settle(10)
	await _shot("90_achievements2_ru")
	scroll.scroll_vertical = int(main.missions_screen._goals_box.position.y)
	await _settle(10)
	await _shot("91_goals_ru")
	main.show_screen("settings")
	Settings.set_value("sfx_on", false)
	main.settings_screen.refresh()
	await _settle(20)
	await _shot("92_sound_ru")
	Settings.set_value("sfx_on", true)
	main.show_screen("home")
	main.open_dialog(ProfileEditSheet.new())
	await _settle(30)
	await _shot("93_edit_ru")


func _home() -> void:
	main.show_screen("home")
	await _settle(80)
	await _shot("60_home_day_ru")
	for t in GameScreen.TABS:
		main.game_screen.open_tab(t[0])
		await _settle(30)
		await _shot("61_home_%s_ru" % t[0])
	main.game_screen.close_drawer()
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
	# The 3D picture is only drawn for the last frames: software rendering of a
	# whole phone screen is slow.
	var views := find_children("*", "SubViewport", true, false)
	for v in views:
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	WorldWindow.no_draw = true
	for i in frames:
		await get_tree().process_frame
	WorldWindow.no_draw = false
	for v in find_children("*", "SubViewport", true, false):
		v.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	for i in 2:
		await get_tree().process_frame


func _shot(shot: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(shot + ".png"))
	print("saved ", shot, " draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			" triangles ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " actors ", main.world.actors.size() if main.world else 0)
