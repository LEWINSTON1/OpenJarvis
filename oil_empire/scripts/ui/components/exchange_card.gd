class_name ExchangeCard
extends GameCard
## Stage 3+: the crude oil exchange. A chart of the crude price, and oil
## companies that buy your crude or sell you theirs at their own quotes, a
## limited amount each period (Market).

var price_label: Label
var timer_label: Label
var chart: PriceChart
## [{name, bid, ask, sell, buy}]
var rows: Array[Dictionary] = []


func _init() -> void:
	super("paper", UITheme.SKY)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("exchange", 40))
	var title := UIFx.label("EXCHANGE_TITLE", "SectionLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	timer_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(timer_label)
	price_label = UIFx.label("", "", true)
	col.add_child(price_label)
	chart = PriceChart.new()
	col.add_child(chart)
	col.add_child(UIFx.label("EXCHANGE_HINT", "CaptionLabel", true))
	for i in Market.traders(GameManager.config).size():
		col.add_child(HSeparator.new())
		var tr_def: Dictionary = Market.traders(GameManager.config)[i]
		var name_label := UIFx.label(str(tr_def.get("name_key", "")), "SectionLabel")
		col.add_child(name_label)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		col.add_child(line)
		var sell_col := VBoxContainer.new()
		sell_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(sell_col)
		var bid := UIFx.label("", "CaptionLabel", true)
		sell_col.add_child(bid)
		var sell := UIFx.button("", "AccentButton")
		sell.custom_minimum_size = Vector2(0, 76)
		var index := i
		sell.pressed.connect(func() -> void: GameManager.trade_crude(index, Market.SIDE_SELL))
		sell_col.add_child(sell)
		var buy_col := VBoxContainer.new()
		buy_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(buy_col)
		var ask := UIFx.label("", "CaptionLabel", true)
		buy_col.add_child(ask)
		var buy := UIFx.button("")
		buy.custom_minimum_size = Vector2(0, 76)
		buy.pressed.connect(func() -> void: GameManager.trade_crude(index, Market.SIDE_BUY))
		buy_col.add_child(buy)
		rows.append({"bid": bid, "ask": ask, "sell": sell, "buy": buy})


func _ready() -> void:
	GameManager.market_changed.connect(func(_w: String) -> void: refresh())
	GameManager.resources_changed.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	if not is_visible_in_tree():
		return
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var hist := Market.history(st, cfg, "crude")
	chart.set_values(hist)
	var now := Market.crude_market(st, cfg)
	var before := hist[hist.size() - 2] if hist.size() > 1 else now
	var pct := (now / maxf(0.01, before) - 1.0) * 100.0
	price_label.text = tr("EXCHANGE_PRICE").format({
		"price": NumberFormat.money(now), "change": ("+" if pct >= 0.0 else "−") + "%.1f%%" % absf(pct)})
	price_label.add_theme_color_override("font_color", UITheme.SUCCESS if pct >= 0.0 else UITheme.DANGER)
	timer_label.text = tr("EXCHANGE_NEXT").format({"time": NumberFormat.duration(Market.next_quote_in(st, cfg))})
	var lot := cfg.mk("trade_lot_bbl")
	for i in rows.size():
		var q := Market.quote(st, cfg, i)
		var row: Dictionary = rows[i]
		var good_bid := float(q["bid"]) > Industry.price(cfg, "crude") + 0.005
		var good_ask := float(q["ask"]) < now - 0.005
		(row["bid"] as Label).text = tr("EXCHANGE_BUYS").format({
			"price": NumberFormat.money(float(q["bid"])),
			"left": tr("UNIT_BBL").format({"value": NumberFormat.compact(float(q["sell_left"]))})})
		(row["bid"] as Label).add_theme_color_override("font_color", UITheme.SUCCESS if good_bid else UITheme.INK_SOFT)
		(row["ask"] as Label).text = tr("EXCHANGE_SELLS").format({
			"price": NumberFormat.money(float(q["ask"])),
			"left": tr("UNIT_BBL").format({"value": NumberFormat.compact(float(q["buy_left"]))})})
		(row["ask"] as Label).add_theme_color_override("font_color", UITheme.SUCCESS if good_ask else UITheme.INK_SOFT)
		var n_sell := Market.tradable(st, cfg, i, Market.SIDE_SELL, lot)
		var n_buy := Market.tradable(st, cfg, i, Market.SIDE_BUY, lot)
		var sell := row["sell"] as Button
		var buy := row["buy"] as Button
		sell.text = "%s\n%s" % [tr("EXCHANGE_SELL").format({"bbl": NumberFormat.compact(maxf(n_sell, 0.0) if n_sell >= 1.0 else lot)}),
			NumberFormat.money_short(float(q["bid"]) * (n_sell if n_sell >= 1.0 else lot))]
		buy.text = "%s\n%s" % [tr("EXCHANGE_BUY").format({"bbl": NumberFormat.compact(n_buy if n_buy >= 1.0 else lot)}),
			NumberFormat.money_short(float(q["ask"]) * (n_buy if n_buy >= 1.0 else lot))]
		sell.disabled = Market.check_trade(st, cfg, i, Market.SIDE_SELL) != Market.R_OK
		buy.disabled = Market.check_trade(st, cfg, i, Market.SIDE_BUY) != Market.R_OK


func _process(_dt: float) -> void:
	if is_visible_in_tree() and Engine.get_process_frames() % 30 == 0:
		timer_label.text = tr("EXCHANGE_NEXT").format({"time": NumberFormat.duration(Market.next_quote_in(GameManager.state, GameManager.config))})
