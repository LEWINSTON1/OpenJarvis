class_name LevelSheet
extends Sheet
## LEVEL PROGRESSION: where the player is, what the next levels pay and
## open, and how to earn experience.

const AHEAD := 14


func _init() -> void:
	super("LVLS_TITLE", "level")
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var lv := Player.level(st)
	var top := Player.max_level(cfg)
	var p := Player.progress(st, cfg)
	var col := UIKit.card(body, "", 10)
	var h := UIKit.hbox(col, 18)
	var me := Portrait.of_player(130)
	me.set_level(lv, p["ratio"])
	h.add_child(me)
	var texts := UIKit.vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(texts, Profile.name_of(st), "SectionLabel")
	UIKit.text(texts, "%s · %s" % [UIKit.tr_key("LVL_LABEL").format({"n": lv}), UIKit.tr_key(Player.title_key(cfg, lv))], "")
	UIKit.text(texts, UIKit.tr_key("LVLS_BONUS").format({"v": BonusText.text("revenue", float(cfg.emp("levels")["reward"]["bonus_revenue"]) * (lv - 1))}), "CaptionLabel")
	var bar := UIKit.bar(col, 20)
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
	UIKit.text(body, "LVLS_HOW", "SectionLabel")
	UIKit.text(UIKit.card(body, "CardAlt"), "LVLS_HOW_BODY", "")
	UIKit.text(body, "LVLS_AHEAD", "SectionLabel")
	for n in range(lv + 1, mini(top, lv + AHEAD) + 1):
		_level(cfg, st, n, n == lv + 1)
	UIKit.button(footer, "ROAD_OPEN", func() -> void: UINav.open(RoadmapSheet.new()), "", 76)


func _level(cfg: GameConfig, st: GameState, n: int, next: bool) -> void:
	var col := UIKit.card(body, "" if next else "CardAlt", 6)
	var h := UIKit.hbox(col, 14)
	h.add_child(LevelBadge.new(n, 64))
	var texts := UIKit.vbox(h, 0)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var new_title := Player.title_key(cfg, n) != Player.title_key(cfg, n - 1)
	UIKit.text(texts, UIKit.tr_key(Player.title_key(cfg, n)) if new_title else UIKit.tr_key("LVL_LABEL").format({"n": n}), "SectionLabel")
	var r := Player.reward(cfg, n)
	var gifts := UIKit.hbox(texts, 6)
	for g in [["cash", NumberFormat.money_short(float(r["cash"]))], ["perk", "+%d" % int(r.get("points", 1))], ["token", "+%d" % int(r["tokens"]) if int(r["tokens"]) > 0 else ""]]:
		if g[1] != "":
			gifts.add_child(UIFx.icon_rect(g[0], 28))
			gifts.add_child(UIFx.label(g[1], "CaptionLabel"))
	for f in cfg.features():
		if int(f["level"]) == n:
			var line := UIKit.hbox(col, 10)
			line.add_child(UIFx.icon_tile(f["icon"], 44))
			var t := UIKit.text(line, f["name_key"], "")
			t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if f.has("stage") and st.stage < int(f["stage"]):
				line.add_child(UIFx.label(UIKit.tr_key("STAGE_LABEL").format({"n": int(f["stage"])}), "CaptionLabel"))


static func _next_title(cfg: GameConfig, lv: int) -> Dictionary:
	for t in cfg.emp("levels").get("titles", []):
		if int(t["level"]) > lv:
			return t
	return {}
