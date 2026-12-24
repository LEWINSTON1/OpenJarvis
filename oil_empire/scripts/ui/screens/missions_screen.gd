class_name MissionsScreen
extends Control
## Daily missions (with the time to the next reset), tutorial missions and
## achievements. Finished tutorials move below the achievements.

var cards: Array[MissionCard] = []
var daily_cards: Array[MissionCard] = []
var achievement_cards: Array[MissionCard] = []
var weekly_cards: Array[MissionCard] = []
var goal_cards: Array[MissionCard] = []
var weekly_reset_label: Label
var _weekly_box: VBoxContainer
var summary_label: Label
var daily_reset_label: Label
var portrait: Portrait
var name_label: Label
var record_label: Label
var _record_bar: ProgressBar
var _col: VBoxContainer
var _tutorial_box: VBoxContainer
var _achievement_box: VBoxContainer
var _goals_box: VBoxContainer
var _daily_box: VBoxContainer


func _init() -> void:
	name = "Missions"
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
	scroll.add_child(pad)
	_col = VBoxContainer.new()
	_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_col.add_theme_constant_override("separation", 14)
	pad.add_child(_col)

	# Whose record this is: portrait, name, and what has been done so far.
	var me := GameCard.new("glass", Color("#C23A78"), 14.0)
	_col.add_child(me)
	var row := UIKit.hbox(me, 16)
	portrait = Portrait.of_player(116)
	row.add_child(portrait)
	var texts := UIKit.vbox(row, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label = UIKit.text(texts, "", "SectionLabel")
	record_label = UIKit.text(texts, "", "CaptionLabel")
	_record_bar = UIKit.bar(texts, 22)
	_record_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))

	_daily_box = _section("DAILY_TITLE", "calendar", UITheme.accent("missions"))
	daily_reset_label = UIFx.label("", "CaptionLabel")
	_daily_box.add_child(daily_reset_label)
	var cfg: GameConfig = GameManager.config
	for i in int(cfg.daily.get("count", 0)):
		var card := MissionCard.new("", false, MissionCard.KIND_DAILY)
		daily_cards.append(card)
		_daily_box.add_child(card)

	_weekly_box = _section("WEEKLY_TITLE", "calendar", UITheme.VIOLET)
	weekly_reset_label = UIFx.label("", "CaptionLabel")
	_weekly_box.add_child(weekly_reset_label)
	for i in int(cfg.weekly.get("count", 0)):
		var card := MissionCard.new("", false, MissionCard.KIND_DAILY)
		weekly_cards.append(card)
		_weekly_box.add_child(card)

	_tutorial_box = _section("MIS_TUTORIAL_TITLE", "missions", UITheme.ACCENT)
	summary_label = UIFx.label("", "CaptionLabel", true)
	_tutorial_box.add_child(summary_label)
	for m in cfg.missions:
		var card := MissionCard.new(str(m["id"]))
		cards.append(card)
		_tutorial_box.add_child(card)

	var goals := _section("GOALS_TITLE", "globe", UITheme.TURQUOISE)
	_goals_box = goals
	goals.add_child(UIFx.label("GOALS_HINT", "CaptionLabel", true))
	_achievement_box = _section("ACH_TITLE", "trophy", UITheme.GOLD.darkened(0.12))
	for a in cfg.achievements:
		var is_goal := bool(a.get("goal", false))
		var card := MissionCard.new(str(a["id"]), false, MissionCard.KIND_MISSION, "globe" if is_goal else "trophy")
		(goal_cards if is_goal else achievement_cards).append(card)
		(goals if is_goal else _achievement_box).add_child(card)


func _section(title_key: String, icon: String, color: Color) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	UIKit.section(box, title_key, icon, color)
	_col.add_child(box)
	return box


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.daily_refreshed.connect(refresh)
	GameManager.mission_claimed.connect(func(_id: String, _c: float) -> void: refresh())
	visibility_changed.connect(func() -> void:
		if visible:
			_sort())
	refresh()


## When the screen opens: ready to claim first, then the closest, taken last.
func _sort() -> void:
	var st: GameState = GameManager.state
	for pair in [[_achievement_box, achievement_cards], [_goals_box, goal_cards]]:
		var order: Array = pair[1].duplicate()
		var rank := {}
		for c: MissionCard in order:
			var now := Missions.status(st, Missions.get_def(GameManager.config, c.mission_id))
			rank[c] = {Missions.State.READY: 300.0, Missions.State.CLAIMED: -100.0}.get(now["state"], 100.0) + float(now["ratio"])
		order.sort_custom(func(a: MissionCard, b: MissionCard) -> bool: return rank[a] > rank[b])
		var first: int = pair[0].get_child_count() - order.size()
		for i in order.size():
			pair[0].move_child(order[i], first + i)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	portrait.set_level(Player.level(st), Player.progress(st, cfg)["ratio"])
	name_label.text = Profile.name_of(st)
	record_label.text = "%s: %d / %d" % [tr("PSTAT_ACHIEVEMENTS"), Missions.earned_count(st, cfg), cfg.achievements.size()]
	_record_bar.value = float(Missions.earned_count(st, cfg)) / maxf(1.0, cfg.achievements.size())
	var picks: Array = st.daily.get("picks", [])
	_daily_box.visible = not picks.is_empty()
	for i in daily_cards.size():
		daily_cards[i].mission_id = str(picks[i]) if i < picks.size() else ""
		daily_cards[i].refresh()
	var week: Array = st.weekly.get("picks", [])
	_weekly_box.visible = not week.is_empty()
	for i in weekly_cards.size():
		weekly_cards[i].mission_id = str(week[i]) if i < week.size() else ""
		weekly_cards[i].refresh()
	var week_left := Daily.seconds_to_week_reset(GameManager.clock.call(), GameManager.tz_bias_min)
	weekly_reset_label.text = tr("WEEKLY_RESETS_IN").format({"d": week_left / 86400, "h": (week_left % 86400) / 3600})
	var left := Daily.seconds_to_reset(GameManager.clock.call(), GameManager.tz_bias_min)
	daily_reset_label.text = tr("DAILY_RESETS_IN").format({"h": left / 3600, "m": (left % 3600) / 60})
	summary_label.text = tr("MIS_SUMMARY").format({
		"done": cards.filter(func(c: MissionCard) -> bool: return Missions.is_claimed(st, c.mission_id)).size(),
		"total": cfg.missions.size()})
	# Finished tutorial goes to the bottom.
	var tutorial_done := Missions.current(st, cfg).is_empty()
	_col.move_child(_tutorial_box, _col.get_child_count() - 1 if tutorial_done else 2)
