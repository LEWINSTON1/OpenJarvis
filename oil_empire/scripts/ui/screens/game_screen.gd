class_name GameScreen
extends Control
## Home screen of the business: HUD, isometric garage, fuel supply,
## upgrades and statistics. All values come from GameManager.

var stage_label: Label
var stage_name_label: Label
var cash_counter: ResourceCounter
var fuel_counter: ResourceCounter
var income_counter: ResourceCounter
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


func _init() -> void:
	name = "GameScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	var top := MarginContainer.new()
	for side in ["left", "right"]:
		top.add_theme_constant_override("margin_" + side, 22)
	top.add_theme_constant_override("margin_top", 18)
	root.add_child(top)
	var top_col := VBoxContainer.new()
	top_col.add_theme_constant_override("separation", 12)
	top.add_child(top_col)
	var stage_col := VBoxContainer.new()
	stage_col.add_theme_constant_override("separation", 0)
	top_col.add_child(stage_col)
	stage_label = UIFx.label("", "CaptionLabel")
	stage_label.uppercase = true
	stage_col.add_child(stage_label)
	stage_name_label = UIFx.label("STAGE_1_NAME", "TitleLabel")
	stage_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stage_col.add_child(stage_name_label)

	var hud := HBoxContainer.new()
	hud.add_theme_constant_override("separation", 10)
	top_col.add_child(hud)
	cash_counter = ResourceCounter.new("cash", "HUD_CASH")
	fuel_counter = ResourceCounter.new("fuel", "HUD_FUEL", true)
	income_counter = ResourceCounter.new("income", "HUD_INCOME")
	var tints := [UITheme.TINT_CASH, UITheme.TINT_FUEL, UITheme.TINT_INCOME]
	for i in 3:
		var c: Control = [cash_counter, fuel_counter, income_counter][i]
		c.theme_type_variation = "PanelContainer"
		var sb := UITheme._card(tints[i], 14)
		sb.border_color = (tints[i] as Color).darkened(0.12)
		c.add_theme_stylebox_override("panel", sb)
		hud.add_child(c)
	warning_label = UIFx.label("HUD_TANK_EMPTY", "WarningLabel", true)
	warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_col.add_child(warning_label)

	# Everything under the HUD scrolls, the garage scene included, so a
	# swipe anywhere on the screen moves it and the cards get the room.
	var scroll := TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	scroll.add_child(body)
	world_view = WorldWindow.new("home")
	world_view.custom_minimum_size = Vector2(0, 430)
	body.add_child(world_view)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 26)
	body.add_child(pad)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	pad.add_child(content)
	goal_card = MissionCard.new("", true)
	content.add_child(goal_card)
	stage_card = StageCard.new()
	content.add_child(stage_card)
	_build_fuel_card()
	pricing_card = PricingCard.new()
	content.add_child(pricing_card)
	content.add_child(UIFx.label("UPGRADES_TITLE", "SectionLabel"))
	for def in GameManager.config.upgrades:
		var card := UpgradeCard.new(str(def["id"]), UpgradeCard.icon_for(def))
		upgrade_cards.append(card)
		content.add_child(card)
	_build_stats_card()


func _build_fuel_card() -> void:
	var card := PanelContainer.new()
	content.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("fuel", 40))
	head.add_child(UIFx.label("FUEL_SUPPLY_TITLE", "SectionLabel"))
	prices_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(prices_label)
	attendant_label = UIFx.label("", "CaptionLabel", true)
	attendant_label.add_theme_color_override("font_color", UITheme.SUCCESS)
	col.add_child(attendant_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	buy_batch_button = UIFx.button("", "AccentButton")
	buy_batch_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_batch_button.custom_minimum_size = Vector2(0, 88)
	buy_batch_button.pressed.connect(func() -> void: GameManager.buy_fuel_batch())
	row.add_child(buy_batch_button)
	fill_button = UIFx.button("")
	fill_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill_button.custom_minimum_size = Vector2(0, 88)
	fill_button.pressed.connect(func() -> void: GameManager.fill_tank())
	row.add_child(fill_button)


func _build_stats_card() -> void:
	content.add_child(UIFx.label("STATS_TITLE", "SectionLabel"))
	var card := PanelContainer.new()
	content.add_child(card)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	card.add_child(grid)
	for key in ["STATS_SERVED", "STATS_LOST", "STATS_SOLD", "STATS_WAGES", "STATS_OPERATING", "STATS_PROFIT",
			"STATS_CRUDE_STOCK", "STATS_CRUDE_PRODUCED"]:
		var name_label := UIFx.label(key, "CaptionLabel", true)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var value := UIFx.label("", "SectionLabel")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value)
		stat_values[key] = value
		stat_names[key] = name_label


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var capacity: float = GameManager.tank_capacity()
	stage_label.text = tr("STAGE_LABEL").format({"n": st.stage})
	stage_name_label.text = tr(str(cfg.get_stage(st.stage).get("name_key", "STAGE_1_NAME")))
	cash_counter.set_value(NumberFormat.money(st.cash), st.cash)
	fuel_counter.set_value(tr("UNIT_LITERS").format({"value": NumberFormat.compact(st.fuel_l)}))
	var ratio := st.fuel_l / maxf(capacity, 1.0)
	fuel_counter.set_progress(ratio, ratio < 0.15)
	income_counter.set_value(NumberFormat.money_short(GameManager.income_per_minute()))
	warning_label.visible = st.fuel_l < 1.0
	prices_label.text = tr("FUEL_PRICES").format({
		"buy": NumberFormat.money(cfg.num("wholesale_price_per_l")),
		"sell": NumberFormat.money(Economy.retail_price(cfg)),
	})
	var batch := cfg.num("buy_batch_l")
	var batch_cost := batch * cfg.num("wholesale_price_per_l")
	buy_batch_button.text = "%s\n%s" % [
		tr("BTN_BUY_FUEL").format({"liters": tr("UNIT_LITERS").format({"value": NumberFormat.compact(batch)})}),
		NumberFormat.money(batch_cost)]
	var free := floorf(Economy.free_tank_space(st, cfg) + Economy.EPS)
	var buyable := Economy.max_buyable_fuel(st, cfg)
	buy_batch_button.disabled = buyable < 1.0
	fill_button.text = "%s\n%s" % [tr("BTN_FILL_TANK"), NumberFormat.money(Economy.fill_tank_cost(st, cfg))]
	fill_button.disabled = free < 1.0 or buyable < 1.0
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
	pricing_card.visible = Progression.has_feature(st, cfg, "pricing")
	attendant_label.visible = Staff.is_hired(st, cfg)
	attendant_label.text = tr("ATTENDANT_STATUS").format({
		"cur": "%d%%" % roundi(cfg.sub("employee", "restock_below_ratio") * 100.0)})
