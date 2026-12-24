class_name ServiceBox
extends LiveBox
## Home: the player's land with the cafe and the other enterprises on it.
## Shows what is open or can be built now, and the next locked one.

## The player wants to see a plot, with an enterprise to build there or "".
signal plot_wanted(plot_id: String, building: String)

## id -> {upgrade, hire, dismiss}
var site_buttons: Dictionary = {}
var cafe_button: Button
## Building -> its button "choose the place".
var place_buttons: Dictionary = {}


func _init() -> void:
	super(14)
	rebuild_on = ["cafe", "site", "land"]


func build() -> void:
	var cfg: GameConfig = GameManager.config
	site_buttons.clear()
	cafe_button = null
	place_buttons.clear()
	UIKit.section(self, "HOME_SERVICE", "build", UITheme.TURQUOISE)
	_land()
	if not LockInfo.is_open("cafe"):
		LockInfo.card(self, "cafe")
		return
	_cafe()
	for d in Sites.all(cfg):
		if not LockInfo.is_open(d["feature"]):
			LockInfo.card(self, d["feature"])
			break
		_site(d)


## How much land there is and the next plot on sale.
func _land() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var card := GameCard.new("glass", Color("#2E7D74"), 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var area := 0
	for id in st.land["owned"]:
		area += Land.area_m2(cfg, id)
	UIKit.text(col, tr("LAND_SUMMARY").format({"n": st.land["owned"].size(), "max": Land.plots(cfg).size(), "area": area}), "SectionLabel")
	for p in Land.plots(cfg):
		if Land.owned(st, p["id"]) and not Land.is_free(st, p["id"]):
			continue
		var free := Land.owned(st, p["id"])
		if not free and not ServiceLot.plot_state(p["id"]) in ["sale", "locked"]:
			continue
		var row := UIKit.hbox(col, 10)
		var text := PlotBox.plot_name(p["id"]) + " · " + (tr("PLOT_FREE") if free else tr("PLOT_PRICE").format({"cost": NumberFormat.money_short(float(p["price"]))}))
		UIKit.text(row, text, "CaptionLabel")
		var id: String = p["id"]
		place_buttons[id] = UIKit.side_button(row, "PLOT_SHOW", func() -> void: plot_wanted.emit(id, ""), "", 170)
		if not free:
			break


## "Choose the place" under a new enterprise.
func _place_button(col: Control, building: String) -> void:
	var best := Land.best_plot(GameManager.state, GameManager.config, building)
	if best.is_empty():
		return
	if float(best["price"]) > 0.0:
		UIKit.text(col, tr("PLOT_WITH_LAND").format({"land": NumberFormat.money_short(best["price"])}), "CaptionLabel")
	place_buttons[building] = UIKit.button(col, "PLOT_PICK", func() -> void: plot_wanted.emit(best["plot"], building), "", 72)


func _cafe() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var lv := Cafe.level(st)
	var card := GameCard.new("paper", Color("#C8692E"), 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	if lv == 0:
		var h := UIKit.art_head(col, "cafe_1", Color("#E08A3C"), "FEAT_CAFE", tr("FEAT_CAFE_DESC"), 136, "cafe")
		h["art"].set_state("", false)
		cafe_button = UIKit.side_button(h["row"], tr("CAFE_BUILD").format({"cost": NumberFormat.money_short(Cafe.next_cost(st, cfg))}),
			func() -> void: GameManager.upgrade_cafe(), "BuyButton", 160)
		live(func() -> void: cafe_button.disabled = Cafe.check_upgrade(GameManager.state, GameManager.config) != Cafe.R_OK)
		_place_button(col, Land.CAFE)
		return
	var h := UIKit.art_head(col, "cafe_%d" % lv, Color("#E08A3C"), "FEAT_CAFE", tr("CAFE_LEVEL_%d" % lv), 136, "cafe")
	h["art"].set_state(tr("LVL_SHORT").format({"n": lv}), false)
	cafe_button = UIKit.side_button(h["row"], "ENT_OPEN", func() -> void: UINav.go("cafe"), "", 160)
	var profit := UIKit.stat_row(col, "CAFE_PROFIT")
	var limit := UIKit.text(col, "", "CaptionLabel")
	live(func() -> void:
		var f := Cafe.flow(GameManager.state, GameManager.config)
		UIKit.money_label(profit, f["profit"])
		limit.text = CafePanel.limit_text(f))


func _site(d: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var id: String = d["id"]
	var lv := Sites.level(st, id)
	var color := Color(IconTile.TINTS.get(d["icon"], "#2F8DFF"))
	var card := GameCard.new("paper", color, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var h := UIKit.art_head(col, UIFx.art_for(d["icon"]), color, d["name_key"], d["desc_key"], 136, d["icon"])
	h["art"].set_state(tr("LVL_SHORT").format({"n": lv}) if lv > 0 else "", false)
	var cost := Sites.cost(st, cfg, id)
	var up := UIKit.side_button(h["row"], tr("UPG_MAX") if lv >= int(cfg.emp("sites")["max_level"])
		else tr("SITE_BUILD" if lv == 0 else "SITE_UPGRADE").format({"cost": NumberFormat.money_short(cost)}),
		func() -> void: GameManager.upgrade_site(id), "BuyButton", 160)
	site_buttons[id] = {"upgrade": up}
	live(func() -> void: up.disabled = not Sites.check_upgrade(GameManager.state, GameManager.config, id) in [Sites.R_OK])
	var stats := UIKit.text(col, "", "CaptionLabel")
	if lv == 0:
		live(func() -> void:
			var s: GameState = GameManager.state
			if Brand.reputation(s) < float(d["min_reputation"]):
				stats.text = tr("SITE_NEED_REP").format({"n": int(d["min_reputation"]), "cur": int(Brand.reputation(s))})
			else:
				stats.text = _stats_text(d, Sites.flow(s, GameManager.config, id, {"level": 1, "workers": 1}), 1))
		_place_button(col, id)
		return
	var hint := UIKit.text(col, "", "WarningLabel")
	live(func() -> void:
		var s: GameState = GameManager.state
		var f := Sites.flow(s, GameManager.config, id)
		stats.text = _stats_text(d, f, Sites.level(s, id))
		hint.visible = not s.sites[id]["open"] or f["demand"] > f["capacity"] * 1.05
		hint.text = tr("SITE_SHORT" if s.sites[id]["open"] else "SITE_CLOSED"))
	var row := UIKit.hbox(col)
	UIKit.text(row, tr("SITE_WORKERS").format({"n": Sites.workers(st, id), "max": Sites.places(st, id)}), "")
	var fire := UIKit.side_button(row, "−", func() -> void: GameManager.dismiss_site_worker(id), "DangerButton", 72)
	fire.disabled = Sites.workers(st, id) < 1
	var hire := UIKit.side_button(row, tr("SITE_HIRE").format({"cost": NumberFormat.money_short(Sites.hire_cost(cfg, id))}),
		func() -> void: GameManager.hire_site_worker(id), "", 210)
	live(func() -> void: hire.disabled = Sites.check_hire(GameManager.state, GameManager.config, id) != Sites.R_OK)
	site_buttons[id].merge({"hire": hire, "dismiss": fire})


func _stats_text(d: Dictionary, f: Dictionary, lv: int) -> String:
	if d.has("mods"):  # serves the company, not customers
		var mods := {}
		for stat in d["mods"]:
			mods[stat] = float(d["mods"][stat]) * lv
		return BonusText.list(mods) + "\n" + tr("SITE_COSTS").format({"costs": NumberFormat.money_short(f["costs"])})
	return tr("SITE_STATS").format({"n": "%.1f" % f["served"], "ticket": NumberFormat.money(float(d["ticket"]))}) + "\n" \
		+ tr("SITE_PROFIT").format({"profit": NumberFormat.money_short(f["profit"]), "costs": NumberFormat.money_short(f["costs"])})
