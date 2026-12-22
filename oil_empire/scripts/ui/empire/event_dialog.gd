class_name EventDialog
extends Control
## A question the business has to answer now. Closing it leaves the question
## open on the Home screen until its time runs out.

var option_buttons: Dictionary = {}
var timer_label: Label
var later_button: Button


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var col := UIKit.card(center, "", 14)
	col.get_parent().custom_minimum_size = Vector2(620, 0)
	var cfg: GameConfig = GameManager.config
	var p := Events.pending(GameManager.state)
	if p.is_empty():
		queue_free()
		return
	var d := Events.get_def(cfg, p["id"])
	var h := UIKit.head(col, d["icon"], EventCard.title_of(p["id"]), "", 72)
	h["title"].theme_type_variation = "TitleLabel"
	var pay := 0.0
	for o in d["options"]:
		if o.has("fuel_l"):
			pay = Events.order_pay(cfg, p, o)
	UIKit.text(col, UIKit.tr_key(EventCard.title_of(p["id"]) + "_DESC").format({
		"liters": UIKit.tr_key("UNIT_LITERS").format({"value": NumberFormat.compact(p["liters"])}), "pay": NumberFormat.money(pay)}))
	timer_label = UIKit.text(col, "", "CaptionLabel")
	for o in d["options"]:
		var t := UIKit.tr_key(EventCard.title_of(p["id"]) + "_" + str(o["id"]).to_upper())
		if o.has("cost_min"):
			t = UIKit.tr_key("EVENT_COST").format({"name": t, "cost": NumberFormat.money(p["cost"])})
		if o.has("mods"):
			t += "\n" + BonusText.list(o["mods"])
		var id: String = o["id"]
		var b := UIKit.button(col, t, func() -> void:
			if GameManager.decide_event(id):
				queue_free(), "AccentButton" if option_buttons.is_empty() else "GhostButton", 84)
		option_buttons[id] = b
	later_button = UIKit.button(col, "DEAL_CLOSE", queue_free, "GhostButton", 60)


func _ready() -> void:
	UIFx.fade_in(self, 0.15)


func _process(_dt: float) -> void:
	var p := Events.pending(GameManager.state)
	if p.is_empty():
		queue_free()
		return
	timer_label.text = tr("EVENT_TIMER").format({"time": NumberFormat.duration(float(p["left"]))})
	for id in option_buttons:
		option_buttons[id].disabled = Events.check_decide(GameManager.state, GameManager.config, id) != Events.R_OK
