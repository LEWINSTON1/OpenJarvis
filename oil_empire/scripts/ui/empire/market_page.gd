class_name MarketPage
extends LiveBox
## Company › Market: rival companies with their money, stations and prices,
## their news, their offers, and the businesses for sale.

var detail_buttons: Dictionary = {}


func _init() -> void:
	super(12)
	rebuild_on = ["deal", "offer", "city"]


func _ready() -> void:
	super()
	GameManager.company_news.connect(func(_n: Array[Dictionary]) -> void: mark_dirty())


func build() -> void:
	detail_buttons.clear()
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var top := GameCard.new("glass", Color("#A8392B"), 14.0)
	add_child(top)
	var th := UIKit.hbox(top, 14)
	th.add_child(LogoBadge.new(st.brand["logo"], Brand.color(st), 84))
	var tt := UIKit.vbox(th, 8)
	tt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var share := UIKit.text(tt, "", "SectionLabel")
	var share_bar := UIKit.bar(tt, 20)
	share_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(Brand.color(st)))
	live(func() -> void:
		var v := Companies.total_share(GameManager.state, cfg)
		share.text = tr("DEALS_YOU").format({"pct": "%.1f" % (v * 100.0)})
		share_bar.value = v)
	var offer := Companies.offer(st)
	if not offer.is_empty():
		_offer(offer)
	UIKit.section(self, "DEALS_RIVALS", "company", UITheme.DANGER)
	for d in Companies.rivals(cfg):
		_rival(d)
	var news := UIKit.card(self, "CardAlt", 4)
	UIKit.head(news, "news", "DEALS_NEWS", "", 40)
	for n in st.companies["news"].slice(0, 5):
		UIKit.text(news, "• " + news_text(n), "CaptionLabel")
	if st.companies["news"].is_empty():
		UIKit.text(news, "DEALS_NO_NEWS", "CaptionLabel")
	UIKit.section(self, "DEALS_FOR_SALE", "handshake", UITheme.GREEN)
	if not LockInfo.is_open("deals"):
		LockInfo.card(self, "deals")
		return
	for d in Companies.targets(cfg):
		_target(d)


static func news_text(n: Dictionary) -> String:
	var p := {"company": UIKit.tr_key(str(n.get("company", ""))), "city": UIKit.tr_key(str(n.get("city", ""))), "n": int(n.get("n", 0))}
	return UIKit.tr_key(str(n["key"])).format(p)


func _offer(o: Dictionary) -> void:
	var d := Companies.get_def(GameManager.config, o["id"])
	var kind: String = str(o["kind"]).to_upper()
	var card := GameCard.new("paper", UITheme.GOLD)
	add_child(card)
	var col := UIKit.vbox(card, 10)
	UIKit.head(col, "handshake", "OFFER_%s_TITLE" % kind, "", 60)
	UIKit.text(col, tr("OFFER_%s_BODY" % kind).format({"company": tr(d["name_key"])}))
	var row := UIKit.hbox(col)
	UIKit.button(row, "OFFER_YES", func() -> void: GameManager.answer_offer(true), "BuyButton").name = "OfferYes"
	UIKit.button(row, "OFFER_NO", func() -> void: GameManager.answer_offer(false), "GhostButton")


func _rival(d: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var id: String = d["id"]
	# In the rival's own colours.
	var own := Color.html(d["color"])
	var card := GameCard.new("glass", own.darkened(0.2), 14.0)
	add_child(card)
	var col := UIKit.vbox(card, 6)
	var h := UIKit.hbox(col, 14)
	h.add_child(LogoBadge.new(d["logo"], own, 92))
	var texts := UIKit.vbox(h, 2)
	UIKit.text(texts, d["name_key"], "SectionLabel")
	var line1 := UIKit.text(texts, "", "CaptionLabel")
	if Companies.is_owned(GameManager.state, id):
		line1.text = tr("DEALS_OWNED")
		return
	var line2 := UIKit.text(col, "", "CaptionLabel")
	var line3 := UIKit.text(col, "", "CaptionLabel")
	var state_line := UIKit.text(col, "", "CaptionLabel")
	state_line.add_theme_color_override("font_color", UITheme.GOLD)
	var bar := UIKit.bar(col, 18)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(own.lightened(0.15)))
	var index := Companies.rivals(cfg).find(d)
	live(func() -> void:
		var st: GameState = GameManager.state
		var r := Companies.rec(st, id)
		var share := Companies.total_share(st, cfg, id)
		line1.text = tr("DEALS_RIVAL_ROW").format({"pct": "%.1f" % (share * 100.0), "n": Companies.station_count(st, id), "staff": Companies.staff_count(st, cfg, id)})
		line2.text = tr("DEALS_RIVAL_MONEY").format({"cash": NumberFormat.money_short(float(r["cash"])), "profit": NumberFormat.money_short(Companies.rival_flow(st, cfg, id)["profit"]), "lv": int(r["level"])})
		line3.text = tr("DEALS_RIVAL_FLEET").format({"trucks": int(r["trucks"]), "cafes": int(r["cafes"]),
			"price": NumberFormat.money(cfg.num("retail_price_per_l") * Market.rival_index(cfg, index, Market.period(st, cfg)) * (1.0 + float(r["price_adj"])))})
		var notes: Array[String] = []
		if int(r["truce"]) > 0:
			notes.append(tr("DEALS_PARTNER"))
		if int(r["sale"]) > 0:
			notes.append(tr("DEALS_ON_SALE"))
		if float(r["stake"]) > 0.0:
			notes.append("%s: %s" % [tr("DEAL_STAKE"), UIKit.pct(float(r["stake"]))])
		state_line.text = " · ".join(notes)
		state_line.visible = not notes.is_empty()
		bar.value = share)
	if LockInfo.is_open("deals"):
		_details(col, id)


func _target(d: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var id: String = d["id"]
	var card := GameCard.new("paper", UITheme.GREEN, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var icon: String = {"station": "station", "cafe": "cafe", "warehouse": "warehouse", "field": "pumpjack", "chain": "station", "fleet": "truck", "refinery": "refinery"}[d["kind"]]
	var art := "station_4" if d["kind"] == "chain" else UIFx.art_for(icon)
	var h := UIKit.art_head(col, art, UITheme.GREEN, d["name_key"], tr("TKIND_" + str(d["kind"]).to_upper()) + " · " + tr(Cities.get_def(cfg, d["city"])["name_key"]), 122, icon)
	if Companies.is_owned(st, id):
		h["row"].add_child(UIFx.icon_rect("check", 60))
		return
	if Player.level(st) < int(d["level"]):
		h["art"].set_state("", true)
		UIKit.text(h["texts"], tr("LOCK_NEED").format({"n": int(d["level"])}), "WarningLabel")
		return
	var line := UIKit.text(h["texts"], "", "SectionLabel")
	line.add_theme_color_override("font_color", UITheme.SUCCESS)
	live(func() -> void:
		var i := Deals.info(GameManager.state, cfg, id)
		line.text = "%s · %s" % [NumberFormat.money_short(i["price"]), tr("MAP_BUILD_GAIN").format({"p": NumberFormat.money_short(i["profit"])})])
	_details(col, id)


func _details(col: Control, id: String) -> void:
	detail_buttons[id] = UIKit.button(col, "DEALS_DETAILS", func() -> void: UINav.open(DealSheet.new(id)), "", 66)
