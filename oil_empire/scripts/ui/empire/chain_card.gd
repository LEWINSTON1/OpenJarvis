class_name ChainCard
extends LiveBox
## Industry: the way of the fuel from the well to the customer.

func _init() -> void:
	super(0)
	rebuild_on = ["none"]


func build() -> void:
	var col := UIKit.card(self, "", 4)
	UIKit.text(col, "CHAIN_TITLE", "SectionLabel")
	UIKit.text(col, "CHAIN_HINT", "CaptionLabel")
	var steps := Business.chain(GameManager.state, GameManager.config)
	var rows: Array = []
	for i in steps.size():
		if i > 0:
			var arrow := Control.new()
			arrow.custom_minimum_size = Vector2(44, 20)
			arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			arrow.draw.connect(func() -> void:
				arrow.draw_line(Vector2(22, 0), Vector2(22, 10), UITheme.ACCENT, 5.0)
				arrow.draw_colored_polygon(PackedVector2Array([Vector2(12, 8), Vector2(32, 8), Vector2(22, 20)]), UITheme.ACCENT))
			col.add_child(arrow)
		var h := UIKit.hbox(col, 14)
		var pic := UIFx.icon_rect(steps[i]["icon"], 44)
		h.add_child(pic)
		var l := UIKit.text(h, steps[i]["name_key"], "")
		var v := UIFx.label("", "SectionLabel")
		h.add_child(v)
		rows.append([h, l, v])
	live(func() -> void:
		var now := Business.chain(GameManager.state, GameManager.config)
		for i in now.size():
			var open: bool = now[i]["open"]
			rows[i][0].modulate.a = 1.0 if open else 0.45
			var unit := "UNIT_BBL" if str(now[i]["unit"]).begins_with("bbl") else "UNIT_LITERS"
			rows[i][2].text = tr(unit).format({"value": NumberFormat.compact(float(now[i]["value"]))}) if open else tr("CHAIN_OFF" if now[i].get("off", false) else "CHAIN_CLOSED")
			rows[i][2].theme_type_variation = "SectionLabel" if open else "CaptionLabel")
