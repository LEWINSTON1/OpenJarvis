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
	var col := UIKit.card(page, "", 8)
	var h := UIKit.hbox(col, 14)
	h.add_child(Avatar.new(int(p["name"]), p["role"], 88))
	var texts := UIKit.vbox(h, 2)
	UIKit.text(texts, "%s · %s" % [UIKit.tr_key("STAFF_NAME_%d" % int(p["name"])), UIKit.tr_key("UPG_LEVEL").format({"level": int(p["level"])})], "SectionLabel")
	UIKit.text(texts, "ROLE_" + str(p["role"]).to_upper(), "CaptionLabel")
	UIKit.text(texts, _effects(p), "").add_theme_color_override("font_color", UITheme.PRIMARY)
	var info := UIKit.text(col, "", "CaptionLabel")
	var bar := UIKit.bar(col, 8)
	var row := UIKit.hbox(col)
	var maxed := int(p["level"]) >= int(cfg.emp("staff")["max_level"])
	var train := UIKit.button(row, UIKit.tr_key("UPG_MAX") if maxed else UIKit.tr_key("STAFF_TRAIN").format({"cost": NumberFormat.money_short(Personnel.train_cost(cfg, p))}),
		func() -> void: GameManager.train_staff(id))
	train.name = "Train_" + id
	var token := UIKit.button(row, "STAFF_TRAIN_TOKEN", func() -> void: GameManager.train_staff(id, true), "GhostButton")
	token.visible = not maxed
	if not is_mark:
		var fire := UIKit.button(row, "STAFF_DISMISS", func() -> void:
			var d := ConfirmDialog.new(UIKit.tr_key("STAFF_DISMISS_TITLE").format({"name": UIKit.tr_key("STAFF_NAME_%d" % int(p["name"]))}),
				"STAFF_DISMISS_BODY", "STAFF_DISMISS")
			d.confirmed.connect(func() -> void: GameManager.dismiss_staff(id))
			UINav.open(d), "GhostButton")
		fire.add_theme_color_override("font_color", UITheme.DANGER)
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


static func vacancy(page: LiveBox, role: String) -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var d := Personnel.role_def(cfg, role)
	var col := UIKit.card(page, "CardAlt", 10)
	UIKit.head(col, d["icon"], "%s: %s" % [UIKit.tr_key("STAFF_VACANCY"), UIKit.tr_key("ROLE_" + role.to_upper())],
		UIKit.tr_key("STAFF_PLACES").format({"n": Personnel.in_role(st, role).size(), "max": Personnel.places(st, cfg, role)}), 44)
	var list := Personnel.candidates(st, cfg, role)
	for i in list.size():
		var p := list[i]
		var h := UIKit.hbox(col, 12)
		h.add_child(Avatar.new(int(p["name"]), role, 66))
		var texts := UIKit.vbox(h, 0)
		UIKit.text(texts, "%s · %s" % [UIKit.tr_key("STAFF_NAME_%d" % int(p["name"])), UIKit.tr_key("STAFF_TALENT").format({"pct": roundi(float(p["talent"]) * 100.0)})], "")
		UIKit.text(texts, _effects(p) + "\n" + UIKit.tr_key("STAFF_SALARY").format({"v": NumberFormat.money(Personnel.salary(cfg, p))}), "CaptionLabel")
		var b := UIKit.side_button(h, UIKit.tr_key("STAFF_HIRE").format({"cost": NumberFormat.money_short(Personnel.hire_cost(cfg, p))}),
			func() -> void: GameManager.hire_staff(role, i), "AccentButton", 150)
		b.name = "Hire_%s_%d" % [role, i]
		page.live(func() -> void: b.disabled = Personnel.check_hire(GameManager.state, cfg, role, i) != Personnel.R_OK)
	UIKit.button(col, "STAFF_OTHERS", func() -> void: GameManager.other_candidates(role), "GhostButton", 56)
