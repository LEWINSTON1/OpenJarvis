class_name RoadmapSheet
extends Sheet
## "Path to the empire": the five stages of the company and every feature
## with the level that opens it.

func _init() -> void:
	super("ROAD_TITLE", "globe", UITheme.TURQUOISE)
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var now := Player.era(st, cfg)
	for e in Player.eras(cfg):
		var n := int(e["n"])
		var card := GameCard.new("tint" if n == now else "glass", UITheme.GOLD.darkened(0.12) if n == now else (UITheme.GREEN.darkened(0.3) if n < now else Color("#46597C")), 12.0)
		body.add_child(card)
		var col := UIKit.vbox(card, 6)
		var h := UIKit.art_head(col, ["garage", "station_2", "truck", "refinery", "office"][clampi(n - 1, 0, 4)], UITheme.ACCENT if n <= now else UITheme.SKY, "%d. %s" % [n, UIKit.tr_key(e["name_key"])], "", 104)
		h["art"].set_state("", n > now)
		if n <= now:
			h["row"].add_child(UIFx.icon_rect("check", 48))
		if n == now + 1:
			for c in e["conditions"]:
				var row := UIKit.hbox(col)
				UIKit.text(row, "    " + ConditionText.label(c), "CaptionLabel")
				row.add_child(UIFx.label(ConditionText.progress_text(st, c), "CaptionLabel"))
	UIKit.section(body, "ROAD_FEATURES", "lock", UITheme.ACCENT)
	for f in cfg.features():
		if LockInfo.is_open(f["id"]):
			var h := UIKit.head(UIKit.card(body), f["icon"], f["name_key"], UIKit.tr_key(f["desc_key"]), 60)
			h["row"].add_child(UIFx.icon_rect("check", 44))
		else:
			LockInfo.card(body, f["id"])
