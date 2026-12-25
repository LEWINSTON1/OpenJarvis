extends TestCase
## The 1.0 screens through the real UI: Mark's story, level-ups, locked tabs,
## the cafe, staff, skills, the map, deals, events, brand, offline window.

const DIR := "user://test_saves_empire"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_clock: Callable
var now := [2_000_000_000]
var main: Control
## The game runs in a phone-sized viewport so the layout matches a phone.
var phone: SubViewport


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	_orig_clock = GameManager.clock
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.clock = func() -> int: return now[0]
	GameManager.booted = false
	GameManager.running = false
	phone = SubViewport.new()
	phone.size = Vector2i(720, 1280)
	phone.gui_disable_input = false
	host.add_child(phone)
	main = load("res://scenes/main.tscn").instantiate()
	phone.add_child(main)
	await wait_frames(2)
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	await wait_frames(1)


func after_each() -> void:
	phone.queue_free()
	await wait_frames(1)
	_wipe()
	SaveManager.save_dir = _orig_dir
	GameManager.state = _orig_state
	GameManager.booted = _orig_booted
	GameManager.running = _orig_running
	GameManager.clock = _orig_clock


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _send(ev: InputEvent) -> void:
	phone.push_input(ev)


func _press(pos: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	ev.position = pos
	ev.global_position = pos
	_send(ev)


func _move(pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	_send(ev)


func _swipe(from: Vector2, dy: float) -> void:
	_press(from, true)
	await wait_frames(1)
	var steps := 10
	for i in range(1, steps + 1):
		_move(from + Vector2(0, dy * i / steps), Vector2(0, dy / steps))
		await wait_frames(1)
	_press(from + Vector2(0, dy), false)
	await wait_frames(2)


func _hub() -> WorldHub:
	return main.world


func _stage(n: int) -> void:
	GameManager.state.stage = n
	GameManager.stage_unlocked.emit(n)
	await wait_frames(1)


func _rich(level: int = 25, stage: int = 6) -> void:
	veteran(main, level)
	GameManager.state.stage = stage
	GameManager.state.cash = 5e7
	GameManager.stage_unlocked.emit(stage)
	GameManager._periodic_checks()
	await wait_frames(2)
	main._waiting.clear()
	while main.top_dialog():
		main.top_dialog().free()
	main._refresh_nav()


func _page(id: String) -> LiveBox:
	main.show_screen(main.SCREEN_COMPANY)
	main.company_screen.show_page(id)
	await wait_frames(3)
	return main.company_screen.pages[id]


func test_story_once_and_buying_the_business() -> void:
	await wait_frames(2)
	var hello := main.top_dialog() as WelcomeOverlay
	assert_true(hello != null, "the player makes a profile first")
	assert_true(hello.start_button.disabled, "a nickname is required")
	hello.editor.name_field.text = "Ab"
	hello.editor.name_field.text_changed.emit("Ab")
	assert_true(hello.start_button.disabled, "too short")
	hello.editor.name_field.text = "Нефтяник 7"
	hello.editor.name_field.text_changed.emit("Нефтяник 7")
	hello.editor.pick("13_energy_magnate")
	assert_false(hello.start_button.disabled)
	hello.start_button.pressed.emit()
	await wait_frames(3)
	assert_eq(GameManager.state.profile["name"], "Нефтяник 7")
	assert_eq(GameManager.state.profile["avatar"], "13_energy_magnate")
	var intro := main.top_dialog() as IntroOverlay
	assert_true(intro != null, "then the story")
	var fuel: float = GameManager.state.fuel_l
	GameManager.running = true
	await wait_seconds(1.0)
	var start: int = GameManager.clock.call()
	GameManager.clock = func() -> int: return start + 3600
	await wait_seconds(0.3)
	assert_eq(GameManager.state.fuel_l, fuel, "nothing is sold before the business is bought")
	assert_eq(GameManager.state.last_active_unix, start + 3600, "the wait is not paid as time away")
	assert_eq(GameManager.state.play_time_s, 0.0)
	GameManager.running = false
	assert_false(intro.more_button.visible)
	intro.buy_button.pressed.emit()
	intro.buy_button.pressed.emit()
	assert_eq(intro.buy_button.text, "INTRO_BUY")
	assert_true(intro.more_button.visible)
	intro.more_button.pressed.emit()
	assert_false(GameManager.state.player["intro_done"], "still talking")
	for i in 3:
		intro.buy_button.pressed.emit()
	assert_true(GameManager.state.player["intro_done"])
	await wait_frames(2)
	assert_true(main.top_dialog() == null)
	main.show_screen(main.SCREEN_MENU)
	main.show_screen(main.SCREEN_HOME)
	await wait_frames(2)
	assert_true(main.top_dialog() == null, "only once")


func test_level_up_window_and_its_reward() -> void:
	veteran(main, 1)
	var st: GameState = GameManager.state
	st.player["bonus_xp"] = Player.xp_for(GameManager.config, 2) + 1.0
	var cash := st.cash
	GameManager._periodic_checks()
	await wait_frames(2)
	var d := main.top_dialog() as LevelUpDialog
	assert_true(d != null, "NEW LEVEL window")
	assert_eq(Player.level(st), 2)
	assert_gt(st.cash, cash, "cash paid")
	assert_eq(int(st.player["points"]), 1)
	d.ok_button.pressed.emit()
	await wait_frames(1)
	assert_true(main.is_tab_open("company"), "skills open the Company tab")


func test_locked_tabs_explain_themselves() -> void:
	veteran(main, 1)
	for tab in ["stations", "map", "industry", "company"]:
		assert_true(main.nav_buttons[tab].visible)
		assert_true(main.nav_buttons[tab].locked, tab)
		main.nav_buttons[tab].pressed.emit()
		var d := main.top_dialog() as InfoDialog
		assert_true(d != null, "a tap on %s explains" % tab)
		assert_eq(main.current, "home", "the tab stays closed")
		d.free()
	await _rich()
	for tab in ["stations", "map", "industry", "company"]:
		assert_false(main.nav_buttons[tab].locked, tab + " opened")


func test_menu_fits_the_width() -> void:
	main.show_screen(main.SCREEN_MENU)
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		await wait_frames(3)
		assert_le(main.menu.get_child(main.menu.get_child_count() - 1).get_combined_minimum_size().x, 720.0, lang)
		assert_eq(main.menu.size.x, 720.0)
	LocalizationManager.set_language("en")


func test_every_page_fits_the_width_in_both_languages() -> void:
	await _rich()
	GameManager.upgrade_cafe()
	for i in 4:
		GameManager.upgrade_cafe()
	for s in Sites.all(GameManager.config):
		GameManager.state.brand["reputation"] = 80.0
		GameManager.upgrade_site(s["id"])
	GameManager.open_city("greenhill")
	GameManager.buy_land("greenhill")
	GameManager.build_in_city("greenhill", "station")
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		for id in main.company_screen.pages:
			main.show_screen(main.SCREEN_COMPANY)
			main.company_screen.show_page(id)
			await wait_frames(3)
			assert_le(main.company_screen.get_child(0).get_child(0).get_combined_minimum_size().x, 720.0, "company:%s %s" % [id, lang])
		for screen in [["home", main.game_screen.content], ["map", main.map_screen.scroll.get_child(0)], ["industry", main.industry_screen.get_child(0).get_child(0)],
				["missions", main.missions_screen.get_child(0).get_child(0)], ["settings", main.settings_screen.get_child(0).get_child(0)]]:
			main.show_screen(screen[0])
			await wait_frames(3)
			assert_le(screen[1].get_combined_minimum_size().x, 720.0, "%s %s" % [screen[0], lang])
		for d in [RoadmapSheet.new(), DealSheet.new("t_oldpump"), DealSheet.new("blue")]:
			main.open_dialog(d)
			await wait_frames(3)
			assert_le(d._panel.get_combined_minimum_size().x, 720.0, "%s %s" % [d.title_label.text, lang])
			d.close()
		main.go_to("cafe")
		await wait_frames(3)
		assert_le(main.top_dialog()._panel.get_combined_minimum_size().x, 720.0, "cafe " + lang)
		main.top_dialog().close()
		await wait_frames(2)
	LocalizationManager.set_language("en")


func test_cafe_from_the_home_card_to_the_menu() -> void:
	await _rich()
	var box: ServiceBox = main.game_screen.service_box
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.open_tab("lot")
	await wait_frames(3)
	assert_false(box.cafe_button.disabled)
	box.cafe_button.pressed.emit()
	await wait_frames(3)
	assert_eq(Cafe.level(GameManager.state), 1)
	assert_true(main.world.service.has_building("cafe"), "the cafe stands across the road")
	box.cafe_button.pressed.emit()
	await wait_frames(3)
	var sheet := main.top_dialog() as Sheet
	assert_true(sheet != null)
	var panel := sheet.body.get_child(0) as CafePanel
	var before := Cafe.price(GameManager.state, Cafe.products(GameManager.config)[0])
	panel.price_rows[Cafe.products(GameManager.config)[0]["id"]]["plus"].pressed.emit()
	assert_gt(Cafe.price(GameManager.state, Cafe.products(GameManager.config)[0]), before, "own price")
	panel.fill_button.pressed.emit()
	GameManager.hire_staff("barista", 0)
	await wait_frames(3)
	GameManager.advance(120.0)
	assert_gt(GameManager.state.stat("cafe_served"), 0.0, "guests served")
	assert_gt(GameManager.state.stat("cafe_revenue"), 0.0)


func test_sites_appear_in_the_world_and_earn() -> void:
	await _rich()
	GameManager.state.brand["reputation"] = 80.0
	GameManager.upgrade_cafe()
	await wait_frames(3)
	var box: ServiceBox = main.game_screen.service_box
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.open_tab("lot")
	await wait_frames(3)
	for s in Sites.all(GameManager.config):
		assert_true(box.site_buttons.has(s["id"]), s["id"])
		box.site_buttons[s["id"]]["upgrade"].pressed.emit()
		await wait_frames(3)
		assert_eq(Sites.level(GameManager.state, s["id"]), 1)
		assert_true(main.world.service.has_building(s["id"]), s["id"] + " in the world")
	GameManager.advance(60.0)
	assert_gt(GameManager.state.stat("site_revenue"), 0.0)


func test_hire_train_and_learn() -> void:
	await _rich()
	var page := await _page("staff")
	var hire := page.find_child("Hire_engineer_0", true, false) as Button
	assert_true(hire != null and not hire.disabled)
	hire.pressed.emit()
	await wait_frames(3)
	assert_eq(Personnel.in_role(GameManager.state, "engineer").size(), 1)
	assert_gt(-GameManager.config.mod("running_costs") if GameManager.config.mod("running_costs") < 0.0 else GameManager.config.mod("running_costs"), 0.0, "the engineer cuts costs")
	GameManager.state.player["points"] = 3
	var skills := await _page("skills") as SkillsPage
	skills.mark_dirty()
	await wait_frames(3)
	assert_false(skills.buy_button.disabled)
	var perk := skills.selected
	skills.buy_button.pressed.emit()
	await wait_frames(3)
	assert_true(Perks.owned(GameManager.state, perk))


func test_map_open_buy_build() -> void:
	await _rich()
	main.nav_buttons["map"].pressed.emit()
	await wait_frames(3)
	var panel: CityPanel = main.map_screen.panel
	main.map_screen.map.buttons["ironford"].pressed.emit()
	await wait_frames(2)
	assert_eq(panel.city, "ironford")
	panel.open_button.pressed.emit()
	await wait_frames(3)
	assert_true(Cities.is_open(GameManager.state, "ironford"))
	panel.land_button.pressed.emit()
	await wait_frames(3)
	panel.build_buttons["station"].pressed.emit()
	await wait_frames(3)
	assert_eq(Cities.objects(GameManager.state, "ironford").size(), 1)
	var rows: Array = Business.enterprises(GameManager.state, GameManager.config).filter(func(r: Dictionary) -> bool: return r["target"][0] == "map")
	assert_eq(rows.size(), 1, "listed under Company")


func test_talks_and_purchase() -> void:
	await _rich()
	var page := await _page("market") as MarketPage
	page.detail_buttons["t_oldpump"].pressed.emit()
	await wait_frames(3)
	var sheet := main.top_dialog() as DealSheet
	sheet.offer = 1.0
	sheet.buttons["offer"].pressed.emit()
	await wait_frames(3)
	assert_false(Companies.is_owned(GameManager.state, "t_oldpump"), "nobody sells for $1")
	assert_true(sheet.say_label.text != tr("DEAL_SAY_START"), "the owner answered")
	assert_false(sheet.buttons["full"].disabled)
	var cash := GameManager.state.cash
	sheet.buttons["full"].pressed.emit()
	await wait_frames(3)
	assert_true(Companies.is_owned(GameManager.state, "t_oldpump"))
	assert_lt_value(GameManager.state.cash, cash)
	assert_gt(Cities.count(GameManager.state), 0, "its station is ours")


func assert_lt_value(a: float, b: float) -> void:
	assert_true(a < b, "%s < %s" % [a, b])


func test_event_question_is_asked_and_decided() -> void:
	await _rich()
	var asked := ""
	for e in Events.all(GameManager.config):
		if e.has("options"):
			asked = e["id"]
			break
	Events.start(GameManager.state, GameManager.config, asked)
	GameManager.event_changed.emit("asked", asked)
	await wait_frames(2)
	var d := main.top_dialog() as EventDialog
	assert_true(d != null)
	d.option_buttons.values()[0].pressed.emit()
	await wait_frames(2)
	assert_true(Events.pending(GameManager.state).is_empty(), "decided")
	assert_true(main.top_dialog() == null)


func test_brand_colour_repaints_the_world() -> void:
	await _rich()
	var page := await _page("brand") as BrandPage
	page.name_edit.text = "Red Barrel"
	page.name_edit.text_submitted.emit("Red Barrel")
	await wait_frames(3)
	var colors: Array = Brand.data(GameManager.config)["colors"]
	page.color_buttons[colors[2]].pressed.emit()
	await wait_frames(3)
	assert_eq(GameManager.state.brand["name"], "Red Barrel")
	assert_true(Toon.BRAND.is_equal_approx(Color.html(colors[2])), "3D colour")
	assert_true(is_instance_valid(main.world.garage) and main.world.garage.is_inside_tree())
	page.color_buttons[colors[0]].pressed.emit()
	await wait_frames(2)


func test_every_weather_and_hour_renders() -> void:
	await _rich()
	var cfg: GameConfig = GameManager.config
	var seen := {}
	for k in 400:
		GameManager.state.world["t"] = 480.0 + k * 160.0 + 5.0
		seen[Clockwork.weather_at(cfg, Clockwork.now(GameManager.state))["id"]] = Clockwork.now(GameManager.state)
	assert_eq(seen.size(), 7, "all kinds of weather happen: %s" % [seen.keys()])
	for id in seen:
		GameManager.state.world["t"] = seen[id]
		for i in 40:
			main.world.sky.tick(0.1, false)
		if id in ["rain", "snow", "fog", "wind"]:
			assert_gt(main.world.sky.get(id), 0.9, id)
		assert_true(ResourceLoader.exists("res://assets/icons/%s.svg" % WorldSky.icon(cfg, seen[id])))
	for i in 24:
		var l := WorldSky.look_at_phase(i / 24.0)
		assert_gt(l["sun"], 0.1)
	assert_gt(WorldSky.look_at_phase(0.8)["dark"], 0.9, "night is dark")
	assert_eq(WorldSky.look_at_phase(0.3)["dark"], 0.0, "day is not")


func test_scroll_inside_a_sheet_works() -> void:
	await _rich()
	var sheet := RoadmapSheet.new()
	main.open_dialog(sheet)
	await wait_frames(3)
	assert_false(sheet.scroll._modal_open(), "its own scroll works")
	assert_true(main.game_screen._scroll._modal_open(), "the screen below is still")


func test_settings_speed_and_about() -> void:
	await _rich()
	main.game_screen.settings_button.pressed.emit()
	await wait_frames(2)
	main.settings_screen.speed_buttons[2].pressed.emit()
	assert_almost(Clockwork.speed(GameManager.state, GameManager.config), 2.0)
	main.settings_screen.about_button.pressed.emit()
	await wait_frames(1)
	var d := main.top_dialog() as InfoDialog
	assert_true(d != null and d.title_label.text == "PETROLEUM EMPIRE" and d.body_label.text.contains("Version " + str(ProjectSettings.get_setting("application/config/version"))), "about")


func test_offline_window_lists_the_business() -> void:
	await _rich()
	GameManager.upgrade_cafe()
	GameManager.hire_staff("barista", 0)
	GameManager.save_now()
	now[0] += 3600
	GameManager.booted = false
	GameManager.continue_game()
	GameManager.running = false
	await wait_frames(2)
	assert_true(is_instance_valid(main.offline_dialog))
	assert_eq(main.offline_dialog.title_label.text, tr("OFF_TITLE"))
	assert_ge(main.offline_dialog.row_values.size(), 5)
