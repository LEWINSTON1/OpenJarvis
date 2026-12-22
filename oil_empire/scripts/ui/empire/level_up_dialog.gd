class_name LevelUpDialog
extends Control
## "NEW LEVEL!" with the old and new level, the reward and what opened.

var ok_button: Button
var number_label: Label
var _portrait: Portrait
var _cash := 0.0
var _tokens := 0
var _from := 1
var _to := 1
var _rays: Control
var _time := 0.0


func _init(r: Dictionary) -> void:
	_from = int(r["from"])
	_to = int(r["to"])
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_rays = Control.new()
	_rays.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rays.draw.connect(_draw_rays)
	add_child(_rays)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var col := UIKit.card(center, "", 12)
	col.get_parent().custom_minimum_size = Vector2(620, 0)
	var cfg: GameConfig = GameManager.config
	var title := UIKit.text(col, "LVL_UP_TITLE", "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", UITheme.ACCENT_DARK)
	var me := UIKit.hbox(col, 22)
	me.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait = Portrait.of_player(150)
	_portrait.set_level(_from, 0.0)
	me.add_child(_portrait)
	var who := UIKit.vbox(me, 0)
	who.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.add_child(UIFx.label(Profile.name_of(GameManager.state), "SectionLabel"))
	number_label = UIFx.label("%d  ›  %d" % [_from, _from], "HeroLabel")
	who.add_child(number_label)
	_cash = float(r["cash"])
	_tokens = int(r["tokens"])
	var name_label := UIKit.text(col, Player.title_key(cfg, _to), "SectionLabel")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if Player.title_key(cfg, _to) != Player.title_key(cfg, _from):
		name_label.text = UIKit.tr_key("LVL_UP_NEW_TITLE").format({"name": UIKit.tr_key(Player.title_key(cfg, _to))})
		name_label.add_theme_color_override("font_color", UITheme.PRIMARY)
	col.add_child(HSeparator.new())
	UIKit.text(col, "LVL_UP_REWARD", "CaptionLabel")
	_line(col, "cash", "+" + NumberFormat.money(float(r["cash"])))
	_line(col, "perk", UIKit.tr_key("LVL_UP_POINTS").format({"n": int(r["points"])}))
	if int(r["tokens"]) > 0:
		_line(col, "token", UIKit.tr_key("LVL_UP_TOKENS").format({"n": int(r["tokens"])}))
	var bonus := float(cfg.emp("levels")["reward"]["bonus_revenue"]) * (_to - _from)
	_line(col, "income", UIKit.tr_key("LVL_UP_BONUS").format({"v": BonusText.text("revenue", bonus)}))
	if not r["features"].is_empty():
		col.add_child(HSeparator.new())
		UIKit.text(col, "LVL_UP_UNLOCKED", "CaptionLabel")
		# Several levels at once (an old save, a long absence): the window must
		# still fit the screen, the rest is on the road map.
		var shown: Array = r["features"].slice(0, 4)
		for id in shown:
			var f := cfg.get_feature(id)
			var h := UIKit.head(col, f["icon"], f["name_key"], UIKit.tr_key(f["desc_key"]), 48)
			if not LockInfo.is_open(id):
				h["caption"].text = UIKit.tr_key("LOCK_STAGE_HINT")
		if r["features"].size() > shown.size():
			UIKit.text(col, UIKit.tr_key("LVL_UP_MORE").format({"n": r["features"].size() - shown.size()}), "CaptionLabel")
	ok_button = UIKit.button(col, "LVL_UP_OK", close, "AccentButton", 84)


func _line(parent: Control, icon: String, t: String) -> void:
	var h := UIKit.hbox(parent)
	h.add_child(UIFx.icon_tile(icon, 50))
	UIKit.text(h, t, "").size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	UIFx.fade_in(self, 0.2)
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: _portrait.set_level(_from, v), 0.0, 1.0, 0.6).set_delay(0.15)
	tw.tween_callback(func() -> void:
		number_label.text = "%d  ›  %d" % [_from, _to]
		UIFx.pop(number_label, 0.35)
		_portrait.set_level(_to, Player.progress(GameManager.state, GameManager.config)["ratio"])
		UIFx.pop(_portrait, 0.2)
		AudioManager.play_sfx("level"))


func _process(delta: float) -> void:
	_time += delta
	_rays.queue_redraw()


## Slowly turning light rays and falling confetti.
func _draw_rays() -> void:
	var c := size * 0.5
	for i in 12:
		var a := TAU * i / 12.0 + _time * 0.25
		var reach := size.length()
		_rays.draw_colored_polygon(PackedVector2Array([c, c + Vector2.from_angle(a) * reach, c + Vector2.from_angle(a + 0.24) * reach]), Color(1.0, 0.85, 0.4, 0.10))
	for i in 40:
		var x := fmod(i * 97.0, 100.0) / 100.0 * size.x + sin(_time * 1.5 + i) * 14.0
		var y := fmod(i * 173.0 + _time * (90.0 + i % 5 * 24.0), size.y + 40.0) - 20.0
		_rays.draw_rect(Rect2(x, y, 10, 14), Toon.CAR[i % Toon.CAR.size()])


func close() -> void:
	GameManager.reward_given.emit({"cash": _cash, "xp": 0.0, "tokens": _tokens})
	queue_free()
