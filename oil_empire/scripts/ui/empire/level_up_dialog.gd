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
var _card: Control
var _prizes: GridContainer
var _time := 0.0


func _init(r: Dictionary) -> void:
	_from = int(r["from"])
	_to = int(r["to"])
	_rays = Control.new()
	_rays.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rays.draw.connect(_draw_rays)
	var m := UIKit.modal(self, "LVL_UP_TITLE", "level", UITheme.ACCENT)
	var col: VBoxContainer = m["col"]
	col.add_theme_constant_override("separation", 11)
	m["title"].add_theme_font_size_override("font_size", 40)
	_card = m["card"]
	add_child(_rays)
	move_child(_rays, 1)
	var cfg: GameConfig = GameManager.config
	var me := UIKit.hbox(col, 22)
	me.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait = Portrait.of_player(158)
	_portrait.set_level(_from, 0.0)
	me.add_child(_portrait)
	var who := UIKit.vbox(me, 0)
	who.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.add_child(UIFx.label(Profile.name_of(GameManager.state), "SectionLabel"))
	number_label = UIFx.label("%d  ›  %d" % [_from, _from], "HeroLabel")
	number_label.add_theme_color_override("font_color", UITheme.GOLD)
	who.add_child(number_label)
	_cash = float(r["cash"])
	_tokens = int(r["tokens"])
	var name_label := UIKit.text(col, Player.title_key(cfg, _to), "SectionLabel")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if Player.title_key(cfg, _to) != Player.title_key(cfg, _from):
		name_label.text = UIKit.tr_key("LVL_UP_NEW_TITLE").format({"name": UIKit.tr_key(Player.title_key(cfg, _to))})
		name_label.add_theme_color_override("font_color", UITheme.PRIMARY)
	UIKit.text(col, "LVL_UP_REWARD", "CaptionLabel").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prizes = GridContainer.new()
	_prizes.columns = 2
	_prizes.add_theme_constant_override("h_separation", 10)
	_prizes.add_theme_constant_override("v_separation", 10)
	col.add_child(_prizes)
	_line(_prizes, "cash", "+" + NumberFormat.money(float(r["cash"])))
	_line(_prizes, "perk", UIKit.tr_key("LVL_UP_POINTS").format({"n": int(r["points"])}))
	if int(r["tokens"]) > 0:
		_line(_prizes, "token", UIKit.tr_key("LVL_UP_TOKENS").format({"n": int(r["tokens"])}))
	var bonus := float(cfg.emp("levels")["reward"]["bonus_revenue"]) * (_to - _from)
	_line(_prizes, "income", UIKit.tr_key("LVL_UP_BONUS").format({"v": BonusText.text("revenue", bonus)}))
	if not r["features"].is_empty():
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
	var mark := UIKit.hbox(col, 10)
	mark.add_child(Avatar.new(0, "manager", 62))
	var line := UIKit.text(mark, UIKit.tr_key("LVL_UP_MARK_%d" % (_to % 4)).format({"name": Profile.name_of(GameManager.state)}), "CaptionLabel")
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ok_button = UIKit.button(col, "LVL_UP_OK", close, "BuyButton", 88)


## A prize on its own coloured plaque.
func _line(parent: Control, icon: String, t: String) -> void:
	var p := GameCard.new("glass", Color(IconTile.TINTS.get(icon, IconTile.DEFAULT)), 8.0)
	parent.add_child(p)
	var h := UIKit.hbox(p, 8)
	h.add_child(UIFx.icon_rect(icon, 58))
	var l := UIKit.text(h, t, "")
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.add_theme_font_override("font", UITheme.font(900))


func _ready() -> void:
	UIFx.fade_in(self, 0.2)
	_card.pivot_offset = Vector2(310, 420)
	_card.scale = Vector2.ONE * 0.6
	create_tween().tween_property(_card, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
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
