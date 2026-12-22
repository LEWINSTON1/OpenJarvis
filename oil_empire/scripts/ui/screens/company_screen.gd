class_name CompanyScreen
extends Control
## Stage 5+: Reputation and the prestige ("sell the company") card, then the
## research tree. The prestige button always asks for confirmation and the
## dialog lists exactly what is reset and what is kept.

var reputation_label: Label
var reputation_info: Label
var prestige_info: Label
var prestige_button: Button
var research_box: VBoxContainer
## research id -> {card, name, desc, status, bar, button}
var research_rows: Dictionary = {}
var confirm_dialog: ConfirmDialog
const PAGES: Array = [["enterprises", "COMPANY_TAB_ALL"], ["staff", "COMPANY_TAB_STAFF"], ["skills", "COMPANY_TAB_SKILLS"],
	["market", "COMPANY_TAB_DEALS"], ["brand", "COMPANY_TAB_BRAND"], ["lab", "COMPANY_TAB_LAB"]]
var page := "enterprises"
var pages: Dictionary = {}
var page_buttons: Dictionary = {}
var lock_box: VBoxContainer
var rush_button: Button
var research_lock: VBoxContainer

signal dialog_requested(dialog: Control)


## The 3D world seen from this screen's location.
var world_view: WorldWindow

func _init() -> void:
	name = "Company"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := TouchScroll.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 24)
	pad.add_theme_constant_override("margin_bottom", 24)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	scroll.add_child(body)
	world_view = WorldWindow.new("company")
	world_view.custom_minimum_size = Vector2(0, 340)
	body.add_child(world_view)
	body.add_child(pad)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	pad.add_child(col)
	col.add_child(UIFx.label("COMPANY_TITLE", "TitleLabel"))
	page_buttons = UIKit.chips(col, PAGES, page, show_page)
	pages = {"enterprises": EnterprisesPage.new(), "staff": StaffPage.new(), "skills": SkillsPage.new(),
		"market": MarketPage.new(), "brand": BrandPage.new(), "lab": VBoxContainer.new()}
	for id in pages:
		col.add_child(pages[id])
	lock_box = UIKit.vbox(col, 0)
	var lab: VBoxContainer = pages["lab"]
	lab.add_theme_constant_override("separation", 14)
	lab.add_child(_build_prestige())
	lab.add_child(UIFx.label("RESEARCH_TITLE", "SectionLabel"))
	lab.add_child(UIFx.label("RESEARCH_HINT", "CaptionLabel", true))
	rush_button = UIKit.button(lab, "RESEARCH_RUSH", func() -> void: GameManager.rush_research(), "GhostButton", 64)
	research_lock = UIKit.vbox(lab, 0)
	research_box = VBoxContainer.new()
	research_box.add_theme_constant_override("separation", 10)
	pages["lab"].add_child(research_box)


func _build_prestige() -> PanelContainer:
	var card := PanelContainer.new()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	head.add_child(UIFx.icon_rect("star", 60))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	reputation_label = UIFx.label("", "SectionLabel")
	titles.add_child(reputation_label)
	reputation_info = UIFx.label("", "CaptionLabel", true)
	titles.add_child(reputation_info)
	col.add_child(HSeparator.new())
	col.add_child(UIFx.label("PRESTIGE_TITLE", "SectionLabel"))
	prestige_info = UIFx.label("", "CaptionLabel", true)
	col.add_child(prestige_info)
	prestige_button = UIFx.button("", "DangerButton")
	prestige_button.custom_minimum_size = Vector2(0, 76)
	prestige_button.pressed.connect(_ask_prestige)
	col.add_child(prestige_button)
	return card


func show_page(id: String) -> void:
	page = id
	refresh()


func _show_pages() -> void:
	var locked := page == "staff" and not LockInfo.is_open("staff")
	for id in pages:
		pages[id].visible = id == page and not locked
		page_buttons[id].theme_type_variation = "ChipActive" if id == page else "Chip"
	UIKit.clear(lock_box)
	if locked:
		LockInfo.card(lock_box, "staff")
	UIKit.clear(research_lock)
	if not LockInfo.is_open("research"):
		LockInfo.card(research_lock, "research")
	rush_button.visible = not Research.current(GameManager.state).is_empty()
	rush_button.disabled = int(GameManager.state.player["tokens"]) < 1


var _shown_key := ""


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	visibility_changed.connect(refresh)
	GameManager.game_started.connect(_rebuild)
	GameManager.stage_unlocked.connect(func(_n: int) -> void: _rebuild())
	GameManager.research_started.connect(func(_id: String) -> void: refresh())
	GameManager.research_completed.connect(func(_id: String) -> void: refresh())
	_rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_rebuild()


func _rebuild() -> void:
	for c in research_box.get_children():
		c.queue_free()
	research_rows.clear()
	for def in GameManager.config.research:
		var card := PanelContainer.new()
		research_box.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)
		row.add_child(UIFx.icon_rect("research", 44))
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", 2)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		var n := UIFx.label(def["name_key"], "SectionLabel", true)
		texts.add_child(n)
		var d := UIFx.label(def["desc_key"], "CaptionLabel", true)
		texts.add_child(d)
		var status := UIFx.label("", "CaptionLabel", true)
		texts.add_child(status)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 8)
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.0
		texts.add_child(bar)
		var b := UIFx.button("", "AccentButton")
		b.custom_minimum_size = Vector2(160, 72)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var id: String = def["id"]
		b.pressed.connect(func() -> void: GameManager.start_research(id))
		row.add_child(b)
		research_rows[id] = {"card": card, "status": status, "bar": bar, "button": b}
	refresh()


func refresh() -> void:
	if not is_node_ready() or not visible:
		return
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var key := "%s|%d|%d|%s|%d|%s" % [page, Player.level(st), st.stage, Research.current(st), int(st.player["tokens"]), TranslationServer.get_locale()]
	if key != _shown_key:
		_shown_key = key
		_show_pages()
	var per_point := cfg.sub("prestige", "bonus_per_point")
	reputation_label.text = tr("COMPANY_REPUTATION").format({"points": int(st.reputation)})
	reputation_info.text = tr("COMPANY_REPUTATION_BONUS").format({
		"pct": "%.0f" % (Prestige.revenue_bonus(st, cfg) * 100.0), "n": int(st.stat("prestiges"))})
	var points := Prestige.pending_points(st, cfg)
	if Progression.has_feature(st, cfg, "prestige"):
		prestige_info.text = tr("PRESTIGE_GAIN").format({"points": points, "pct": "%.0f" % (points * per_point * 100.0),
			"revenue": NumberFormat.money_short(Prestige.run_revenue(st))})
		prestige_button.visible = true
		prestige_button.text = tr("PRESTIGE_BUTTON").format({"points": points})
		prestige_button.disabled = Prestige.check(st, cfg) != Prestige.R_OK
	else:
		prestige_info.text = tr("PRESTIGE_LOCKED")
		prestige_button.visible = false
	for def in cfg.research:
		var id: String = def["id"]
		var r: Dictionary = research_rows.get(id, {})
		if r.is_empty():
			continue
		var running := Research.current(st) == id
		r["bar"].visible = running
		if Research.is_done(st, id):
			r["status"].text = tr("RESEARCH_DONE")
			r["status"].add_theme_color_override("font_color", UITheme.SUCCESS)
			r["button"].text = tr("RESEARCH_DONE")
			r["button"].disabled = true
			continue
		r["status"].remove_theme_color_override("font_color")
		var reason := Research.check_start(st, cfg, id)
		if running:
			r["bar"].value = Research.progress(st, cfg)
			r["status"].text = tr("RESEARCH_IN_PROGRESS").format({"time": NumberFormat.duration(float(st.research["left_s"]))})
		elif reason == Research.R_STAGE:
			r["status"].text = tr("RESEARCH_NEEDS_STAGE").format({"n": int(def["stage"])})
		elif reason == Research.R_REQUIRES:
			var names: Array[String] = []
			for q in def.get("requires", []):
				if not Research.is_done(st, str(q)):
					names.append(tr(cfg.get_research(str(q)).get("name_key", "")))
			r["status"].text = tr("RESEARCH_REQUIRES").format({"names": ", ".join(names)})
			r["status"].add_theme_color_override("font_color", UITheme.DANGER)
		else:
			r["status"].text = tr("RESEARCH_TIME").format({"time": NumberFormat.duration(float(def["time_s"]))})
		r["button"].text = NumberFormat.money_short(float(def["cost"]))
		r["button"].disabled = reason != Research.R_OK


func _ask_prestige() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var points := Prestige.pending_points(st, cfg)
	var body := tr("PRESTIGE_CONFIRM_BODY").format({"points": points,
		"pct": "%.0f" % (points * cfg.sub("prestige", "bonus_per_point") * 100.0)})
	confirm_dialog = ConfirmDialog.new("PRESTIGE_CONFIRM_TITLE", body, "PRESTIGE_CONFIRM_OK")
	confirm_dialog.confirmed.connect(func() -> void: GameManager.activate_prestige())
	# The main scene shows dialogs above the navigation bar.
	dialog_requested.emit(confirm_dialog)
