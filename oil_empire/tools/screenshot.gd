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
	Settings.path = "user://screenshot_settings.cfg"
	DirAccess.remove_absolute(Settings.path)
	Settings.load_from_disk()
	var offset := [0]
	GameManager.clock = func() -> int: return int(Time.get_unix_time_from_system()) + offset[0]
	TranslationServer.set_locale("en")
	var main: Control = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _settle(40)
	await _shot(out, "01_menu_en")
	main.menu.continue_button.pressed.emit()
	GameManager.advance(28.0)
	await _settle(50)
	await _shot(out, "02_garage_en")
	GameManager.buy_fuel_batch()
	await _settle(20)
	await _shot(out, "03_goal_claimable_en")
	GameManager.claim_mission("t_buy_fuel")
	GameManager.state.cash = 900.0
	GameManager.purchase_upgrade("dispenser_speed")
	GameManager.purchase_upgrade("tank_capacity")
	GameManager.purchase_upgrade("fuel_attendant")
	GameManager.advance(70.0)
	await _settle(30)
	await _shot(out, "04_garage_attendant_en")
	# A car at the pump with its refuelling bubble.
	var lot: GarageLot = main.world.garage
	for i in 120:
		var serving: Dictionary = GameManager.state.sim["serving"]
		if lot._pump_car != null and lot._pump_car.is_stopped() and not serving.is_empty() \
				and float(serving["dispensed"]) > float(serving["demand"]) * 0.35:
			break
		await _settle(5)
	await _shot(out, "04b_refuel_bubble_en")
	var scroll: ScrollContainer = main.game_screen.find_children("*", "TouchScroll", true, false)[0]
	GameManager.set_price_ratio(0.9)
	await _settle(4)
	_scroll_to(scroll, main.game_screen.pricing_card)
	await _settle(10)
	await _shot(out, "04c_pricing_en")
	GameManager.set_price_ratio(1.0)
	_scroll_to(scroll, main.game_screen.upgrade_cards[0])
	await _settle(10)
	await _shot(out, "05_upgrades_en")
	scroll.scroll_vertical = 0
	main.nav_buttons["missions"].pressed.emit()
	await _settle(20)
	await _shot(out, "06_missions_en")
	# Leave and come back 3 h later (fake clock) to show the offline report.
	main.show_screen("menu")
	GameManager.save_now()
	GameManager.booted = false
	GameManager.running = false
	offset[0] += 3 * 3600 + 25 * 60
	main.menu.continue_button.pressed.emit()
	await _settle(30)
	await _shot(out, "07_offline_en")
	main.offline_dialog.ok_button.pressed.emit()
	LocalizationManager.set_language("ru")
	await _settle(10)
	main.show_screen("home")
	await _settle(20)
	await _shot(out, "08_garage_ru")
	_scroll_to(scroll, main.game_screen.pricing_card)
	await _settle(10)
	await _shot(out, "09_upgrades_ru")
	main.nav_buttons["missions"].pressed.emit()
	await _settle(20)
	await _shot(out, "10_missions_ru")
	main.game_screen.settings_button.pressed.emit()
	await _settle(20)
	await _shot(out, "11_settings_ru")
	# Stage 2: stage card, unlock, stations.
	LocalizationManager.set_language("en")
	main.show_screen("home")
	GameManager.state.upgrade_levels["dispenser_speed"] = 6
	GameManager.state.stats["lifetime_revenue"] = 3100.0
	GameManager.resources_changed.emit()
	scroll.scroll_vertical = 660
	await _settle(20)
	await _shot(out, "13_stage_card_en")
	GameManager.state.stats["lifetime_revenue"] = 6000.0
	GameManager.state.cash = 60_000.0
	GameManager.unlock_next_stage()
	GameManager.buy_station("roadside")
	GameManager.upgrade_station(0, "pumps")
	GameManager.upgrade_station(0, "pump_speed")
	GameManager.advance(30.0)
	main.nav_buttons["stations"].pressed.emit()
	await _settle(30)
	await _shot(out, "14_stations_en")
	main.nav_buttons["missions"].pressed.emit()
	await _settle(20)
	await _shot(out, "15_missions_daily_en")
	LocalizationManager.set_language("ru")
	main.nav_buttons["stations"].pressed.emit()
	await _settle(20)
	await _shot(out, "16_stations_ru")
	# Stages 3-4: industry.
	LocalizationManager.set_language("en")
	GameManager.state.cash = 2_000_000.0
	GameManager.buy_station("highway")
	GameManager.state.stats["lifetime_revenue"] = 70_000.0
	GameManager.unlock_next_stage()
	main.show_screen("home")
	scroll.scroll_vertical = 660
	await _settle(20)
	GameManager.buy_field("prairie")
	for i in 4:
		GameManager.drill_well(0)
	GameManager.upgrade_pumpjack(0, 0)
	GameManager.upgrade_pumpjack(0, 0)
	GameManager.advance(30.0)
	main.nav_buttons["industry"].pressed.emit()
	await _settle(30)
	await _shot(out, "17_industry_oil_en")
	GameManager.state.stats["crude_produced"] = 3500.0
	GameManager.unlock_next_stage()
	GameManager.build_refinery()
	GameManager.upgrade_refinery("efficiency")
	GameManager.buy_field("desert")
	GameManager.drill_well(1)
	GameManager.advance(60.0)
	GameManager.state.cash = 40_000.0
	await _settle(30)
	await _shot(out, "18_refinery_en")
	var iscroll: ScrollContainer = main.industry_screen.get_child(0)
	GameManager.state.industry["crude_bbl"] = 220.0
	GameManager.advance(1.0)
	_scroll_to(iscroll, main.industry_screen.exchange_card)
	await _settle(15)
	await _shot(out, "18b_exchange_en")
	iscroll.scroll_vertical = 0
	LocalizationManager.set_language("ru")
	await _settle(20)
	await _shot(out, "19_industry_ru")
	_scroll_to(iscroll, main.industry_screen.fields_box)
	await _settle(15)
	await _shot(out, "20_fields_ru")
	main.show_screen("home")
	scroll.scroll_vertical = 660
	await _settle(20)
	await _shot(out, "21_stage_card_ru")
	# Stages 5-6: fleet, contracts, company, prestige.
	LocalizationManager.set_language("en")
	GameManager.state.cash = 5_000_000.0
	GameManager.buy_station("city")
	GameManager.state.stats["gasoline_produced_l"] = 150_000.0
	GameManager.unlock_next_stage()
	GameManager.buy_truck()
	GameManager.buy_truck()
	GameManager.set_own_supply(0, true)
	GameManager.state.stations[0]["fuel_l"] = 100.0
	var offers: Array = Logistics.board(GameManager.state)
	GameManager.accept_contract(offers[0]["id"])
	GameManager.upgrade_logistics("speed")
	GameManager.start_research("r_marketing")
	GameManager.advance(25.0)
	GameManager.state.cash = 180_000.0
	main.nav_buttons["industry"].pressed.emit()
	await _settle(20)
	_scroll_to(iscroll, main.industry_screen.logistics_panel)
	await _settle(15)
	await _shot(out, "22_fleet_en")
	iscroll.scroll_vertical += 690
	await _settle(15)
	await _shot(out, "23_contracts_en")
	main.nav_buttons["company"].pressed.emit()
	await _settle(20)
	await _shot(out, "24_company_en")
	main.nav_buttons["stations"].pressed.emit()
	await _settle(20)
	await _shot(out, "25_station_supply_en")
	LocalizationManager.set_language("ru")
	main.nav_buttons["industry"].pressed.emit()
	await _settle(20)
	_scroll_to(iscroll, main.industry_screen.logistics_panel)
	await _settle(15)
	await _shot(out, "26_fleet_ru")
	GameManager.state.stats["liters_delivered"] = 200_000.0
	GameManager.state.stats["lifetime_revenue"] = 12_000_000.0
	GameManager.state.cash = 2_000_000.0
	GameManager.unlock_next_stage()
	main.nav_buttons["company"].pressed.emit()
	await _settle(20)
	await _shot(out, "27_company_ru")
	main.company_screen.prestige_button.pressed.emit()
	await _settle(20)
	await _shot(out, "28_prestige_confirm_ru")
	main.company_screen.confirm_dialog.cancel_button.pressed.emit()
	await _settle(5)
	offset[0] += 9 * 3600
	GameManager.save_now()
	GameManager.booted = false
	main.show_screen("menu")
	offset[0] += 10 * 3600
	main.menu.continue_button.pressed.emit()
	await _settle(30)
	await _shot(out, "12_offline_capped_ru")
	LocalizationManager.set_language("en")
	get_tree().quit()


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _scroll_to(scroll: ScrollContainer, c: Control) -> void:
	scroll.scroll_vertical = int(c.global_position.y - scroll.global_position.y + scroll.scroll_vertical - 150)


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("saved %s  draw_calls=%d objects=%d primitives=%d" % [name,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
