class_name EventCard
extends LiveBox
## Events running now with the time they still last, and a waiting question.

func _init() -> void:
	super(8)


func _ready() -> void:
	super()
	GameManager.event_changed.connect(func(_t: String, _id: String) -> void: mark_dirty())


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var p := Events.pending(st)
	if not p.is_empty():
		var d := Events.get_def(cfg, p["id"])
		var card := GameCard.new("tint", EventDialog.GROUP_COLOR.get(d.get("group", ""), UITheme.DANGER), 12.0)
		add_child(card)
		var col := UIKit.vbox(card, 6)
		var h := UIKit.head(col, d["icon"], EventDialog.title_text(p), tr("EVENT_GROUP_" + str(d.get("group", "business")).to_upper()), 56)
		UIKit.side_button(h["row"], "MARK_GO", func() -> void: UINav.open(EventDialog.new()), "GoldButton", 150)
	for a in Events.active(st):
		var d := Events.get_def(cfg, a["id"])
		if d.is_empty():
			continue
		var card := GameCard.new("glass", Color("#3B4FC4"), 12.0)
		add_child(card)
		var col := UIKit.vbox(card, 8)
		var mods := Events._mods(cfg, a)
		var h := UIKit.head(col, d["icon"], title_of(a["id"]), BonusText.list(mods), 56)
		h["title"].text = tr(title_of(a["id"])).format({"who": tr("CORP_STAFF")})
		if str(a.get("city", "")) != "":
			h["title"].text = "%s: %s" % [tr(Cities.get_def(cfg, a["city"]).get("name_key", "")), tr(title_of(a["id"]))]
		var bar := UIKit.bar(col, 18)
		bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.ACCENT))
		live(func() -> void: bar.value = float(a["left"]) / maxf(1.0, float(a["total"])))


## One line about a decision made: "Repair · -$120 · +4 reputation".
static func result_text(r: Dictionary) -> String:
	var parts: Array[String] = []
	if absf(float(r.get("cash", 0.0))) >= 1.0:
		parts.append(("+" if r["cash"] > 0.0 else "") + NumberFormat.money(r["cash"]))
	if float(r.get("rep", 0.0)) != 0.0:
		parts.append(UIKit.tr_key("EVENT_REP").format({"n": "%+d" % roundi(r["rep"])}))
	var what := " · ".join(parts) if not parts.is_empty() else UIKit.tr_key("EVENT_RESULT_DONE")
	var option := str(r.get("option", ""))
	return UIKit.tr_key("EVENT_RESULT").format({"name": UIKit.tr_key(title_of(r["id"]) + "_" + option.to_upper()), "what": what})


static func title_of(id: String) -> String:
	return "EVENT_" + id.to_upper()
