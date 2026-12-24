class_name ChainCard
extends LiveBox
## Industry: the way of the fuel from the well to the customer, drawn as a
## pipeline that snakes through pictures of each stop. Oil runs in the parts
## that work; the closed ones are grey.

const ART := {"buy": "for_sale", "wells": "pumpjack", "crude": "crude_tanks", "refine": "refinery", "products": "barrels", "trucks": "truck", "own": "station_2", "sales": "canopy"}
const COLUMNS := 4

var board: ChainBoard
var bottleneck_count := 0


class ChainBoard:
	extends Control
	var stops: Array[Control] = []
	var open: Array = []
	var _time := 0.0

	func _process(delta: float) -> void:
		if is_visible_in_tree():
			_time += delta
			queue_redraw()

	func _draw() -> void:
		for i in stops.size() - 1:
			var a := stops[i].position + Vector2(stops[i].size.x * 0.5, 56)
			var b := stops[i + 1].position + Vector2(stops[i + 1].size.x * 0.5, 56)
			var on: bool = open.size() > i + 1 and open[i] and open[i + 1]
			var way := PackedVector2Array([a, b])
			if absf(a.x - b.x) < 4.0:
				# Around the texts, along the edge of the board.
				var x := size.x - 7.0
				way = PackedVector2Array([a, Vector2(x, a.y), Vector2(x, b.y), b])
			draw_polyline(way, Color("#0C1430"), 22.0, true)
			draw_polyline(way, Color("#8A5BE8") if on else Color("#4A5478"), 14.0, true)
			for p in way:
				draw_circle(p, 7.0, Color("#8A5BE8") if on else Color("#4A5478"), true, -1.0, true)
			if on:
				for s in way.size() - 1:
					var n := maxi(1, int(way[s].distance_to(way[s + 1]) / 34.0))
					for k in n:
						draw_circle(way[s].lerp(way[s + 1], fposmod((k + _time * 1.3) / n, 1.0)), 5.0, UITheme.GOLD, true, -1.0, true)


## Where the profit arises, link by link, and where it is lost.
func _money(col: Control) -> void:
	UIKit.text(col, "CHAIN_PROFIT", "SectionLabel")
	var bars := {}
	for id in ["wells", "refine", "trucks", "sales", "cities"]:
		var row := UIKit.hbox(col, 10)
		UIKit.text(row, "CHAIN_L_" + str(id).to_upper(), "CaptionLabel").custom_minimum_size.x = 150
		var b := UIKit.bar(row, 18)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 2.0
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var v := UIFx.label("", "SectionLabel")
		v.custom_minimum_size.x = 120
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(v)
		bars[id] = [row, b, v]
	var necks := UIKit.vbox(col, 8)
	var shown := [""]
	live(func() -> void:
		var st: GameState = GameManager.state
		var cfg: GameConfig = GameManager.config
		var now := Business.chain_profit(st, cfg)
		var top := 1.0
		for id in now:
			top = maxf(top, absf(now[id]))
		for id in bars:
			bars[id][0].visible = absf(now[id]) >= 0.5
			bars[id][1].value = absf(now[id]) / top
			bars[id][1].add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GREEN if now[id] >= 0.0 else UITheme.DANGER))
			bars[id][2].text = NumberFormat.money_short(now[id])
		var list := Business.bottlenecks(st, cfg).slice(0, 2)
		var key := str(list) + TranslationServer.get_locale()
		if key == shown[0]:
			return
		shown[0] = key
		UIKit.clear(necks)
		bottleneck_count = list.size()
		if list.is_empty():
			var ok := GameCard.new("tint", UITheme.GREEN, 10.0)
			necks.add_child(ok)
			UIKit.text(ok, "CHAIN_FINE", "")
		for n in list:
			var c := GameCard.new("tint", UITheme.DANGER, 10.0)
			necks.add_child(c)
			var t := UIKit.vbox(c, 0)
			UIKit.text(t, tr(n["key"]).format(n["params"]), "")
			UIKit.text(t, tr("CHAIN_LOSS").format({"lost": NumberFormat.money_short(n["lost"])}), "CaptionLabel").add_theme_color_override("font_color", Color.WHITE))


func _init() -> void:
	super(0)
	rebuild_on = ["none"]


func build() -> void:
	var card := GameCard.new("glass", Color("#3A2C78"), 14.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	UIKit.text(col, "CHAIN_TITLE", "SectionLabel")
	UIKit.text(col, "CHAIN_HINT", "CaptionLabel")
	var steps := Business.chain(GameManager.state, GameManager.config)
	board = ChainBoard.new()
	var rows := ceili(float(steps.size()) / COLUMNS)
	board.custom_minimum_size = Vector2(0, rows * 206.0)
	col.add_child(board)
	var cells: Array = []
	for i in steps.size():
		var cell := UIKit.vbox(board, 1)
		var art := ArtPanel.new(ART.get(steps[i]["id"], ""), 112, Color("#8A5BE8"), steps[i]["icon"])
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cell.add_child(art)
		var v := UIKit.text(cell, "", "SectionLabel")
		var l := UIKit.text(cell, steps[i]["name_key"], "CaptionLabel")
		for t in [v, l]:
			t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			t.add_theme_constant_override("line_spacing", -4)
		v.add_theme_font_size_override("font_size", 20)
		l.add_theme_font_size_override("font_size", 16)
		board.stops.append(cell)
		cells.append([art, v])
	_money(col)
	var place := func() -> void:
		var w := (board.size.x - 16.0) / COLUMNS
		for i in board.stops.size():
			var r := i / COLUMNS
			var c := i % COLUMNS if r % 2 == 0 else COLUMNS - 1 - i % COLUMNS
			board.stops[i].position = Vector2(c * w, r * 206.0)
			board.stops[i].size = Vector2(w, 0)
	board.resized.connect(place)
	live(func() -> void:
		var now := Business.chain(GameManager.state, GameManager.config)
		board.open = now.map(func(s: Dictionary) -> bool: return s["open"])
		for i in now.size():
			var open: bool = now[i]["open"]
			cells[i][0].set_state("", not open and not now[i].get("off", false))
			var unit := "UNIT_BBL" if str(now[i]["unit"]).begins_with("bbl") else "UNIT_LITERS"
			cells[i][1].text = tr(unit).format({"value": NumberFormat.compact(float(now[i]["value"]))}) if open else tr("CHAIN_OFF" if now[i].get("off", false) else "CHAIN_CLOSED")
			cells[i][1].add_theme_color_override("font_color", UITheme.GOLD if open else UITheme.ON_DARK_SOFT))
