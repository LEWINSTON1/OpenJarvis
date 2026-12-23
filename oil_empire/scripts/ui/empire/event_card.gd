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
		var card := GameCard.new("tint", UITheme.DANGER, 12.0)
		add_child(card)
		var col := UIKit.vbox(card, 6)
		var h := UIKit.head(col, d["icon"], title_of(p["id"]), "", 56)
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
		if str(a.get("city", "")) != "":
			h["title"].text = "%s: %s" % [tr(Cities.get_def(cfg, a["city"]).get("name_key", "")), tr(title_of(a["id"]))]
		var bar := UIKit.bar(col, 18)
		bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.ACCENT))
		live(func() -> void: bar.value = float(a["left"]) / maxf(1.0, float(a["total"])))


static func title_of(id: String) -> String:
	return "EVENT_" + id.to_upper()
