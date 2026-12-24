class_name MapScreen
extends Control
## World map tab: the map on top, the chosen city below it.

var map: WorldMap
var panel: CityPanel
var summary_label: Label
var scroll: TouchScroll
var mode_buttons: Dictionary = {}
var _modes: VBoxContainer


func _init() -> void:
	name = "Map"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll = TouchScroll.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(pad)
	var col := UIKit.vbox(pad, 12)
	var top := GameCard.new("glass", UITheme.TURQUOISE.darkened(0.25), 12.0)
	col.add_child(top)
	var th := UIKit.hbox(top, 12)
	th.add_child(UIFx.icon_rect("globe", 64))
	summary_label = UIKit.text(th, "", "")
	summary_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_modes = UIKit.vbox(col, 6)
	var frame := PanelContainer.new()
	var sb := UISkin.box(Color("#7CCBEA"), Color("#4FA9D2"), {"radius": 28, "lip": 9, "rim": UITheme.GOLD, "rim_w": 5.0, "margin": 9, "shadow": 1.0, "lip_color": Color("#A86A00")})
	frame.add_theme_stylebox_override("panel", sb)
	col.add_child(frame)
	map = WorldMap.new()
	frame.add_child(map)
	panel = CityPanel.new()
	col.add_child(panel)
	map.city_picked.connect(pick)


func _ready() -> void:
	GameManager.empire_changed.connect(func(_w: String) -> void: refresh())
	GameManager.level_up.connect(func(_r: Dictionary) -> void: refresh())
	GameManager.game_started.connect(refresh)
	GameManager.city_opened.connect(func(id: String) -> void:
		if is_visible_in_tree():
			map.play_opening(id))
	visibility_changed.connect(refresh)
	map.selected = panel.city
	set_mode("all")
	refresh()


func pick(id: String) -> void:
	map.selected = id
	map.refresh()
	panel.show_city(id)


## Switches what the map tells about the cities.
func set_mode(id: String) -> void:
	map.mode = id
	UIKit.clear(_modes)
	mode_buttons = UIKit.chips(_modes, [["all", "MAP_MODE_ALL"], ["profit", "MAP_MODE_PROFIT"], ["rivals", "MAP_MODE_RIVALS"], ["invest", "MAP_MODE_INVEST"]], id,
		func(v: String) -> void: set_mode.call_deferred(v), 4)
	if id != "all":
		UIKit.text(_modes, "MAP_MODE_%s_HINT" % id.to_upper(), "CaptionLabel")
	map.refresh()


func refresh() -> void:
	if not is_visible_in_tree():
		return
	map.refresh()
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var profit := 0.0
	for id in st.cities:
		profit += Cities.flow(st, cfg, id)["profit"]
	summary_label.text = tr("MAP_SUMMARY").format({"n": st.cities.size(), "o": Cities.count(st), "p": NumberFormat.money_short(profit)}) if not st.cities.is_empty() else tr("MAP_HINT")


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()
