class_name CafePanel
extends LiveBox
## The cafe: how it runs, its next size, the menu with prices, supplies and
## staff.

## product id -> {minus, plus, price}
var price_rows: Dictionary = {}
var upgrade_button: Button
var fill_button: Button
var auto_check: CheckButton


func _init() -> void:
	super(14)
	rebuild_on = ["cafe", "staff"]


static func limit_text(f: Dictionary) -> String:
	if f["limit"] == "":
		return UIKit.tr_key("CAFE_NO_LIMIT")
	return UIKit.tr_key("CAFE_LIMIT").format({"role": UIKit.tr_key("ROLE_" + str(f["limit"]).to_upper())})


func build() -> void:
	price_rows.clear()
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var lv := Cafe.level(st)
	var view := WorldWindow.new("cafe")
	view.custom_minimum_size = Vector2(0, 300)
	add_child(view)
	# How it runs
	var col := UIKit.card(self, "", 6)
	UIKit.text(col, tr("CAFE_LEVEL_%d" % maxi(1, lv)), "SectionLabel")
	var limit := UIKit.text(col, "", "CaptionLabel")
	var rows := {}
	for key in ["GUESTS", "SERVED", "LEAVE", "REVENUE", "GOODS", "WAGES", "UPKEEP", "PROFIT"]:
		rows[key] = UIKit.stat_row(col, "CAFE_" + key)
	live(func() -> void:
		var f := Cafe.flow(GameManager.state, GameManager.config)
		limit.text = limit_text(f)
		rows["GUESTS"].text = "%.1f" % f["visitors"]
		rows["SERVED"].text = "%.1f" % f["rate"]
		rows["LEAVE"].text = "%.1f" % maxf(0.0, f["buyers"] - f["rate"])
		rows["REVENUE"].text = NumberFormat.money(f["revenue"])
		for k in ["GOODS", "WAGES", "UPKEEP"]:
			rows[k].text = "-" + NumberFormat.money(f[k.to_lower()])
		UIKit.money_label(rows["PROFIT"], f["profit"]))
	_next_size(lv)
	_staff()
	_menu()
	_supplies()


func _next_size(lv: int) -> void:
	var cfg: GameConfig = GameManager.config
	upgrade_button = null
	if lv >= Cafe.max_level(cfg):
		return
	var now := Cafe.level_def(cfg, lv)
	var next := Cafe.level_def(cfg, lv + 1)
	var col := UIKit.card(self)
	var h := UIKit.head(col, "cafe", tr("CAFE_NEXT").format({"name": tr("CAFE_LEVEL_%d" % (lv + 1))}),
		tr("CAFE_NEXT_GAIN").format({"a": int(now.get("visitors", 0)), "b": int(next["visitors"]), "c": _slots(now), "d": _slots(next)}))
	upgrade_button = UIKit.side_button(h["row"], tr("CAFE_UPGRADE").format({"cost": NumberFormat.money_short(float(next["cost"]))}),
		func() -> void: GameManager.upgrade_cafe())
	live(func() -> void: upgrade_button.disabled = Cafe.check_upgrade(GameManager.state, GameManager.config) != Cafe.R_OK)
	var fresh: Array[String] = []
	for p in Cafe.products(cfg):
		if int(p["level"]) == lv + 1:
			fresh.append(tr(p["name_key"]))
	if not fresh.is_empty():
		UIKit.text(col, tr("CAFE_NEW_ITEMS").format({"names": ", ".join(fresh)}), "CaptionLabel")


func _slots(d: Dictionary) -> int:
	var n := 0
	for k in d.get("slots", {}):
		n += int(d["slots"][k])
	return n


func _staff() -> void:
	UIKit.text(self, "CAFE_STAFF", "SectionLabel")
	UIKit.text(self, "CAFE_ADMIN_NOTE", "CaptionLabel")
	for r in Personnel.roles(GameManager.config, "cafe"):
		if Personnel.places(GameManager.state, GameManager.config, r["id"]) > 0:
			StaffCards.role_cards(self, r["id"])


func _menu() -> void:
	var cfg: GameConfig = GameManager.config
	UIKit.text(self, "CAFE_MENU", "SectionLabel")
	for p in Cafe.menu(GameManager.state, cfg):
		var id: String = p["id"]
		var icon: String = {"drink": "cafe", "food": "food", "counter": "shop"}[p["kind"]]
		var col := UIKit.card(self, "", 6)
		var h := UIKit.head(col, icon, p["name_key"], " ", 48)
		var minus := UIKit.side_button(h["row"], "−", _change_price.bind(id, -1), "GhostButton", 64)
		var price := UIFx.label("", "SectionLabel")
		price.custom_minimum_size.x = 84
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h["row"].add_child(price)
		var plus := UIKit.side_button(h["row"], "+", _change_price.bind(id, 1), "GhostButton", 64)
		price_rows[id] = {"minus": minus, "plus": plus, "price": price}
		var share := UIKit.text(col, "", "CaptionLabel")
		live(func() -> void:
			var st: GameState = GameManager.state
			var v := Cafe.price(st, p)
			var cost := Cafe.unit_cost(cfg, p)
			price.text = NumberFormat.money(v)
			h["caption"].text = tr("CAFE_ITEM").format({"cost": NumberFormat.money(cost), "profit": NumberFormat.money(v - cost),
				"time": tr("UNIT_SECONDS").format({"value": int(p["prep_s"])})})
			if Cafe.in_stock(st, p):
				share.text = tr("CAFE_ITEM_SHARE").format({"pct": roundi(float(Cafe.flow(st, cfg)["shares"].get(id, 0.0)) * 100.0)})
				share.remove_theme_color_override("font_color")
			else:
				share.text = tr("CAFE_ITEM_OUT").format({"names": ", ".join(p["recipe"].keys().filter(func(i: String) -> bool:
					return Cafe.stock(st, i) < float(p["recipe"][i])).map(func(i: String) -> String: return tr("ING_" + i.to_upper())))})
				share.add_theme_color_override("font_color", UITheme.DANGER))


func _change_price(id: String, dir: int) -> void:
	var ratio := float(GameManager.state.cafe["prices"].get(id, 1.0)) + dir * float(Cafe.data(GameManager.config)["price_step"])
	# Prices change in place: rebuilding under the finger would lose taps.
	rebuild_on = ["staff"]
	GameManager.set_cafe_price(id, ratio)
	rebuild_on = ["cafe", "staff"]
	refresh()


func _supplies() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	UIKit.text(self, "CAFE_STOCK", "SectionLabel")
	var col := UIKit.card(self, "", 10)
	auto_check = CheckButton.new()
	auto_check.text = tr("CAFE_AUTO").format({"pct": roundi(float(Cafe.data(cfg)["restock_fee"]) * 100.0)})
	auto_check.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	auto_check.custom_minimum_size = Vector2(0, 64)
	auto_check.button_pressed = st.cafe["auto"]
	auto_check.toggled.connect(func(on: bool) -> void: GameManager.set_cafe_auto(on))
	col.add_child(auto_check)
	for i in Cafe.used_ingredients(st, cfg):
		var id: String = i["id"]
		var row := UIKit.hbox(col, 10)
		var l := UIKit.text(row, i["name_key"], "CaptionLabel")
		l.size_flags_stretch_ratio = 1.1
		var bar := UIKit.bar(row, 14)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var amount := UIFx.label("", "CaptionLabel")
		amount.custom_minimum_size.x = 64
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(amount)
		var b := UIFx.button("", "GhostButton")
		b.custom_minimum_size = Vector2(120, 56)
		b.add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
		b.pressed.connect(func() -> void: GameManager.fill_cafe(id))
		row.add_child(b)
		live(func() -> void:
			var s: GameState = GameManager.state
			bar.value = Cafe.stock(s, id) / maxf(1.0, Cafe.stock_capacity(s, cfg))
			amount.text = str(int(Cafe.stock(s, id)))
			b.text = NumberFormat.money_short(Cafe.fill_cost(s, cfg, id))
			b.disabled = Cafe.fill_cost(s, cfg, id) < 0.5)
	fill_button = UIKit.button(col, "", func() -> void: GameManager.fill_cafe())
	live(func() -> void:
		var cost := Cafe.fill_cost(GameManager.state, cfg)
		fill_button.text = tr("CAFE_FILL_ALL").format({"cost": NumberFormat.money(cost)})
		fill_button.disabled = cost < 0.5)
