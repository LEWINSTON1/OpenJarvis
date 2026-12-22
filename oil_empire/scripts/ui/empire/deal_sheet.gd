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
	super(d["name_key"], "handshake")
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
	var col := UIKit.card(box, "", 6)
	for r in [["DEAL_VALUE", NumberFormat.money_short(i["value"])], ["DEAL_ASK", NumberFormat.money_short(i["ask"])], ["DEAL_PROFIT", NumberFormat.money_short(i["profit"])],
			["DEAL_COSTS", NumberFormat.money_short(i["costs"])], ["DEAL_DEBT", NumberFormat.money_short(i["debt"])], ["DEAL_DEBT_PAY", NumberFormat.money_short(i["debt_pay"])], ["DEAL_STAFF", str(i["staff"])],
			["DEAL_OBJECTS", str(i["objects"])], ["DEAL_REPUTATION", str(roundi(i["reputation"]))], ["DEAL_CONDITION", UIKit.pct(i["condition"])], ["DEAL_STAKE", UIKit.pct(i["stake"])]]:
		UIKit.stat_row(col, r[0], r[1])
	if Player.level(st) < Deals.required_level(cfg, id):
		UIKit.text(col, tr("LOCK_NEED").format({"n": Deals.required_level(cfg, id)}), "WarningLabel")
	# Buying outright
	col = UIKit.card(box)
	var row := UIKit.hbox(col, 10)
	var terms := Deals.loan_terms(st, cfg, id)
	buttons["full"] = UIKit.button(row, tr("DEAL_BUY").format({"cost": NumberFormat.money_short(i["price"])}), func() -> void: GameManager.buy_company(id, "full"))
	buttons["loan"] = UIKit.button(row, tr("DEAL_LOAN").format({"down": NumberFormat.money_short(terms["down"])}), func() -> void: GameManager.buy_company(id, "loan"), "")
	buttons["stake"] = UIKit.button(row, tr("DEAL_STAKE_BUY").format({"cost": NumberFormat.money_short(Deals.stake_price(st, cfg, id))}), func() -> void: GameManager.buy_company(id, "stake"), "GhostButton")
	for k in buttons:
		buttons[k].add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
	UIKit.text(col, tr("DEAL_LOAN_HINT").format({"per": NumberFormat.money_short(terms["per_min"]), "loan": NumberFormat.money_short(terms["loan"])}), "CaptionLabel")
	UIKit.text(col, "DEAL_STAKE_HINT", "CaptionLabel")
	# Talks
	if offer <= 0.0:
		offer = roundf(i["price"] * 0.8)
	col = UIKit.card(box)
	UIKit.text(col, "DEAL_TALK", "SectionLabel")
	var h := UIKit.hbox(col, 14)
	h.add_child(Avatar.new(8 + absi(hash(id)) % 12, "accountant", 80))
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
