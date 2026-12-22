class_name StaffPage
extends LiveBox
## Company › Staff: Mark and the company's specialists, and what each does.

var promote_button: Button


func _init() -> void:
	super(12)
	rebuild_on = ["staff"]


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var hint := UIKit.text(self, "", "CaptionLabel")
	var tokens := UIKit.text(self, "", "CaptionLabel")
	live(func() -> void:
		hint.text = tr("STAFF_HINT").format({"v": NumberFormat.money(Personnel.salaries_per_minute(GameManager.state, cfg))})
		tokens.text = tr("TOKENS_LABEL").format({"n": int(GameManager.state.player["tokens"])}) + ". " + tr("TOKENS_HINT"))
	promote_button = null
	for r in Personnel.roles(cfg, "company"):
		if Personnel.places(st, cfg, r["id"]) > 0 or not Personnel.in_role(st, r["id"]).is_empty():
			StaffCards.role_cards(self, r["id"])
			if r["id"] == "manager" and Personnel.find(st, Personnel.MARK).get("role", "") == "manager":
				if Personnel.can_promote_mark(st, cfg):
					promote_button = UIKit.button(self, "STAFF_PROMOTE", func() -> void: GameManager.promote_mark(), "")
				else:
					UIKit.text(self, tr("STAFF_PROMOTE_AT").format({"n": int(cfg.emp("staff")["mark"]["promote_level"])}), "CaptionLabel")
		else:
			var col := UIKit.card(self, "CardAlt", 6)
			var f := cfg.get_feature(r["feature"])
			var h := UIKit.head(col, r["icon"], "ROLE_" + str(r["id"]).to_upper(), tr("LOCK_NEED").format({"n": int(f["level"])}) + " · " + tr(f["name_key"]), 48)
			h["icon"].modulate.a = 0.45
			h["row"].add_child(UIFx.icon_rect("lock", 34))
