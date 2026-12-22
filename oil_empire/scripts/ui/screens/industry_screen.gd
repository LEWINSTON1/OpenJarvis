class_name IndustryScreen
extends Control
## Stages 3-4: stocks with auto-sell and Sell buttons, crude storage, oil
## fields with their wells, and the refinery. Structure is rebuilt when the
## player buys something; values refresh every simulation step.

var summary_label: Label
## resource -> {row, stock, price, auto, sell}
var resource_rows: Dictionary = {}
var storage_label: Label
var storage_button: Button
var fields_box: VBoxContainer
var refinery_box: VBoxContainer
## Stage 5: fleet and contracts.
var logistics_panel: LogisticsPanel
## Crude oil exchange with other companies.
var exchange_card: ExchangeCard
## Rebuilt parts, refreshed in place: [{kind, ...}]
var _field_cards: Array = []
var _buy_field_cards: Dictionary = {}
var _refinery: Dictionary = {}


## The 3D world seen from this screen's location.
var world_view: WorldWindow

func _init() -> void:
	name = "Industry"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := TouchScroll.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 24)
	pad.add_theme_constant_override("margin_bottom", 24)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	scroll.add_child(body)
	world_view = WorldWindow.new("industry")
	world_view.custom_minimum_size = Vector2(0, 430)
	body.add_child(world_view)
	body.add_child(pad)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	pad.add_child(col)
	col.add_child(UIFx.label("IND_TITLE", "TitleLabel"))
	summary_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(summary_label)
	col.add_child(ChainCard.new())
	col.add_child(_build_stocks())
	exchange_card = ExchangeCard.new()
	col.add_child(exchange_card)
	refinery_box = VBoxContainer.new()
	refinery_box.add_theme_constant_override("separation", 12)
	col.add_child(refinery_box)
	logistics_panel = LogisticsPanel.new()
	col.add_child(logistics_panel)
	col.add_child(UIFx.label("IND_FIELDS", "SectionLabel"))
	fields_box = VBoxContainer.new()
	fields_box.add_theme_constant_override("separation", 14)
	col.add_child(fields_box)


func _build_stocks() -> PanelContainer:
	var card := PanelContainer.new()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)
	col.add_child(UIFx.label("IND_STOCKS", "SectionLabel"))
	for res in Industry.RESOURCES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		col.add_child(row)
		row.add_child(UIFx.icon_rect({"crude": "barrel", "gasoline": "gasoline", "diesel": "diesel"}[res], 44))
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		var stock := UIFx.label("", "SectionLabel")
		texts.add_child(stock)
		var price := UIFx.label("", "CaptionLabel", true)
		texts.add_child(price)
		var auto := CheckButton.new()
		auto.text = "IND_AUTO"
		auto.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		auto.toggled.connect(func(on: bool) -> void: GameManager.set_auto_sell(res, on))
		row.add_child(auto)
		var sell := UIFx.button("IND_SELL", "GhostButton")
		sell.custom_minimum_size = Vector2(120, 64)
		sell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sell.pressed.connect(func() -> void: GameManager.sell_resource(res))
		row.add_child(sell)
		resource_rows[res] = {"row": row, "stock": stock, "price": price, "auto": auto, "sell": sell}
	col.add_child(HSeparator.new())
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 12)
	col.add_child(srow)
	storage_label = UIFx.label("", "", true)
	storage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(storage_label)
	storage_button = UIFx.button("", "AccentButton")
	storage_button.custom_minimum_size = Vector2(150, 68)
	storage_button.pressed.connect(func() -> void: GameManager.upgrade_crude_storage())
	srow.add_child(storage_button)
	return card


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(_rebuild)
	GameManager.stage_unlocked.connect(func(_n: int) -> void: _rebuild())
	GameManager.industry_changed.connect(func(_w: String) -> void: _rebuild())
	_rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_rebuild()


# --- Structure ----------------------------------------------------------------

func _rebuild() -> void:
	for c in fields_box.get_children() + refinery_box.get_children():
		c.queue_free()
	_field_cards.clear()
	_buy_field_cards.clear()
	_refinery = {}
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	for i in st.industry["fields"].size():
		_field_cards.append(_build_field(i))
	for ft in cfg.field_types():
		if not Industry.owns_field(st, ft["id"]):
			_buy_field_cards[ft["id"]] = _build_buy_field(ft)
	if Progression.has_feature(st, cfg, "refinery"):
		_build_refinery()
	logistics_panel.visible = Progression.has_feature(st, cfg, "logistics")
	logistics_panel.rebuild()
	refresh()


func _build_field(index: int) -> Dictionary:
	var card := PanelContainer.new()
	fields_box.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("pumpjack", 56))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	var name_l := UIFx.label("", "SectionLabel", true)
	titles.add_child(name_l)
	var info := UIFx.label("", "CaptionLabel", true)
	titles.add_child(info)
	var wells: Array = []
	var f: Dictionary = GameManager.state.industry["fields"][index]
	for w in f["wells"].size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		col.add_child(row)
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		var wl := UIFx.label("", "", true)
		texts.add_child(wl)
		var we := UIFx.label("", "CaptionLabel", true)
		texts.add_child(we)
		var wb := UIFx.button("", "AccentButton")
		wb.custom_minimum_size = Vector2(150, 64)
		wb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var wi: int = w
		wb.pressed.connect(func() -> void: GameManager.upgrade_pumpjack(index, wi))
		row.add_child(wb)
		wells.append({"label": wl, "effect": we, "button": wb})
	var drill := UIFx.button("", "")
	drill.custom_minimum_size = Vector2(0, 72)
	drill.pressed.connect(func() -> void: GameManager.drill_well(index))
	col.add_child(drill)
	return {"index": index, "name": name_l, "info": info, "wells": wells, "drill": drill}


func _build_buy_field(ft: Dictionary) -> Dictionary:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardAlt"
	fields_box.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	row.add_child(UIFx.icon_rect("pumpjack", 52))
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	texts.add_child(UIFx.label(ft["name_key"], "SectionLabel", true))
	texts.add_child(UIFx.label(ft["desc_key"], "CaptionLabel", true))
	var info := UIFx.label("", "CaptionLabel", true)
	texts.add_child(info)
	var b := UIFx.button("", "AccentButton")
	b.custom_minimum_size = Vector2(170, 80)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var id: String = ft["id"]
	b.pressed.connect(func() -> void: GameManager.buy_field(id))
	row.add_child(b)
	return {"info": info, "button": b}


func _build_refinery() -> void:
	var card := PanelContainer.new()
	refinery_box.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("refinery", 60))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UIFx.label("REF_NAME", "SectionLabel"))
	var info := UIFx.label("", "CaptionLabel", true)
	titles.add_child(info)
	var status := UIFx.label("", "CaptionLabel")
	status.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(status)
	_refinery = {"info": info, "status": status, "rows": {}}
	if not Industry.refinery_built(GameManager.state):
		var b := UIFx.button("", "AccentButton")
		b.custom_minimum_size = Vector2(0, 80)
		b.pressed.connect(func() -> void: GameManager.build_refinery())
		col.add_child(b)
		_refinery["build"] = b
		return
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 10)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	col.add_child(bar)
	_refinery["bar"] = bar
	col.add_child(HSeparator.new())
	for u in GameManager.config.refinery_upgrades():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		col.add_child(row)
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		var n := UIFx.label("", "", true)
		texts.add_child(n)
		var e := UIFx.label("", "CaptionLabel", true)
		texts.add_child(e)
		var b := UIFx.button("", "AccentButton")
		b.custom_minimum_size = Vector2(150, 64)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var id: String = u["id"]
		b.pressed.connect(func() -> void: GameManager.upgrade_refinery(id))
		row.add_child(b)
		_refinery["rows"][id] = {"name": n, "effect": e, "button": b}


# --- Values -------------------------------------------------------------------

func refresh() -> void:
	if not is_node_ready():
		return
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	if cfg.industry.is_empty():
		return
	var ind: Dictionary = st.industry
	var bpm := Industry.crude_rate(st, cfg) * 60.0
	summary_label.text = tr("IND_SUMMARY").format({
		"bpm": "%.1f" % bpm, "profit": NumberFormat.money_short(Industry.profit_per_minute(st, cfg))})
	var built := Industry.refinery_built(st)
	for res in Industry.RESOURCES:
		var r: Dictionary = resource_rows[res]
		r["row"].visible = res == "crude" or built
		var cap: float
		var unit := "UNIT_BBL" if res == "crude" else "UNIT_LITERS"
		match res:
			"crude":
				cap = Industry.crude_capacity(st, cfg)
			"gasoline":
				cap = Industry.gasoline_capacity(st, cfg)
			_:
				cap = Industry.diesel_capacity(st, cfg)
		r["stock"].text = "%s · %s / %s" % [tr("RES_" + res.to_upper()), NumberFormat.compact(Industry.stock(st, res)),
			tr(unit).format({"value": NumberFormat.compact(cap)})]
		var price_key := "IND_PRICE_BBL" if res == "crude" else "IND_PRICE_L"
		var hist := Market.history(st, cfg, res, 2)
		var change := (hist[1] / maxf(0.0001, hist[0]) - 1.0) * 100.0
		var change_text := "" if absf(change) < 0.05 else " · %s%.1f%%" % ["+" if change > 0.0 else "−", absf(change)]
		r["price"].text = tr(price_key).format({"price": NumberFormat.money(Industry.price(cfg, res))}) + change_text
		r["auto"].set_pressed_no_signal(bool(ind["auto_sell"][res]))
		r["sell"].disabled = Industry.stock(st, res) - Industry.product_reserve(st, cfg, res) < 0.01
	var lv: int = ind["crude_storage_level"]
	var maxed := lv >= int(cfg.ind_sub("crude_storage", "max_level"))
	var cap_now := tr("UNIT_BBL").format({"value": NumberFormat.compact(Industry.crude_capacity(st, cfg))})
	if maxed:
		storage_label.text = tr("IND_STORAGE_MAX").format({"cur": cap_now})
		storage_button.text = tr("UPG_MAX")
		storage_button.disabled = true
	else:
		storage_label.text = tr("IND_STORAGE").format({"cur": cap_now,
			"next": tr("UNIT_BBL").format({"value": NumberFormat.compact(Industry.crude_capacity(st, cfg, lv + 1))})})
		var cost := Industry.crude_storage_cost(st, cfg)
		storage_button.text = NumberFormat.money_short(cost)
		storage_button.disabled = st.cash + Economy.EPS < cost
	exchange_card.visible = Progression.has_feature(st, cfg, "oil")
	exchange_card.refresh()
	_refresh_fields(st, cfg)
	_refresh_refinery(st, cfg)


func _refresh_fields(st: GameState, cfg: GameConfig) -> void:
	for card in _field_cards:
		var i: int = card["index"]
		if i >= st.industry["fields"].size():
			continue
		var f: Dictionary = st.industry["fields"][i]
		var ft := cfg.get_field_type(f["type"])
		var rate := 0.0
		for w in f["wells"]:
			rate += Industry.well_rate(cfg, ft, w)
		card["name"].text = tr(ft["name_key"])
		card["info"].text = tr("FIELD_INFO").format({"n": f["wells"].size(), "max": int(ft["max_wells"]),
			"bpm": "%.1f" % (rate * 60.0)})
		var max_pj := int(cfg.ind_sub("pumpjack", "max_level"))
		for w in card["wells"].size():
			var row: Dictionary = card["wells"][w]
			var lv: int = f["wells"][w]
			row["label"].text = "%s  %s" % [tr("WELL_N").format({"n": w + 1}), tr("UPG_LEVEL").format({"level": lv})]
			var cur := "%.1f" % (Industry.well_rate(cfg, ft, lv) * 60.0)
			if lv >= max_pj:
				row["effect"].text = tr("WELL_EFFECT_MAX").format({"cur": cur})
				row["button"].text = tr("UPG_MAX")
				row["button"].disabled = true
			else:
				row["effect"].text = tr("WELL_EFFECT").format({"cur": cur, "next": "%.1f" % (Industry.well_rate(cfg, ft, lv + 1) * 60.0)})
				var cost := Industry.pumpjack_cost(cfg, f, w)
				row["button"].text = NumberFormat.money_short(cost)
				row["button"].disabled = st.cash + Economy.EPS < cost
		var full: bool = f["wells"].size() >= int(ft["max_wells"])
		card["drill"].visible = not full
		if not full:
			var cost := Industry.next_well_cost(cfg, f)
			card["drill"].text = tr("WELL_DRILL").format({"cost": NumberFormat.money_short(cost),
				"bpm": "%.1f" % (Industry.well_rate(cfg, ft, 0) * 60.0)})
			card["drill"].disabled = st.cash + Economy.EPS < cost
	for id in _buy_field_cards:
		var b: Dictionary = _buy_field_cards[id]
		var ft := cfg.get_field_type(id)
		var reason := Industry.check_buy_field(st, cfg, id)
		if reason == Industry.R_REQUIRES:
			b["info"].text = tr("STATION_REQUIRES").format({"name": tr(cfg.get_field_type(ft["requires"])["name_key"])})
			b["info"].add_theme_color_override("font_color", UITheme.DANGER)
		else:
			b["info"].text = tr("FIELD_PREVIEW").format({"max": int(ft["max_wells"]),
				"bpm": "%.1f" % (Industry.well_rate(cfg, ft, 0) * 60.0)})
			b["info"].add_theme_color_override("font_color", UITheme.SUCCESS)
		b["button"].text = "%s\n%s" % [tr("STATION_BUY"), NumberFormat.money_short(float(ft["price"]))]
		b["button"].disabled = reason != Industry.R_OK


func _refresh_refinery(st: GameState, cfg: GameConfig) -> void:
	if _refinery.is_empty():
		return
	var y := Industry.yields(st, cfg)
	var cap_bpm := Industry.refinery_capacity(st, cfg) * 60.0
	_refinery["info"].text = tr("REF_INFO").format({"cap": "%.1f" % cap_bpm,
		"g": roundi(y[0] * 100.0), "d": roundi(y[1] * 100.0)})
	if _refinery.has("build"):
		var cost := cfg.ind_sub("refinery", "build_cost")
		_refinery["build"].text = tr("REF_BUILD").format({"cost": NumberFormat.money_short(cost)})
		_refinery["build"].disabled = Industry.check_build_refinery(st, cfg) != Industry.R_OK
		_refinery["status"].text = ""
		return
	var status: String = st.industry["status"]["refinery"]
	_refinery["status"].text = tr("IND_STATUS_" + status.to_upper())
	_refinery["status"].add_theme_color_override("font_color",
		UITheme.SUCCESS if status == Industry.STATUS_OK else UITheme.DANGER)
	var crude_in := Industry.crude_rate(st, cfg)
	_refinery["bar"].value = clampf(crude_in / maxf(Industry.refinery_capacity(st, cfg), 0.0001), 0.0, 1.0)
	for u in cfg.refinery_upgrades():
		var id: String = u["id"]
		var r: Dictionary = _refinery["rows"][id]
		var lv := Industry.refinery_level(st, id)
		var maxed := Industry.refinery_upgrade_maxed(st, cfg, id)
		r["name"].text = "%s  %s" % [tr(u["name_key"]), tr("UPG_LEVEL").format({"level": lv})]
		var next := {"id": id, "level": lv + 1}
		var text := ""
		match str(u["stat"]):
			"capacity_bonus":
				text = tr("REF_EFFECT_CAPACITY").format({"cur": "%.1f" % cap_bpm,
					"next": "%.1f" % (Industry.refinery_capacity(st, cfg, next) * 60.0)})
			"yield_bonus":
				var y2 := Industry.yields(st, cfg, next)
				text = tr("REF_EFFECT_YIELD").format({"cur": roundi((y[0] + y[1]) * 100.0), "next": roundi((y2[0] + y2[1]) * 100.0)})
			_:
				text = tr("REF_EFFECT_STORAGE").format({
					"cur": NumberFormat.compact(Industry.gasoline_capacity(st, cfg)),
					"next": NumberFormat.compact(Industry.gasoline_capacity(st, cfg, next))})
		r["effect"].text = text
		# Capacity beyond the crude supply earns nothing: warn in red.
		var useless: bool = u["stat"] == "capacity_bonus" and crude_in <= Industry.refinery_capacity(st, cfg) + Economy.EPS
		r["effect"].add_theme_color_override("font_color", UITheme.DANGER if useless and not maxed else UITheme.INK_SOFT)
		if maxed:
			r["button"].text = tr("UPG_MAX")
			r["button"].disabled = true
		else:
			var cost := Industry.refinery_upgrade_cost(st, cfg, id)
			r["button"].text = NumberFormat.money_short(cost)
			r["button"].disabled = st.cash + Economy.EPS < cost
