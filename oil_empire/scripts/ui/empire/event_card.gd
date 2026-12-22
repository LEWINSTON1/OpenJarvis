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
		var col := UIKit.card(self, "CardAlt", 6)
		var h := UIKit.head(col, d["icon"], title_of(p["id"]), "", 44)
		UIKit.side_button(h["row"], "MARK_GO", func() -> void: UINav.open(EventDialog.new()))
	for a in Events.active(st):
		var d := Events.get_def(cfg, a["id"])
		if d.is_empty():
			continue
		var col := UIKit.card(self, "CardAlt", 6)
		var mods := Events._mods(cfg, a)
		var h := UIKit.head(col, d["icon"], title_of(a["id"]), BonusText.list(mods), 44)
		if str(a.get("city", "")) != "":
			h["title"].text = "%s: %s" % [tr(Cities.get_def(cfg, a["city"]).get("name_key", "")), tr(title_of(a["id"]))]
		var bar := UIKit.bar(col, 8)
		live(func() -> void: bar.value = float(a["left"]) / maxf(1.0, float(a["total"])))


static func title_of(id: String) -> String:
	return "EVENT_" + id.to_upper()
