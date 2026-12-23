class_name EnterprisesPage
extends LiveBox
## Company › Enterprises: every business the player owns, by category, with
## profit, costs, people and condition, and a button that leads to it.
## City objects can be upgraded and repaired right here.

var category := "all"
var chips: Dictionary = {}
var _count := -1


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
	# The company at a glance: a golden plate with three figures.
	var hero := GameCard.new("glass", Color("#2E5FA8"), 14.0)
	add_child(hero)
	var col := UIKit.vbox(hero, 10)
	var h := UIKit.art_head(col, "office", UITheme.GOLD, st.brand["name"] if st.brand["name"] != "" else tr("GAME_TITLE"), " ", 132)
	h["title"].theme_type_variation = "TitleLabel"
	var profit_label: Label = h["caption"]
	profit_label.theme_type_variation = "SectionLabel"
	var g := UIKit.grid(col, 3, 8)
	var worth := UIKit.plaque(g, "bank", tr("PSTAT_WORTH"), "", Color("#1F7A54"), 40)
	var count := UIKit.plaque(g, "company", tr("PSTAT_ENTERPRISES"), "", Color("#A8662A"), 40)
	var debt := UIKit.plaque(g, "contract", tr("DEAL_DEBT"), "", Color("#8E3B52"), 40)
	live(func() -> void:
		var s: GameState = GameManager.state
		profit_label.text = tr("ENT_TOTAL").format({"profit": NumberFormat.money_short(Business.total_profit(s, cfg))})
		worth.text = NumberFormat.money_short(Business.capitalization(s, cfg))
		count.text = str(Business.enterprise_count(s, cfg))
		debt.text = NumberFormat.money_short(Finance.debt(s)))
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
