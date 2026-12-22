class_name BonusSheet
extends Sheet
## Daily gift and temporary bonuses.

var gift_button: Button
var boost_buttons: Dictionary = {}
var _box: VBoxContainer


func _init() -> void:
	super("BONUS_TITLE", "gift")
	_box = UIKit.vbox(body, 14)
	_build()
	GameManager.boosts_changed.connect(_later)
	tree_exiting.connect(func() -> void: GameManager.boosts_changed.disconnect(_later))


func _later() -> void:
	(func() -> void:
		if is_inside_tree():
			UIKit.clear(_box)
			_build()).call_deferred()


func _build() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	boost_buttons.clear()
	UIKit.text(_box, "GIFT_TITLE", "SectionLabel")
	var col := UIKit.card(_box, "", 12)
	UIKit.text(col, "GIFT_HINT", "CaptionLabel")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	var can := GameManager.can_take_gift()
	var now := Boosts.gift_index(st, cfg)
	for i in Boosts.gifts(cfg).size():
		_gift(grid, i, now, can)
	gift_button = UIKit.button(col, "GIFT_TAKE" if can else "GIFT_TOMORROW", func() -> void: GameManager.take_gift(), "AccentButton", 80)
	gift_button.disabled = not can

	var h := UIKit.hbox(_box)
	UIKit.text(h, "BOOST_TITLE", "SectionLabel")
	h.add_child(UIFx.icon_rect("token", 36))
	h.add_child(UIFx.label(str(int(st.player["tokens"])), "SectionLabel"))
	UIKit.text(_box, "BOOST_HINT", "CaptionLabel")
	for d in Boosts.all(cfg):
		if d.has("feature") and not LockInfo.is_open(d["feature"]):
			continue
		var c := UIKit.card(_box)
		var head := UIKit.head(c, d["icon"], d["name_key"], UIKit.tr_key(d["desc_key"]).format({"v": BonusText.amount(d["stat"], float(d["value"])), "m": int(d["seconds"]) / 60}))
		var id: String = d["id"]
		var b := UIKit.side_button(head["row"], str(int(d["tokens"])), func() -> void: GameManager.buy_boost(id), "AccentButton", 130)
		b.icon = UIFx.icon("token")
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 40)
		b.disabled = Boosts.check_buy(st, cfg, id) != Boosts.R_OK
		boost_buttons[id] = b
		if Boosts.left(st, id) > 0.0:
			var l := UIKit.text(c, "", "")
			l.add_theme_color_override("font_color", UITheme.SUCCESS)
			var show := func() -> void: l.text = UIKit.tr_key("BOOST_LEFT").format({"t": clock_text(Boosts.left(GameManager.state, id))})
			show.call()
			var t := Timer.new()
			t.wait_time = 0.5
			t.autostart = true
			t.timeout.connect(show)
			c.add_child(t)


func _gift(grid: Control, i: int, now: int, can: bool) -> void:
	var today := i == now
	var got := i < now
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := UITheme._flat(Color("#FFE4BC") if today and can else UITheme.CARD_ALT, 18)
	sb.border_color = UITheme.ACCENT if today and can else UITheme.LINE
	sb.set_border_width_all(3)
	sb.set_content_margin_all(8)
	cell.add_theme_stylebox_override("panel", sb)
	grid.add_child(cell)
	var c := UIKit.vbox(cell, 2)
	var r := Boosts.gift_reward(GameManager.state, GameManager.config, i)
	var icon := "coins"
	var text := NumberFormat.money_short(r["cash"])
	if r["boost"] != "":
		icon = Boosts.get_def(GameManager.config, r["boost"])["icon"]
		text = UIKit.tr_key("GIFT_BOOST")
	elif r["tokens"] > 0:
		icon = "token"
		text += " +%d" % r["tokens"]
	elif r["cash"] <= 0.0:
		icon = "xp"
		text = UIKit.tr_key("REWARD_XP").format({"n": int(r["xp"])})
	for t in [UIKit.tr_key("GIFT_DAY").format({"n": i + 1}), "", text]:
		if t == "":
			var pic := UIFx.icon_rect("check" if got else icon, 56)
			pic.modulate.a = 1.0 if today or got else 0.7
			c.add_child(pic)
		else:
			var l := UIFx.label(t, "CaptionLabel")
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.add_theme_font_size_override("font_size", UITheme.FS_NAV)
			c.add_child(l)


static func clock_text(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]
