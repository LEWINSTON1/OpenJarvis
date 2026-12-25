class_name EventDialog
extends Control
## A question the business has to answer now: what happened, and for every
## answer its price and what it brings. Closing it leaves the question open
## on the Home screen until its time runs out.

const GROUP_COLOR := {"station": Color("#E0702A"), "business": Color("#6B46D6"), "market": Color("#1F8A8C")}
const GROUP_ART := {"station": "canopy", "business": "office", "market": "barrels"}
const ART := {"tour_bus": "cafe_3", "neighbour_plot": "for_sale", "export_order": "city_port", "pump_wear": "pumpjack", "refinery_rush": "refinery", "fuel_shortage": "tank", "special_order": "truck", "rival_opens": "station_2"}

var option_buttons: Dictionary = {}
var timer_label: Label
var later_button: Button
var _bar: ProgressBar


func _init() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var p := Events.pending(st)
	if p.is_empty():
		queue_free()
		return
	var d := Events.get_def(cfg, p["id"])
	var group: String = d.get("group", "business")
	var color: Color = GROUP_COLOR.get(group, UITheme.VIOLET)
	var col: VBoxContainer = UIKit.modal(self, title_text(p), d["icon"], color)["col"]
	col.add_theme_constant_override("separation", 12)
	var row := UIKit.hbox(col, 14)
	row.add_child(ArtPanel.new(ART.get(p["id"], GROUP_ART.get(group, "")), 132, color, d["icon"]))
	var texts := UIKit.vbox(row, 4)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(texts, "EVENT_GROUP_" + group.to_upper(), "CaptionLabel").add_theme_color_override("font_color", color)
	UIKit.text(texts, _story(cfg, p, d))
	_bar = UIKit.bar(col, 14)
	_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(color))
	timer_label = UIKit.text(col, "", "CaptionLabel")
	for o in d["options"]:
		var id: String = o["id"]
		var b := UIKit.button(col, "", func() -> void:
			if GameManager.decide_event(id):
				queue_free(), "BuyButton" if option_buttons.is_empty() else ("" if o.has("mods") or o.has("cost_min") else "GhostButton"), 84)
		option_buttons[id] = b
	later_button = UIKit.button(col, "DEAL_CLOSE", queue_free, "GhostButton", 60)
	_refresh()


## Title with the name of the person or city it is about.
static func title_text(p: Dictionary) -> String:
	var who := Personnel.find(GameManager.state, str(p.get("who", "")))
	return UIKit.tr_key(EventCard.title_of(p["id"])).format({"who": UIKit.tr_key("STAFF_NAME_%d" % int(who["name"])) if not who.is_empty() else ""})


static func _story(cfg: GameConfig, p: Dictionary, d: Dictionary) -> String:
	var pay := 0.0
	for o in d["options"]:
		if o.has("pays"):
			pay = Events.order_pay(cfg, p, o)
	return UIKit.tr_key(EventCard.title_of(p["id"]) + "_DESC").format({"pay": NumberFormat.money(pay), "city": UIKit.tr_key(str(Cities.get_def(cfg, str(p.get("city", ""))).get("name_key", ""))),
		"liters": UIKit.tr_key("UNIT_LITERS").format({"value": NumberFormat.compact(p["liters"])})})


## "Repair · $120" and below it everything the answer brings.
static func option_text(state: GameState, cfg: GameConfig, p: Dictionary, o: Dictionary) -> String:
	var t := UIKit.tr_key(EventCard.title_of(p["id"]) + "_" + str(o["id"]).to_upper())
	var cost := Events.option_cost(state, cfg, p, o)
	if cost > 0.0:
		t = UIKit.tr_key("EVENT_COST").format({"name": t, "cost": NumberFormat.money(cost)})
	var parts: Array[String] = []
	if o.has("pays"):
		parts.append(UIKit.tr_key("EVENT_GET").format({"cash": NumberFormat.money(Events.order_pay(cfg, p, o))}))
	if o.has("land"):
		parts.append(UIKit.tr_key("EVENT_PLOT"))
	if o.has("raise"):
		parts.append(UIKit.tr_key("EVENT_RAISE").format({"v": "+%d%%" % roundi(float(o["raise"]) * 100.0)}))
	if o.has("check"):
		parts.append(UIKit.tr_key("EVENT_CHECK").format({"pct": roundi(float(state.brand["clean"]) * 100.0), "need": roundi(float(cfg.emp("events")["clean_pass"]) * 100.0)}))
	if o.has("rep"):
		parts.append(UIKit.tr_key("EVENT_REP").format({"n": "%+d" % roundi(float(o["rep"]))}))
	if o.has("mods"):
		parts.append(BonusText.list(o["mods"]))
	return t if parts.is_empty() else t + "\n" + " · ".join(parts)


func _ready() -> void:
	UIFx.modal_in(self)


func _process(_dt: float) -> void:
	_refresh()


func _refresh() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var p := Events.pending(st)
	if p.is_empty():
		queue_free()
		return
	var opts: Array = Events.get_def(cfg, p["id"])["options"]
	_bar.value = float(p["left"]) / float(cfg.emp("events")["decide_s"])
	timer_label.text = tr("EVENT_TIMER").format({"time": NumberFormat.duration(float(p["left"]))}) + " · " \
		+ tr("EVENT_NO_ANSWER").format({"name": tr(EventCard.title_of(p["id"]) + "_" + str(opts[-1]["id"]).to_upper())})
	for o in opts:
		if option_buttons.has(o["id"]):
			var t := option_text(st, cfg, p, o)
			if option_buttons[o["id"]].text != t:
				option_buttons[o["id"]].text = t
			option_buttons[o["id"]].disabled = Events.check_decide(st, cfg, o["id"]) != Events.R_OK
