class_name LevelSheet
extends Sheet
## LEVEL PROGRESSION: where the player is, what the next levels pay and
## open, and how to earn experience.

const AHEAD := 14


func _init() -> void:
	super("LVLS_TITLE", "level", UITheme.VIOLET)
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var lv := Player.level(st)
	var top := Player.max_level(cfg)
	var p := Player.progress(st, cfg)
	var hero := GameCard.new("glass", UITheme.VIOLET.darkened(0.2), 16.0)
	body.add_child(hero)
	var col := UIKit.vbox(hero, 10)
	var h := UIKit.hbox(col, 18)
	var me := Portrait.of_player(130)
	me.set_level(lv, p["ratio"])
	h.add_child(me)
	var texts := UIKit.vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(texts, Profile.name_of(st), "SectionLabel")
	UIKit.text(texts, "%s · %s" % [UIKit.tr_key("LVL_LABEL").format({"n": lv}), UIKit.tr_key(Player.title_key(cfg, lv))], "")
	UIKit.text(texts, UIKit.tr_key("LVLS_BONUS").format({"v": BonusText.text("revenue", float(cfg.emp("levels")["reward"]["bonus_revenue"]) * (lv - 1))}), "CaptionLabel")
	var bar := UIKit.bar(col, 28)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
	bar.value = 0.0
	bar.ready.connect(func() -> void: bar.create_tween().tween_property(bar, "value", p["ratio"], 0.8).set_delay(0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT))
	if lv >= top:
		UIKit.text(col, "LVL_MAX", "SectionLabel")
	else:
		var line := UIKit.stat_row(col, UIKit.tr_key("LVL_XP").format({"cur": NumberFormat.compact(p["current"]), "need": NumberFormat.compact(p["needed"])}),
			UIKit.tr_key("LVLS_LEFT").format({"n": NumberFormat.compact(maxf(0.0, p["needed"] - p["current"]))}))
		line.add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
		var next := _next_title(cfg, lv)
		if not next.is_empty():
			UIKit.text(col, UIKit.tr_key("LVLS_NEXT_TITLE").format({"name": UIKit.tr_key(next["name_key"]), "n": int(next["level"])}), "CaptionLabel")
	UIKit.section(body, "LVLS_HOW", "xp", UITheme.TURQUOISE)
	UIKit.text(UIKit.card(body, "CardAlt"), "LVLS_HOW_BODY", "")
	UIKit.section(body, "LVLS_AHEAD", "level", UITheme.ACCENT)
	var road := UIKit.vbox(body, 0)
	for n in range(lv + 1, mini(top, lv + AHEAD) + 1):
		_level(road, cfg, st, n, n == lv + 1)
	UIKit.button(footer, "ROAD_OPEN", func() -> void: UINav.open(RoadmapSheet.new()), "", 76)


func _level(road: Control, cfg: GameConfig, st: GameState, n: int, next: bool) -> void:
	var new_title := Player.title_key(cfg, n) != Player.title_key(cfg, n - 1)
	# A stop on the road: the shield on the asphalt, the card beside it.
	var line_row := UIKit.hbox(road, 12)
	var way := Control.new()
	way.custom_minimum_size = Vector2(92, 0)
	way.draw.connect(func() -> void:
		way.draw_rect(Rect2(28, 0, 36, way.size.y), Color("#232E4C"))
		for i in ceili(way.size.y / 30.0):
			way.draw_rect(Rect2(44, i * 30.0 + 4, 4, 16), Color("#FFE08A")))
	line_row.add_child(way)
	var badge := LevelBadge.new(n, 88 if next or new_title else 70)
	badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	way.add_child(badge)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 6)
	line_row.add_child(pad)
	var card := GameCard.new("paper", UITheme.ACCENT, 13.0) if next else GameCard.new("tint" if new_title else "glass", Color("#C98A12") if new_title else Color("#46427F"), 12.0)
	pad.add_child(card)
	var col := UIKit.vbox(card, 6)
	var texts := UIKit.vbox(col, 2)
	UIKit.text(texts, UIKit.tr_key(Player.title_key(cfg, n)) if new_title else UIKit.tr_key("LVL_LABEL").format({"n": n}), "SectionLabel")
	var r := Player.reward(cfg, n)
	var gifts := UIKit.hbox(texts, 6)
	for g in [["cash", NumberFormat.money_short(float(r["cash"]))], ["perk", "+%d" % int(r.get("points", 1))], ["token", "+%d" % int(r["tokens"]) if int(r["tokens"]) > 0 else ""]]:
		if g[1] != "":
			gifts.add_child(UIFx.icon_rect(g[0], 36))
			gifts.add_child(UIFx.label(g[1], ""))
	for f in cfg.features():
		if int(f["level"]) == n:
			var line := UIKit.hbox(col, 10)
			line.add_child(UIFx.icon_tile(f["icon"], 56))
			var t := UIKit.text(line, f["name_key"], "")
			t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if f.has("stage") and st.stage < int(f["stage"]):
				line.add_child(UIFx.label(UIKit.tr_key("STAGE_LABEL").format({"n": int(f["stage"])}), "CaptionLabel"))


static func _next_title(cfg: GameConfig, lv: int) -> Dictionary:
	for t in cfg.emp("levels").get("titles", []):
		if int(t["level"]) > lv:
			return t
	return {}
