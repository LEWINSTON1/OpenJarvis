class_name HistorySheet
extends Sheet
## The journal: levels, rewards, purchases and events, newest first.

func _init() -> void:
	super("LOG_TITLE", "history")
	var h := UIKit.hbox(UIKit.card(body), 16)
	h.add_child(Portrait.of_player(84))
	UIKit.text(h, UIKit.tr_key("LOG_HEAD").format({"name": Profile.name_of(GameManager.state)}), "SectionLabel").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var list: Array = GameManager.state.profile["journal"].duplicate()
	list.reverse()
	if list.is_empty():
		UIKit.text(UIKit.card(body, "CardAlt"), "LOG_EMPTY", "")
	var day := ""
	var col: VBoxContainer
	for e in list:
		var d := ProfileSheet.date_text(int(e["t"]))
		if d != day:
			day = d
			UIKit.text(body, d, "CaptionLabel")
			col = UIKit.card(body, "", 10)
		var row := UIKit.hbox(col, 12)
		row.add_child(UIFx.icon_tile(e["icon"], 50))
		var texts := UIKit.vbox(row, 0)
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UIKit.text(texts, Profile.entry_text(e), "")
		var got := reward_text(e["reward"])
		if not got.is_empty():
			UIKit.text(texts, got, "CaptionLabel").add_theme_color_override("font_color", UITheme.SUCCESS)


static func reward_text(r: Dictionary) -> String:
	var out: Array[String] = []
	if float(r.get("cash", 0.0)) > 0.0:
		out.append("+" + NumberFormat.money_short(float(r["cash"])))
	if float(r.get("xp", 0.0)) > 0.0:
		out.append(UIKit.tr_key("REWARD_XP").format({"n": int(r["xp"])}))
	if int(r.get("tokens", 0)) > 0:
		out.append(UIKit.tr_key("LVL_UP_TOKENS").format({"n": int(r["tokens"])}))
	return " · ".join(out)
