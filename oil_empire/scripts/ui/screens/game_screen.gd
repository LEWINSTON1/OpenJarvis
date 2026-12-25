class_name GameScreen
extends Control
## Home: the player's own station fills the screen. Over it float the top
## bar (portrait, level, money), a few round buttons, Mark's tip, the current
## goal, and the dock. The dock opens a drawer with the pages Upgrades, Fuel,
## Territory and Business; the world stays visible above it.

const TABS: Array = [["upgrades", "upgrade", "HOME_TAB_UPGRADES"], ["fuel", "fuel", "HOME_TAB_FUEL"], ["lot", "build", "HOME_TAB_LOT"], ["business", "company", "HOME_TAB_BUSINESS"]]
const DOCK_LOOK := {"upgrades": "BuyButton", "fuel": "AccentButton", "lot": "TealButton", "business": "VioletButton"}
const DOCK_COLOR := {"upgrades": UITheme.GREEN, "fuel": UITheme.ACCENT, "lot": UITheme.TURQUOISE, "business": UITheme.VIOLET}
## Share of the screen the open drawer takes.
const DRAWER := 0.5

var name_label: Label
var stage_label: Label
var cash_counter: ResourceCounter
var fuel_counter: ResourceCounter
var income_counter: ResourceCounter
var portrait: Portrait
var profile_button: Button
var settings_button: Button
var world_view: WorldWindow
var prices_label: Label
var warning_label: Label
var buy_batch_button: Button
var fill_button: Button
var upgrade_cards: Array[UpgradeCard] = []
var goal_card: MissionCard
var stage_card: StageCard
var attendant_label: Label
var stat_values: Dictionary = {}
var stat_names: Dictionary = {}
var content: VBoxContainer
var pricing_card: PricingCard
var home_card: HomeCard
var event_card: EventCard
var service_box: ServiceBox
## The page about one plot of land (opened by tapping it).
var plot_box: PlotBox
var view_button: Button
var _saved_view := 0.0
var xp_bar: ProgressBar
var clock_label: Label
var clock_icon: TextureRect
## tab id -> its button / its page
var dock_buttons: Dictionary = {}
var pages: Dictionary = {}
var tab := ""
var gift_button: Button
var report_button: Button
var event_button: Button
var stage_button: Button
var goal_chip: GoalChip
var tip_button: Button
var tip_label: Label
var bottom: VBoxContainer
var _drawer: PanelContainer
var _scroll: TouchScroll
var _boost_row: HBoxContainer
var _badges: Dictionary = {}
var _tip_target := ""
var _tip_timer := 0.0
var _tween: Tween


func _init() -> void:
	name = "GameScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	world_view = WorldWindow.full_screen("home")
	add_child(world_view)
	var touch := TouchArea.new()
	touch.tapped.connect(_on_world_tapped)
	touch.swiped.connect(func(up: bool) -> void:
		if up and tab.is_empty():
			open_tab("upgrades")
		elif not up:
			close_drawer())
	world_view.pulled_up.connect(func() -> void:
		if tab.is_empty():
			open_tab("upgrades"))
	add_child(touch)
	add_child(_build_top())
	add_child(_build_sides())
	bottom = _build_bottom()
	add_child(bottom)


# --- Top bar --------------------------------------------------------------------

func _build_top() -> Control:
	var plate := PanelContainer.new()
	plate.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	plate.theme = UITheme.dark_labels()
	plate.add_theme_stylebox_override("panel", UISkin.box(Color("#2C579B"), Color("#122750"), {"radius": 32, "lip": 9, "lip_color": UITheme.GOLD.darkened(0.08),
		"square_top": true, "margin": 10, "margin_x": 12, "shadow": 1.0}))
	var col := UIKit.vbox(plate, 8)
	var row := UIKit.hbox(col, 12)
	profile_button = UIFx.button("", "NavButton")
	profile_button.custom_minimum_size = Vector2(104, 104)
	profile_button.pressed.connect(func() -> void: UINav.open(ProfileSheet.new()))
	portrait = Portrait.of_player(104)
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_button.add_child(portrait)
	row.add_child(profile_button)
	var texts := UIKit.vbox(row, 3)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label = UIFx.label("", "SectionLabel")
	stage_label = UIFx.label("", "CaptionLabel")
	for l in [name_label, stage_label]:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		texts.add_child(l)
	xp_bar = UIKit.bar(texts, 20)
	xp_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.VIOLET))
	var clock := UIKit.vbox(row, -4)
	clock.size_flags_horizontal = Control.SIZE_SHRINK_END
	clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clock_icon = UIFx.icon_rect("w_sunny", 58)
	clock.add_child(clock_icon)
	clock_label = UIFx.label("", "CaptionLabel")
	clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock.add_child(clock_label)
	settings_button = _round("settings", func() -> void: UINav.go("settings"), 76)
	row.add_child(settings_button)
	var pills := UIKit.hbox(col, 8)
	cash_counter = ResourceCounter.new("cash", "HUD_CASH", false)
	fuel_counter = ResourceCounter.new("fuel", "HUD_FUEL", true)
	income_counter = ResourceCounter.new("income", "HUD_INCOME", false)
	cash_counter.size_flags_stretch_ratio = 1.15
	for c in [cash_counter, fuel_counter, income_counter]:
		pills.add_child(c)
	return plate


static func _round(icon: String, action: Callable, px: float = 92.0, look: String = "RoundButton") -> Button:
	var b := UIFx.button("", look)
	b.icon = UIFx.icon(icon)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(px, px)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(action)
	return b


# --- Round buttons beside the scene -----------------------------------------------

func _build_sides() -> Control:
	var box := MarginContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	box.offset_top = 236
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		box.add_theme_constant_override("margin_" + side, 14)
	var row := UIKit.hbox(box, 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := UIKit.vbox(row, 8)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warning_label = UIFx.label("HUD_TANK_EMPTY", "WarningLabel")
	warning_label.add_theme_stylebox_override("normal", UISkin.tint(UITheme.DANGER, 10.0, 20.0))
	warning_label.add_theme_color_override("font_color", Color.WHITE)
	warning_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(warning_label)
	_boost_row = UIKit.hbox(left, 8)
	_boost_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var right := UIKit.vbox(row, 12)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gift_button = _round("gift", func() -> void: UINav.open(BonusSheet.new()), 92, "VioletButton")
	report_button = _round("report", func() -> void: UINav.open(FinanceSheet.new()), 92, "BuyButton")
	event_button = _round("event", _on_event_button, 92, "DangerButton")
	for b in [gift_button, report_button, event_button]:
		right.add_child(b)
	_badges["gift"] = _badge(gift_button)
	view_button = _round("map", _on_view_button, 76)
	view_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.add_child(view_button)
	return box


## Back to the garage; from there out to see all the land.
func _on_view_button() -> void:
	if world_view.is_moved():
		world_view.reset_camera()
	else:
		world_view.zoom_by(1.7)


func _on_event_button() -> void:
	if Events.pending(GameManager.state).is_empty():
		open_tab("business")
		show_node(event_card)
	else:
		UINav.open(EventDialog.new())


static func _badge(b: Control) -> Label:
	var l := Label.new()
	l.theme_type_variation = "BadgeLabel"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(34, 34)
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	l.position = Vector2(-26, -8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.visible = false
	b.add_child(l)
	return l


# --- Bottom: tip, goal, dock and drawer --------------------------------------------

func _build_bottom() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	pad.add_theme_constant_override("margin_bottom", 10)
	col.add_child(pad)
	var over := UIKit.vbox(pad, 10)
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Mark's tip: his portrait with a speech bubble.
	tip_button = UIFx.button("", "RoundButton")
	tip_button.custom_minimum_size = Vector2(0, 104)
	tip_button.pressed.connect(func() -> void:
		if not _tip_target.is_empty():
			UINav.go(_tip_target)
		else:
			open_tab("business"))
	var th := HBoxContainer.new()
	th.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	th.add_theme_constant_override("separation", 12)
	th.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_button.add_child(th)
	th.add_child(Avatar.new(0, "manager", 78))
	tip_label = UIKit.text(th, "", "CaptionLabel")
	tip_label.add_theme_color_override("font_color", Color.WHITE)
	tip_label.max_lines_visible = 3
	tip_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tip_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	over.add_child(tip_button)
	goal_chip = GoalChip.new()
	over.add_child(goal_chip)
	stage_button = UIKit.button(over, "STAGE_GO_NEXT", func() -> void: GameManager.unlock_next_stage(), "GoldButton", 96)
	stage_button.icon = UIFx.icon("level")
	stage_button.expand_icon = true
	stage_button.add_theme_constant_override("icon_max_width", 60)

	var dock_pad := MarginContainer.new()
	dock_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		dock_pad.add_theme_constant_override("margin_" + side, 10)
	dock_pad.add_theme_constant_override("margin_bottom", 8)
	col.add_child(dock_pad)
	var dock := UIKit.hbox(dock_pad, 8)
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for t in TABS:
		var b := UIFx.button(t[2], DOCK_LOOK[t[0]])
		b.icon = UIFx.icon(t[1])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 66)
		b.custom_minimum_size = Vector2(0, 118)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 19)
		for state in UITheme.STATES:
			var sb := UISkin.own(UISkin.button(DOCK_COLOR[t[0]], state, 24.0, 8.0))
			sb.content_margin_left = 3
			sb.content_margin_right = 3
			b.add_theme_stylebox_override(state, sb)
		var id: String = t[0]
		b.pressed.connect(func() -> void:
			if tab == id:
				close_drawer()
			else:
				open_tab(id))
		dock.add_child(b)
		dock_buttons[id] = b
		_badges[id] = _badge(b)

	_drawer = PanelContainer.new()
	_drawer.clip_contents = true
	_drawer.visible = false
	var sb := UISkin.own(UISkin.box(Color("#2A5599"), Color("#12264C"), {"radius": 30, "lip": 0, "rim": Color("#6C9BE6"), "rim_w": 4.0, "square_bottom": true, "margin": 14}))
	sb.content_margin_bottom = 0
	_drawer.add_theme_stylebox_override("panel", sb)
	col.add_child(_drawer)
	_scroll = TouchScroll.new()
	_drawer.add_child(_scroll)
	content = UIKit.vbox(_scroll, 14)
	for t in TABS:
		pages[t[0]] = UIKit.vbox(content, 14)
		pages[t[0]].visible = false
	_fill_pages()
	return col


func _fill_pages() -> void:
	for def in GameManager.config.upgrades:
		var card := UpgradeCard.new(str(def["id"]), UpgradeCard.icon_for(def))
		upgrade_cards.append(card)
		pages["upgrades"].add_child(card)
	_build_fuel_card()
	pricing_card = PricingCard.new()
	pages["fuel"].add_child(pricing_card)
	service_box = ServiceBox.new()
	pages["lot"].add_child(service_box)
	service_box.plot_wanted.connect(open_plot)
	pages["plot"] = UIKit.vbox(content, 14)
	pages["plot"].visible = false
	plot_box = PlotBox.new()
	pages["plot"].add_child(plot_box)
	plot_box.preview.connect(func(b: String) -> void:
		if WorldHub.instance:
			WorldHub.instance.service.show_ghost(b, plot_box.plot_id if not b.is_empty() else ""))
	event_card = EventCard.new()
	pages["business"].add_child(event_card)
	stage_card = StageCard.new()
	pages["business"].add_child(stage_card)
	goal_card = MissionCard.new("", true)
	pages["business"].add_child(goal_card)
	home_card = HomeCard.new()
	pages["business"].add_child(home_card)
	_build_stats_card()
	for p in pages.values():
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 10)
		p.add_child(gap)


func open_tab(id: String) -> void:
	var opening := tab.is_empty()
	tab = id
	if id != "plot":
		_leave_plot()
	for t in pages:
		pages[t].visible = t == id
		_mark_dock(t, t == id)
	_scroll.scroll_vertical = 0
	_drawer.visible = true
	bottom.get_child(0).visible = false
	# Keep in sight what the page is about: the garage, or the lot across the road.
	world_view.covered = DRAWER * (0.95 if id in ["lot", "plot"] else 0.4)
	UIFx.cascade(pages[id])
	if opening:
		AudioManager.play_sfx("open")
		_slide(_drawer_height())
	refresh()


## Shows a plot: the camera goes there and the drawer tells about it.
func open_plot(plot_id: String, building: String = "") -> void:
	if WorldHub.instance:
		WorldHub.instance.service.select(plot_id)
	var at := ServiceLot.center(plot_id)
	world_view.focus_on(at + Vector3(-1.0, 0, -4.0), 26.0)
	plot_box.open(plot_id, building)
	open_tab("plot")


func _leave_plot() -> void:
	world_view.clear_focus()
	if WorldHub.instance and WorldHub.instance.service:
		WorldHub.instance.service.select("")


## The open tab stands up, the others step back.
func _mark_dock(id: String, on: bool) -> void:
	if not dock_buttons.has(id):
		return
	var b: Button = dock_buttons[id]
	b.modulate = Color.WHITE if on or tab.is_empty() else Color(0.84, 0.87, 0.94)
	if on:
		UIFx.pop(b, 0.08)


func close_drawer() -> void:
	if tab.is_empty():
		return
	tab = ""
	for t in dock_buttons:
		_mark_dock(t, false)
	_leave_plot()
	world_view.covered = 0.0
	AudioManager.play_sfx("close")
	_slide(0.0)


func is_drawer_open() -> bool:
	return not tab.is_empty()


func _drawer_height() -> float:
	return floorf(maxf(size.y, 600.0) * DRAWER)


func _slide(h: float) -> void:
	if _tween:
		_tween.kill()
	if h > 0.0 and not is_visible_in_tree():
		_drawer.custom_minimum_size.y = h
		return
	_tween = create_tween()
	_tween.tween_property(_drawer, "custom_minimum_size:y", h, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if h <= 0.0:
		_tween.tween_callback(func() -> void:
			_drawer.visible = false
			for t in pages:
				pages[t].visible = false
			bottom.get_child(0).visible = true)


## Opens the page `node` is on and scrolls to it.
func show_node(node: Control) -> void:
	for t in pages:
		if pages[t].is_ancestor_of(node):
			open_tab(t)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(node) and node.is_visible_in_tree():
		_scroll.scroll_vertical = int(node.global_position.y - content.global_position.y)


func _on_world_tapped(at: Vector2) -> void:
	var id := world_view.marker_at(at)
	match id:
		"":
			var plot := ServiceLot.plot_at(world_view.ground_at(at))
			if (not is_drawer_open() or tab == "plot") and not plot.is_empty() and ServiceLot.plot_state(plot) != "wild":
				open_plot(plot)
			else:
				close_drawer()
		"tank":
			open_tab("fuel")
		"pump":
			open_tab("upgrades")
		_:
			open_plot(id)


# --- Cards ----------------------------------------------------------------------

func _build_fuel_card() -> void:
	var card := GameCard.new("paper", UITheme.ACCENT, 14.0)
	pages["fuel"].add_child(card)
	var col := UIKit.vbox(card, 10)
	var h := UIKit.art_head(col, "tank", UITheme.ACCENT, "FUEL_SUPPLY_TITLE", " ", 140, "tank")
	prices_label = h["caption"]
	attendant_label = UIFx.label("", "CaptionLabel", true)
	attendant_label.add_theme_color_override("font_color", UITheme.SUCCESS)
	col.add_child(attendant_label)
	var row := UIKit.hbox(col)
	buy_batch_button = UIFx.button("", "BuyButton")
	buy_batch_button.pressed.connect(func() -> void: GameManager.buy_fuel_batch())
	fill_button = UIFx.button("", "AccentButton")
	fill_button.pressed.connect(func() -> void: GameManager.fill_tank())
	for b in [buy_batch_button, fill_button]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 92)
		row.add_child(b)


func _build_stats_card() -> void:
	UIKit.section(pages["business"], "STATS_TITLE", "report", UITheme.SKY)
	var card := GameCard.new()
	pages["business"].add_child(card)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	card.add_child(grid)
	for key in ["STATS_SERVED", "STATS_LOST", "STATS_SOLD", "STATS_WAGES", "STATS_OPERATING", "STATS_PROFIT",
			"STATS_CRUDE_STOCK", "STATS_CRUDE_PRODUCED"]:
		var n := UIFx.label(key, "CaptionLabel", true)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(n)
		var value := UIFx.label("", "SectionLabel")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value)
		stat_values[key] = value
		stat_names[key] = n


# --- Values ---------------------------------------------------------------------

func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.profile_changed.connect(refresh)
	GameManager.boosts_changed.connect(refresh)
	GameManager.stage_unlocked.connect(func(_n: int) -> void: refresh())
	resized.connect(func() -> void:
		if is_drawer_open():
			_drawer.custom_minimum_size.y = _drawer_height())
	refresh()
	world_view.restore_camera(Settings.get_value("home_camera"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_tip_timer = 0.0
		refresh()


func _process(delta: float) -> void:
	_tip_timer -= delta
	if _tip_timer <= 0.0 and is_visible_in_tree() and GameManager.booted:
		_tip_timer = 1.0
		_refresh_tip()
	_saved_view += delta
	if _saved_view > 4.0:
		_saved_view = 0.0
		Settings.set_value("home_camera", world_view.camera_state())
	if stage_button.visible:
		stage_button.pivot_offset = stage_button.size * 0.5
		stage_button.scale = Vector2.ONE * (1.0 + 0.018 * sin(Time.get_ticks_msec() / 180.0))


func _refresh_tip() -> void:
	var t := Advisor.tip(GameManager.state, GameManager.config)
	var params: Dictionary = t["params"].duplicate()
	for k in params:
		if params[k] is String:
			params[k] = tr(params[k])
	var text := tr(t["key"]).format(params)
	if tip_label.text != text:
		tip_label.text = text
		UIFx.pop(tip_button, 0.03)
	_tip_target = t["target"]


## Under the name: where the player is, and by turns what the next level opens.
func _stage_line(cfg: GameConfig, st: GameState, lv: int) -> String:
	var next := cfg.next_feature(lv)
	if not next.is_empty() and Time.get_ticks_msec() / 5000 % 2 == 1:
		return tr("HOME_NEXT_LEVEL").format({"n": int(next["level"]), "name": tr(next["name_key"])})
	return "%s: %s" % [tr("STAGE_LABEL").format({"n": st.stage}), tr(str(cfg.get_stage(st.stage).get("name_key", "")))]


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var lv := Player.level(st)
	var p := Player.progress(st, cfg)
	name_label.text = Profile.name_of(st) if not Profile.name_of(st).is_empty() else tr(Player.title_key(cfg, lv))
	stage_label.text = _stage_line(cfg, st, lv)
	portrait.set_level(lv, p["ratio"])
	portrait.follow_player()
	if is_visible_in_tree() and p["ratio"] > xp_bar.value + 0.001:
		create_tween().tween_property(xp_bar, "value", p["ratio"], 0.4)
	else:
		xp_bar.value = p["ratio"]
	var now := Clockwork.now(st)
	clock_label.text = Clockwork.time_text(cfg, now)
	clock_icon.texture = UIFx.icon(WorldSky.icon(cfg, now))
	var capacity: float = GameManager.tank_capacity()
	cash_counter.set_money(st.cash)
	fuel_counter.set_value(tr("UNIT_LITERS").format({"value": NumberFormat.compact(st.fuel_l)}))
	var ratio := st.fuel_l / maxf(capacity, 1.0)
	fuel_counter.set_progress(ratio, ratio < 0.15)
	income_counter.set_value(NumberFormat.money_short(GameManager.income_per_minute()))
	warning_label.visible = st.fuel_l < 1.0
	_refresh_fuel(cfg, st)
	_refresh_stats(cfg, st)
	_refresh_overlays(cfg, st, ratio)


func _refresh_overlays(cfg: GameConfig, st: GameState, fuel_ratio: float) -> void:
	stage_button.visible = Progression.check_unlock(st, cfg) == Progression.R_OK
	if stage_button.visible:
		stage_button.text = tr("STAGE_GO_NEXT").format({"cost": NumberFormat.money_short(float(Progression.next_stage(st, cfg).get("cost", 0.0)))})
	goal_chip.refresh()
	_badges["gift"].visible = GameManager.can_take_gift()
	_badges["gift"].text = "!"
	gift_button.visible = GameManager.booted
	event_button.visible = not Events.pending(st).is_empty() or not Events.active(st).is_empty()
	var ready_upgrades := 0
	for def in cfg.upgrades:
		ready_upgrades += int(Upgrades.check(st, cfg, def["id"]) == Upgrades.R_OK)
	_badge_number("upgrades", ready_upgrades)
	var sites := []
	if Cafe.check_upgrade(st, cfg) == Cafe.R_OK:
		sites.append("cafe")
	for s in Sites.all(cfg):
		if Sites.check_upgrade(st, cfg, s["id"]) == Sites.R_OK:
			sites.append(s["id"])
	_badge_number("lot", sites.size())
	_badge_number("business", int(stage_button.visible))
	_badges["fuel"].visible = fuel_ratio < 0.15 and not Staff.is_hired(st, cfg)
	_badges["fuel"].text = "!"
	# Pins over the world: only what can be done right now.
	var pins: Array[Dictionary] = []
	if fuel_ratio < 0.15:
		pins.append({"id": "tank", "pos": GarageLot.TANK_AT + Vector3(0, 5.5, 0), "icon": "fuel", "alert": true})
	if Upgrades.check(st, cfg, "dispenser_speed") == Upgrades.R_OK:
		pins.append({"id": "pump", "pos": GarageLot.ISLAND + Vector3(0, 5.5, 0), "icon": "upgrade"})
	elif st.fuel_l >= 1.0:
		pins.append({"id": "pump", "pos": GarageLot.ISLAND + Vector3(0, 5.5, 0), "icon": "upgrade", "show": false})
	for p in Land.plots(cfg):
		var at := ServiceLot.center(p["id"])
		match ServiceLot.plot_state(p["id"]):
			"built":
				var b := Land.building_on(st, p["id"])
				var better := b in sites
				pins.append({"id": p["id"], "pos": at + Vector3(0, 6.0, 0), "icon": PlotBox.icon_of(b), "show": better})
			"site":
				pins.append({"id": p["id"], "pos": at + Vector3(0, 2.5, 0), "icon": "build"})
			"sale":
				pins.append({"id": p["id"], "pos": at + Vector3(0, 3.5, 0), "icon": "price", "show": Land.check_buy(st, cfg, p["id"]) == Land.R_OK})
	world_view.markers = pins
	# Running boosts with their time.
	var active: Dictionary = st.boosts["active"]
	if _boost_row.get_child_count() != active.size():
		UIKit.clear(_boost_row)
		for id in active:
			var pill := ResourceCounter.new(Boosts.get_def(cfg, id).get("icon", "boost"), "")
			pill.set_meta("boost", id)
			pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			pill.value_label.clip_text = false
			_boost_row.add_child(pill)
	for pill in _boost_row.get_children():
		pill.set_value(BonusSheet.clock_text(Boosts.left(st, pill.get_meta("boost"))))


func _badge_number(id: String, n: int) -> void:
	_badges[id].visible = n > 0
	_badges[id].text = str(n)


func _refresh_fuel(cfg: GameConfig, st: GameState) -> void:
	prices_label.text = tr("FUEL_PRICES").format({
		"buy": NumberFormat.money(cfg.wholesale()),
		"sell": NumberFormat.money(Economy.retail_price(cfg)),
	})
	var batch := cfg.num("buy_batch_l")
	buy_batch_button.text = "%s\n%s" % [
		tr("BTN_BUY_FUEL").format({"liters": tr("UNIT_LITERS").format({"value": NumberFormat.compact(batch)})}),
		NumberFormat.money(batch * cfg.wholesale())]
	var free := floorf(Economy.free_tank_space(st, cfg) + Economy.EPS)
	var buyable := Economy.max_buyable_fuel(st, cfg)
	buy_batch_button.disabled = buyable < 1.0
	fill_button.text = "%s\n%s" % [tr("BTN_FILL_TANK"), NumberFormat.money(Economy.fill_tank_cost(st, cfg))]
	fill_button.disabled = free < 1.0 or buyable < 1.0
	pricing_card.visible = Progression.has_feature(st, cfg, "pricing")
	attendant_label.visible = Staff.is_hired(st, cfg)
	attendant_label.text = tr("ATTENDANT_STATUS").format({
		"cur": "%d%%" % roundi(cfg.sub("employee", "restock_below_ratio") * 100.0)})


func _refresh_stats(cfg: GameConfig, st: GameState) -> void:
	stat_values["STATS_SERVED"].text = NumberFormat.compact(st.stat("customers_served"))
	stat_values["STATS_LOST"].text = NumberFormat.compact(st.stat("customers_lost"))
	stat_values["STATS_SOLD"].text = tr("UNIT_LITERS").format({"value": NumberFormat.compact(st.stat("liters_sold"))})
	stat_values["STATS_WAGES"].text = NumberFormat.money(st.stat("wages_paid"))
	stat_values["STATS_OPERATING"].text = NumberFormat.money(st.stat("operating_costs"))
	stat_values["STATS_PROFIT"].text = NumberFormat.money(
		st.stat("lifetime_profit") - st.stat("wages_paid") - st.stat("operating_costs"))
	var oil := Progression.has_feature(st, cfg, "oil")
	for key in ["STATS_CRUDE_STOCK", "STATS_CRUDE_PRODUCED"]:
		stat_names[key].visible = oil
		stat_values[key].visible = oil
	if oil:
		stat_values["STATS_CRUDE_STOCK"].text = tr("UNIT_BBL").format({"value": NumberFormat.compact(st.industry["crude_bbl"])})
		stat_values["STATS_CRUDE_PRODUCED"].text = tr("UNIT_BBL").format({"value": NumberFormat.compact(st.stat("crude_produced"))})
