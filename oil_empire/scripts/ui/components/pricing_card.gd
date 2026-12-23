class_name PricingCard
extends GameCard
## Your fuel price against the rival companies (Market). The − / + buttons
## change the price level of the garage and every station at once; the card
## shows what that does to customers and to the margin per liter.

var price_label: Label
var level_label: Label
var effect_label: Label
var margin_label: Label
var down_button: Button
var up_button: Button
var match_button: Button
var timer_label: Label
var rival_rows: Array[Dictionary] = []
var hint_label: Label


func _init() -> void:
	super("paper", UITheme.TURQUOISE)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("price", 40))
	var title := UIFx.label("PRICE_TITLE", "SectionLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)

	# − price +
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	down_button = UIFx.button("−", "AccentButton")
	down_button.custom_minimum_size = Vector2(96, 84)
	down_button.add_theme_font_size_override("font_size", 40)
	down_button.pressed.connect(func() -> void: _step(-1))
	row.add_child(down_button)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 0)
	row.add_child(mid)
	price_label = UIFx.label("", "TitleLabel")
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(price_label)
	level_label = UIFx.label("", "CaptionLabel", true)
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.custom_minimum_size = Vector2(120, 0)
	mid.add_child(level_label)
	up_button = UIFx.button("+", "AccentButton")
	up_button.custom_minimum_size = Vector2(96, 84)
	up_button.add_theme_font_size_override("font_size", 40)
	up_button.pressed.connect(func() -> void: _step(1))
	row.add_child(up_button)

	effect_label = UIFx.label("", "SectionLabel", true)
	col.add_child(effect_label)
	margin_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(margin_label)

	col.add_child(HSeparator.new())
	col.add_child(UIFx.label("RIVALS_TITLE", "SectionLabel"))
	timer_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(timer_label)
	for r in Market.rivals(GameManager.config):
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		col.add_child(line)
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(dot)
		var name_label := UIFx.label(str(r.get("name_key", "")))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(name_label)
		var change := UIFx.label("", "CaptionLabel")
		line.add_child(change)
		var price := UIFx.label("", "SectionLabel")
		price.custom_minimum_size = Vector2(110, 0)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(price)
		rival_rows.append({"dot": dot, "price": price, "change": change})
	match_button = UIFx.button("PRICE_MATCH", "GhostButton")
	match_button.pressed.connect(_match)
	col.add_child(match_button)
	hint_label = UIFx.label("PRICE_HINT", "CaptionLabel", true)
	col.add_child(hint_label)


func _ready() -> void:
	GameManager.market_changed.connect(func(_w: String) -> void: refresh())
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func _step(direction: int) -> void:
	var cfg: GameConfig = GameManager.config
	var before := Market.price_ratio(GameManager.state)
	var r := GameManager.set_price_ratio(before + direction * cfg.mk("price_step"))
	if not is_equal_approx(r, before):
		UIFx.pop(price_label, 0.12)


func _match() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	GameManager.set_price_ratio(Market.rival_average_for(st, cfg))
	UIFx.pop(price_label, 0.12)


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var ratio := Market.price_ratio(st)
	var price := Economy.retail_price(cfg)
	price_label.text = tr("PRICE_PER_LITER").format({"price": NumberFormat.money(price)})
	level_label.text = tr("PRICE_LEVEL").format({"pct": roundi(ratio * 100.0)})
	down_button.disabled = ratio <= cfg.mk("price_ratio_min") + 0.0001
	up_button.disabled = ratio >= cfg.mk("price_ratio_max") - 0.0001
	var demand := Market.demand(st, cfg)
	var pct := roundi((demand - 1.0) * 100.0)
	var key := "PRICE_EFFECT_MORE" if pct > 0 else ("PRICE_EFFECT_LESS" if pct < 0 else "PRICE_EFFECT_SAME")
	effect_label.text = tr(key).format({"pct": absi(pct)})
	effect_label.add_theme_color_override("font_color",
		UITheme.SUCCESS if pct > 0 else (UITheme.DANGER if pct < -5 else UITheme.INK))
	var cost := maxf(st.fuel_avg_cost, cfg.num("wholesale_price_per_l"))
	margin_label.text = tr("PRICE_MARGIN").format({
		"margin": NumberFormat.money(price - cost), "cost": NumberFormat.money(cost)})
	var k := Market.period(st, cfg)
	var avg := Market.rival_average_for(st, cfg)
	match_button.disabled = absf(avg - ratio) < cfg.mk("price_step") * 0.5
	timer_label.text = tr("RIVALS_NEXT").format({"time": NumberFormat.duration(Market.next_reprice_in(st, cfg))})
	var prices := Market.rival_prices(st, cfg)
	# Your price on the same footing as theirs (without the Reputation bonus).
	var mine := cfg.num("retail_price_per_l") * ratio
	for i in mini(prices.size(), rival_rows.size()):
		var p: Dictionary = prices[i]
		var row: Dictionary = rival_rows[i]
		# A rival the player bought no longer competes.
		(row["dot"] as Control).get_parent().visible = not Companies.is_owned(st, str(Companies.rivals(cfg)[i]["id"]) if i < Companies.rivals(cfg).size() else "")
		(row["price"] as Label).text = NumberFormat.money(float(p["price"]))
		var delta := float(p["price"]) - float(p["before"])
		var change := row["change"] as Label
		if absf(delta) < 0.005:
			change.text = ""
		else:
			change.text = ("+" if delta > 0.0 else "-") + NumberFormat.money(absf(delta))
			# A rival getting dearer is good news for you.
			change.add_theme_color_override("font_color", UITheme.SUCCESS if delta > 0.0 else UITheme.DANGER)
		# Green dot: you are cheaper than this rival; red: they are cheaper.
		(row["dot"] as ColorRect).color = UITheme.SUCCESS if mine < float(p["price"]) - 0.005 \
			else (UITheme.DANGER if mine > float(p["price"]) + 0.005 else UITheme.INK_SOFT)


## Ticks the countdown.
func _process(_dt: float) -> void:
	if is_visible_in_tree() and Engine.get_process_frames() % 30 == 0:
		var cfg: GameConfig = GameManager.config
		timer_label.text = tr("RIVALS_NEXT").format({"time": NumberFormat.duration(Market.next_reprice_in(GameManager.state, cfg))})
