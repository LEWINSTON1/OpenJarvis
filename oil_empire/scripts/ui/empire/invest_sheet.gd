class_name InvestSheet
extends Sheet
## "Where to invest": the best purchase of every direction side by side, by
## the time it takes to pay back. A row is bought right here or opened.

var rows: Array[Dictionary] = []
var buy_buttons: Array[Button] = []
var _box: LiveBox


class Page:
	extends LiveBox
	var sheet: InvestSheet

	func _ready() -> void:
		super()
		for s in [GameManager.station_bought, GameManager.industry_changed, GameManager.logistics_changed]:
			s.connect(func(_x: Variant) -> void: mark_dirty())
		GameManager.station_upgraded.connect(func(_i: int, _u: String, _l: int) -> void: mark_dirty())
		GameManager.upgrade_purchased.connect(func(_u: String, _l: int) -> void: mark_dirty())

	func build() -> void:
		sheet.fill(self)


func _init() -> void:
	super("INVEST_TITLE", "income", UITheme.GREEN)
	UIKit.text(body, "INVEST_HINT", "CaptionLabel")
	_box = Page.new(12)
	_box.sheet = self
	body.add_child(_box)


func fill(box: LiveBox) -> void:
	var cfg: GameConfig = GameManager.config
	rows = Investments.by_kind(GameManager.state, cfg)
	buy_buttons.clear()
	if rows.is_empty():
		UIKit.text(box, "INVEST_EMPTY", "SectionLabel")
	for i in rows.size():
		var r := rows[i]
		var best := i == 0
		var color: Color = UITheme.GOLD.darkened(0.08) if best else Color(IconTile.TINTS.get(r["icon"], "#3B4FC4"))
		var card := GameCard.new("glass" if best else "paper", color.darkened(0.25) if best else color, 13.0)
		box.add_child(card)
		var col := UIKit.vbox(card, 6)
		if best:
			UIKit.text(col, "INVEST_BEST", "CaptionLabel").add_theme_color_override("font_color", UITheme.GOLD)
		var h := UIKit.art_head(col, UIFx.art_for(r["icon"]), color, "INVEST_KIND_" + str(r["kind"]).to_upper(), row_name(r), 112, r["icon"])
		var gain := UIKit.text(h["texts"], tr("INVEST_ROW").format({"gain": NumberFormat.money_short(r["gain"]), "time": NumberFormat.duration(float(r["minutes"]) * 60.0)}), "")
		gain.add_theme_color_override("font_color", UITheme.GOLD if best else UITheme.SUCCESS)
		var pay := float(r.get("pay_now", r["cost"]))
		var act := UIKit.vbox(h["row"], 6)
		act.size_flags_horizontal = Control.SIZE_SHRINK_END
		var b := UIKit.side_button(act, NumberFormat.money_short(pay), func() -> void: GameManager.invest(r), "BuyButton", 158)
		b.custom_minimum_size.y = 66
		buy_buttons.append(b)
		box.live(func() -> void: b.disabled = GameManager.state.cash + Economy.EPS < pay)
		var go := UIKit.side_button(act, "ENT_OPEN", func() -> void:
			close()
			UINav.go(r["target"]), "GhostButton", 158)
		go.custom_minimum_size.y = 54


static func row_name(r: Dictionary) -> String:
	var t := UIKit.tr_key(r["name_key"])
	return t if r["place"] == "" else "%s · %s" % [t, UIKit.tr_key(r["place"])]
