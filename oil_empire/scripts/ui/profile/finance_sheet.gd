class_name FinanceSheet
extends Sheet
## Financial report: income and costs of each line of business per minute,
## and everything received and paid since the start.

var profit_label: Label


func _init() -> void:
	super("FIN_TITLE", "report")
	var box := UIKit.vbox(body, 14)
	_fill(box)
	var t := Timer.new()
	t.wait_time = 2.0
	t.autostart = true
	t.timeout.connect(func() -> void:
		if not scroll.is_dragging():
			UIKit.clear(box)
			_fill(box))
	add_child(t)


func _fill(box: VBoxContainer) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var r := Ledger.per_minute(st, cfg)
	var top := UIKit.card(box, "", 8)
	var h := UIKit.hbox(top, 16)
	h.add_child(Portrait.of_player(84))
	var texts := UIKit.vbox(h, 0)
	UIKit.text(texts, "FIN_PER_MIN", "CaptionLabel")
	profit_label = UIKit.text(texts, "", "TitleLabel")
	UIKit.money_label(profit_label, r["profit"], "UNIT_PER_MIN_CASH")
	UIKit.stat_row(top, "FIN_INCOME", "+" + NumberFormat.money_short(r["income"])).add_theme_color_override("font_color", UITheme.SUCCESS)
	UIKit.stat_row(top, "FIN_COSTS", "-" + NumberFormat.money_short(r["costs"])).add_theme_color_override("font_color", UITheme.DANGER)
	UIKit.text(top, "FIN_HINT", "CaptionLabel")
	UIKit.text(box, "FIN_BY_BUSINESS", "SectionLabel")
	var col := UIKit.card(box, "", 14)
	var most := 1.0
	for row in r["rows"]:
		most = maxf(most, maxf(absf(row["income"]), row["costs"]))
	for row in r["rows"]:
		var line := UIKit.hbox(col, 12)
		line.add_child(UIFx.icon_tile(row["icon"], 56))
		var c := UIKit.vbox(line, 4)
		UIKit.money_label(UIKit.stat_row(c, row["name_key"]), row["profit"])
		if absf(row["income"]) > 0.004:
			_bar(c, row["income"] / most, UITheme.SUCCESS if row["income"] >= 0.0 else UITheme.DANGER, row["income"])
		if row["costs"] > 0.004:
			_bar(c, row["costs"] / most, UITheme.DANGER, -row["costs"])
	UIKit.text(box, "FIN_TOTALS", "SectionLabel")
	var all := UIKit.card(box, "", 6)
	for row in Ledger.totals(st):
		UIKit.money_label(UIKit.stat_row(all, row[0]), row[1])


func _bar(parent: Control, ratio: float, color: Color, amount: float) -> void:
	var h := UIKit.hbox(parent, 10)
	var b := UIKit.bar(h, 12)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.value = clampf(absf(ratio), 0.01, 1.0)
	var fill := UITheme._flat(color, 6)
	b.add_theme_stylebox_override("fill", fill)
	var l := UIFx.label(NumberFormat.money_short(amount), "CaptionLabel")
	l.custom_minimum_size.x = 110
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(l)
