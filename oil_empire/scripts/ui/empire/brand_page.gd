class_name BrandPage
extends LiveBox
## Company › Brand: reputation and what it is made of, then the company's
## name, logo and colour.

var name_edit: LineEdit
var clean_button: Button
var logo_buttons: Dictionary = {}
var color_buttons: Dictionary = {}
var shape_buttons: Dictionary = {}
var sign_buttons: Dictionary = {}


func _init() -> void:
	super(12)
	rebuild_on = ["brand", "staff"]


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var card := GameCard.new("glass", Color("#B23A66"), 16.0)
	add_child(card)
	var col := UIKit.vbox(card, 8)
	var h := UIKit.hbox(col, 12)
	h.add_child(UIFx.icon_rect("star", 84))
	var t := UIKit.vbox(h, 8)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := UIKit.text(t, "", "SectionLabel")
	var bar := UIKit.bar(t, 24)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
	var hint := UIKit.text(col, "", "CaptionLabel")
	live(func() -> void:
		var st: GameState = GameManager.state
		var m := Brand.modifiers(st, cfg)
		title.text = tr("REP_TITLE").format({"n": roundi(Brand.reputation(st))})
		bar.value = Brand.reputation(st) / 100.0
		hint.text = tr("REP_HINT").format({"c": BonusText.amount("demand", float(m.get("demand", 0.0))),
			"k": BonusText.amount("contract_price", float(m.get("contract_price", 0.0))), "t": roundi(Brand.target(st, cfg))}))
	for k in Brand.parts(GameManager.state, cfg):
		var row := UIKit.hbox(col)
		UIKit.text(row, "REP_" + str(k).to_upper(), "CaptionLabel")
		var b := UIKit.bar(row, 16)
		b.custom_minimum_size.x = 240
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		live(func() -> void:
			var v := float(Brand.parts(GameManager.state, cfg).get(k, 0.0))
			b.value = v
			b.modulate = Color.WHITE if v >= 0.5 else UITheme.DANGER.lightened(0.2))
	if Brand.has_cleaner(GameManager.state):
		UIKit.text(col, "REP_CLEANER", "CaptionLabel")
	else:
		clean_button = UIKit.button(col, "", func() -> void: GameManager.clean_up(), "TealButton")
		live(func() -> void:
			var cost := Brand.clean_cost(GameManager.state, cfg)
			clean_button.text = tr("REP_CLEAN_UP").format({"cost": NumberFormat.money(cost)})
			clean_button.disabled = float(GameManager.state.brand["clean"]) > 0.95 or GameManager.state.cash < cost)
	_look()


func _look() -> void:
	var cfg: GameConfig = GameManager.config
	var b: Dictionary = GameManager.state.brand
	logo_buttons.clear()
	color_buttons.clear()
	shape_buttons.clear()
	sign_buttons.clear()
	# A signboard in the company's colours, then the choices.
	var own := Brand.color(GameManager.state)
	var sign_card := GameCard.new("tint", own, 18.0)
	add_child(sign_card)
	var h := UIKit.hbox(sign_card, 16)
	h.add_child(LogoBadge.own(118))
	var col := UIKit.card(self, "", 12)
	var texts := UIKit.vbox(h, 2)
	UIKit.text(texts, "BRAND_TITLE", "CaptionLabel")
	UIKit.text(texts, b["name"] if b["name"] != "" else tr("GAME_TITLE"), "TitleLabel")
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for l in texts.get_children():
		l.add_theme_color_override("font_color", Color.WHITE)
		l.add_theme_color_override("font_outline_color", own.darkened(0.6))
		l.add_theme_constant_override("outline_size", 10)
	UIKit.text(col, "BRAND_HINT", "CaptionLabel")
	UIKit.text(col, "BRAND_NAME", "SectionLabel")
	name_edit = LineEdit.new()
	name_edit.text = b["name"]
	name_edit.placeholder_text = "GAME_TITLE"
	name_edit.max_length = Brand.NAME_MAX
	name_edit.custom_minimum_size = Vector2(0, 68)
	name_edit.text_submitted.connect(func(t: String) -> void: _apply(t, "", ""))
	name_edit.focus_exited.connect(func() -> void:
		if name_edit.text != GameManager.state.brand["name"]:
			_apply(name_edit.text, "", ""))
	col.add_child(name_edit)
	UIKit.text(col, "BRAND_LOGO", "SectionLabel")
	var logos := _flow(col)
	for l in Brand.data(cfg)["logos"]:
		logo_buttons[l] = _pick(logos, l, Brand.color(GameManager.state), l == b["logo"], func() -> void: _apply("", l, ""))
	var own_sign := Color.html(b["color2"])
	UIKit.text(col, "BRAND_SHAPE", "SectionLabel")
	var forms := _flow(col)
	for f in Brand.data(cfg)["shapes"]:
		shape_buttons[f] = _pick(forms, b["logo"], own, f == b["shape"], func() -> void: GameManager.set_logo(f, b["color2"]), f, own_sign)
	UIKit.text(col, "BRAND_COLOR2", "SectionLabel")
	var signs := _flow(col)
	for c in Brand.data(cfg)["colors"]:
		if c != b["color"]:
			sign_buttons[c] = _pick(signs, b["logo"], own, c == b["color2"], func() -> void: GameManager.set_logo(b["shape"], c), b["shape"], Color.html(c))
	UIKit.text(col, "BRAND_COLOR", "SectionLabel")
	var colors := _flow(col)
	for c in Brand.data(cfg)["colors"]:
		color_buttons[c] = _pick(colors, b["logo"], Color.html(c), c == b["color"], func() -> void: _apply("", "", c))


func _flow(parent: Control) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 10)
	f.add_theme_constant_override("v_separation", 10)
	parent.add_child(f)
	return f


func _pick(parent: Control, logo: String, color: Color, chosen: bool, action: Callable, shape: String = "", sign: Color = Color.WHITE) -> Button:
	var b := UIFx.button("", "ChipActive" if chosen else "Chip")
	b.custom_minimum_size = Vector2(68, 68)
	var badge := LogoBadge.new(logo, color, 50, shape if shape != "" else str(GameManager.state.brand["shape"]), sign)
	badge.position = Vector2(9, 9)
	badge.size = Vector2(50, 50)
	b.add_child(badge)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _apply(company: String, logo: String, hex: String) -> void:
	var b: Dictionary = GameManager.state.brand
	var typed := company if company != "" or (logo == "" and hex == "") else name_edit.text
	GameManager.set_brand(typed, logo if logo != "" else str(b["logo"]), hex if hex != "" else str(b["color"]))
