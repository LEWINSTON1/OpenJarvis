class_name GrowthSheet
extends Sheet
## The history of the company: its value day by day, and its place among the
## rivals. Tapping the chart shows the figures of that day.

var chart: GrowthChart


class GrowthChart:
	extends Control
	## One line on one scale (company value); the picked day is marked.
	var rows: Array = []
	var picked := -1
	signal day_picked(i: int)

	func _init() -> void:
		custom_minimum_size = Vector2(0, 260)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and rows.size() > 1:
			picked = clampi(roundi((e.position.x - 12.0) / maxf(1.0, size.x - 24.0) * (rows.size() - 1)), 0, rows.size() - 1)
			day_picked.emit(picked)
			queue_redraw()

	func _draw() -> void:
		if rows.size() < 2:
			return
		var top := 1.0
		for r in rows:
			top = maxf(top, float(r["worth"]))
		var font := UITheme.font(700)
		var area := Rect2(12, 34, size.x - 24, size.y - 46)
		for i in 3:
			var y := area.position.y + area.size.y * i / 2.0
			draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.14), 2.0)
			draw_string(font, Vector2(area.position.x, y - 6), NumberFormat.money_short(top * (1.0 - i / 2.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UITheme.ON_DARK_SOFT)
		var pts := PackedVector2Array()
		for i in rows.size():
			pts.append(Vector2(area.position.x + area.size.x * i / (rows.size() - 1.0), area.end.y - area.size.y * float(rows[i]["worth"]) / top))
		var fill := pts.duplicate()
		fill.append(Vector2(area.end.x, area.end.y + 1.0))
		fill.append(Vector2(area.position.x, area.end.y + 1.0))
		if not Geometry2D.triangulate_polygon(fill).is_empty():
			draw_colored_polygon(fill, Color(UITheme.GOLD, 0.2))
		draw_polyline(pts, UITheme.GOLD, 5.0, true)
		var at := picked if picked >= 0 else rows.size() - 1
		draw_line(Vector2(pts[at].x, area.position.y), Vector2(pts[at].x, area.end.y), Color(1, 1, 1, 0.35), 2.0)
		draw_circle(pts[at], 10.0, UITheme.NAVY, true, -1.0, true)
		draw_circle(pts[at], 7.0, Color.WHITE, true, -1.0, true)


func _init() -> void:
	super("CORP_HISTORY", "report", UITheme.SKY)
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var card := GameCard.new("glass", Color("#23407E"), 14.0)
	body.add_child(card)
	var col := UIKit.vbox(card, 8)
	UIKit.text(col, "CORP_CHART", "SectionLabel")
	var list: Array = st.corp["history"]
	if list.size() < 2:
		UIKit.text(col, "CORP_CHART_EMPTY", "CaptionLabel")
	else:
		chart = GrowthChart.new()
		chart.rows = list
		col.add_child(chart)
		var line := UIKit.text(col, "", "CaptionLabel")
		var show := func(i: int) -> void:
			line.text = tr("CORP_CHART_ROW").format({"n": Clockwork.day(cfg, float(list[i]["t"])) + 1, "worth": NumberFormat.money_short(list[i]["worth"]),
				"profit": NumberFormat.money_short(list[i]["profit"]), "e": int(list[i]["n"])})
		show.call(list.size() - 1)
		chart.day_picked.connect(show)
	UIKit.section(body, "CORP_RANKING", "trophy", UITheme.GOLD.darkened(0.12))
	var ranks := UIKit.card(body, "", 10)
	var all := Corporation.ranking(st, cfg)
	var best := maxf(1.0, float(all[0]["worth"]))
	for i in all.size():
		var you: bool = all[i]["id"] == "you"
		var d := Companies.get_def(cfg, all[i]["id"])
		var row := UIKit.hbox(ranks, 12)
		UIKit.text(row, str(i + 1), "TitleLabel", false).custom_minimum_size.x = 34
		row.add_child(LogoBadge.own(60) if you else LogoBadge.new(d["logo"], Color.html(d["color"]), 60))
		var texts := UIKit.vbox(row, 2)
		UIKit.text(texts, (st.brand["name"] if st.brand["name"] != "" else tr("GAME_TITLE")) if you else tr(d["name_key"]), "SectionLabel" if you else "")
		var b := UIKit.bar(texts, 14)
		b.value = float(all[i]["worth"]) / best
		b.add_theme_stylebox_override("fill", UITheme.bar_fill(Brand.color(st) if you else Color.html(d["color"])))
		UIKit.text(row, NumberFormat.money_short(all[i]["worth"]), "SectionLabel", false).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(ranks, tr("CORP_RATING_HINT").format({"r": Corporation.rating(st, cfg)}), "CaptionLabel")
