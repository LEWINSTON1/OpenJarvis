class_name StaffCards
extends RefCounted
## Cards of employees and vacancies, used by the staff page and the cafe.

## Every person in a role, then a vacancy with candidates when a place is
## free. `page` is the LiveBox the cards live in.
static func role_cards(page: LiveBox, role: String) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	for p in Personnel.in_role(st, role):
		person(page, p)
	if Personnel.in_role(st, role).size() < Personnel.places(st, cfg, role):
		vacancy(page, role)


static func _effects(p: Dictionary) -> String:
	var out: Array[String] = []
	for e in Personnel.role_def(GameManager.config, p["role"]).get("effects", []):
		out.append(BonusText.text(e["stat"], Personnel.effect_value(p, e)))
	return " · ".join(out)


static func person(page: LiveBox, p: Dictionary) -> void:
	var cfg: GameConfig = GameManager.config
	var id: String = p["id"]
	var is_mark := id == Personnel.MARK
	# A staff pass: a coloured strip with the portrait and the job, then paper.
	var color := role_color(p["role"])
	var pass_card := GameCard.new("paper", color, 0.0)
	page.add_child(pass_card)
	var whole := UIKit.vbox(pass_card, 0)
	var strip := GameCard.new("tint", color, 10.0)
	whole.add_child(strip)
	var col := UIKit.vbox(_padded(whole), 8)
	var h := UIKit.hbox(strip, 14)
	h.add_child(Avatar.new(int(p["name"]), p["role"], 116))
	var texts := UIKit.vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(texts, "%s · %s" % [UIKit.tr_key("STAFF_NAME_%d" % int(p["name"])), UIKit.tr_key("UPG_LEVEL").format({"level": int(p["level"])})], "SectionLabel")
	UIKit.text(texts, "ROLE_" + str(p["role"]).to_upper(), "CaptionLabel")
	for l in texts.get_children():
		l.add_theme_color_override("font_color", Color.WHITE)
		l.add_theme_color_override("font_outline_color", color.darkened(0.5))
		l.add_theme_constant_override("outline_size", 8)
	UIKit.text(col, _effects(p), "SectionLabel").add_theme_color_override("font_color", UITheme.SUCCESS)
	var info := UIKit.text(col, "", "CaptionLabel")
	var bar := UIKit.bar(col, 16)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.VIOLET))
	var row := UIKit.hbox(col)
	var maxed := int(p["level"]) >= int(cfg.emp("staff")["max_level"])
	var train := UIKit.button(row, UIKit.tr_key("UPG_MAX") if maxed else UIKit.tr_key("STAFF_TRAIN").format({"cost": NumberFormat.money_short(Personnel.train_cost(cfg, p))}),
		func() -> void: GameManager.train_staff(id), "BuyButton")
	train.name = "Train_" + id
	var token := UIKit.button(row, "STAFF_TRAIN_TOKEN", func() -> void: GameManager.train_staff(id, true), "VioletButton")
	token.visible = not maxed
	if not is_mark:
		var fire := UIKit.button(row, "STAFF_DISMISS", func() -> void:
			var d := ConfirmDialog.new(UIKit.tr_key("STAFF_DISMISS_TITLE").format({"name": UIKit.tr_key("STAFF_NAME_%d" % int(p["name"]))}),
				"STAFF_DISMISS_BODY", "STAFF_DISMISS")
			d.confirmed.connect(func() -> void: GameManager.dismiss_staff(id))
			UINav.open(d), "DangerButton")
		fire.add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
	for b in [train, token]:
		b.add_theme_font_size_override("font_size", UITheme.FS_CAPTION)
	page.live(func() -> void:
		var parts: Array[String] = [UIKit.tr_key("STAFF_FREE") if is_mark else UIKit.tr_key("STAFF_SALARY").format({"v": NumberFormat.money(Personnel.salary(cfg, p))}),
			UIKit.tr_key("STAFF_TALENT").format({"pct": roundi(float(p["talent"]) * 100.0)})]
		var left := Personnel.xp_needed(cfg, p) - float(p["xp"])
		if not p["paid"]:
			parts.append(UIKit.tr_key("STAFF_UNPAID"))
		elif left > 0.0 and not maxed:
			parts.append(UIKit.tr_key("STAFF_NEXT_AT").format({"n": ceili(left)}))
		info.text = " · ".join(parts)
		info.add_theme_color_override("font_color", UITheme.INK_SOFT if p["paid"] else UITheme.DANGER)
		bar.value = clampf(float(p["xp"]) / Personnel.xp_needed(cfg, p), 0.0, 1.0)
		train.disabled = Personnel.check_train(GameManager.state, cfg, id, false) != Personnel.R_OK
		token.disabled = Personnel.check_train(GameManager.state, cfg, id, true) != Personnel.R_OK)


const ROLE_COLOR := {"manager": Color("#FF9226"), "engineer": Color("#2F8DFF"), "accountant": Color("#22A35A"), "logistician": Color("#19A79F"),
	"region_manager": Color("#8B5CF6"), "director": Color("#E0527A"), "barista": Color("#A5663A"), "cashier": Color("#22A35A"), "cook": Color("#EE7A3C"), "admin": Color("#5A78C8")}


static func role_color(role: String) -> Color:
	return ROLE_COLOR.get(role, UITheme.SKY)


static func _padded(parent: Node) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	parent.add_child(m)
	return m


static func vacancy(page: LiveBox, role: String) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var d := Personnel.role_def(cfg, role)
	var card := GameCard.new("glass", role_color(role).darkened(0.35), 14.0)
	page.add_child(card)
	var col := UIKit.vbox(card, 10)
	UIKit.head(col, d["icon"], "%s: %s" % [UIKit.tr_key("STAFF_VACANCY"), UIKit.tr_key("ROLE_" + role.to_upper())],
		UIKit.tr_key("STAFF_PLACES").format({"n": Personnel.in_role(st, role).size(), "max": Personnel.places(st, cfg, role)}), 44)
	var list := Personnel.candidates(st, cfg, role)
	for i in list.size():
		var p := list[i]
		var h := UIKit.hbox(col, 12)
		h.add_child(Avatar.new(int(p["name"]), role, 84))
		var texts := UIKit.vbox(h, 0)
		UIKit.text(texts, "%s · %s" % [UIKit.tr_key("STAFF_NAME_%d" % int(p["name"])), UIKit.tr_key("STAFF_TALENT").format({"pct": roundi(float(p["talent"]) * 100.0)})], "")
		UIKit.text(texts, _effects(p) + "\n" + UIKit.tr_key("STAFF_SALARY").format({"v": NumberFormat.money(Personnel.salary(cfg, p))}), "CaptionLabel")
		var b := UIKit.side_button(h, UIKit.tr_key("STAFF_HIRE").format({"cost": NumberFormat.money_short(Personnel.hire_cost(cfg, p))}),
			func() -> void: GameManager.hire_staff(role, i), "BuyButton", 170)
		b.name = "Hire_%s_%d" % [role, i]
		page.live(func() -> void: b.disabled = Personnel.check_hire(GameManager.state, cfg, role, i) != Personnel.R_OK)
	UIKit.button(col, "STAFF_OTHERS", func() -> void: GameManager.other_candidates(role), "GhostButton", 56)
