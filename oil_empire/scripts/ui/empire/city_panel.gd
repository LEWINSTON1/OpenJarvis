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
	var color := type_color(c["type"])
	var opened := Cities.is_open(st, city)
	# The city's own banner: its skyline, name and what it is known for.
	var hero := GameCard.new("glass", color.darkened(0.12), 14.0)
	add_child(hero)
	var col := UIKit.vbox(hero, 10)
	var h := UIKit.art_head(col, "city_" + str(c["type"]), color, c["name_key"],
		tr("CTYPE_" + type) + " · " + tr("MAP_HOME" if c["country"] == "home" else "MAP_ABROAD"), 168, Cities.type_def(cfg, c["type"])["icon"])
	h["title"].theme_type_variation = "TitleLabel"
	h["caption"].add_theme_color_override("font_color", UITheme.GOLD)
	h["art"].set_state("", not opened and Player.level(st) < int(c["level"]))
	UIKit.text(h["texts"], "CTYPE_%s_DESC" % type, "CaptionLabel").add_theme_color_override("font_color", Color.WHITE)
	var g := UIKit.grid(col, 2, 8)
	var tile := color.darkened(0.42)
	UIKit.plaque(g, "staff", tr("MAP_POPULATION"), tr("MAP_PEOPLE").format({"n": NumberFormat.compact(float(c["population_k"]))}), tile, 46)
	var demand := UIKit.plaque(g, "car", tr("MAP_DEMAND"), "", tile, 46)
	live(func() -> void: demand.text = tr("UNIT_LITERS").format({"value": NumberFormat.compact(Cities.demand(GameManager.state, cfg, city))}))
	UIKit.plaque(g, "diesel", tr("MAP_DIESEL"), UIKit.pct(float(c["diesel_share"])), tile, 46)
	UIKit.plaque(g, "price", tr("MAP_PRICE"), NumberFormat.money(float(c["price_per_l"])), tile, 46)
	UIKit.plaque(g, "handshake", tr("MAP_COMPETITION"), tr(_grade(Companies.pull(st, cfg, city), 2.7, 4.0)), tile, 46)
	UIKit.plaque(g, "barrel", tr("MAP_RESOURCES"), tr("MAP_NONE") if float(c["oil"]) <= 1.0 else tr(_grade(float(c["oil"]), 1.5, 2.0)), tile, 46)
	UIKit.plaque(g, "map", tr("MAP_LAND"), NumberFormat.money_short(Cities.land_price(st, cfg, city)), tile, 46)
	UIKit.plaque(g, "build", tr("MAP_BUILD_COST"), UIKit.pct(float(c["build_mult"])), tile, 46)
	if not opened:
		UIKit.stat_row(col, "MAP_POTENTIAL", tr("UNIT_PER_MIN_CASH").format({"value": NumberFormat.money_short(Cities.build_gain(st, cfg, city, "station"))}))
		_closed(col, c)
		_market()
		return
	var profit := UIKit.text(col, "", "SectionLabel")
	profit.add_theme_color_override("font_color", UITheme.GOLD)
	live(func() -> void:
		var f := Cities.flow(GameManager.state, cfg, city)
		profit.text = tr("MAP_CITY_PROFIT").format({"p": NumberFormat.money_short(f["profit"]), "s": "%.1f" % (f["share"] * 100.0)}))
	_market()
	_objects()
	_building(c)


const TYPE_COLOR := {"suburb": Color("#4FA84A"), "industrial": Color("#C46A3A"), "metro": Color("#3E72D8"), "oil": Color("#B4832A"), "port": Color("#1C93B8"), "finance": Color("#8456D8"), "highway": Color("#D9722E"), "hub": Color("#4C6FB8")}


static func type_color(type: String) -> Color:
	return TYPE_COLOR.get(type, UITheme.TURQUOISE)


func _grade(v: float, medium: float, high: float) -> String:
	return "MAP_HIGH" if v >= high else ("MAP_MEDIUM" if v >= medium else "MAP_LOW")


func _closed(col: VBoxContainer, c: Dictionary) -> void:
	var st: GameState = GameManager.state
	if Player.level(st) < int(c["level"]) or not LockInfo.is_open("map"):
		var need := int(c["level"])
		UIKit.text(col, "LOCK_TITLE", "WarningLabel")
		UIKit.text(col, " · ".join([tr("LOCK_NEED").format({"n": need}), tr("LOCK_NOW").format({"n": Player.level(st)}), tr("LOCK_LEFT").format({"n": maxi(0, need - Player.level(st))})]), "CaptionLabel")
		UIKit.bar(col, 20).value = Player.xp(st, GameManager.config) / Player.xp_for(GameManager.config, need)
	open_button = UIKit.button(col, tr("MAP_OPEN_CITY").format({"cost": NumberFormat.money_short(float(c["open_cost"]))}), func() -> void: GameManager.open_city(city), "BuyButton", 88)
	live(func() -> void: open_button.disabled = Cities.check_open(GameManager.state, GameManager.config, city) != Cities.R_OK)


func _market() -> void:
	var cfg: GameConfig = GameManager.config
	UIKit.section(self, "MAP_MARKET", "report", UITheme.TURQUOISE)
	var col := UIKit.card(self, "", 10)
	for m in Companies.market(GameManager.state, cfg, city):
		var row := UIKit.hbox(col, 10)
		var d := Companies.get_def(cfg, m["id"])
		var color: Color = Brand.color(GameManager.state) if m["id"] == "you" else (Color.html(d["color"]) if not d.is_empty() else UITheme.INK_SOFT)
		var logo: String = str(d["logo"]) if not d.is_empty() else "drop"
		row.add_child(LogoBadge.own(60) if m["id"] == "you" else LogoBadge.new(logo, color, 60))
		var texts := UIKit.vbox(row, 0)
		UIKit.text(texts, m["name_key"], "")
		var line := UIKit.text(texts, "", "CaptionLabel")
		var bar := UIKit.bar(texts, 16)
		bar.add_theme_stylebox_override("fill", UITheme.bar_fill(color))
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
		if i == 0:
			UIKit.section(self, "MAP_YOURS", "company", UITheme.ACCENT)
		var card := GameCard.new("paper", UITheme.ACCENT, 13.0)
		add_child(card)
		var col := UIKit.vbox(card, 8)
		var own_name: String = " · " + tr(o["name_key"]) if str(o.get("name_key", "")) != "" else ""
		var h := UIKit.art_head(col, UIFx.art_for(k["icon"]), type_color(Cities.get_def(cfg, city)["type"]), tr("KIND_" + str(o["kind"]).to_upper()) + own_name, " ", 116, k["icon"])
		h["art"].set_state(tr("LVL_SHORT").format({"n": int(o["level"])}), false)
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
	var up := UIKit.button(row, UIKit.tr_key("UPG_MAX") if maxed else "", func() -> void: GameManager.upgrade_city_object(city_id, index), "BuyButton", 68)
	page.live(func() -> void:
		var s: GameState = GameManager.state
		if maxed or index >= Cities.objects(s, city_id).size():
			up.disabled = true
			return
		up.text = "%s (+%s)" % [UIKit.tr_key("MAP_UPGRADE").format({"cost": NumberFormat.money_short(Cities.upgrade_cost(s, cfg, city_id, index))}),
			UIKit.tr_key("MAP_BUILD_GAIN").format({"p": NumberFormat.money_short(Cities.upgrade_gain(s, cfg, city_id, index))})]
		up.disabled = Cities.check_upgrade(s, cfg, city_id, index) != Cities.R_OK)
	if float(o["condition"]) < 0.98:
		var fix := UIKit.button(row, "", func() -> void: GameManager.repair_city_object(city_id, index), "DangerButton", 68)
		page.live(func() -> void:
			var cost := Cities.repair_cost(cfg, city_id, o)
			fix.text = UIKit.tr_key("MAP_REPAIR").format({"cost": NumberFormat.money_short(cost)})
			fix.disabled = GameManager.state.cash < cost)


func _building(c: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var free := Cities.free_plots(st, city)
	var card := GameCard.new("paper", UITheme.GREEN, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	UIKit.art_head(col, "for_sale", UITheme.GREEN, tr("MAP_PLOTS").format({"n": Cities.plots(st, city), "max": int(c["plots"]), "f": free}), "", 104, "map")
	if Cities.plots(st, city) < int(c["plots"]):
		land_button = UIKit.button(col, "", func() -> void: GameManager.buy_land(city), "" if free > 0 else "BuyButton", 72)
		live(func() -> void:
			land_button.text = tr("MAP_BUY_LAND").format({"cost": NumberFormat.money_short(Cities.land_price(GameManager.state, cfg, city))})
			land_button.disabled = Cities.check_land(GameManager.state, cfg, city) != Cities.R_OK)
	UIKit.section(self, "MAP_BUILD_TITLE", "build", UITheme.GREEN)
	if free < 1:
		UIKit.text(self, "MAP_NEED_LAND", "CaptionLabel")
	for k in Cities.kinds_for(cfg, city):
		var kind: String = k["id"]
		var locked: bool = k.has("feature") and not LockInfo.is_open(k["feature"])
		var card2 := GameCard.new("glass" if locked else "paper", Color("#46597C") if locked else UITheme.GREEN, 13.0)
		add_child(card2)
		var box := UIKit.vbox(card2, 6)
		var h := UIKit.art_head(box, UIFx.art_for(k["icon"]), UITheme.SKY, "KIND_" + kind.to_upper(), tr("KIND_%s_DESC" % kind.to_upper()), 116, k["icon"])
		h["art"].set_state("", locked)
		if locked:
			UIKit.text(h["texts"], " · ".join(LockInfo.lines(k["feature"])), "WarningLabel")
			continue
		var b := UIKit.side_button(h["row"], "", func() -> void: GameManager.build_in_city(city, kind), "BuyButton", 170)
		build_buttons[kind] = b
		live(func() -> void:
			var s: GameState = GameManager.state
			b.text = "%s\n+%s" % [NumberFormat.money_short(Cities.build_cost(cfg, city, kind)), tr("MAP_BUILD_GAIN").format({"p": NumberFormat.money_short(Cities.build_gain(s, cfg, city, kind))})]
			b.disabled = Cities.check_build(s, cfg, city, kind) != Cities.R_OK)
