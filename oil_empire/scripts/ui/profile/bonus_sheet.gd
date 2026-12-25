class_name BonusSheet
extends Sheet
## Daily gift and temporary bonuses.

var gift_button: Button
var boost_buttons: Dictionary = {}
var offer_buttons: Dictionary = {}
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
	UIKit.section(_box, "GIFT_TITLE", "gift", UITheme.VIOLET)
	var chest := GameCard.new("glass", Color("#6B46D6"), 14.0)
	_box.add_child(chest)
	var col := UIKit.vbox(chest, 12)
	UIKit.text(col, "GIFT_HINT", "CaptionLabel")
	_streak(col)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	var can := GameManager.can_take_gift()
	var now := Boosts.gift_index(st, cfg)
	for i in Boosts.gifts(cfg).size():
		_gift(grid, i, now, can)
	gift_button = UIKit.button(col, "GIFT_TAKE" if can else "GIFT_TOMORROW", func() -> void: GameManager.take_gift(), "GoldButton", 92)
	gift_button.disabled = not can

	_offers()
	var h := UIKit.hbox(_box)
	UIKit.text(h, "BOOST_TITLE", "SectionLabel")
	h.add_child(UIFx.icon_rect("token", 36))
	h.add_child(UIFx.label(str(int(st.player["tokens"])), "SectionLabel"))
	UIKit.text(_box, "BOOST_HINT", "CaptionLabel")
	if GameManager.can_watch("boost_sales"):
		UIKit.button(_box, "AD_BOOST", func() -> void: GameManager.watch_ad("boost_sales"), "GoldButton", 84).icon = UIFx.icon("video")
	for d in Boosts.all(cfg):
		if d.has("feature") and not LockInfo.is_open(d["feature"]):
			continue
		var card := GameCard.new("paper", Color(IconTile.TINTS.get(d["icon"], "#3B4FC4")), 13.0)
		_box.add_child(card)
		var c := UIKit.vbox(card, 8)
		var head := UIKit.head(c, d["icon"], d["name_key"], UIKit.tr_key(d["desc_key"]).format({"v": BonusText.amount(d["stat"], float(d["value"])), "m": int(d["seconds"]) / 60}), 72)
		var id: String = d["id"]
		var b := UIKit.side_button(head["row"], str(int(d["tokens"])), func() -> void: GameManager.buy_boost(id), "VioletButton", 130)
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


## Days in a row on a line, with golden barrels waiting at the marks.
func _streak(col: Control) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var marks: Array = cfg.emp("boosts").get("streak", {}).get("marks", [])
	var n := Boosts.streak_on(st, GameManager.today())
	if GameManager.can_take_gift():
		n -= 1
	UIKit.text(col, tr("STREAK_TITLE").format({"n": n}), "SectionLabel").add_theme_color_override("font_color", UITheme.GOLD)
	UIKit.text(col, tr("STREAK_HINT").format({"v": "+%d%%" % roundi(Boosts.streak_bonus(cfg, maxi(1, n)) * 100.0), "b": int(st.boosts["best_streak"])}), "CaptionLabel")
	var row := UIKit.hbox(col, 8)
	var from := 0
	for m in marks:
		var cell := UIKit.vbox(row, 2)
		var to := int(m["day"])
		var b := UIKit.bar(cell, 16)
		b.value = clampf(float(n - from) / float(to - from), 0.0, 1.0)
		b.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
		from = to
		var h := UIKit.hbox(cell, 3)
		h.alignment = BoxContainer.ALIGNMENT_END
		h.add_child(UIFx.icon_rect("check" if n >= to else "token", 30))
		h.add_child(UIFx.label(("" if n >= to else "%d · " % int(m["tokens"])) + tr("STREAK_MARK").format({"n": to}), "CaptionLabel"))


func _offers() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	offer_buttons.clear()
	var today: int = GameManager.today()
	UIKit.section(_box, "OFFERS_TITLE", "handshake", UITheme.ACCENT)
	UIKit.text(_box, "OFFERS_HINT", "CaptionLabel")
	for o in Offers.todays(cfg, today):
		var id: String = o["id"]
		var card := GameCard.new("paper", Color(IconTile.TINTS.get(o["icon"], "#E0702A")), 13.0)
		_box.add_child(card)
		var key := "OFFER_DAY_" + id.to_upper()
		var head := UIKit.head(card, o["icon"], key, UIKit.tr_key(key + "_DESC").format({"v": "%d%%" % roundi(float(o.get("discount", 0.0)) * 100.0), "n": int(o.get("xp", o.get("rep", 0)))}), 66)
		var taken := Offers.is_taken(st, id, today)
		var b := UIKit.side_button(head["row"], "OFFER_TAKEN" if taken else NumberFormat.money_short(Offers.cost(st, cfg, o)), func() -> void: GameManager.take_offer(id), "BuyButton", 150)
		b.disabled = Offers.check(st, cfg, id, today) != Offers.R_OK
		offer_buttons[id] = b


func _gift(grid: Control, i: int, now: int, can: bool) -> void:
	var today := i == now
	var got := i < now
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var c0 := UITheme.GOLD if today and can else (UITheme.GREEN if got else Color("#5A4BB0"))
	var sb := UISkin.own(UISkin.box(c0.lightened(0.18), c0.darkened(0.12), {"radius": 18, "lip": 6, "lip_color": c0.darkened(0.5), "rim": Color.WHITE if today and can else c0.lightened(0.4), "rim_w": 4.0 if today and can else 2.0, "margin": 8}))
	cell.theme = UITheme.dark_labels()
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
			var pic := UIFx.icon_rect("check" if got else icon, 70)
			pic.modulate.a = 1.0 if today or got else 0.7
			c.add_child(pic)
		else:
			var l := UIFx.label(t, "CaptionLabel")
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.add_theme_font_size_override("font_size", UITheme.FS_NAV)
			l.add_theme_color_override("font_color", Color.WHITE)
			l.add_theme_color_override("font_outline_color", c0.darkened(0.6))
			l.add_theme_constant_override("outline_size", 7)
			c.add_child(l)


static func clock_text(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]
