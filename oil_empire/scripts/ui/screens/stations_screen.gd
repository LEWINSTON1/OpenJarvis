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
	col.add_child(UIFx.label("STATIONS_TITLE", "TitleLabel"))
	summary_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(summary_label)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 14)
	col.add_child(list)
	for t in GameManager.config.station_types():
		_build_buy_card(t)


func _build_buy_card(t: Dictionary) -> void:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardAlt"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	row.add_child(UIFx.icon_rect("station", 56))
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 2)
	row.add_child(texts)
	var n := UIFx.label(t["name_key"], "SectionLabel", true)
	texts.add_child(n)
	var d := UIFx.label(t["desc_key"], "CaptionLabel", true)
	texts.add_child(d)
	var info := UIFx.label("", "CaptionLabel", true)
	texts.add_child(info)
	var b := UIFx.button("", "AccentButton")
	b.custom_minimum_size = Vector2(170, 80)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var id: String = t["id"]
	b.pressed.connect(func() -> void: GameManager.buy_station(id))
	row.add_child(b)
	buy_cards[id] = {"card": card, "info": info, "button": b}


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
			b["info"].add_theme_color_override("font_color", UITheme.DANGER)
		else:
			b["info"].text = tr("STATION_PREVIEW").format({
				"pumps": int(t["base_pumps"]),
				"profit": NumberFormat.money_short(Stations.profit_per_minute(cfg, preview))})
			b["info"].add_theme_color_override("font_color", UITheme.SUCCESS)
		b["button"].text = "%s\n%s" % [tr("STATION_BUY"), NumberFormat.money_short(float(t["price"]))]
		b["button"].disabled = reason != Stations.R_OK
