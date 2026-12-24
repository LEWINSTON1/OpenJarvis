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
## The research tree: directions as chips, one direction drawn at a time and
## the card of the chosen project below it.
var branch := ""
var project := ""
var tree: TechTree
var _tree_box: VBoxContainer
## research id -> {card, name, desc, status, bar, button}
var research_rows: Dictionary = {}
## Shown only when a rewarded video is really available.
var video_button: Button
var confirm_dialog: ConfirmDialog
## Each page has its own colour: [id, icon, name, colour].
const PAGES: Array = [["enterprises", "company", "COMPANY_TAB_ALL", Color("#FFA51F")], ["staff", "staff", "COMPANY_TAB_STAFF", Color("#19BDB9")],
	["skills", "perk", "COMPANY_TAB_SKILLS", Color("#8B5CF6")], ["market", "handshake", "COMPANY_TAB_DEALS", Color("#EE5440")],
	["brand", "star", "COMPANY_TAB_BRAND", Color("#F2517E")], ["lab", "research", "COMPANY_TAB_LAB", Color("#2F8DFF")]]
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
	page_buttons = UIKit.tabs(col, PAGES, page, show_page)
	pages = {"enterprises": EnterprisesPage.new(), "staff": StaffPage.new(), "skills": SkillsPage.new(),
		"market": MarketPage.new(), "brand": BrandPage.new(), "lab": VBoxContainer.new()}
	for id in pages:
		col.add_child(pages[id])
	lock_box = UIKit.vbox(col, 0)
	var lab: VBoxContainer = pages["lab"]
	lab.add_theme_constant_override("separation", 14)
	UIKit.section(lab, "RESEARCH_TITLE", "research", UITheme.SKY)
	lab.add_child(UIFx.label("RESEARCH_HINT", "CaptionLabel", true))
	rush_button = UIKit.button(lab, "RESEARCH_RUSH", func() -> void: GameManager.rush_research(), "VioletButton", 72)
	video_button = UIKit.button(lab, "AD_RESEARCH", func() -> void: GameManager.watch_ad("research_skip"), "GoldButton", 72)
	video_button.icon = UIFx.icon("video")
	research_lock = UIKit.vbox(lab, 0)
	_tree_box = UIKit.vbox(lab, 10)
	research_box = VBoxContainer.new()
	research_box.add_theme_constant_override("separation", 10)
	pages["lab"].add_child(research_box)
	lab.add_child(_build_prestige())


func _build_prestige() -> PanelContainer:
	var card := GameCard.new("glass", Color("#7A4BD0"))
	var col := UIKit.vbox(card, 10)
	var h := UIKit.art_head(col, "", UITheme.GOLD, "", " ", 120, "star")
	reputation_label = h["title"]
	reputation_info = h["caption"]
	var sep := HSeparator.new()
	sep.modulate = Color(1, 1, 1, 0.35)
	col.add_child(sep)
	UIKit.text(col, "PRESTIGE_TITLE", "SectionLabel")
	prestige_info = UIKit.text(col, "", "CaptionLabel")
	prestige_button = UIKit.button(col, "", _ask_prestige, "GoldButton", 84)
	return card


func show_page(id: String) -> void:
	page = id
	refresh()


func _show_pages() -> void:
	var locked := page == "staff" and not LockInfo.is_open("staff")
	for id in pages:
		pages[id].visible = id == page and not locked
		page_buttons[id].active = id == page
	UIKit.clear(lock_box)
	if locked:
		LockInfo.card(lock_box, "staff")
	UIKit.clear(research_lock)
	if not LockInfo.is_open("research"):
		LockInfo.card(research_lock, "research")
	rush_button.visible = not Research.current(GameManager.state).is_empty()
	video_button.visible = GameManager.can_watch("research_skip")
	rush_button.disabled = int(GameManager.state.player["tokens"]) < 1


## Draws the chosen direction and selects a project: the running one, the
## first that can start, or the first.
func show_branch(id: String) -> void:
	branch = id
	var list: Array = GameManager.config.research.filter(func(r: Dictionary) -> bool: return r["branch"] == id)
	project = str(list[0]["id"]) if not list.is_empty() else ""
	for want in [[Research.R_OK, Research.R_NO_CASH], [Research.R_BUSY], [Research.R_STAGE]]:
		var hit := list.filter(func(r: Dictionary) -> bool: return Research.check_start(GameManager.state, GameManager.config, r["id"]) in want)
		if not hit.is_empty():
			project = hit[0]["id"]
			break
	var running := Research.current(GameManager.state)
	if list.any(func(r: Dictionary) -> bool: return r["id"] == running):
		project = running
	UIKit.clear(_tree_box)
	var options: Array = TechTree.branches(GameManager.config).map(func(b: Dictionary) -> Array:
		return [b["id"], b["icon"], "BRANCH_" + str(b["id"]).to_upper(), Color(b["color"])])
	UIKit.tabs(_tree_box, options, id, func(v: String) -> void: show_branch.call_deferred(v))
	tree = TechTree.new(id)
	var board := GameCard.new("glass", tree.color().darkened(0.35), 12.0)
	_tree_box.add_child(board)
	board.add_child(tree)
	tree.picked.connect(func(v: String) -> void:
		project = v
		refresh())
	refresh()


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
	UIKit.clear(research_box)
	research_rows.clear()
	for def in GameManager.config.research:
		var id: String = def["id"]
		var card := GameCard.new("glass", UITheme.SKY.darkened(0.25), 14.0)
		research_box.add_child(card)
		var col := UIKit.vbox(card, 10)
		var h := UIKit.art_head(col, "", UITheme.SKY, def["name_key"], def["desc_key"], 96, "research")
		var foot := UIKit.hbox(col, 12)
		var texts := UIKit.vbox(foot, 6)
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var status := UIKit.text(texts, "", "CaptionLabel")
		var bar := UIKit.bar(texts, 18)
		bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.TURQUOISE))
		var b := UIKit.side_button(foot, "", func() -> void: GameManager.start_research(id), "BuyButton", 170)
		b.custom_minimum_size.y = 70
		h["art"].set_state("", false)
		research_rows[id] = {"card": card, "art": h["art"], "status": status, "bar": bar, "button": b}
	show_branch(branch if branch != "" else "fuel")


func refresh() -> void:
	if not is_node_ready() or not visible:
		return
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var key := "%s|%d|%d|%s|%d|%s" % [page, Player.level(st), st.stage, Research.current(st), int(st.player["tokens"]), TranslationServer.get_locale()]
	if key != _shown_key:
		_shown_key = key
		_show_pages()
	if tree != null and is_instance_valid(tree) and page == "lab":
		if tree.selected != project:
			tree.selected = project
		tree.refresh()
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
		r["card"].visible = id == project
		var running := Research.current(st) == id
		r["bar"].visible = running
		r["art"].set_state("", Research.check_start(st, cfg, id) in [Research.R_STAGE, Research.R_REQUIRES])
		if Research.is_done(st, id):
			r["status"].text = tr("RESEARCH_DONE")
			r["status"].add_theme_color_override("font_color", Color("#6BF0A5"))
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
			r["status"].add_theme_color_override("font_color", Color("#FFB0A3"))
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
