class_name DealSheet
extends Sheet
## Everything about a company for sale, the three ways to buy it, and the
## talks with its owner.

var id := ""
var offer := 0.0
var trade: Dictionary = {}
var buttons: Dictionary = {}
var say_label: Label
var offer_label: Label
var _page: LiveBox


## The body is a LiveBox so that prices stay current.
class _Body:
	extends LiveBox
	var sheet: DealSheet

	func _init(s: DealSheet) -> void:
		super(12)
		sheet = s
		rebuild_on = ["deal"]

	func build() -> void:
		sheet._build(self)


func _init(company: String) -> void:
	id = company
	var d := Companies.get_def(GameManager.config, id)
	super(d["name_key"], "handshake", UITheme.GOLD.darkened(0.15))
	_page = _Body.new(self)
	body.add_child(_page)


func _build(box: LiveBox) -> void:
	buttons.clear()
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var d := Companies.get_def(cfg, id)
	if Companies.is_owned(st, id):
		UIKit.head(UIKit.card(box), "check", "DEAL_SAY_ACCEPT", tr("DEAL_DONE").format({"name": tr(d["name_key"])}))
		return
	var i := Deals.info(st, cfg, id)
	# The company's file: its picture, then every figure on its own plaque.
	var file := GameCard.new("glass", Color.html(d["color"]).darkened(0.25) if d.has("color") else Color("#2E5FA8"), 14.0)
	box.add_child(file)
	var col := UIKit.vbox(file, 10)
	var kind: String = str(d.get("kind", "chain"))
	var h0 := UIKit.art_head(col, {"station": "station_2", "cafe": "cafe_3", "warehouse": "depot", "field": "pumpjack", "fleet": "truck", "refinery": "refinery"}.get(kind, "station_4"), UITheme.GOLD,
		d["name_key"], tr("DEAL_ASK") + ": " + NumberFormat.money_short(i["ask"]), 132, "company")
	h0["caption"].theme_type_variation = "SectionLabel"
	h0["caption"].add_theme_color_override("font_color", UITheme.GOLD)
	UIKit.text(h0["texts"], tr("DEAL_VALUE") + ": " + NumberFormat.money_short(i["value"]), "CaptionLabel")
	var g := UIKit.grid(col, 2, 8)
	for r in [["income", "DEAL_PROFIT", NumberFormat.money_short(i["profit"]), "#1F7A54"], ["price", "DEAL_COSTS", NumberFormat.money_short(i["costs"]), "#8E3B2C"],
			["bank", "DEAL_DEBT", NumberFormat.money_short(i["debt"]), "#8E3B2C"], ["contract", "DEAL_DEBT_PAY", NumberFormat.money_short(i["debt_pay"]), "#8E3B2C"], ["staff", "DEAL_STAFF", str(i["staff"]), "#2E5FA8"],
			["company", "DEAL_OBJECTS", str(i["objects"]), "#2E5FA8"], ["star", "DEAL_REPUTATION", str(roundi(i["reputation"])), "#6A3FA0"], ["service", "DEAL_CONDITION", UIKit.pct(i["condition"]), "#6A3FA0"]]:
		UIKit.plaque(g, r[0], tr(r[1]), r[2], Color(r[3]), 44)
	if float(i["stake"]) > 0.0:
		UIKit.stat_row(col, "DEAL_STAKE", UIKit.pct(i["stake"]))
	if Player.level(st) < Deals.required_level(cfg, id):
		UIKit.text(col, tr("LOCK_NEED").format({"n": Deals.required_level(cfg, id)}), "WarningLabel")
	# Buying outright
	col = UIKit.card(box)
	var row := UIKit.hbox(col, 10)
	var terms := Deals.loan_terms(st, cfg, id)
	buttons["full"] = UIKit.button(row, tr("DEAL_BUY").format({"cost": NumberFormat.money_short(i["price"])}), func() -> void: GameManager.buy_company(id, "full"), "BuyButton", 92)
	buttons["loan"] = UIKit.button(row, tr("DEAL_LOAN").format({"down": NumberFormat.money_short(terms["down"])}), func() -> void: GameManager.buy_company(id, "loan"), "", 92)
	buttons["stake"] = UIKit.button(row, tr("DEAL_STAKE_BUY").format({"cost": NumberFormat.money_short(Deals.stake_price(st, cfg, id))}), func() -> void: GameManager.buy_company(id, "stake"), "VioletButton", 92)
	for k in buttons:
		buttons[k].add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
	UIKit.text(col, tr("DEAL_LOAN_HINT").format({"per": NumberFormat.money_short(terms["per_min"]), "loan": NumberFormat.money_short(terms["loan"])}), "CaptionLabel")
	UIKit.text(col, "DEAL_STAKE_HINT", "CaptionLabel")
	# Talks
	if offer <= 0.0:
		offer = roundf(i["price"] * 0.8)
	col = UIKit.card(box)
	UIKit.section(col, "DEAL_TALK", "handshake", UITheme.ACCENT)
	var h := UIKit.hbox(col, 14)
	h.add_child(Avatar.new(8 + absi(hash(id)) % 12, "accountant", 108))
	var texts := UIKit.vbox(h, 2)
	UIKit.text(texts, "OWNER_" + str(d["owner"]).to_upper(), "CaptionLabel")
	var talks := Deals.talks(st, cfg, id)
	say_label = UIKit.text(texts, "", "")
	if float(talks["until"]) > 0.0:
		say_label.text = tr("DEAL_SAY_BROKEN")
	elif float(talks["counter"]) > 0.0:
		say_label.text = tr("DEAL_SAY_COUNTER").format({"v": NumberFormat.money_short(float(talks["counter"]))})
	elif int(talks["left"]) < int(Companies.data(cfg)["owners"][d["owner"]]["patience"]):
		say_label.text = tr("DEAL_SAY_REJECT")
	else:
		say_label.text = tr("DEAL_SAY_START")
	offer_label = UIKit.text(col, "", "SectionLabel")
	var line := UIKit.hbox(col, 8)
	for step in [[-0.1, "−10%"], [-0.02, "−2%"], [0.02, "+2%"], [0.1, "+10%"]]:
		UIKit.button(line, step[1], func() -> void:
			offer = clampf(roundf(offer + i["price"] * float(step[0])), 0.0, i["price"])
			_show_offer(), "GhostButton", 60)
	# One of the player's own city objects may go in exchange.
	var picks: Array = [["", "DEAL_NO_TRADE"]]
	for city in st.cities:
		var list := Cities.objects(st, city)
		for n in list.size():
			picks.append(["%s:%d" % [city, n], "%s, %s (%s)" % [tr("KIND_" + str(list[n]["kind"]).to_upper()), tr(Cities.get_def(cfg, city)["name_key"]),
				NumberFormat.money_short(Deals.trade_in_value(st, cfg, {"city": city, "index": n}))]])
	if picks.size() > 1:
		var now: String = "" if trade.is_empty() else "%s:%d" % [trade["city"], trade["index"]]
		UIKit.chips(col, picks.slice(0, 9), now, func(pick: String) -> void:
			trade = {} if pick.is_empty() else {"city": pick.get_slice(":", 0), "index": int(pick.get_slice(":", 1))}
			box.rebuild())
	buttons["offer"] = UIKit.button(col, "DEAL_SEND", _send)
	box.live(func() -> void:
		var s: GameState = GameManager.state
		var ok := Deals.check(s, cfg, id) == Deals.R_OK
		buttons["full"].disabled = not ok or s.cash < i["price"]
		buttons["loan"].disabled = not ok or s.cash < terms["down"]
		buttons["stake"].disabled = Deals.check_stake(s, cfg, id) != Deals.R_OK
		buttons["offer"].disabled = not ok or s.cash < offer
		_show_offer())


func _show_offer() -> void:
	offer_label.text = tr("DEAL_OFFER").format({"v": NumberFormat.money(offer)})


func _send() -> void:
	var r := GameManager.propose_deal(id, offer, trade)
	if r["ok"] and r["answer"] == Deals.ACCEPT:
		trade = {}
