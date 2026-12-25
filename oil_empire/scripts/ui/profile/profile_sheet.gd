class_name ProfileSheet
extends Sheet
## The player's own page: portrait, level, career and statistics.

var edit_button: Button
var name_label: Label
var stat_values: Dictionary = {}


func _init() -> void:
	super("PROFILE_TITLE", "profile", Color("#4B5FE0"))
	var hero := GameCard.new("glass", Color("#3B5FC9"), 20.0)
	hero.add_theme_stylebox_override("panel", UISkin.box(Color("#4F7FE8"), Color("#1B3272"), {"radius": 30, "lip": 9, "rim": UITheme.GOLD, "rim_w": 5.0, "margin": 20, "shadow": 1.0, "lip_color": Color("#A86A00")}))
	body.add_child(hero)
	hero.draw.connect(func() -> void:  # quiet drops of oil in the background
		for i in 7:
			hero.draw_circle(Vector2(hero.size.x * (0.42 + 0.1 * i), 26 + 52 * (i % 3)), 12 + 7 * (i % 3), Color(1, 1, 1, 0.09)))
	var hc := UIKit.vbox(hero, 12)
	var row := UIKit.hbox(hc, 20)
	row.add_child(Portrait.of_player(190, false))
	var texts := UIKit.vbox(row, 4)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label = UIKit.text(texts, "", "TitleLabel", false)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var title := UIKit.text(texts, "", "SectionLabel")
	var level := UIKit.text(texts, "", "")
	for l in [name_label, title, level]:
		l.add_theme_color_override("font_color", Color.WHITE)
	edit_button = UIKit.button(texts, "PROFILE_EDIT", func() -> void: UINav.open(ProfileEditSheet.new()), "AccentButton", 64)
	edit_button.icon = UIFx.icon("edit")
	edit_button.expand_icon = true
	edit_button.add_theme_constant_override("icon_max_width", 34)
	edit_button.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	var xp_bar := UIKit.bar(hc, 26)
	xp_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.VIOLET))
	var xp := UIKit.text(hc, "", "CaptionLabel")
	xp.add_theme_color_override("font_color", Color.WHITE)
	xp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var links := UIKit.hbox(body, 10)
	for l in [["LVLS_TITLE", "level", func() -> void: UINav.open(LevelSheet.new())], ["FIN_TITLE", "report", func() -> void: UINav.open(FinanceSheet.new())],
			["LOG_TITLE", "history", func() -> void: UINav.open(HistorySheet.new())]]:
		var b := UIKit.button(links, l[0], l[2], {"level": "VioletButton", "report": "BuyButton"}.get(l[1], "GhostButton"), 132)
		b.icon = UIFx.icon(l[1])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 66)

	for group in [["PROFILE_MONEY", [["balance", "cash"], ["earned", "income"], ["worth", "bank"], ["tokens", "token"]]],
			["PROFILE_BUSINESS", [["enterprises", "company"], ["stations", "station"], ["cities", "map"], ["companies", "handshake"], ["upgrades", "upgrade"]]],
			["PROFILE_CAREER", [["achievements", "trophy"], ["tasks", "calendar"], ["served", "car"], ["sold", "fuel"], ["reputation", "star"], ["played", "history"], ["since", "calendar"]]]]:
		UIKit.text(body, group[0], "SectionLabel")
		# Statistics are plaques: a big icon, the number and its name.
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		body.add_child(grid)
		for s in group[1]:
			var plaque := GameCard.new("glass", {"PROFILE_MONEY": Color("#1F7A54"), "PROFILE_BUSINESS": Color("#2E5FA8")}.get(group[0], Color("#6A3FA0")), 10.0)
			grid.add_child(plaque)
			var h := UIKit.hbox(plaque, 10)
			h.add_child(UIFx.icon_rect(s[1], 60))
			var t := UIKit.vbox(h, -2)
			t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var v := UIKit.text(t, "", "SectionLabel", false)
			v.clip_text = true
			v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			UIKit.text(t, "PSTAT_" + str(s[0]).to_upper(), "CaptionLabel").add_theme_font_size_override("font_size", 18)
			stat_values[s[0]] = v
	var fill := func() -> void:
		var st: GameState = GameManager.state
		var cfg: GameConfig = GameManager.config
		var lv := Player.level(st)
		name_label.text = Profile.name_of(st)
		title.text = tr(Player.title_key(cfg, lv))
		level.text = tr("LVL_LABEL").format({"n": lv})
		var p := Player.progress(st, cfg)
		xp_bar.value = p["ratio"]
		xp.text = tr("LVL_MAX") if lv >= Player.max_level(cfg) else tr("LVL_XP").format({"cur": NumberFormat.compact(p["current"]), "need": NumberFormat.compact(p["needed"])})
		var vals := values(st, cfg)
		for k in vals:
			stat_values[k].text = vals[k]
	ready.connect(fill)
	GameManager.profile_changed.connect(fill)
	tree_exiting.connect(func() -> void: GameManager.profile_changed.disconnect(fill))
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(fill)
	add_child(t)


static func values(st: GameState, cfg: GameConfig) -> Dictionary:
	var stations := 1 + st.stations.size()
	for id in st.cities:
		for o in st.cities[id]["objects"]:
			stations += int(o["kind"] == "station")
	return {
		"balance": NumberFormat.money(st.cash), "earned": NumberFormat.money_short(st.stat("lifetime_revenue")),
		"worth": NumberFormat.money_short(Business.capitalization(st, cfg)), "tokens": str(int(st.player["tokens"])),
		"enterprises": str(Business.enterprise_count(st, cfg)), "stations": str(stations), "cities": str(st.cities.size()),
		"companies": NumberFormat.compact(st.stat("companies_bought")), "upgrades": NumberFormat.compact(st.stat("upgrades_bought")),
		"achievements": "%d / %d" % [Missions.earned_count(st, cfg), cfg.achievements.size()],
		"tasks": NumberFormat.compact(st.stat("missions_claimed") + st.stat("daily_claimed")),
		"served": NumberFormat.compact(st.stat("customers_served")), "sold": UIKit.tr_key("UNIT_LITERS").format({"value": NumberFormat.compact(st.stat("liters_sold"))}),
		"reputation": "%d / 100" % roundi(Brand.reputation(st)), "played": NumberFormat.duration(st.play_time_s), "since": date_text(st.created_at_unix),
	}


static func date_text(unix: int) -> String:
	if unix <= 0:
		return "—"
	var d := Time.get_date_dict_from_unix_time(unix + Daily.local_bias_minutes() * 60)
	return "%02d.%02d.%d" % [d["day"], d["month"], d["year"]]
