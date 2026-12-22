class_name CityPanel
extends LiveBox
## The city chosen on the map: its character, the market, and everything the
## player can do there.

var city := "greenhill"
var open_button: Button
var land_button: Button
## kind -> Button
var build_buttons: Dictionary = {}


func _init() -> void:
	super(12)
	rebuild_on = ["city", "deal"]


func show_city(id: String) -> void:
	city = id
	rebuild()


func build() -> void:
	build_buttons.clear()
	open_button = null
	land_button = null
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var c := Cities.get_def(cfg, city)
	var type := str(c["type"]).to_upper()
	var col := UIKit.card(self, "", 6)
	UIKit.head(col, Cities.type_def(cfg, c["type"])["icon"], c["name_key"],
		tr("CTYPE_" + type) + " · " + tr("MAP_HOME" if c["country"] == "home" else "MAP_ABROAD") + "\n" + tr("CTYPE_%s_DESC" % type), 68)
	UIKit.stat_row(col, "MAP_POPULATION", tr("MAP_PEOPLE").format({"n": NumberFormat.compact(float(c["population_k"]))}))
	var demand := UIKit.stat_row(col, "MAP_DEMAND")
	live(func() -> void: demand.text = tr("UNIT_LITERS").format({"value": NumberFormat.compact(Cities.demand(GameManager.state, cfg, city))}))
	UIKit.stat_row(col, "MAP_DIESEL", UIKit.pct(float(c["diesel_share"])))
	UIKit.stat_row(col, "MAP_COMPETITION", tr(_grade(Companies.pull(st, cfg, city), 2.7, 4.0)))
	UIKit.stat_row(col, "MAP_LAND", NumberFormat.money_short(Cities.land_price(st, cfg, city)))
	UIKit.stat_row(col, "MAP_PRICE", NumberFormat.money(float(c["price_per_l"])))
	UIKit.stat_row(col, "MAP_BUILD_COST", UIKit.pct(float(c["build_mult"])))
	UIKit.stat_row(col, "MAP_RESOURCES", tr("MAP_NONE") if float(c["oil"]) <= 1.0 else tr(_grade(float(c["oil"]), 1.5, 2.0)))
	if not Cities.is_open(st, city):
		UIKit.stat_row(col, "MAP_POTENTIAL", tr("UNIT_PER_MIN_CASH").format({"value": NumberFormat.money_short(Cities.build_gain(st, cfg, city, "station"))}))
		_closed(col, c)
		_market()
		return
	var profit := UIKit.text(col, "", "SectionLabel")
	live(func() -> void:
		var f := Cities.flow(GameManager.state, cfg, city)
		profit.text = tr("MAP_CITY_PROFIT").format({"p": NumberFormat.money_short(f["profit"]), "s": "%.1f" % (f["share"] * 100.0)}))
	_market()
	_objects()
	_building(c)


func _grade(v: float, medium: float, high: float) -> String:
	return "MAP_HIGH" if v >= high else ("MAP_MEDIUM" if v >= medium else "MAP_LOW")


func _closed(col: VBoxContainer, c: Dictionary) -> void:
	var st: GameState = GameManager.state
	if Player.level(st) < int(c["level"]) or not LockInfo.is_open("map"):
		var need := int(c["level"])
		UIKit.text(col, "LOCK_TITLE", "WarningLabel")
		UIKit.text(col, " · ".join([tr("LOCK_NEED").format({"n": need}), tr("LOCK_NOW").format({"n": Player.level(st)}), tr("LOCK_LEFT").format({"n": maxi(0, need - Player.level(st))})]), "CaptionLabel")
		UIKit.bar(col).value = Player.xp(st, GameManager.config) / Player.xp_for(GameManager.config, need)
	open_button = UIKit.button(col, tr("MAP_OPEN_CITY").format({"cost": NumberFormat.money_short(float(c["open_cost"]))}), func() -> void: GameManager.open_city(city))
	live(func() -> void: open_button.disabled = Cities.check_open(GameManager.state, GameManager.config, city) != Cities.R_OK)


func _market() -> void:
	var cfg: GameConfig = GameManager.config
	var col := UIKit.card(self, "CardAlt", 6)
	UIKit.text(col, "MAP_MARKET", "SectionLabel")
	for m in Companies.market(GameManager.state, cfg, city):
		var row := UIKit.hbox(col, 10)
		var d := Companies.get_def(cfg, m["id"])
		var color: Color = Brand.color(GameManager.state) if m["id"] == "you" else (Color.html(d["color"]) if not d.is_empty() else UITheme.INK_SOFT)
		var logo: String = str(GameManager.state.brand["logo"]) if m["id"] == "you" else (str(d["logo"]) if not d.is_empty() else "drop")
		row.add_child(LogoBadge.new(logo, color, 40))
		var texts := UIKit.vbox(row, 0)
		UIKit.text(texts, m["name_key"], "")
		var line := UIKit.text(texts, "", "CaptionLabel")
		var bar := UIKit.bar(texts, 8)
		var id: String = m["id"]
		live(func() -> void:
			for now in Companies.market(GameManager.state, cfg, city):
				if now["id"] == id:
					line.text = tr("MAP_MARKET_ROW").format({"share": "%.1f" % (float(now["share"]) * 100.0), "n": int(now["stations"]) if id != "locals" else 1, "price": NumberFormat.money(now["price"])})
					bar.value = now["share"])


func _objects() -> void:
	var cfg: GameConfig = GameManager.config
	var list := Cities.objects(GameManager.state, city)
	for i in list.size():
		var o: Dictionary = list[i]
		var k := Cities.kind_def(cfg, o["kind"])
		if k.is_empty():
			continue
		var col := UIKit.card(self, "", 6)
		var own_name: String = " · " + tr(o["name_key"]) if str(o.get("name_key", "")) != "" else ""
		var h := UIKit.head(col, k["icon"], tr("KIND_" + str(o["kind"]).to_upper()) + own_name, " ", 48)
		live(func() -> void:
			if i >= Cities.objects(GameManager.state, city).size():
				return
			var f: Dictionary = Cities.flow(GameManager.state, cfg, city)["objects"][i]
			h["caption"].text = tr("UPG_LEVEL").format({"level": int(o["level"])}) + " · " + tr("ENT_MONEY").format({"profit": NumberFormat.money_short(f["profit"]), "costs": NumberFormat.money_short(f["costs"])}) \
				+ "\n" + tr("ENT_CONDITION").format({"pct": roundi(float(o["condition"]) * 100.0)}) + ("" if o["open"] else " · " + tr("ENT_STATUS_NO_CASH")))
		object_buttons(self, col, city, i)


## Upgrade and repair buttons of a city object (also used by Enterprises).
static func object_buttons(page: LiveBox, col: Control, city_id: String, index: int) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	if index >= Cities.objects(st, city_id).size():
		return
	var o: Dictionary = Cities.objects(st, city_id)[index]
	var row := UIKit.hbox(col)
	var maxed := int(o["level"]) >= int(cfg.emp("cities")["max_level"])
	var up := UIKit.button(row, UIKit.tr_key("UPG_MAX") if maxed else "", func() -> void: GameManager.upgrade_city_object(city_id, index), "AccentButton", 64)
	page.live(func() -> void:
		var s: GameState = GameManager.state
		if maxed or index >= Cities.objects(s, city_id).size():
			up.disabled = true
			return
		up.text = "%s (+%s)" % [UIKit.tr_key("MAP_UPGRADE").format({"cost": NumberFormat.money_short(Cities.upgrade_cost(s, cfg, city_id, index))}),
			UIKit.tr_key("MAP_BUILD_GAIN").format({"p": NumberFormat.money_short(Cities.upgrade_gain(s, cfg, city_id, index))})]
		up.disabled = Cities.check_upgrade(s, cfg, city_id, index) != Cities.R_OK)
	if float(o["condition"]) < 0.98:
		var fix := UIKit.button(row, "", func() -> void: GameManager.repair_city_object(city_id, index), "", 64)
		page.live(func() -> void:
			var cost := Cities.repair_cost(cfg, city_id, o)
			fix.text = UIKit.tr_key("MAP_REPAIR").format({"cost": NumberFormat.money_short(cost)})
			fix.disabled = GameManager.state.cash < cost)


func _building(c: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var col := UIKit.card(self, "", 8)
	var free := Cities.free_plots(st, city)
	UIKit.text(col, tr("MAP_PLOTS").format({"n": Cities.plots(st, city), "max": int(c["plots"]), "f": free}), "SectionLabel")
	if Cities.plots(st, city) < int(c["plots"]):
		land_button = UIKit.button(col, "", func() -> void: GameManager.buy_land(city), "" if free > 0 else "AccentButton", 68)
		live(func() -> void:
			land_button.text = tr("MAP_BUY_LAND").format({"cost": NumberFormat.money_short(Cities.land_price(GameManager.state, cfg, city))})
			land_button.disabled = Cities.check_land(GameManager.state, cfg, city) != Cities.R_OK)
	UIKit.text(self, "MAP_BUILD_TITLE", "SectionLabel")
	if free < 1:
		UIKit.text(self, "MAP_NEED_LAND", "CaptionLabel")
	for k in Cities.kinds_for(cfg, city):
		var kind: String = k["id"]
		var box := UIKit.card(self, "", 6)
		var h := UIKit.head(box, k["icon"], "KIND_" + kind.to_upper(), tr("KIND_%s_DESC" % kind.to_upper()), 48)
		if k.has("feature") and not LockInfo.is_open(k["feature"]):
			UIKit.text(box, " · ".join(LockInfo.lines(k["feature"])), "WarningLabel")
			h["row"].add_child(UIFx.icon_rect("lock", 34))
			continue
		var b := UIKit.side_button(h["row"], "", func() -> void: GameManager.build_in_city(city, kind), "AccentButton", 170)
		build_buttons[kind] = b
		live(func() -> void:
			var s: GameState = GameManager.state
			b.text = "%s\n+%s" % [NumberFormat.money_short(Cities.build_cost(cfg, city, kind)), tr("MAP_BUILD_GAIN").format({"p": NumberFormat.money_short(Cities.build_gain(s, cfg, city, kind))})]
			b.disabled = Cities.check_build(s, cfg, city, kind) != Cities.R_OK)
