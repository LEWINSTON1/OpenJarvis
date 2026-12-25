class_name StationCard
extends GameCard
## One owned station: status, throughput, profit, fuel and its upgrades.
## Each upgrade row shows what it changes in the station's net profit, so
## the player can see when an upgrade would not help (e.g. more pumps when
## customers, not pumps, are the limit).

const UPGRADE_ICON := {"pumps": "dispenser", "pump_speed": "boost", "traffic": "car", "storage": "tank"}

var index := -1
var art: ArtPanel
var name_label: Label
var status_label: Label
var stats_label: Label
var fuel_bar: ProgressBar
var fuel_label: Label
## Own trucks vs wholesale (stage 5).
var supply_toggle: CheckButton
## upgrade id -> {name, effect, button}
var rows: Dictionary = {}
var manager_label: Label
var manager_button: Button
var auto_toggle: CheckButton
var _manager_row: Control


func _init(station_index: int) -> void:
	super("paper", UITheme.SKY)
	index = station_index
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := UIKit.vbox(self, 10)
	var h := UIKit.art_head(col, "station_1", UITheme.SKY, "", " ", 156, "station")
	art = h["art"]
	name_label = h["title"]
	stats_label = h["caption"]
	status_label = UIKit.text(h["texts"], "", "SectionLabel")
	status_label.add_theme_font_size_override("font_size", 21)
	var fuel_row := UIKit.hbox(col, 10)
	fuel_row.add_child(UIFx.icon_rect("tank", 40))
	fuel_bar = UIKit.bar(fuel_row, 24)
	fuel_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.ACCENT))
	fuel_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fuel_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fuel_label = UIFx.label("", "CaptionLabel")
	fuel_row.add_child(fuel_label)
	supply_toggle = CheckButton.new()
	supply_toggle.text = "STATION_SUPPLY_OWN"
	supply_toggle.tooltip_text = "STATION_SUPPLY_HINT"
	supply_toggle.toggled.connect(func(on: bool) -> void: GameManager.set_own_supply(index, on))
	col.add_child(supply_toggle)
	_manager_row = UIKit.vbox(col, 6)
	var m := UIKit.hbox(_manager_row, 12)
	m.add_child(UIFx.icon_tile("staff", 60))
	var mt := UIKit.vbox(m, 0)
	mt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(mt, "SMAN_TITLE", "")
	manager_label = UIKit.text(mt, "", "CaptionLabel")
	manager_button = UIKit.side_button(m, "", _manager_pressed, "VioletButton", 150)
	manager_button.custom_minimum_size.y = 70
	auto_toggle = CheckButton.new()
	auto_toggle.text = "SMAN_AUTO"
	auto_toggle.toggled.connect(func(on: bool) -> void: GameManager.set_station_auto(index, on))
	_manager_row.add_child(auto_toggle)
	col.add_child(HSeparator.new())
	for u in GameManager.config.station_upgrades():
		var id: String = u["id"]
		var row := UIKit.hbox(col, 12)
		row.add_child(UIFx.icon_tile(UPGRADE_ICON.get(id, "upgrade"), 60))
		var texts := UIKit.vbox(row, 0)
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var n := UIKit.text(texts, "", "")
		var e := UIKit.text(texts, "", "CaptionLabel")
		var b := UIKit.side_button(row, "", func() -> void: GameManager.upgrade_station(index, id), "BuyButton", 150)
		b.custom_minimum_size.y = 70
		rows[id] = {"name": n, "effect": e, "button": b}


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	refresh()


func _manager_pressed() -> void:
	if StationManagers.of(GameManager.state.stations[index]).is_empty():
		GameManager.hire_station_manager(index)
	else:
		var d := ConfirmDialog.new("SMAN_DISMISS", "SMAN_DISMISS_ASK", "SMAN_DISMISS")
		d.confirmed.connect(func() -> void: GameManager.dismiss_station_manager(index))
		UINav.open(d)


func _show_manager(cfg: GameConfig, stt: GameState, st: Dictionary) -> void:
	_manager_row.visible = Progression.has_feature(stt, cfg, "staff") and not StationManagers.data(cfg).is_empty()
	var m := StationManagers.of(st)
	auto_toggle.visible = not m.is_empty()
	auto_toggle.set_pressed_no_signal(st.get("auto", false))
	if m.is_empty():
		var cost := StationManagers.hire_cost(cfg, st)
		manager_label.text = tr("SMAN_NONE").format({"t": BonusText.amount("demand", float(StationManagers.data(cfg).get("traffic", 0.0)))})
		manager_button.text = NumberFormat.money_short(cost)
		manager_button.theme_type_variation = "BuyButton"
		manager_button.disabled = stt.cash + Economy.EPS < cost
		return
	manager_label.text = tr("SMAN_ROW").format({"name": tr("STAFF_NAME_%d" % int(m["name"])), "n": int(m["level"]),
		"t": BonusText.amount("demand", StationManagers.traffic(cfg, st)), "pay": NumberFormat.money(StationManagers.salary(cfg, st))}) \
		+ ("\n" + tr("SMAN_AUTO_HINT").format({"pct": roundi(float(StationManagers.data(cfg)["budget"]) * 100.0)}) if st.get("auto", false) else "")
	manager_button.text = tr("SMAN_DISMISS")
	manager_button.theme_type_variation = "GhostButton"
	manager_button.disabled = false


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
	var pumps := Stations.pumps(cfg, st)
	art.show_art("station_1" if pumps < 2 else ("station_2" if pumps < 4 else "station_4"), "station")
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
	_show_manager(cfg, stt, st)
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
