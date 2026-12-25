class_name GoalChip
extends Button
## The current mission in one line over the world: progress, and a tap
## collects the reward or opens the tasks.

var _title: Label
var _bar: ProgressBar
var _value: Label
var _tile: IconTile
var _id := ""


func _init() -> void:
	theme_type_variation = "RoundButton"
	custom_minimum_size = Vector2(0, 96)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIFx.press_feedback(self)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	h.offset_right = -20
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 12)
	add_child(h)
	_tile = UIFx.icon_tile("missions", 68)
	h.add_child(_tile)
	var col := UIKit.vbox(h, 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title = UIFx.label("", "")
	_title.add_theme_font_override("font", UITheme.font(900))
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(_title)
	_bar = UIKit.bar(col, 18)
	_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
	_value = UIFx.label("", "SectionLabel")
	_value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_value)
	pressed.connect(func() -> void:
		if Missions.check_claim(GameManager.state, GameManager.config, _id) == Missions.R_OK:
			GameManager.claim_mission(_id)
		else:
			UINav.go("missions"))


func refresh() -> void:
	var st: GameState = GameManager.state
	var m := Missions.current(st, GameManager.config)
	visible = not m.is_empty()
	if m.is_empty():
		return
	_id = m["id"]
	var done := Missions.is_complete(st, m)
	_title.text = tr(m["title_key"])
	_bar.value = clampf(Missions.progress(st, m) / maxf(1.0, Missions.target(m)), 0.0, 1.0)
	_value.text = tr("GOAL_TAKE") if done else "%d%%" % int(_bar.value * 100.0)
	_value.add_theme_color_override("font_color", Color.WHITE if done else UITheme.GOLD)
	theme_type_variation = "DockButtonActive" if done else "RoundButton"
	_tile.set_icon("gift" if done else "missions")
