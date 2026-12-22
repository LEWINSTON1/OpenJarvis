class_name RoadmapSheet
extends Sheet
## "Path to the empire": the five stages of the company and every feature
## with the level that opens it.

func _init() -> void:
	super("ROAD_TITLE", "globe")
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var now := Player.era(st, cfg)
	var col := UIKit.card(body)
	for e in Player.eras(cfg):
		var n := int(e["n"])
		var h := UIKit.hbox(col)
		h.add_child(UIFx.icon_rect("check" if n <= now else "pending", 32))
		var l := UIKit.text(h, "%d. %s" % [n, UIKit.tr_key(e["name_key"])], "SectionLabel")
		if n > now:
			l.add_theme_color_override("font_color", UITheme.INK_SOFT)
		if n == now + 1:
			for c in e["conditions"]:
				var row := UIKit.hbox(col)
				UIKit.text(row, "    " + ConditionText.label(c), "CaptionLabel")
				row.add_child(UIFx.label(ConditionText.progress_text(st, c), "CaptionLabel"))
	for f in cfg.features():
		if LockInfo.is_open(f["id"]):
			var c := UIKit.card(body)
			var h := UIKit.head(c, f["icon"], f["name_key"], UIKit.tr_key(f["desc_key"]))
			h["row"].add_child(UIFx.icon_rect("check", 34))
		else:
			LockInfo.card(body, f["id"])
