extends Control
## Root of the application: applies the theme, owns the screens and the
## bottom navigation, routes notifications to the toast, handles Android
## "back" and safe-area insets.

const SCREEN_MENU := "menu"
const SCREEN_HOME := "home"
const SCREEN_MISSIONS := "missions"
const SCREEN_STATIONS := "stations"
const SCREEN_INDUSTRY := "industry"
const SCREEN_COMPANY := "company"
const SCREEN_SETTINGS := "settings"

var menu: MainMenuScreen
var game_screen: GameScreen
var settings_screen: SettingsScreen
var missions_screen: MissionsScreen
var stations_screen: StationsScreen
var industry_screen: IndustryScreen
var company_screen: CompanyScreen
var missions_badge: Label
var nav_bar: PanelContainer
var nav_buttons: Dictionary = {}
var toast: Toast
var current := ""
## Screen to return to from settings opened via the main menu.
var _settings_return := SCREEN_HOME

var _safe_area: MarginContainer
var _stack: Control


## The shared 3D world all screens look at.
var world: WorldHub

func _ready() -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	world = WorldHub.new()
	add_child(world)

	_safe_area = MarginContainer.new()
	_safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_area)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	_safe_area.add_child(col)
	_stack = Control.new()
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_stack)

	menu = MainMenuScreen.new()
	menu.continue_requested.connect(_on_continue)
	menu.new_game_requested.connect(_on_new_game)
	menu.settings_requested.connect(func() -> void: _open_settings(SCREEN_MENU))
	_stack.add_child(menu)
	game_screen = GameScreen.new()
	_stack.add_child(game_screen)
	missions_screen = MissionsScreen.new()
	_stack.add_child(missions_screen)
	stations_screen = StationsScreen.new()
	_stack.add_child(stations_screen)
	industry_screen = IndustryScreen.new()
	_stack.add_child(industry_screen)
	company_screen = CompanyScreen.new()
	company_screen.dialog_requested.connect(func(d: Control) -> void: add_child(d))
	_stack.add_child(company_screen)
	settings_screen = SettingsScreen.new()
	settings_screen.reset_requested.connect(_on_reset)
	settings_screen.main_menu_requested.connect(func() -> void: show_screen(SCREEN_MENU))
	_stack.add_child(settings_screen)

	nav_bar = _build_nav()
	col.add_child(nav_bar)

	toast = Toast.new()
	toast.position.y = 40
	add_child(toast)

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
		if what == "truck":
			AudioManager.play_sfx("upgrade")
			notify("NOTIFY_TRUCK_BOUGHT")
		elif what in ["depot", "fleet_upgrade", "contract_accepted"]:
			AudioManager.play_sfx("upgrade"))
	GameManager.contract_event.connect(func(type: String, _id: String) -> void:
		if type == "contract_done":
			AudioManager.play_sfx("reward")
			notify("NOTIFY_CONTRACT_DONE")
		else:
			notify("NOTIFY_CONTRACT_EXPIRED"))
	GameManager.research_started.connect(func(id: String) -> void:
		AudioManager.play_sfx("upgrade")
		notify("NOTIFY_RESEARCH_STARTED", {"name": tr(GameManager.config.get_research(id).get("name_key", ""))}))
	GameManager.research_completed.connect(func(id: String) -> void:
		AudioManager.play_sfx("reward")
		notify("NOTIFY_RESEARCH_DONE", {"name": tr(GameManager.config.get_research(id).get("name_key", ""))}))
	GameManager.prestige_done.connect(func(points: int) -> void:
		AudioManager.play_sfx("reward")
		_refresh_nav()
		show_screen(SCREEN_HOME)
		notify("NOTIFY_PRESTIGE", {"points": points}))
	GameManager.industry_sold.connect(func(res: String, revenue: float) -> void:
		AudioManager.play_sfx("coins")
		notify("NOTIFY_SOLD", {"what": tr("RES_" + res.to_upper()), "cash": NumberFormat.money(revenue)}))
	GameManager.station_upgraded.connect(func(_i: int, _id: String, _l: int) -> void: AudioManager.play_sfx("upgrade"))
	GameManager.achievements_unlocked.connect(_on_achievements_unlocked)
	GameManager.customer_served.connect(func(_i: int, _l: float, _r: float) -> void: AudioManager.play_sfx("cash"))
	GameManager.fuel_purchased.connect(func(_l: float, _c: float) -> void: AudioManager.play_sfx("pour"))
	GameManager.market_changed.connect(func(what: String) -> void:
		if what == "trade":
			AudioManager.play_sfx("coins"))
	SaveManager.save_failed.connect(func(_e: String) -> void: notify("NOTIFY_SAVE_FAILED"))
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	show_screen(SCREEN_MENU)


func _build_nav() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "NavBar"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	for entry in [[SCREEN_HOME, "home", "NAV_HOME"], [SCREEN_STATIONS, "station", "NAV_STATIONS"],
			[SCREEN_INDUSTRY, "industry", "NAV_INDUSTRY"], [SCREEN_COMPANY, "company", "NAV_COMPANY"],
			[SCREEN_MISSIONS, "missions", "NAV_MISSIONS"], [SCREEN_SETTINGS, "settings", "NAV_SETTINGS"]]:
		var b := UIFx.button(entry[2], "NavButton")
		b.icon = UIFx.icon(entry[1])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 40)
		b.custom_minimum_size = Vector2(0, 96)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Tabs share the width equally; a long label is shortened instead of
		# pushing the bar (and every screen) wider than the display.
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var target: String = entry[0]
		b.pressed.connect(func() -> void:
			if target == SCREEN_SETTINGS:
				_open_settings(SCREEN_HOME)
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
	missions_badge.position = Vector2(8, 6)
	missions_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	missions_badge.visible = false
	nav_buttons[SCREEN_MISSIONS].add_child(missions_badge)
	return bar


## Tabs appear with the features of the reached stage.
func _refresh_nav() -> void:
	nav_buttons[SCREEN_STATIONS].visible = GameManager.booted \
		and Progression.has_feature(GameManager.state, GameManager.config, "stations")
	nav_buttons[SCREEN_INDUSTRY].visible = GameManager.booted \
		and Progression.has_feature(GameManager.state, GameManager.config, "industry")
	nav_buttons[SCREEN_COMPANY].visible = GameManager.booted \
		and (Progression.has_feature(GameManager.state, GameManager.config, "company") or GameManager.state.reputation > 0.0)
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
	current = screen_id
	menu.visible = screen_id == SCREEN_MENU
	game_screen.visible = screen_id == SCREEN_HOME
	settings_screen.visible = screen_id == SCREEN_SETTINGS
	missions_screen.visible = screen_id == SCREEN_MISSIONS
	stations_screen.visible = screen_id == SCREEN_STATIONS
	industry_screen.visible = screen_id == SCREEN_INDUSTRY
	company_screen.visible = screen_id == SCREEN_COMPANY
	nav_bar.visible = screen_id != SCREEN_MENU and GameManager.booted
	for key in nav_buttons:
		nav_buttons[key].theme_type_variation = "NavButtonActive" if key == screen_id else "NavButton"
	world.attract = screen_id == SCREEN_MENU
	if screen_id == SCREEN_MENU:
		menu.refresh()
	if screen_id != SCREEN_MENU:
		AudioManager.start_background()
	_refresh_nav()
	var shown: Control = {SCREEN_MENU: menu, SCREEN_HOME: game_screen, SCREEN_SETTINGS: settings_screen,
		SCREEN_MISSIONS: missions_screen, SCREEN_STATIONS: stations_screen, SCREEN_INDUSTRY: industry_screen, SCREEN_COMPANY: company_screen}[screen_id]
	UIFx.fade_in(shown, 0.18)


func notify(key: String, params: Dictionary = {}) -> void:
	toast.show_message(tr(key).format(params))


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
		Market.R_NO_SPACE: "ERR_NO_SPACE", Market.R_NO_STOCK: "ERR_NO_STOCK", Market.R_SOLD_OUT: "ERR_SOLD_OUT",
	}
	notify(keys.get(reason, "NOTIFY_INVALID"))


func _on_load_notice(code: String) -> void:
	var keys := {"recovered_from_backup": "NOTIFY_RECOVERED", "load_failed": "NOTIFY_LOAD_FAILED", "newer_version": "NOTIFY_NEWER_VERSION"}
	notify(keys.get(code, "NOTIFY_LOAD_FAILED"))


func _on_mission_claimed(_id: String, cash: float) -> void:
	AudioManager.play_sfx("reward")
	notify("NOTIFY_MISSION_REWARD", {"cash": NumberFormat.money(cash)})


func _on_stage_unlocked(n: int) -> void:
	AudioManager.play_sfx("reward")
	_refresh_nav()
	notify("NOTIFY_STAGE_UNLOCKED", {"n": n, "name": tr(GameManager.config.get_stage(n).get("name_key", ""))})


func _on_station_bought(index: int) -> void:
	AudioManager.play_sfx("upgrade")
	var st: Dictionary = GameManager.state.stations[index]
	notify("NOTIFY_STATION_BOUGHT", {"name": tr(Stations.type_def(GameManager.config, st).get("name_key", ""))})


func _on_industry_changed(what: String) -> void:
	var keys := {"field": "NOTIFY_FIELD_BOUGHT", "well": "NOTIFY_WELL_DRILLED", "refinery": "NOTIFY_REFINERY_BUILT"}
	if what == "auto_sell":
		return
	AudioManager.play_sfx("upgrade")
	if keys.has(what):
		notify(keys[what])


func _on_achievements_unlocked(ids: Array[String]) -> void:
	_refresh_badge()
	if ids.size() == 1:
		notify("NOTIFY_ACHIEVEMENT", {"name": tr(GameManager.config.get_achievement(ids[0]).get("title_key", ""))})
	else:
		notify("NOTIFY_ACHIEVEMENTS", {"n": ids.size()})


## The latest offline dialog, if one is open (a newer report replaces it).
var offline_dialog: InfoDialog


func _on_offline_report(r: Dictionary, show: bool) -> void:
	if not show:
		return
	if is_instance_valid(offline_dialog):
		offline_dialog.queue_free()
	var minutes := int(float(r["seconds"]) / 60.0)
	var duration := tr("OFFLINE_DURATION").format({"h": minutes / 60, "m": minutes % 60})
	var business: bool = not GameManager.state.stations.is_empty() or not r.get("industry", {}).is_empty()
	var body_key := "OFFLINE_BODY_BUSINESS" if business else "OFFLINE_BODY"
	var body := tr(body_key).format({"time": duration})
	if r.get("capped", false):
		body += "\n" + tr("OFFLINE_CAPPED").format({"h": int(OfflineProgress.max_seconds(GameManager.config) / 3600.0)})
	var rows := [
		[tr("OFFLINE_SOLD"), tr("UNIT_LITERS").format({"value": NumberFormat.compact(r["liters_sold"])})],
		[tr("OFFLINE_REVENUE"), NumberFormat.money(r["revenue"])],
	]
	var oil_revenue: float = float(r.get("industry", {}).get("stats", {}).get("industry_revenue", 0.0))
	if oil_revenue > 0.0:
		rows.append([tr("OFFLINE_OIL_REVENUE"), NumberFormat.money(oil_revenue)])
	if float(r["fuel_cost"]) > 0.0:
		rows.append([tr("OFFLINE_FUEL_COST"), "-" + NumberFormat.money(r["fuel_cost"])])
	if float(r["wages"]) > 0.0:
		rows.append([tr("OFFLINE_WAGES"), "-" + NumberFormat.money(r["wages"])])
	if float(r.get("operating_costs", 0.0)) > 0.0:
		rows.append([tr("OFFLINE_OPERATING"), "-" + NumberFormat.money(r["operating_costs"])])
	rows.append([tr("OFFLINE_NET"), NumberFormat.money(r["net_cash"])])
	if float(r["liters_sold"]) <= 0.0 and oil_revenue <= 0.0:
		body += "\n" + tr("OFFLINE_TANK_EMPTY")
	offline_dialog = InfoDialog.new(tr("OFFLINE_TITLE"), body, rows, "OFFLINE_COLLECT")
	offline_dialog.closed.connect(func() -> void: AudioManager.play_sfx("cash"))
	add_child(offline_dialog)


func _on_upgrade_purchased(id: String, level: int) -> void:
	AudioManager.play_sfx("upgrade")
	var def := GameManager.config.get_upgrade(id)
	var key := "NOTIFY_HIRED" if def.get("category") == "employees" else "NOTIFY_UPGRADED"
	notify(key, {"name": tr(def["name_key"]), "level": level})


## Android back button / desktop Escape: go up one level, quit from menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()


func _go_back() -> void:
	for child in get_children():
		if child is ConfirmDialog:
			child.cancel_button.pressed.emit()
			return
		if child is InfoDialog and not child.is_queued_for_deletion():
			child.ok_button.pressed.emit()
			return
	match current:
		SCREEN_SETTINGS:
			show_screen(_settings_return if (_settings_return != SCREEN_HOME or GameManager.booted) else SCREEN_MENU)
		SCREEN_HOME:
			show_screen(SCREEN_MENU)
		SCREEN_MISSIONS, SCREEN_STATIONS, SCREEN_INDUSTRY, SCREEN_COMPANY:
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
	_safe_area.add_theme_constant_override("margin_top", int(safe.position.y * scale))
	_safe_area.add_theme_constant_override("margin_bottom", int((window_size.y - safe.end.y) * scale))
