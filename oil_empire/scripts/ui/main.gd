extends Control
## Root of the application: applies the theme, owns the screens and the
## title bar and bottom navigation, routes notifications to the toast, handles Android
## "back" and safe-area insets.

const SCREEN_MENU := "menu"
const SCREEN_HOME := "home"
const SCREEN_MISSIONS := "missions"
const SCREEN_STATIONS := "stations"
const SCREEN_INDUSTRY := "industry"
const SCREEN_COMPANY := "company"
const SCREEN_MAP := "map"
const SCREEN_SETTINGS := "settings"

var menu: MainMenuScreen
var game_screen: GameScreen
var settings_screen: SettingsScreen
var missions_screen: MissionsScreen
var stations_screen: StationsScreen
var industry_screen: IndustryScreen
var company_screen: CompanyScreen
var map_screen: MapScreen
var missions_badge: Label
var nav_bar: PanelContainer
## Title bar of every screen but Home.
var screen_bar: ScreenBar
## Coins and stars flying to the top bar.
var fly: FlyLayer
var guide: GuideOverlay
var nav_buttons: Dictionary = {}
var toast: Toast
var current := ""
## Screen to return to from settings opened via the main menu.
var _settings_return := SCREEN_HOME

var _safe_area: MarginContainer
## Height of the notch or status bar in interface units.
var safe_top := 0.0
var _stack: Control


## The shared 3D world all screens look at.
var world: WorldHub
## Ground of all screens, in the colours of the section.
var backdrop: Backdrop

func _ready() -> void:
	UINav.main = self
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop = Backdrop.new("menu")
	add_child(backdrop)

	world = WorldHub.new()
	add_child(world)

	_safe_area = MarginContainer.new()
	_safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_area)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	_safe_area.add_child(col)
	screen_bar = ScreenBar.new()
	screen_bar.back_button.pressed.connect(_go_back)
	col.add_child(screen_bar)
	_stack = Control.new()
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_stack)

	menu = MainMenuScreen.new()
	menu.continue_requested.connect(_on_continue)
	menu.new_game_requested.connect(_on_new_game)
	menu.settings_requested.connect(func() -> void: _open_settings(SCREEN_MENU))
	_stack.add_child(menu)
	UITheme.section = "home"
	game_screen = GameScreen.new()
	_stack.add_child(game_screen)
	UITheme.section = "missions"
	missions_screen = MissionsScreen.new()
	_stack.add_child(missions_screen)
	UITheme.section = "stations"
	stations_screen = StationsScreen.new()
	_stack.add_child(stations_screen)
	UITheme.section = "industry"
	industry_screen = IndustryScreen.new()
	_stack.add_child(industry_screen)
	UITheme.section = "company"
	company_screen = CompanyScreen.new()
	company_screen.dialog_requested.connect(open_dialog)
	_stack.add_child(company_screen)
	UITheme.section = "map"
	map_screen = MapScreen.new()
	_stack.add_child(map_screen)
	UITheme.section = "settings"
	settings_screen = SettingsScreen.new()
	settings_screen.reset_requested.connect(_on_reset)
	settings_screen.main_menu_requested.connect(func() -> void: show_screen(SCREEN_MENU))
	_stack.add_child(settings_screen)

	nav_bar = _build_nav()
	col.add_child(nav_bar)

	toast = Toast.new()
	toast.position.y = 40
	add_child(toast)
	fly = FlyLayer.new()
	add_child(fly)

	GameManager.action_failed.connect(_on_action_failed)
	GameManager.load_notice.connect(_on_load_notice)
	GameManager.upgrade_purchased.connect(_on_upgrade_purchased)
	GameManager.mission_claimed.connect(_on_mission_claimed)
	GameManager.offline_report.connect(_on_offline_report)
	GameManager.resources_changed.connect(_refresh_badge)
	GameManager.game_started.connect(_refresh_nav)
	GameManager.daily_claimed.connect(_on_mission_claimed)
	GameManager.stage_unlocked.connect(_on_stage_unlocked)
	GameManager.station_bought.connect(_on_station_bought)
	GameManager.industry_changed.connect(_on_industry_changed)
	GameManager.logistics_changed.connect(func(what: String) -> void:
		if what in ["truck", "depot", "fleet_upgrade"]:
			_paid("build" if what == "depot" else "upgrade")
		if what == "truck":
			notify("NOTIFY_TRUCK_BOUGHT", {}, "truck")
		elif what == "contract_accepted":
			AudioManager.play_sfx("notify"))
	GameManager.contract_event.connect(func(type: String, _id: String) -> void:
		if type == "contract_done":
			AudioManager.play_sfx("reward")
			notify("NOTIFY_CONTRACT_DONE", {}, "contract")
		else:
			notify("NOTIFY_CONTRACT_EXPIRED", {}, "contract"))
	GameManager.research_started.connect(func(id: String) -> void:
		_paid("notify")
		notify("NOTIFY_RESEARCH_STARTED", {"name": tr(GameManager.config.get_research(id).get("name_key", ""))}, "research"))
	GameManager.research_completed.connect(func(id: String) -> void:
		AudioManager.play_sfx("reward")
		notify("NOTIFY_RESEARCH_DONE", {"name": tr(GameManager.config.get_research(id).get("name_key", ""))}, "research"))
	GameManager.prestige_done.connect(func(points: int) -> void:
		AudioManager.play_sfx("reward")
		_refresh_nav()
		show_screen(SCREEN_HOME)
		notify("NOTIFY_PRESTIGE", {"points": points}, "star"))
	GameManager.industry_sold.connect(func(res: String, revenue: float) -> void:
		AudioManager.play_sfx("coins")
		notify("NOTIFY_SOLD", {"what": tr("RES_" + res.to_upper()), "cash": NumberFormat.money(revenue)}, "coins"))
	GameManager.station_upgraded.connect(func(_i: int, _id: String, _l: int) -> void: _paid("upgrade"))
	GameManager.achievements_unlocked.connect(_on_achievements_unlocked)
	GameManager.customer_served.connect(func(_i: int, _l: float, _r: float) -> void: AudioManager.play_sfx("cash"))
	GameManager.fuel_purchased.connect(func(_l: float, _c: float) -> void: _paid("pour"))
	GameManager.market_changed.connect(func(what: String) -> void:
		if what == "trade":
			AudioManager.play_sfx("coins"))
	_connect_empire()
	SaveManager.save_failed.connect(func(_e: String) -> void: notify("NOTIFY_SAVE_FAILED"))
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	show_screen(SCREEN_MENU)


func _build_nav() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "NavBar"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	bar.add_child(row)
	for entry in [[SCREEN_HOME, "home", "NAV_HOME"], [SCREEN_STATIONS, "station", "NAV_STATIONS"],
			[SCREEN_MAP, "map", "NAV_MAP"], [SCREEN_INDUSTRY, "industry", "NAV_INDUSTRY"], [SCREEN_COMPANY, "company", "NAV_COMPANY"],
			[SCREEN_MISSIONS, "missions", "NAV_MISSIONS"]]:
		var b := NavTab.new(entry[2], entry[1], UITheme.accent(entry[0]))
		var target: String = entry[0]
		b.pressed.connect(func() -> void:
			if not is_tab_open(target):
				open_dialog(LockInfo.dialog(TAB_FEATURE[target]))
			else:
				show_screen(target))
		row.add_child(b)
		nav_buttons[target] = b
	# Badge with the number of rewards waiting on the Missions tab.
	missions_badge = Label.new()
	missions_badge.theme_type_variation = "BadgeLabel"
	missions_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	missions_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	missions_badge.custom_minimum_size = Vector2(34, 34)
	missions_badge.position = Vector2(6, -2)
	missions_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	missions_badge.visible = false
	nav_buttons[SCREEN_MISSIONS].add_child(missions_badge)
	return bar


const NAV_ORDER := [SCREEN_HOME, SCREEN_STATIONS, SCREEN_MAP, SCREEN_INDUSTRY, SCREEN_COMPANY, SCREEN_MISSIONS]

## Feature that opens each lockable tab.
const TAB_FEATURE := {SCREEN_STATIONS: "stations", SCREEN_MAP: "map", SCREEN_INDUSTRY: "oil", SCREEN_COMPANY: "perks"}


func is_tab_open(id: String) -> bool:
	if not TAB_FEATURE.has(id):
		return true
	if not GameManager.booted:
		return false
	if id == SCREEN_COMPANY and GameManager.state.reputation > 0.0:
		return true  # the Legacy is shown there
	return LockInfo.is_open(TAB_FEATURE[id])


## Closed tabs stay in the bar, dimmed and with a lock; a tap explains when
## they open.
func _refresh_nav() -> void:
	for id in TAB_FEATURE:
		nav_buttons[id].locked = not is_tab_open(id)
	_refresh_badge()


func _refresh_badge() -> void:
	var n := 0
	if GameManager.booted:
		n = Missions.claimable_count(GameManager.state, GameManager.config) \
			+ Daily.claimable_count(GameManager.state, GameManager.config)
	missions_badge.visible = n > 0
	missions_badge.text = str(n)


func show_screen(screen_id: String) -> void:
	if screen_id == current:
		return
	var before := NAV_ORDER.find(current)
	current = screen_id
	UITheme.section = screen_id
	backdrop.show_section(screen_id)
	menu.visible = screen_id == SCREEN_MENU
	game_screen.visible = screen_id == SCREEN_HOME
	settings_screen.visible = screen_id == SCREEN_SETTINGS
	missions_screen.visible = screen_id == SCREEN_MISSIONS
	stations_screen.visible = screen_id == SCREEN_STATIONS
	industry_screen.visible = screen_id == SCREEN_INDUSTRY
	company_screen.visible = screen_id == SCREEN_COMPANY
	map_screen.visible = screen_id == SCREEN_MAP
	nav_bar.visible = screen_id != SCREEN_MENU and GameManager.booted
	screen_bar.show_for(screen_id)
	_place_toast()
	_known = _enterprise_keys()
	for key in nav_buttons:
		nav_buttons[key].active = key == screen_id
	world.attract = screen_id == SCREEN_MENU
	if screen_id == SCREEN_MENU:
		menu.refresh()
	AudioManager.start_background()
	_refresh_nav()
	var shown: Control = {SCREEN_MENU: menu, SCREEN_HOME: game_screen, SCREEN_SETTINGS: settings_screen,
		SCREEN_MISSIONS: missions_screen, SCREEN_STATIONS: stations_screen, SCREEN_INDUSTRY: industry_screen, SCREEN_COMPANY: company_screen, SCREEN_MAP: map_screen}[screen_id]
	# The new screen slides in from the side its tab is on.
	UIFx.slide_in(shown, signi(NAV_ORDER.find(screen_id) - before) if screen_id in NAV_ORDER and before >= 0 else 0)
	if screen_id == SCREEN_HOME:
		_maybe_intro()
	else:
		game_screen.close_drawer()


## A notice; `icon` as for Toast.show_message.
## Under the top bar; above a window when one is open.
func _place_toast() -> void:
	if top_dialog() != null:
		toast.position.y = safe_top + 6
	elif current == SCREEN_HOME:
		toast.position.y = safe_top + 236
	else:
		toast.position.y = safe_top + (40 if current == SCREEN_MENU else 110)


func notify(key: String, params: Dictionary = {}, icon: String = "") -> void:
	toast.show_message(tr(key).format(params), icon)


func _open_settings(return_to: String) -> void:
	_settings_return = return_to
	show_screen(SCREEN_SETTINGS)


func _on_continue() -> void:
	if not GameManager.booted:
		GameManager.continue_game()
	show_screen(SCREEN_HOME)


func _on_new_game() -> void:
	var dialog := ConfirmDialog.new("MENU_NEW_GAME_CONFIRM_TITLE", "MENU_NEW_GAME_CONFIRM_BODY", "MENU_NEW_GAME")
	dialog.confirmed.connect(func() -> void:
		GameManager.start_new_game()
		show_screen(SCREEN_HOME))
	add_child(dialog)


func _on_reset() -> void:
	var dialog := ConfirmDialog.new("SETTINGS_RESET_CONFIRM_TITLE", "SETTINGS_RESET_CONFIRM_BODY", "SETTINGS_RESET_CONFIRM")
	dialog.confirmed.connect(func() -> void:
		GameManager.start_new_game()
		show_screen(SCREEN_HOME))
	add_child(dialog)


func _on_action_failed(reason: String) -> void:
	AudioManager.play_sfx("error")
	var keys := {
		Economy.R_NO_CASH: "NOTIFY_NO_CASH", Economy.R_TANK_FULL: "NOTIFY_TANK_FULL",
		Upgrades.R_LOCKED: "NOTIFY_LOCKED", Upgrades.R_MAX_LEVEL: "NOTIFY_MAX_LEVEL",
		Missions.R_NOT_DONE: "NOTIFY_MISSION_NOT_DONE", Missions.R_CLAIMED: "NOTIFY_MISSION_CLAIMED",
		Progression.R_NOT_READY: "NOTIFY_STAGE_NOT_READY", Stations.R_STAGE: "NOTIFY_LOCKED",
		Stations.R_OWNED: "NOTIFY_STATION_OWNED",
		Industry.R_EMPTY: "NOTIFY_NOTHING_TO_SELL", Logistics.R_FLEET_FULL: "NOTIFY_FLEET_FULL",
		Logistics.R_CONTRACTS_FULL: "NOTIFY_CONTRACTS_FULL", Research.R_BUSY: "NOTIFY_RESEARCH_BUSY",
		Research.R_DONE: "NOTIFY_ALREADY_DONE", Prestige.R_TOO_LOW: "NOTIFY_REPUTATION_TOO_LOW",
		Upgrades.R_LEVEL: "NOTIFY_LEVEL_LOCKED", Perks.R_POINTS: "NOTIFY_NO_POINTS", "staff_full": "NOTIFY_STAFF_FULL",
		Land.R_NO_PLOT: "NOTIFY_NO_PLOT", Land.R_LEVEL: "NOTIFY_LEVEL_LOCKED", Land.R_FAR: "PLOT_NEED_NEXT", Land.R_TAKEN: "NOTIFY_NO_PLOT", Land.R_SMALL: "NOTIFY_PLOT_SMALL",
		"staff_not_ready": "NOTIFY_STAFF_NOT_READY", "no_tokens": "NOTIFY_NO_TOKENS", "low_reputation": "NOTIFY_LOW_REPUTATION",
		"no_land": "NOTIFY_NO_LAND", "land_max": "NOTIFY_LAND_MAX", "talks_broken": "NOTIFY_TALKS_BROKEN",
		Market.R_NO_SPACE: "ERR_NO_SPACE", Market.R_NO_STOCK: "ERR_NO_STOCK", Market.R_SOLD_OUT: "ERR_SOLD_OUT",
	}
	notify(keys.get(reason, "NOTIFY_INVALID"), {}, "lock")


func _on_load_notice(code: String) -> void:
	var keys := {"recovered_from_backup": "NOTIFY_RECOVERED", "load_failed": "NOTIFY_LOAD_FAILED", "newer_version": "NOTIFY_NEWER_VERSION"}
	notify(keys.get(code, "NOTIFY_LOAD_FAILED"))


func _on_mission_claimed(_id: String, cash: float) -> void:
	AudioManager.play_sfx("reward")
	notify("NOTIFY_MISSION_REWARD", {"cash": NumberFormat.money(cash)}, "player")


func _on_stage_unlocked(n: int) -> void:
	_refresh_nav()
	_known = _enterprise_keys()
	if GameManager.booted and current != SCREEN_MENU and n > 1:
		game_screen.close_drawer()
		open_dialog(StageCutscene.new(n, GameManager.last_stage_reward))


func _on_station_bought(index: int) -> void:
	_paid("build")
	var st: Dictionary = GameManager.state.stations[index]
	notify("NOTIFY_STATION_BOUGHT", {"name": tr(Stations.type_def(GameManager.config, st).get("name_key", ""))}, "station")


func _on_industry_changed(what: String) -> void:
	var keys := {"field": "NOTIFY_FIELD_BOUGHT", "well": "NOTIFY_WELL_DRILLED", "refinery": "NOTIFY_REFINERY_BUILT"}
	if what == "auto_sell":
		return
	_paid("build" if keys.has(what) else "upgrade")
	if keys.has(what):
		notify(keys[what])


func _on_achievements_unlocked(ids: Array[String]) -> void:
	_refresh_badge()
	AudioManager.play_sfx("achievement")
	if ids.size() == 1:
		notify("NOTIFY_ACHIEVEMENT", {"name": tr(GameManager.config.get_achievement(ids[0]).get("title_key", ""))}, "trophy")
	else:
		notify("NOTIFY_ACHIEVEMENTS", {"n": ids.size()}, "trophy")


## The latest offline dialog, if one is open (a newer report replaces it).
var offline_dialog: InfoDialog


func _on_offline_report(r: Dictionary, show: bool) -> void:
	if not show:
		return
	if is_instance_valid(offline_dialog):
		offline_dialog.queue_free()
	offline_dialog = InfoDialog.new(tr("OFF_TITLE"), OfflineText.body(r), OfflineText.rows(r), "OFFLINE_COLLECT")
	offline_dialog.greet("OFF_GREETING")
	offline_dialog.hero(r)
	offline_dialog.closed.connect(func() -> void: AudioManager.play_sfx("cash"))
	if GameManager.can_watch("offline_double"):
		var b := UIFx.button(tr("AD_OFFLINE").format({"cash": NumberFormat.money_short(float(r["revenue"]))}), "VioletButton")
		b.icon = UIFx.icon("video")
		b.custom_minimum_size = Vector2(0, 84)
		b.pressed.connect(func() -> void:
			b.hide()
			GameManager.watch_ad("offline_double"))
		offline_dialog.ok_button.add_sibling(b)
	open_dialog(offline_dialog)


func _on_ad_reward(r: Dictionary) -> void:
	AudioManager.play_sfx("cash")
	notify("NOTIFY_AD", {}, "gift")
	if r.has("cash"):
		_on_reward({"cash": r["cash"], "xp": 0, "tokens": 0})


func _on_upgrade_purchased(id: String, level: int) -> void:
	_paid("upgrade")
	var def := GameManager.config.get_upgrade(id)
	var key := "NOTIFY_HIRED" if def.get("category") == "employees" else "NOTIFY_UPGRADED"
	notify(key, {"name": tr(def["name_key"]), "level": level}, UpgradeCard.icon_for(def))


## Android back button / desktop Escape: go up one level, quit from menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()


func _go_back() -> void:
	var top := top_dialog()
	if top is ConfirmDialog:
		top.cancel_button.pressed.emit()
		return
	if top is InfoDialog:
		top.ok_button.pressed.emit()
		return
	if top is IntroOverlay or top is WelcomeOverlay:
		return  # the story ends with the purchase
	if top != null:
		if top.has_method("close"):
			top.close()
		else:
			top.queue_free()
		return
	if current == SCREEN_HOME and game_screen.is_drawer_open():
		game_screen.close_drawer()
		return
	match current:
		SCREEN_SETTINGS:
			show_screen(_settings_return if (_settings_return != SCREEN_HOME or GameManager.booted) else SCREEN_MENU)
		SCREEN_HOME:
			show_screen(SCREEN_MENU)
		SCREEN_MISSIONS, SCREEN_STATIONS, SCREEN_INDUSTRY, SCREEN_COMPANY, SCREEN_MAP:
			show_screen(SCREEN_HOME)
		SCREEN_MENU:
			GameManager.save_now()
			get_tree().quit()


## Keeps content clear of notches / system bars on Android.
func _apply_safe_area() -> void:
	var window_size := Vector2(DisplayServer.window_get_size())
	if window_size.x <= 0.0 or not OS.has_feature("mobile"):
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var scale := size.x / window_size.x
	safe_top = safe.position.y * scale
	_safe_area.add_theme_constant_override("margin_top", int(safe_top))
	_safe_area.add_theme_constant_override("margin_bottom", int((window_size.y - safe.end.y) * scale))


# --- Dialogs and the 1.0 systems ----------------------------------------------

## Dialogs waiting for the current one to close: [{make: Callable}].
var _waiting: Array[Callable] = []


## Shows a dialog above everything, at once.
func open_dialog(d: Control) -> void:
	add_child(d)
	if d is LevelUpDialog or d is StageCutscene or d is WelcomeOverlay or d is IntroOverlay:
		return  # these have sounds of their own
	AudioManager.play_sfx("open")
	d.tree_exiting.connect(func() -> void:
		if d.is_queued_for_deletion():
			AudioManager.play_sfx("close"))


## The dialog on top, or null.
func top_dialog() -> Control:
	for i in range(get_child_count() - 1, -1, -1):
		var c := get_child(i)
		if c is Control and c.is_in_group(TouchScroll.MODAL_GROUP) and not c.is_queued_for_deletion():
			return c
	return null


## Shows a dialog when nothing else is open. `make` builds it at that moment
## (or returns null when it is no longer needed).
func queue_dialog(make: Callable) -> void:
	_waiting.append(make)
	_next_dialog()


func _next_dialog() -> void:
	while not _waiting.is_empty() and current != SCREEN_MENU and top_dialog() == null:
		var d: Control = _waiting.pop_front().call()
		if d != null:
			add_child(d)


## Cash at the end of the last frame: what a purchase took is the difference.
var _cash_before := 0.0


## Something was bought: the till, the sound of the thing itself, and the sum
## leaving the cash counter.
func _paid(sound: String) -> void:
	AudioManager.play_sfx(sound)
	var spent := _cash_before - GameManager.state.cash
	if spent < 0.5 or not GameManager.running or current == SCREEN_MENU:
		return
	_cash_before = GameManager.state.cash
	AudioManager.play_sfx("spend")
	var counter: Control = game_screen.cash_counter if current == SCREEN_HOME else screen_bar.cash
	fly.sum(tr("NOTIFY_SPENT").format({"cash": NumberFormat.money_short(spent)}), counter.get_global_rect())


func _process(_delta: float) -> void:
	_cash_before = GameManager.state.cash
	AudioManager.set_night(GameManager.booted and current != SCREEN_MENU and Clockwork.is_evening(GameManager.config, Clockwork.now(GameManager.state)))
	if toast.visible:
		_place_toast()
	if not _waiting.is_empty():
		_next_dialog()
	elif GameManager.booted:
		_maybe_guide()


## Opens a screen, "cafe", "company:<page>" or "map:<city>".
func go_to(target: String) -> void:
	var id := target.get_slice(":", 0)
	var page := target.get_slice(":", 1) if ":" in target else ""
	if id == "cafe":
		if Cafe.level(GameManager.state) > 0:
			var sheet := Sheet.new("FEAT_CAFE", "cafe")
			sheet.body.add_child(CafePanel.new())
			open_dialog(sheet)
		else:
			show_screen(SCREEN_HOME)
			game_screen.show_node(game_screen.service_box)
		return
	if id == "invest":
		open_dialog(InvestSheet.new())
		return
	if id == "site":
		show_screen(SCREEN_HOME)
		game_screen.show_node(game_screen.service_box)
		return
	if not is_tab_open(id):
		open_dialog(LockInfo.dialog(TAB_FEATURE[id]))
		return
	var top := top_dialog()
	if top is Sheet:
		top.close()
	if id == SCREEN_SETTINGS:
		_open_settings(SCREEN_HOME)
	else:
		show_screen(id)
	if id == SCREEN_COMPANY and not page.is_empty():
		company_screen.show_page(page)
	if id == SCREEN_MAP and not page.is_empty():
		map_screen.pick(page)


func _maybe_intro() -> void:
	if GameManager.booted and not GameManager.state.profile["done"]:
		queue_dialog(func() -> Control: return null if GameManager.state.profile["done"] else WelcomeOverlay.new())
	if GameManager.booted and not GameManager.state.player["intro_done"] and not GameManager.config.empire.is_empty():
		queue_dialog(func() -> Control: return null if GameManager.state.player["intro_done"] else IntroOverlay.new())


var _guide_again := false


## Mark's first lesson, for new players (or when asked for in Settings).
func _maybe_guide() -> void:
	var st: GameState = GameManager.state
	if is_instance_valid(guide) or not GameManager.booted or current != SCREEN_HOME or not _waiting.is_empty() or top_dialog() != null:
		return
	if st.player["intro_done"] and st.profile["done"] and not "guide" in st.player["seen_features"]:
		if not _guide_again and (Player.level(st) > 3 or st.stage > 1):
			GameManager.finish_guide()  # an experienced player needs no lesson
			return
		_guide_again = false
		guide = GuideOverlay.new(game_screen)
		add_child(guide)


## What the player owned when last looked: key -> [icon, name, text, target].
var _known: Dictionary = {}


func _enterprise_keys() -> Dictionary:
	var out := {}
	if not GameManager.booted:
		return out
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	if Cafe.level(st) > 0:
		out["cafe"] = ["cafe", "FEAT_CAFE", "FEAT_CAFE_DESC", "cafe"]
	for s in Sites.all(cfg):
		if Sites.level(st, s["id"]) > 0:
			out["site:" + s["id"]] = [s["icon"], s["name_key"], s["desc_key"], "site:" + s["id"]]
	for s in st.stations:
		var t := Stations.type_def(cfg, s)
		out["station:" + str(s["type"])] = ["station", t.get("name_key", ""), t.get("desc_key", ""), SCREEN_STATIONS]
	for f in st.industry["fields"]:
		var t := cfg.get_field_type(f["type"])
		out["field:" + str(f["type"])] = ["pumpjack", t.get("name_key", ""), "FEAT_OIL_DESC", SCREEN_INDUSTRY]
	if Industry.refinery_built(st):
		out["refinery"] = ["refinery", "FEAT_REFINERY", "FEAT_REFINERY_DESC", SCREEN_INDUSTRY]
	if not Logistics.trucks(st).is_empty():
		out["fleet"] = ["truck", "ENT_FLEET", "FEAT_LOGISTICS_DESC", SCREEN_INDUSTRY]
	for c in st.cities:
		if not st.cities[c]["objects"].is_empty():
			out["city:" + c] = ["city", Cities.get_def(cfg, c)["name_key"], "UNLOCK_CITY", "map:" + c]
	return out


## A new kind of enterprise gets its own announcement.
func _look_for_new() -> void:
	var now := _enterprise_keys()
	var fresh: Array = now.keys().filter(func(k: String) -> bool: return not _known.has(k))
	_known = now
	if fresh.is_empty() or current == SCREEN_MENU or not GameManager.running:
		return
	var e: Array = now[fresh[-1]]
	add_child(UnlockBanner.new(e[0], e[1], tr(e[2]), e[3]))


## Coins, stars and barrels fly to the top bar.
func _on_reward(r: Dictionary) -> void:
	if not is_inside_tree() or current == SCREEN_MENU:
		return
	var home := current == SCREEN_HOME
	var cash_at: Vector2 = (game_screen.cash_counter if home else screen_bar.cash).get_global_rect().get_center()
	var me_at: Vector2 = (game_screen.portrait if home else screen_bar.profile_button).get_global_rect().get_center()
	fly.reward(r, size * Vector2(0.5, 0.52), cash_at, me_at)
	if float(r.get("xp", 0.0)) > 0.0:
		get_tree().create_timer(0.55).timeout.connect(func() -> void: AudioManager.play_sfx("xp"))
	AudioManager.play_sfx("reward")


func _connect_empire() -> void:
	GameManager.reward_given.connect(_on_reward)
	GameManager.ad_reward.connect(_on_ad_reward)
	GameManager.guide_requested.connect(func() -> void:
		_guide_again = true
		show_screen(SCREEN_HOME))
	GameManager.game_started.connect(func() -> void: _known = _enterprise_keys())
	GameManager.empire_changed.connect(func(_w: String) -> void: _look_for_new())
	GameManager.station_bought.connect(func(_i: int) -> void: _look_for_new())
	GameManager.industry_changed.connect(func(_w: String) -> void: _look_for_new())
	GameManager.logistics_changed.connect(func(_w: String) -> void: _look_for_new())
	GameManager.boosts_changed.connect(func() -> void: AudioManager.play_sfx("upgrade"))
	GameManager.profile_changed.connect(func() -> void:
		notify("NOTIFY_PROFILE", {"name": Profile.name_of(GameManager.state)}, "player"))
	GameManager.level_up.connect(_on_level_up)
	GameManager.event_changed.connect(_on_event)
	GameManager.event_result.connect(func(r: Dictionary) -> void: notify("NOTIFY_TEXT", {"text": EventCard.result_text(r)}, "event"))
	GameManager.station_managed.connect(func(i: int, id: String, _c: float) -> void:
		var cfg: GameConfig = GameManager.config
		notify("SMAN_DID", {"name": tr(Stations.type_def(cfg, GameManager.state.stations[i])["name_key"]), "up": tr(cfg.get_station_upgrade(id)["name_key"])}, "staff"))
	GameManager.corporation_level.connect(func(n: int) -> void:
		AudioManager.play_sfx("corp")
		notify("CORP_UP", {"n": n}, "company"))
	GameManager.city_opened.connect(func(id: String) -> void:
		AudioManager.play_sfx("reward")
		notify("MAP_OPENED", {"city": tr(Cities.get_def(GameManager.config, id)["name_key"])}, "map"))
	GameManager.empire_changed.connect(func(what: String) -> void:
		_refresh_nav()
		if not what in ["speed", "offer"]:
			_paid({"cafe": "build", "site": "build", "land": "build", "city": "build", "deal": "coins", "event": "select", "token": "coins"}.get(what, "upgrade")))


func _on_level_up(r: Dictionary) -> void:
	_refresh_nav()
	queue_dialog(func() -> Control: return LevelUpDialog.new(r))
	# Cities that just came within reach.
	if not LockInfo.is_open("map"):
		return
	var before := int(r["from"])
	var names: Array[String] = []
	for c in Cities.all(GameManager.config):
		var opens := maxi(int(c["level"]), int(GameManager.config.get_feature("map")["level"]))
		if opens > before and opens <= int(r["to"]):
			names.append(tr("MAP_NEW_REGION_BODY").format({"city": tr(c["name_key"])}))
	if not names.is_empty():
		queue_dialog(func() -> Control:
			AudioManager.play_sfx("reward")
			return InfoDialog.new(tr("MAP_NEW_REGION"), "\n".join(names), []))


func _on_event(type: String, id: String) -> void:
	var event_name := tr(EventCard.title_of(id))
	match type:
		"asked":
			AudioManager.play_sfx("event")
			queue_dialog(func() -> Control: return null if Events.pending(GameManager.state).is_empty() else EventDialog.new())
		"started":
			AudioManager.play_sfx("notify")
			notify("EVENT_NOW", {"name": event_name}, "event")
		"ended":
			notify("EVENT_ENDED", {"name": event_name}, "event")
