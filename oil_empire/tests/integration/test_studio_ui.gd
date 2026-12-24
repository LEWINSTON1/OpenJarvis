extends TestCase
## 1.1 screens with real buttons: profile, guide, stage cutscene, gifts,
## unlock banner, upgrade statuses, screen sizes.

const DIR := "user://test_saves_studio"
var _orig: Array
var main: Control
var phone: SubViewport


func before_each() -> void:
	_orig = [SaveManager.save_dir, GameManager.state, GameManager.booted, GameManager.running]
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.booted = false
	GameManager.running = false
	phone = SubViewport.new()
	phone.size = Vector2i(720, 1280)
	host.add_child(phone)
	main = load("res://scenes/main.tscn").instantiate()
	phone.add_child(main)
	await wait_frames(2)
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	await wait_frames(2)


func after_each() -> void:
	phone.queue_free()
	await wait_frames(1)
	_wipe()
	SaveManager.save_dir = _orig[0]
	GameManager.state = _orig[1]
	GameManager.booted = _orig[2]
	GameManager.running = _orig[3]


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _start() -> void:
	veteran(main)
	main._waiting.clear()
	while main.top_dialog():
		main.top_dialog().free()
	await wait_frames(1)


func test_guide_follows_what_the_player_does() -> void:
	veteran(main, 1)
	GameManager.state.player["seen_features"] = []
	main._waiting.clear()
	while main.top_dialog():
		main.top_dialog().free()
	await wait_frames(3)
	var g: GuideOverlay = main.guide
	assert_true(is_instance_valid(g), "the lesson starts by itself")
	var home: GameScreen = main.game_screen
	GameManager.state.cash = 500.0
	g._ok.pressed.emit()
	assert_eq(g.step, 1)
	home.dock_buttons["fuel"].pressed.emit()
	await wait_frames(2)
	assert_eq(g.step, 2, "opened Fuel")
	await wait_frames(3)
	assert_eq(g.step, 2, "waits until fuel is bought")
	home.buy_batch_button.pressed.emit()
	await wait_frames(2)
	assert_eq(g.step, 3)
	home.dock_buttons["upgrades"].pressed.emit()
	await wait_frames(2)
	home.upgrade_cards[0].buy_button.pressed.emit()
	await wait_frames(2)
	assert_eq(g.step, 5)
	g._ok.pressed.emit()
	await wait_frames(2)
	assert_true("guide" in GameManager.state.player["seen_features"])
	assert_false(is_instance_valid(main.guide))
	main.show_screen(main.SCREEN_MENU)
	main.show_screen(main.SCREEN_HOME)
	await wait_frames(3)
	assert_false(is_instance_valid(main.guide), "only once")
	GameManager.restart_guide()
	await wait_frames(3)
	assert_true(is_instance_valid(main.guide), "and again when asked for")
	main.guide.skip_button.pressed.emit()
	await wait_frames(2)
	assert_false(is_instance_valid(main.guide))


func test_edit_profile_from_the_portrait() -> void:
	await _start()
	main.game_screen.profile_button.pressed.emit()
	await wait_frames(2)
	assert_true(main.top_dialog() is ProfileSheet)
	main.top_dialog().close()
	await wait_frames(2)
	main.open_dialog(ProfileEditSheet.new())
	await wait_frames(2)
	var e := main.top_dialog() as ProfileEditSheet
	e.editor.name_field.text = "Baron"
	e.editor.name_field.text_changed.emit("Baron")
	e.editor.pick("05_mechanic")
	e.save_button.pressed.emit()
	await wait_frames(2)
	assert_eq(main.game_screen.name_label.text, "Baron", "Home shows it at once")
	var saved := JSON.stringify(SaveManager.load_game())
	assert_true(saved.contains("05_mechanic") and saved.contains("Baron"), "written to the save")


func test_stage_journey() -> void:
	await _start()
	GameManager.state.cash = 1e6
	GameManager.state.player["best_stage"] = 1
	var tokens := int(GameManager.state.player["tokens"])
	GameManager.state.add_stat("lifetime_revenue", 1e5)
	GameManager.state.upgrade_levels["dispenser_speed"] = 6
	GameManager.resources_changed.emit()
	assert_eq(Progression.check_unlock(GameManager.state, GameManager.config), Progression.R_OK)
	assert_true(main.game_screen.stage_button.visible, "the big button is there")
	main.game_screen.stage_button.pressed.emit()
	await wait_frames(2)
	assert_eq(GameManager.state.stage, 2)
	assert_gt(int(GameManager.state.player["tokens"]), tokens, "the reward was paid")
	var cut := main.top_dialog() as StageCutscene
	assert_true(cut != null, "the journey plays")
	cut.skip()
	cut.continue_button.pressed.emit()
	await wait_frames(2)
	assert_eq(main.current, main.SCREEN_STATIONS, "and ends at the new place")


func test_impatient_taps_do_not_break_the_journey() -> void:
	await _start()
	GameManager.state.cash = 1e6
	GameManager.state.player["best_stage"] = 1
	GameManager.state.add_stat("lifetime_revenue", 1e5)
	GameManager.state.upgrade_levels["dispenser_speed"] = 6
	GameManager.resources_changed.emit()
	for i in 5:
		main.game_screen.stage_button.pressed.emit()
	await wait_frames(2)
	assert_eq(GameManager.state.stage, 2, "one stage only")
	var cuts := main.get_children().filter(func(c: Node) -> bool: return c is StageCutscene)
	assert_le(cuts.size(), 1.0, "one journey only")
	var cut := main.top_dialog() as StageCutscene
	for i in 4:
		cut.skip()
	for i in 3:
		cut.continue_button.pressed.emit()
	await wait_frames(30)
	assert_true(main.top_dialog() == null or not (main.top_dialog() is StageCutscene), "the way is free again")
	assert_eq(main.current, main.SCREEN_STATIONS)


func test_every_avatar_can_be_picked_and_kept() -> void:
	await _start()
	for id in Profile.AVATARS:
		main.open_dialog(ProfileEditSheet.new())
		await wait_frames(1)
		var e := main.top_dialog() as ProfileEditSheet
		e.editor.name_field.text = "Baron"
		e.editor.avatar_buttons[id].pressed.emit()
		e.save_button.pressed.emit()
		await wait_frames(2)
		var again := GameState.from_dict(SaveManager.load_game()["data"]["state"], GameManager.config)
		assert_eq(str(again.profile["avatar"]), id)
		while main.top_dialog():
			main.top_dialog().free()


func test_nickname_field_types_and_submits() -> void:
	await _start()
	main.open_dialog(ProfileEditSheet.new())
	await wait_frames(2)
	var f: NameField = (main.top_dialog() as ProfileEditSheet).editor.name_field
	assert_true(f.editable and f.virtual_keyboard_enabled and f.virtual_keyboard_show_on_focus)
	f.grab_focus()
	f.clear()
	for c in "Нефть7":
		var k := InputEventKey.new()
		k.unicode = c.unicode_at(0)
		k.pressed = true
		phone.push_input(k)
	assert_eq(f.text, "Нефть7")
	for code in [KEY_BACKSPACE, KEY_LEFT]:
		var k := InputEventKey.new()
		k.keycode = code
		k.pressed = true
		phone.push_input(k)
	assert_eq(f.text, "Нефть")
	assert_eq(f.caret_column, 4)
	DisplayServer.clipboard_set("_9")
	f.insert_text_at_caret("_9")
	assert_eq(f.text, "Нефт_9ь")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	phone.push_input(enter)
	await wait_frames(1)
	assert_false(f.has_focus(), "Done closes the field")


func test_card_changes_the_moment_it_becomes_ready() -> void:
	await _start()
	var st: GameState = GameManager.state
	st.player["level"] = 9
	st.claimed_missions.erase("a_first_empire")
	st.sites = {"shop": {"level": 1, "workers": 1, "open": true}, "wash": {"level": 1, "workers": 1, "open": true}}
	main.show_screen(main.SCREEN_MISSIONS)
	await wait_frames(2)
	var card: MissionCard
	for c in main.missions_screen._achievement_box.get_children():
		if c is MissionCard and c.mission_id == "a_first_empire":
			card = c
	assert_true(card.claim_button.disabled)
	assert_eq(card.claim_button.text, UIKit.tr_key("ACH_BTN_LOCKED"))
	st.player["level"] = 10
	GameManager.resources_changed.emit()
	assert_false(card.claim_button.disabled)
	assert_eq(card.claim_button.text, UIKit.tr_key("MIS_CLAIM"))


func test_gift_and_boost_buttons() -> void:
	await _start()
	main.game_screen.gift_button.pressed.emit()
	await wait_frames(2)
	var s := main.top_dialog() as BonusSheet
	assert_true(s != null)
	var n := int(GameManager.state.boosts["gift_n"])
	s.gift_button.pressed.emit()
	await wait_frames(3)
	assert_eq(int(GameManager.state.boosts["gift_n"]), n + 1)
	assert_true(s.gift_button.disabled, "one a day")


func test_first_cafe_is_announced() -> void:
	await _start()
	GameManager.state.stage = 2
	GameManager.state.cash = 1e6
	GameManager.running = true
	GameManager.upgrade_cafe()
	await wait_frames(2)
	GameManager.running = false
	assert_true(is_instance_valid(UnlockBanner.current), "banner")
	UnlockBanner.current.go_button.pressed.emit()
	await wait_frames(3)
	assert_true(main.top_dialog() is Sheet, "Go opens the cafe")


func test_upgrade_card_statuses() -> void:
	await _start()
	var st: GameState = GameManager.state
	var card: UpgradeCard = main.game_screen.upgrade_cards[0]
	st.player["level"] = 1
	st.cash = 0.0
	GameManager.resources_changed.emit()
	assert_eq(card.status, "no_cash")
	st.cash = 1e6
	GameManager.resources_changed.emit()
	assert_eq(card.status, "can_buy")
	assert_true(card.profit_label.visible, "shows what it earns")
	st.upgrade_levels["dispenser_speed"] = int(GameManager.config.get_upgrade("dispenser_speed")["max_level"])
	GameManager.resources_changed.emit()
	assert_eq(card.status, "max")
	assert_true(card.buy_button.disabled)
	var found := {}
	for c in main.game_screen.upgrade_cards:
		found[c.status] = true
	assert_true(found.keys().any(func(k: String) -> bool: return k.begins_with("locked")), "some are locked at level 1: %s" % [found.keys()])


func test_screen_sizes() -> void:
	await _start()
	for size in [Vector2i(720, 1280), Vector2i(720, 1600), Vector2i(960, 1280)]:
		phone.size = size
		for lang in ["en", "ru"]:
			LocalizationManager.set_language(lang)
			for scr in [main.SCREEN_HOME, main.SCREEN_MISSIONS, main.SCREEN_SETTINGS]:
				main.show_screen(scr)
				await wait_frames(2)
				assert_le(main.get_combined_minimum_size().x, 720.0, "%s %s" % [scr, lang])
				assert_le(main.nav_bar.get_global_rect().end.y, size.y + 1.0, "tabs on screen %s" % size)
			main.show_screen(main.SCREEN_HOME)
			for t in GameScreen.TABS:
				main.game_screen.open_tab(t[0])
				await wait_frames(2)
				assert_le(main.game_screen.bottom.get_combined_minimum_size().x, 720.0, "%s %s" % [t[0], lang])
			main.game_screen.close_drawer()
	LocalizationManager.set_language("en")


func test_world_stands_still_under_a_window() -> void:
	await _start()
	var v: SubViewport = main.game_screen.world_view.viewport
	await wait_frames(2)
	assert_eq(v.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE)
	main.open_dialog(ProfileSheet.new())
	await wait_seconds(0.8)
	assert_eq(v.render_target_update_mode, SubViewport.UPDATE_DISABLED)
	main.top_dialog().close()
	await wait_seconds(0.3)
	assert_eq(v.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE, "alive again")


func test_new_sheets_fit_a_phone() -> void:
	await _start()
	Profile.log_event(GameManager.state, 1000, "star", "LOG_LEVEL", {"n": 2, "name": "@MENU_PLAY"}, {"cash": 50.0, "xp": 5})
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		for make: Callable in [func() -> Control: return ProfileSheet.new(), func() -> Control: return ProfileEditSheet.new(), func() -> Control: return LevelSheet.new(),
				func() -> Control: return FinanceSheet.new(), func() -> Control: return HistorySheet.new(), func() -> Control: return BonusSheet.new(), func() -> Control: return PrivacySheet.new()]:
			var d: Sheet = make.call()
			main.open_dialog(d)
			await wait_frames(2)
			assert_le(d._panel.get_combined_minimum_size().x, 720.0, "%s %s" % [d.title_label.text, lang])
			d.close()
			await wait_frames(1)
	LocalizationManager.set_language("en")


class FakeAds:
	extends AdProvider
	func is_ready() -> bool:
		return true
	func show_ad(ticket: int) -> void:
		rewarded.emit(ticket)
		closed.emit(ticket)


func test_offline_income_doubles_once_after_a_confirmed_video() -> void:
	await _start()
	GameManager._offline_offer = 500.0
	assert_false(GameManager.can_watch("offline_double"), "the game ships without ads")
	GameManager.ads.set_provider(FakeAds.new())
	var cash: float = GameManager.state.cash
	GameManager.watch_ad("offline_double")
	assert_almost(GameManager.state.cash, cash + 500.0, 0.01)
	GameManager.watch_ad("offline_double")
	assert_almost(GameManager.state.cash, cash + 500.0, 0.01, "only once")
	GameManager.ads.set_provider(AdProvider.new())


func test_garage_and_station_change_with_every_level() -> void:
	await _start()
	var hub := WorldHub.instance
	var st: GameState = GameManager.state
	for id in ["dispenser_speed", "tank_capacity", "customer_traffic", "parking", "modern_equipment", "auto_checkout"]:
		st.upgrade_levels[id] = 1
		hub.garage.sync(false)
		var before: Array = hub.garage._keys.values()
		st.upgrade_levels[id] = 2
		hub.garage.sync(false)
		assert_false(before == hub.garage._keys.values(), id + " shows on the lot")
	st.stage = maxi(st.stage, 2)
	st.stations.assign([{"type": "roadside", "levels": {}, "fuel_l": 100.0, "cust_acc": 0.0, "status": "ok", "own_supply": false}])
	hub.stations.sync(false)
	for id in ["pumps", "pump_speed", "traffic", "storage"]:
		var before: String = hub.stations._keys[0]
		st.stations[0]["levels"][id] = 1
		hub.stations.sync(false)
		assert_false(before == hub.stations._keys[0], id + " shows on the station")


func test_every_icon_named_in_the_code_exists() -> void:
	var find := RegEx.create_from_string("(?:UIFx\\.icon|icon_rect|UIKit\\.section)\\([^\"\\n]*?(?:\"[A-Z_0-9]*\", )?\"([a-z][a-z_0-9]*)\"")
	var seen := 0
	for dir in ["res://scripts/ui/", "res://scripts/ui/components/", "res://scripts/ui/empire/", "res://scripts/ui/profile/", "res://scripts/ui/screens/"]:
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".gd"):
				for m in find.search_all(FileAccess.get_file_as_string(dir + file)):
					if m.get_string(1) in ["logo_", "business"]:
						continue  # a prefix and a page name, not icons
					seen += 1
					assert_true(ResourceLoader.exists("res://assets/icons/%s.svg" % m.get_string(1)) or ResourceLoader.exists("res://assets/icons/3d/%s.png" % m.get_string(1)), file + ": " + m.get_string(1))
	assert_true(seen > 30, "the search works")
