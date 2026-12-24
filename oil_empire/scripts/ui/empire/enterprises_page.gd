class_name EnterprisesPage
extends LiveBox
## Company › Enterprises: every business the player owns, by category, with
## profit, costs, people and condition, and a button that leads to it.
## City objects can be upgraded and repaired right here.

var category := "all"
var chips: Dictionary = {}
var _count := -1
var level_label: Label
var invest_button: Button
var strategy_button: Button
var history_button: Button


func _init() -> void:
	super(12)


func _ready() -> void:
	super()
	for s in [GameManager.station_bought, GameManager.industry_changed, GameManager.logistics_changed]:
		s.connect(func(_x: Variant) -> void: mark_dirty())
	GameManager.station_upgraded.connect(func(_i: int, _u: String, _l: int) -> void: mark_dirty())


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	_corporation(cfg, st)
	_loans()
	var options: Array = [["all", "CAT_ALL"]]
	var rows := Business.enterprises(st, cfg)
	for c in Business.CATEGORIES:
		if rows.any(func(r: Dictionary) -> bool: return r["category"] == c):
			options.append([c, "CAT_" + c.to_upper()])
	chips = UIKit.chips(self, options, category, func(id: String) -> void:
		category = id
		rebuild())
	for i in rows.size():
		if category == "all" or rows[i]["category"] == category:
			_row(rows[i], i)


## The corporation at a glance: logo, level with the way to the next one, the
## figures, and the three places where its course is decided.
func _corporation(cfg: GameConfig, st: GameState) -> void:
	var hero := GameCard.new("glass", Color("#2E5FA8"), 14.0)
	add_child(hero)
	var col := UIKit.vbox(hero, 10)
	var row := UIKit.hbox(col, 14)
	row.add_child(LogoBadge.own(118))
	var texts := UIKit.vbox(row, 4)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(texts, st.brand["name"] if st.brand["name"] != "" else tr("GAME_TITLE"), "TitleLabel")
	level_label = UIKit.text(texts, "", "SectionLabel")
	level_label.add_theme_color_override("font_color", UITheme.GOLD)
	var bar := UIKit.bar(texts, 20)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
	var hint := UIKit.text(texts, "", "CaptionLabel")
	var g := UIKit.grid(col, 2, 8)
	var tiles := {}
	for t in [["revenue", "income", "CORP_REVENUE", "#1F7A54"], ["profit", "coins", "CORP_PROFIT", "#1F7A54"], ["count", "company", "PSTAT_ENTERPRISES", "#A8662A"], ["staff", "staff", "CORP_STAFF", "#A8662A"],
			["worth", "bank", "PSTAT_WORTH", "#3B57B8"], ["capacity", "refinery", "CORP_CAPACITY", "#6B46C0"], ["rating", "star", "CORP_RATING", "#A83A66"], ["place", "trophy", "CORP_PLACE", "#A83A66"]]:
		tiles[t[0]] = UIKit.plaque(g, t[1], tr(t[2]), "", Color(t[3]), 42)
	live(func() -> void:
		var s: GameState = GameManager.state
		var lv := Corporation.level(s, cfg)
		var way := Corporation.progress(s, cfg)
		var bonus := "+%d%%" % roundi((lv - 1) * float(Corporation.data(cfg)["bonus_revenue"]) * 100.0)
		level_label.text = "%s · %s" % [tr(Corporation.title_key(cfg, lv)), tr("LVL_SHORT").format({"n": lv})]
		bar.value = way["ratio"]
		hint.text = tr("CORP_TOP").format({"v": bonus}) if way["need"] <= 0.0 else tr("CORP_NEXT").format({"have": NumberFormat.money_short(way["worth"]), "need": NumberFormat.money_short(way["need"]), "v": bonus})
		var m := Corporation.money(s, cfg)
		tiles["revenue"].text = NumberFormat.money_short(m["revenue"])
		tiles["profit"].text = NumberFormat.money_short(m["profit"])
		tiles["count"].text = str(Business.enterprise_count(s, cfg))
		tiles["staff"].text = str(Corporation.employees(s, cfg))
		tiles["worth"].text = NumberFormat.money_short(Business.capitalization(s, cfg))
		tiles["capacity"].text = tr("CORP_CAPACITY_V").format({"n": NumberFormat.compact(Industry.refinery_capacity(s, cfg) * 60.0)}) if Industry.refinery_built(s) else tr("CORP_CAPACITY_NONE")
		tiles["rating"].text = Corporation.rating(s, cfg)
		tiles["place"].text = tr("CORP_PLACE_V").format({"n": Corporation.place(s, cfg), "of": Corporation.ranking(s, cfg).size()}))
	invest_button = UIKit.button(col, "INVEST_TITLE", func() -> void: UINav.open(InvestSheet.new()), "BuyButton", 78)
	invest_button.icon = UIFx.icon("income")
	invest_button.add_theme_constant_override("icon_max_width", 50)
	var more := UIKit.hbox(col, 10)
	if LockInfo.is_open(str(Corporation.data(cfg)["feature"])):
		strategy_button = UIKit.button(more, "", func() -> void: UINav.open(StrategySheet.new()), "VioletButton", 74)
		live(func() -> void: strategy_button.text = tr("CORP_STRATEGY").format({"name": tr("STRATEGY_" + Corporation.strategy(GameManager.state).to_upper())}))
	history_button = UIKit.button(more, "CORP_HISTORY", func() -> void: UINav.open(GrowthSheet.new()), "TealButton", 74)


func _loans() -> void:
	var list := Finance.loans(GameManager.state)
	if list.is_empty():
		return
	var col := UIKit.card(self, "CardAlt", 8)
	UIKit.text(col, "LOAN_TITLE", "SectionLabel")
	for l in list:
		var id: String = l["id"]
		var h := UIKit.hbox(col)
		var info := UIKit.text(h, "", "CaptionLabel")
		var b := UIKit.side_button(h, "", func() -> void: GameManager.repay_loan(id), "GhostButton")
		live(func() -> void:
			info.text = tr("LOAN_ROW").format({"name": tr(l["name_key"]), "left": NumberFormat.money_short(float(l["left"])), "per": NumberFormat.money(float(l["per_min"]))}) \
				+ (" · " + tr("LOAN_LATE") if l["late"] else "")
			b.text = tr("LOAN_REPAY").format({"cost": NumberFormat.money_short(float(l["left"]))})
			b.disabled = GameManager.state.cash < float(l["left"]))


const CATEGORY_COLOR := {"stations": Color("#2F8DFF"), "service": Color("#C8692E"), "fields": Color("#E2922A"), "refineries": Color("#7A5AE0"),
	"transport": Color("#19A79F"), "warehouses": Color("#5A78A8"), "offices": Color("#D05A8A")}


func _row(r: Dictionary, index: int) -> void:
	var color: Color = CATEGORY_COLOR.get(r["category"], UITheme.SKY)
	var card := GameCard.new("paper", color, 13.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var place: String = " · " + tr(r["city"]) if r["city"] != "" else ""
	var h := UIKit.art_head(col, UIFx.art_for(r["icon"]), color, tr(r["name_key"]) + place, " ", 128, r["icon"])
	var target: Array = r["target"]
	var money := UIKit.text(h["texts"], "", "")
	var status := UIKit.text(h["texts"], "", "CaptionLabel")
	var go := UIKit.side_button(h["row"], "ENT_OPEN", func() -> void: UINav.go(str(target[0]) + (":" + str(target[1]) if target.size() > 1 and target[0] == "map" else "")), "", 160)
	go.custom_minimum_size.y = 70
	live(func() -> void:
		# The list is rebuilt when it changes, so the index still fits.
		var rows := Business.enterprises(GameManager.state, GameManager.config)
		if index >= rows.size():
			return
		var now := rows[index]
		h["art"].set_state(tr("LVL_SHORT").format({"n": now["level"]}), false)
		h["caption"].text = tr("ENT_ROW").format({"lv": now["level"], "staff": now["staff"]})
		money.text = tr("ENT_MONEY").format({"profit": NumberFormat.money_short(now["profit"]), "costs": NumberFormat.money_short(now["costs"])})
		money.add_theme_color_override("font_color", UITheme.SUCCESS if now["profit"] >= 0.0 else UITheme.DANGER)
		status.text = tr("ENT_STATUS_" + str(now["status"]).to_upper()) + " · " + tr("ENT_CONDITION").format({"pct": roundi(float(now["condition"]) * 100.0)})
		status.add_theme_color_override("font_color", UITheme.INK_SOFT if now["status"] in ["ok", "idle"] else UITheme.DANGER))
	if target[0] == "map":
		CityPanel.object_buttons(self, col, target[1], int(target[2]))
