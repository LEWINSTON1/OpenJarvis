class_name StationsScreen
extends Control
## Stage 2: owned gas stations and the next ones to buy.

var summary_label: Label
var list: VBoxContainer
var station_cards: Array[StationCard] = []
## type id -> {card, name, desc, info, button}
var buy_cards: Dictionary = {}


## The 3D world seen from this screen's location.
var world_view: WorldWindow

func _init() -> void:
	name = "Stations"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := TouchScroll.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 24)
	pad.add_theme_constant_override("margin_bottom", 24)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	scroll.add_child(body)
	world_view = WorldWindow.new("stations")
	world_view.custom_minimum_size = Vector2(0, 380)
	body.add_child(world_view)
	body.add_child(pad)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	pad.add_child(col)
	var top := GameCard.new("glass", UITheme.SKY.darkened(0.3), 12.0)
	col.add_child(top)
	var th := UIKit.hbox(top, 12)
	th.add_child(UIFx.icon_rect("station", 64))
	summary_label = UIKit.text(th, "", "SectionLabel")
	summary_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 14)
	col.add_child(list)
	for t in GameManager.config.station_types():
		_build_buy_card(t)


func _build_buy_card(t: Dictionary) -> void:
	var card := GameCard.new("glass", Color("#2C4F86"), 14.0)
	var col := UIKit.vbox(card, 10)
	var h := UIKit.art_head(col, "for_sale", UITheme.GREEN, t["name_key"], t["desc_key"], 140, "station")
	var foot := UIKit.hbox(col, 12)
	var info := UIKit.text(foot, "", "")
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var id: String = t["id"]
	var b := UIKit.side_button(foot, "", func() -> void: GameManager.buy_station(id), "BuyButton", 200)
	buy_cards[id] = {"card": card, "art": h["art"], "info": info, "button": b}


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(_rebuild)
	GameManager.station_bought.connect(func(_i: int) -> void: _rebuild())
	_rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


## Owned stations first, then the purchasable/locked ones.
func _rebuild() -> void:
	for c in station_cards:
		c.queue_free()
	station_cards.clear()
	for b in buy_cards.values():
		if b["card"].get_parent():
			b["card"].get_parent().remove_child(b["card"])
	for i in GameManager.state.stations.size():
		var card := StationCard.new(i)
		station_cards.append(card)
		list.add_child(card)
	for t in GameManager.config.station_types():
		if not Stations.owns(GameManager.state, t["id"]):
			list.add_child(buy_cards[t["id"]]["card"])
	refresh()


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	summary_label.text = tr("STATIONS_SUMMARY").format({
		"n": st.stations.size(), "profit": NumberFormat.money_short(GameManager.stations_profit_per_minute())})
	for t in cfg.station_types():
		var b: Dictionary = buy_cards[t["id"]]
		var reason := Stations.check_buy(st, cfg, t["id"])
		var preview := {"type": t["id"], "levels": {}}
		if reason == Stations.R_REQUIRES:
			b["info"].text = tr("STATION_REQUIRES").format({"name": tr(cfg.get_station_type(t["requires"])["name_key"])})
			b["info"].add_theme_color_override("font_color", Color("#FFB0A3"))
		else:
			b["info"].text = tr("STATION_PREVIEW").format({
				"pumps": int(t["base_pumps"]),
				"profit": NumberFormat.money_short(Stations.profit_per_minute(cfg, preview))})
			b["info"].add_theme_color_override("font_color", Color("#7CF0AE"))
		b["art"].set_state("", reason == Stations.R_REQUIRES)
		b["button"].text = "%s\n%s" % [tr("STATION_BUY"), NumberFormat.money_short(float(t["price"]))]
		b["button"].disabled = reason != Stations.R_OK
