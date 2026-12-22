class_name StageCutscene
extends Control
## The journey to the next stage: clouds close over the screen, the camera
## moves to the new place behind them, they part, the stage's name comes in,
## and Mark explains what is here and what was paid. A tap hurries it.

## Stage -> [view of the world, screen to continue on].
const PLACES := {2: ["stations", "stations"], 3: ["oilfield", "industry"], 4: ["refinery", "industry"], 5: ["depot", "industry"], 6: ["company", "company"]}
const CLOSE_S := 1.1
const OPEN_S := 1.3

signal finished

var stage := 2
var continue_button: Button
## 0 = clear sky, 1 = the screen is covered.
var cover := 0.0
var _world: WorldWindow
var _clouds: Control
var _title: VBoxContainer
var _card: Control
var _time := 0.0
var _tween: Tween
var _reward: Dictionary


func _init(n: int, reward: Dictionary) -> void:
	stage = n
	_reward = reward
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	z_index = 60
	var cfg: GameConfig = GameManager.config
	_world = WorldWindow.full_screen(PLACES.get(n, ["home", "home"])[0])
	_world.visible = false
	add_child(_world)

	_title = VBoxContainer.new()
	_title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_title.offset_top = 110 + UINav.safe_top()
	_title.add_theme_constant_override("separation", 4)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.modulate.a = 0.0
	add_child(_title)
	var badge := CenterContainer.new()
	badge.add_child(LevelBadge.new(n, 130))
	_title.add_child(badge)
	for t in [[UIKit.tr_key("STAGE_LABEL").format({"n": n}), UITheme.FS_TITLE], [str(cfg.get_stage(n).get("name_key", "")), 58]]:
		var l := UIFx.label(t[0], "HeroLabel", true)
		l.add_theme_font_size_override("font_size", t[1])
		l.add_theme_color_override("font_color", Color.WHITE)
		l.add_theme_constant_override("outline_size", 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title.add_child(l)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	pad.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for side in ["left", "right", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	add_child(pad)
	_card = pad
	_card.visible = false
	var col := UIKit.card(pad, "", 12)
	var h := UIKit.hbox(col, 16)
	h.add_child(Avatar.new(0, "manager", 110))
	var texts := UIKit.vbox(h, 4)
	UIKit.text(texts, "STAFF_NAME_0", "SectionLabel")
	UIKit.text(texts, UIKit.tr_key("CUT_STAGE_%d" % n).format({"name": Profile.name_of(GameManager.state)}), "")
	var got := HistorySheet.reward_text(reward)
	if not got.is_empty():
		var line := UIKit.hbox(col, 10)
		line.add_child(UIFx.icon_tile("gift", 52))
		UIKit.text(line, "%s: %s" % [UIKit.tr_key("LVL_UP_REWARD"), got], "SectionLabel").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	continue_button = UIKit.button(col, "CUT_CONTINUE", finish, "AccentButton", 88)

	_clouds = Control.new()
	_clouds.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clouds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clouds.draw.connect(_draw_clouds)
	add_child(_clouds)


func _ready() -> void:
	AudioManager.play_sfx("whoosh")
	_tween = create_tween()
	_tween.tween_property(self, "cover", 1.0, CLOSE_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(func() -> void: _world.visible = true)
	_tween.tween_interval(0.35)
	_tween.tween_callback(func() -> void: AudioManager.play_sfx("level"))
	_tween.tween_property(self, "cover", 0.0, OPEN_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.parallel().tween_property(_title, "modulate:a", 1.0, 0.5).set_delay(0.45)
	_tween.tween_callback(_show_card)


func _show_card() -> void:
	if _card.visible:
		return
	_card.visible = true
	UIFx.fade_in(_card, 0.25)
	AudioManager.play_sfx("pop")


func _process(delta: float) -> void:
	_time += delta
	_clouds.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and not _card.visible:
		skip()


## Straight to Mark's words.
func skip() -> void:
	_tween.kill()
	_world.visible = true
	cover = 0.0
	_title.modulate.a = 1.0
	_show_card()


## Two walls of puffs that meet in the middle; behind them, once they have
## met, the screen is filled completely.
func _draw_clouds() -> void:
	if cover <= 0.001:
		return
	var w := size.x
	var h := size.y
	if cover > 0.8:
		_clouds.draw_rect(Rect2(Vector2.ZERO, size), Color(0.93, 0.965, 1.0, (cover - 0.8) * 5.0))
	for layer in 3:
		var tint: Color = [Color("#CFE3F5"), Color("#E6F1FB"), Color.WHITE][layer]
		for side in [-1.0, 1.0]:
			for i in 11:
				var y := h * (i / 10.0) + sin(_time * 0.9 + i * 1.7 + layer) * 12.0
				var r := w * (0.24 + 0.05 * ((i * 7 + layer * 3) % 4))
				var edge: float = w * 0.5 + side * (1.0 - cover) * (w * 0.5 + r + 60.0 + 40.0 * layer) + side * w * 0.02 * layer
				_clouds.draw_circle(Vector2(edge + side * r * (0.35 + 0.12 * (i % 3)), y), r, tint)
			var x: float = w * 0.5 + side * ((1.0 - cover) * (w * 0.5 + w * 0.4 + 100.0) + w * 0.2)
			_clouds.draw_rect(Rect2(x if side > 0 else x - w, 0, w, h), tint)


func finish() -> void:
	if is_queued_for_deletion():
		return
	finished.emit()
	queue_free()
	UINav.go(PLACES.get(stage, ["home", "home"])[1])
