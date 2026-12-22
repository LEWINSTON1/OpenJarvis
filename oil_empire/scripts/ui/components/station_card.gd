class_name StationCard
extends PanelContainer
## One owned station: status, throughput, profit, fuel and its upgrades.
## Each upgrade row shows what it changes in the station's net profit, so
## the player can see when an upgrade would not help (e.g. more pumps when
## customers, not pumps, are the limit).

var index := -1
var name_label: Label
var status_label: Label
var stats_label: Label
var fuel_bar: ProgressBar
var fuel_label: Label
## Own trucks vs wholesale (stage 5).
var supply_toggle: CheckButton
## upgrade id -> {name, effect, button}
var rows: Dictionary = {}


func _init(station_index: int) -> void:
	index = station_index
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_tile("station", 72))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	name_label = UIFx.label("", "SectionLabel", true)
	titles.add_child(name_label)
	stats_label = UIFx.label("", "CaptionLabel", true)
	titles.add_child(stats_label)
	status_label = UIFx.label("", "CaptionLabel")
	status_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(status_label)
	var fuel_row := HBoxContainer.new()
	fuel_row.add_theme_constant_override("separation", 10)
	col.add_child(fuel_row)
	fuel_bar = ProgressBar.new()
	fuel_bar.custom_minimum_size = Vector2(0, 10)
	fuel_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fuel_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fuel_bar.show_percentage = false
	fuel_bar.max_value = 1.0
	fuel_bar.step = 0.0
	fuel_row.add_child(fuel_bar)
	fuel_label = UIFx.label("", "CaptionLabel")
	fuel_row.add_child(fuel_label)
	supply_toggle = CheckButton.new()
	supply_toggle.text = "STATION_SUPPLY_OWN"
	supply_toggle.tooltip_text = "STATION_SUPPLY_HINT"
	supply_toggle.toggled.connect(func(on: bool) -> void: GameManager.set_own_supply(index, on))
	col.add_child(supply_toggle)
	col.add_child(HSeparator.new())
	for u in GameManager.config.station_upgrades():
		var id: String = u["id"]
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
		b.custom_minimum_size = Vector2(150, 68)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func() -> void: GameManager.upgrade_station(index, id))
		row.add_child(b)
		rows[id] = {"name": n, "effect": e, "button": b}


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var stt: GameState = GameManager.state
	if index >= stt.stations.size():
		return
	var st: Dictionary = stt.stations[index]
	var td := Stations.type_def(cfg, st)
	name_label.text = tr(td.get("name_key", ""))
	stats_label.text = tr("STATION_STATS").format({
		"pumps": Stations.pumps(cfg, st),
		"cust": "%.1f" % (Stations.customers_per_second(cfg, st) * 60.0),
		"profit": NumberFormat.money_short(Stations.profit_per_minute(cfg, st)),
	})
	var status: String = st.get("status", Stations.STATUS_OK)
	status_label.text = tr("STATION_STATUS_" + status.to_upper())
	status_label.add_theme_color_override("font_color", UITheme.SUCCESS if status == Stations.STATUS_OK else UITheme.DANGER)
	var cap := Stations.tank_capacity(cfg, st)
	fuel_bar.value = float(st["fuel_l"]) / maxf(cap, 1.0)
	supply_toggle.visible = Progression.has_feature(stt, cfg, "logistics")
	supply_toggle.set_pressed_no_signal(Stations.own_supply(st))
	supply_toggle.text = tr("STATION_SUPPLY_OWN") if Stations.own_supply(st) else tr("STATION_SUPPLY_MARKET")
	fuel_label.text = "%s / %s" % [NumberFormat.compact(float(st["fuel_l"])), tr("UNIT_LITERS").format({"value": NumberFormat.compact(cap)})]
	for u in cfg.station_upgrades():
		var id: String = u["id"]
		var r: Dictionary = rows[id]
		var lv := Stations.level(st, id)
		var maxed := Stations.is_maxed(cfg, st, id)
		r["name"].text = "%s  %s" % [tr(u["name_key"]), tr("UPG_LEVEL").format({"level": lv})]
		r["effect"].text = _effect_text(cfg, st, u, lv, maxed)
		# Warn when the next level would not raise profit (another bottleneck).
		var useless: bool = not maxed and u["stat"] != "tank_capacity_bonus" \
			and Stations.profit_per_minute(cfg, st, {"id": id, "level": lv + 1}) <= Stations.profit_per_minute(cfg, st) + 0.01
		r["effect"].add_theme_color_override("font_color", UITheme.DANGER if useless else UITheme.INK_SOFT)
		if maxed:
			r["button"].text = tr("UPG_MAX")
			r["button"].disabled = true
		else:
			var cost := Stations.upgrade_cost(cfg, st, id)
			r["button"].text = NumberFormat.money_short(cost)
			r["button"].disabled = stt.cash + Economy.EPS < cost


func _effect_text(cfg: GameConfig, st: Dictionary, u: Dictionary, lv: int, maxed: bool) -> String:
	var id: String = u["id"]
	if u["stat"] == "tank_capacity_bonus":
		var cur := tr("UNIT_LITERS").format({"value": NumberFormat.compact(Stations.tank_capacity(cfg, st))})
		if maxed:
			return tr("SUPG_EFFECT_TANK_MAX").format({"cur": cur})
		var nxt := tr("UNIT_LITERS").format({"value": NumberFormat.compact(Stations.tank_capacity(cfg, st, {"id": id, "level": lv + 1}))})
		return tr("SUPG_EFFECT_TANK").format({"cur": cur, "next": nxt})
	var p_cur := NumberFormat.money_short(Stations.profit_per_minute(cfg, st))
	if maxed:
		return tr("SUPG_EFFECT_PROFIT_MAX").format({"cur": p_cur})
	var p_next := NumberFormat.money_short(Stations.profit_per_minute(cfg, st, {"id": id, "level": lv + 1}))
	return tr("SUPG_EFFECT_PROFIT").format({"cur": p_cur, "next": p_next})
