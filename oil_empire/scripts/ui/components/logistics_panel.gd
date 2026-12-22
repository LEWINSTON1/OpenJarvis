class_name LogisticsPanel
extends VBoxContainer
## Stage 5, inside the Industry tab: the fleet (trucks, depot, upgrades,
## what each truck is doing) and delivery contracts (offers and active).
## Rebuilt when the fleet or contracts change; values refresh every step.

var fleet_summary: Label
var fleet_status: Label
var buy_button: Button
var depot_label: Label
var depot_button: Button
## upgrade id -> {name, effect, button}
var upgrade_rows: Dictionary = {}
var trucks_box: VBoxContainer
var truck_labels: Array[Label] = []
var queue_label: Label
var contracts_box: VBoxContainer
var contracts_info: Label
## contract id -> {label, bar, info}
var active_rows: Dictionary = {}
## offer id -> {label, terms, accept, skip}
var offer_rows: Dictionary = {}


func _init() -> void:
	add_theme_constant_override("separation", 14)
	add_child(_build_fleet())
	add_child(_build_contracts())


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	visibility_changed.connect(refresh)
	GameManager.logistics_changed.connect(func(_w: String) -> void: rebuild())
	GameManager.game_started.connect(rebuild)
	rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		rebuild()


static func _row(parent: Control) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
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
	row.add_child(b)
	return {"name": n, "effect": e, "button": b}


func _build_fleet() -> PanelContainer:
	var card := PanelContainer.new()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_tile("truck", 72))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UIFx.label("LOG_TITLE", "SectionLabel"))
	fleet_summary = UIFx.label("", "CaptionLabel", true)
	titles.add_child(fleet_summary)
	fleet_status = UIFx.label("LOG_NO_CASH", "CaptionLabel", true)
	fleet_status.add_theme_color_override("font_color", UITheme.DANGER)
	col.add_child(fleet_status)
	trucks_box = VBoxContainer.new()
	trucks_box.add_theme_constant_override("separation", 2)
	col.add_child(trucks_box)
	queue_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(queue_label)
	buy_button = UIFx.button("", "")
	buy_button.custom_minimum_size = Vector2(0, 72)
	buy_button.pressed.connect(func() -> void: GameManager.buy_truck())
	col.add_child(buy_button)
	col.add_child(HSeparator.new())
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 12)
	col.add_child(drow)
	depot_label = UIFx.label("", "", true)
	depot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drow.add_child(depot_label)
	depot_button = UIFx.button("", "AccentButton")
	depot_button.custom_minimum_size = Vector2(150, 64)
	depot_button.pressed.connect(func() -> void: GameManager.upgrade_depot())
	drow.add_child(depot_button)
	for u in GameManager.config.logistics_upgrades():
		var r := _row(col)
		var id: String = u["id"]
		r["button"].pressed.connect(func() -> void: GameManager.upgrade_logistics(id))
		upgrade_rows[id] = r
	return card


func _build_contracts() -> PanelContainer:
	var card := PanelContainer.new()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_tile("contract", 64))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UIFx.label("CONTRACT_TITLE", "SectionLabel"))
	titles.add_child(UIFx.label("CONTRACT_HINT", "CaptionLabel", true))
	contracts_info = UIFx.label("", "CaptionLabel", true)
	col.add_child(contracts_info)
	contracts_box = VBoxContainer.new()
	contracts_box.add_theme_constant_override("separation", 10)
	col.add_child(contracts_box)
	return card


# --- Structure ----------------------------------------------------------------

func rebuild() -> void:
	if not is_node_ready():
		return
	var st: GameState = GameManager.state
	if st.logistics.is_empty():
		return
	for c in trucks_box.get_children() + contracts_box.get_children():
		c.queue_free()
	truck_labels.clear()
	active_rows.clear()
	offer_rows.clear()
	for i in Logistics.trucks(st).size():
		var l := UIFx.label("", "CaptionLabel", true)
		trucks_box.add_child(l)
		truck_labels.append(l)
	for c in Logistics.active(st):
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		contracts_box.add_child(box)
		var label := UIFx.label("", "", true)
		box.add_child(label)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 10)
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.0
		box.add_child(bar)
		var info := UIFx.label("", "CaptionLabel", true)
		box.add_child(info)
		active_rows[c["id"]] = {"label": label, "bar": bar, "info": info}
	if not Logistics.active(st).is_empty():
		contracts_box.add_child(HSeparator.new())
	for o in Logistics.board(st):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		contracts_box.add_child(row)
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		var label := UIFx.label("", "", true)
		texts.add_child(label)
		var terms := UIFx.label("", "CaptionLabel", true)
		texts.add_child(terms)
		var buttons := VBoxContainer.new()
		buttons.add_theme_constant_override("separation", 6)
		row.add_child(buttons)
		var id: String = o["id"]
		var accept := UIFx.button("CONTRACT_ACCEPT", "AccentButton")
		accept.custom_minimum_size = Vector2(140, 56)
		accept.pressed.connect(func() -> void: GameManager.accept_contract(id))
		buttons.add_child(accept)
		var skip := UIFx.button("CONTRACT_SKIP", "GhostButton")
		skip.custom_minimum_size = Vector2(140, 48)
		skip.pressed.connect(func() -> void: GameManager.decline_contract(id))
		buttons.add_child(skip)
		offer_rows[id] = {"label": label, "terms": terms, "accept": accept, "skip": skip}
	refresh()


# --- Values -------------------------------------------------------------------

func _target_name(st: GameState, cfg: GameConfig, job: Dictionary) -> String:
	if job.get("kind") == "station" and int(job["index"]) < st.stations.size():
		return tr(Stations.type_def(cfg, st.stations[job["index"]]).get("name_key", ""))
	return tr(cfg.get_region(str(job.get("region", ""))).get("name_key", ""))


func _offer_text(cfg: GameConfig, c: Dictionary) -> String:
	return tr("CONTRACT_OFFER").format({"volume": NumberFormat.compact(float(c["volume"])),
		"product": tr("RES_" + str(c["product"]).to_upper()).to_lower(),
		"region": tr(cfg.get_region(c["region"]).get("name_key", ""))})


func refresh() -> void:
	if not is_node_ready() or not visible:
		return
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	if cfg.logistics.is_empty() or st.logistics.is_empty():
		return
	var n := Logistics.trucks(st).size()
	var max_n := Logistics.max_trucks(st, cfg)
	fleet_summary.text = tr("LOG_SUMMARY").format({"n": n, "max": max_n,
		"cap": NumberFormat.compact(Logistics.truck_capacity(st, cfg)),
		"trip": NumberFormat.duration(Logistics.trip_time(st, cfg, 1.0) * 2.0 + cfg.log_sub("truck", "load_s"))})
	fleet_status.visible = n > 0 and st.logistics["status"] == Logistics.STATUS_NO_CASH
	for i in mini(truck_labels.size(), n):
		var t: Dictionary = Logistics.trucks(st)[i]
		match str(t["phase"]):
			Logistics.OUT:
				truck_labels[i].text = tr("LOG_TRUCK_OUT").format({"n": i + 1, "cargo": NumberFormat.compact(float(t["cargo"])),
					"target": _target_name(st, cfg, t["job"]), "time": NumberFormat.duration(float(t["t"]))})
			Logistics.BACK:
				truck_labels[i].text = tr("LOG_TRUCK_BACK").format({"n": i + 1, "time": NumberFormat.duration(float(t["t"]))})
			_:
				truck_labels[i].text = tr("LOG_TRUCK_IDLE").format({"n": i + 1})
	queue_label.text = "%s · %s" % [tr("LOG_QUEUE").format({"n": st.logistics["queue"].size()}),
		tr("LOG_COSTS").format({"cost": NumberFormat.money(Logistics.cost_per_second(st, cfg) * 60.0)})]
	queue_label.visible = n > 0
	var reason := Logistics.check_buy_truck(st, cfg)
	if reason == Logistics.R_FLEET_FULL:
		buy_button.text = tr("LOG_FLEET_FULL")
	else:
		buy_button.text = tr("LOG_BUY_TRUCK").format({"cost": NumberFormat.money_short(Logistics.truck_price(st, cfg))})
	buy_button.disabled = reason != Logistics.R_OK
	var dl: int = st.logistics["depot_level"]
	if dl >= int(cfg.log_sub("depot", "max_level")):
		depot_label.text = tr("LOG_DEPOT_MAX").format({"cur": max_n})
		depot_button.text = tr("UPG_MAX")
		depot_button.disabled = true
	else:
		depot_label.text = tr("LOG_DEPOT").format({"cur": max_n, "next": max_n + int(cfg.log_sub("depot", "trucks_per_level"))})
		var cost := Logistics.depot_cost(st, cfg)
		depot_button.text = NumberFormat.money_short(cost)
		depot_button.disabled = st.cash + Economy.EPS < cost
	for u in cfg.logistics_upgrades():
		var id: String = u["id"]
		var r: Dictionary = upgrade_rows[id]
		var lv := Logistics.level(st, id)
		var maxed := lv >= int(u["max_level"])
		r["name"].text = "%s  %s" % [tr(u["name_key"]), tr("UPG_LEVEL").format({"level": lv})]
		if u["stat"] == "capacity_bonus":
			var nxt := cfg.log_sub("truck", "capacity_l") * (1.0 + float(u["per_level"]) * (lv + 1) + cfg.mod("truck_capacity"))
			r["effect"].text = tr("LUPG_EFFECT_CAPACITY").format({"cur": NumberFormat.compact(Logistics.truck_capacity(st, cfg)),
				"next": NumberFormat.compact(nxt)})
		else:
			var cur_trip := Logistics.trip_time(st, cfg, 1.0)
			var nxt_trip := cfg.log_sub("truck", "trip_s") / (1.0 + float(u["per_level"]) * (lv + 1) + cfg.mod("truck_speed"))
			r["effect"].text = tr("LUPG_EFFECT_SPEED").format({"cur": NumberFormat.duration(cur_trip),
				"next": NumberFormat.duration(nxt_trip)})
		if maxed:
			r["button"].text = tr("UPG_MAX")
			r["button"].disabled = true
		else:
			var cost := Logistics.upgrade_cost(st, cfg, id)
			r["button"].text = NumberFormat.money_short(cost)
			r["button"].disabled = st.cash + Economy.EPS < cost
	var max_active := int(cfg.logistics["contracts"]["max_active"])
	contracts_info.text = tr("CONTRACT_FULL").format({"n": Logistics.active(st).size(), "max": max_active})
	if n == 0:
		contracts_info.text += "\n" + tr("CONTRACT_NEED_TRUCK")
	for c in Logistics.active(st):
		var r: Dictionary = active_rows.get(c["id"], {})
		if r.is_empty():
			continue
		r["label"].text = _offer_text(cfg, c)
		r["bar"].value = float(c["delivered"]) / maxf(float(c["volume"]), 1.0)
		r["info"].text = tr("CONTRACT_ACTIVE").format({"delivered": NumberFormat.compact(float(c["delivered"])),
			"volume": NumberFormat.compact(float(c["volume"])), "time": NumberFormat.duration(float(c["time_left"]))})
	var full := Logistics.active(st).size() >= max_active
	for o in Logistics.board(st):
		var r: Dictionary = offer_rows.get(o["id"], {})
		if r.is_empty():
			continue
		r["label"].text = _offer_text(cfg, o)
		r["terms"].text = tr("CONTRACT_TERMS").format({"price": NumberFormat.money(Logistics.pay_price(cfg, o)),
			"time": NumberFormat.duration(float(o["duration"])),
			"trip": NumberFormat.duration(Logistics.trip_time(st, cfg, float(cfg.get_region(o["region"]).get("distance", 1.0))) * 2.0)})
		r["accept"].disabled = full
