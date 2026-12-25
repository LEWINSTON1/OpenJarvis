class_name PlotBox
extends ServiceBox
## One plot of the player's land, shown in the home drawer while the camera
## keeps the plot in view: buying it, choosing an enterprise with a preview
## on the ground, building it, and running what stands there.

## Shows a see-through model on the plot; an empty id takes it away.
signal preview(building: String)

var plot_id := ""
## The enterprise being previewed.
var chosen := ""
var buy_button: Button
var build_button: Button
var choose_buttons: Dictionary = {}
var move_buttons: Dictionary = {}


func _init() -> void:
	super()
	rebuild_on = ["cafe", "site", "land"]


func open(id: String, building: String = "") -> void:
	plot_id = id
	chosen = ""
	if not building.is_empty() and Land.level_of(GameManager.state, building) < 1 and Land.fits(GameManager.config, building, id):
		chosen = building
	preview.emit(chosen)
	rebuild()


static func plot_name(id: String) -> String:
	return UIKit.tr_key("PLOT_NAME").format({"n": id.to_upper()})


static func icon_of(building: String) -> String:
	return "cafe" if building == Land.CAFE else str(Sites.get_def(GameManager.config, building)["icon"])


static func name_key(building: String) -> String:
	return "FEAT_CAFE" if building == Land.CAFE else str(Sites.get_def(GameManager.config, building)["name_key"])


static func feature_of(building: String) -> String:
	return "cafe" if building == Land.CAFE else str(Sites.get_def(GameManager.config, building)["feature"])


static func price_of(building: String) -> float:
	var cfg: GameConfig = GameManager.config
	return float(Cafe.level_def(cfg, 1)["cost"]) if building == Land.CAFE else Sites.build_cost(GameManager.state, cfg, building)


func build() -> void:
	site_buttons.clear()
	choose_buttons.clear()
	move_buttons.clear()
	cafe_button = null
	buy_button = null
	build_button = null
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var p := Land.plot(cfg, plot_id)
	if p.is_empty():
		return
	var b := Land.building_on(st, plot_id)
	if not b.is_empty():
		chosen = ""
	UIKit.section(self, tr("PLOT_TITLE").format({"name": plot_name(plot_id), "area": Land.area_m2(cfg, plot_id), "size": tr("PLOT_SIZE_" + p["size"])}), "map", UITheme.TURQUOISE)
	if not b.is_empty():
		_standing(b)
	elif not chosen.is_empty():
		_confirm()
	elif Land.owned(st, plot_id):
		_choice()
	else:
		_offer(p)


## A plot that is not the player's yet.
func _offer(p: Dictionary) -> void:
	var card := GameCard.new("paper", UITheme.ACCENT, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var h := UIKit.art_head(col, "for_sale", UITheme.ACCENT, plot_name(plot_id), tr("PLOT_OFFER"), 136, "map")
	buy_button = UIKit.side_button(h["row"], tr("PLOT_BUY").format({"cost": NumberFormat.money_short(float(p["price"]))}),
		func() -> void: GameManager.buy_plot(plot_id), "BuyButton", 170)
	var why := UIKit.text(col, "", "WarningLabel")
	live(func() -> void:
		var reason := Land.check_buy(GameManager.state, GameManager.config, plot_id)
		if is_instance_valid(buy_button):
			buy_button.disabled = reason != Land.R_OK
		why.visible = reason in [Land.R_LEVEL, Land.R_FAR]
		why.text = tr("PLOT_NEED_LEVEL").format({"n": int(p["level"]), "cur": Player.level(GameManager.state)}) if reason == Land.R_LEVEL else tr("PLOT_NEED_NEXT"))
	_list_of_fits(col)


## Small table of what could stand here, with the level it opens at.
func _list_of_fits(col: Control) -> void:
	UIKit.text(col, "PLOT_FITS", "SectionLabel")
	for b in Land.buildings(GameManager.config):
		if Land.level_of(GameManager.state, b) > 0 or not Land.fits(GameManager.config, b, plot_id):
			continue
		var open := LockInfo.is_open(feature_of(b))
		var row := UIKit.hbox(col, 10)
		var pic := UIFx.icon_rect(icon_of(b), 44)
		pic.modulate.a = 1.0 if open else 0.45
		row.add_child(pic)
		UIKit.text(row, tr(name_key(b)), "")
		var right := UIFx.label("", "CaptionLabel")
		right.text = NumberFormat.money_short(price_of(b)) if open else tr("LVL_SHORT").format({"n": int(GameManager.config.get_feature(feature_of(b)).get("level", 1))})
		row.add_child(right)


## Own empty land: every enterprise that fits, what it brings and costs.
func _choice() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var none := true
	for b in Land.buildings(cfg):
		if Land.level_of(st, b) > 0 or not Land.fits(cfg, b, plot_id) or not LockInfo.is_open(feature_of(b)):
			continue
		none = false
		var color := Color(IconTile.TINTS.get(icon_of(b), "#2F8DFF"))
		var card := GameCard.new("paper", color, 13.0)
		add_child(card)
		var col := UIKit.vbox(card, 6)
		var h := UIKit.art_head(col, "cafe_1" if b == Land.CAFE else UIFx.art_for(icon_of(b)), color, name_key(b), _about(b), 120, icon_of(b))
		choose_buttons[b] = UIKit.side_button(h["row"], tr("PLOT_CHOOSE").format({"cost": NumberFormat.money_short(price_of(b))}), func() -> void: _choose(b), "BuyButton", 160)
	if none:
		UIKit.text(self, "PLOT_NOTHING", "CaptionLabel")
	# Enterprises that stand elsewhere can move here for free.
	var movable := Land.buildings(cfg).filter(func(b: String) -> bool: return Land.level_of(st, b) > 0 and Land.fits(cfg, b, plot_id))
	if not movable.is_empty():
		var card := GameCard.new("glass", Color("#46597C"), 12.0)
		add_child(card)
		var col := UIKit.vbox(card, 8)
		UIKit.text(col, "PLOT_MOVE_TITLE", "SectionLabel")
		for b in movable:
			var row := UIKit.hbox(col, 10)
			row.add_child(UIFx.icon_rect(icon_of(b), 48))
			UIKit.text(row, tr(name_key(b)), "")
			move_buttons[b] = UIKit.side_button(row, "PLOT_MOVE", func() -> void: GameManager.move_building(b, plot_id), "", 170)
	_locked_next()


func _locked_next() -> void:
	for f in GameManager.config.emp("levels")["features"]:
		for b in Land.buildings(GameManager.config):
			if feature_of(b) == f["id"] and not LockInfo.is_open(f["id"]):
				LockInfo.card(self, f["id"])
				return


## What a new enterprise brings, in one or two lines.
func _about(b: String) -> String:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	if b == Land.CAFE:
		return tr("FEAT_CAFE_DESC")
	var d := Sites.get_def(cfg, b)
	if Brand.reputation(st) < float(d["min_reputation"]):
		return tr("SITE_NEED_REP").format({"n": int(d["min_reputation"]), "cur": int(Brand.reputation(st))})
	if d.has("mods"):
		return tr(d["desc_key"]) + "\n" + BonusText.list(d["mods"])
	return tr(d["desc_key"]) + "\n" + tr("PLOT_INCOME").format({"profit": NumberFormat.money_short(Sites.flow(st, cfg, b, {"level": 1, "workers": 1})["profit"])})


func _choose(b: String) -> void:
	chosen = b
	preview.emit(b)
	rebuild()


## The preview stands on the plot: build or think again.
func _confirm() -> void:
	var b := chosen
	var color := Color(IconTile.TINTS.get(icon_of(b), "#2F8DFF"))
	var card := GameCard.new("paper", color, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	UIKit.art_head(col, "cafe_1" if b == Land.CAFE else UIFx.art_for(icon_of(b)), color, name_key(b), _about(b), 136, icon_of(b))
	var owned := Land.owned(GameManager.state, plot_id)
	var land := 0.0 if owned else Land.price(GameManager.config, plot_id)
	UIKit.text(col, tr("PLOT_PREVIEW").format({"plot": plot_name(plot_id)}), "CaptionLabel")
	if land > 0.0:
		UIKit.text(col, tr("PLOT_WITH_LAND").format({"land": NumberFormat.money_short(land)}), "CaptionLabel")
	var row := UIKit.hbox(col, 10)
	var back := UIKit.side_button(row, "PLOT_BACK", func() -> void: _choose(""), "", 200)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build_button = UIKit.side_button(row, tr("PLOT_BUILD").format({"cost": NumberFormat.money_short(price_of(b) + land)}), _build_chosen, "BuyButton", 260)
	build_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var why := UIKit.text(col, "", "WarningLabel")
	live(func() -> void:
		var st: GameState = GameManager.state
		var reason := Cafe.check_upgrade(st, GameManager.config) if b == Land.CAFE else Sites.check_upgrade(st, GameManager.config, b)
		var total := price_of(b) + (0.0 if Land.owned(st, plot_id) else Land.price(GameManager.config, plot_id))
		var poor := st.cash + Economy.EPS < total
		if is_instance_valid(build_button):
			build_button.disabled = poor or not reason in ["", "no_cash"]
		why.visible = poor or reason == Sites.R_REPUTATION
		why.text = tr("NOTIFY_LOW_REPUTATION") if reason == Sites.R_REPUTATION else tr("PLOT_SHORT").format({"left": NumberFormat.money_short(maxf(0.0, total - st.cash))}))


func _build_chosen() -> void:
	var b := chosen
	if not Land.owned(GameManager.state, plot_id) and not GameManager.buy_plot(plot_id):
		return
	preview.emit("")
	if GameManager.build_on(b, plot_id):
		chosen = ""


## An enterprise: its card, and the free plots it could move to.
func _standing(b: String) -> void:
	if b == Land.CAFE:
		_cafe()
	else:
		_site(Sites.get_def(GameManager.config, b))
	UIKit.text(self, "PLOT_MOVE_HINT", "CaptionLabel")
