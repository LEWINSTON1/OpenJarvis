class_name MissionCard
extends PanelContainer
## One tutorial mission: title, progress bar, reward and a Claim button.
## `follow_current` makes the card always show the first unclaimed mission
## (used for the "Current goal" card on the home screen).

const MONEY_STATS: Array[String] = ["lifetime_revenue", "lifetime_profit", "mission_rewards"]
const LITER_STATS: Array[String] = ["fuel_purchased_l", "liters_sold"]

var mission_id := ""
var follow_current := false
var caption_label: Label
var title_label: Label
var progress_bar: ProgressBar
var progress_label: Label
var reward_label: Label
var claim_button: Button


func _init(id: String = "", follow: bool = false) -> void:
	mission_id = id
	follow_current = follow
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	row.add_child(UIFx.icon_rect("missions", 52))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)
	caption_label = UIFx.label("MIS_CURRENT_GOAL", "CaptionLabel")
	caption_label.visible = follow
	col.add_child(caption_label)
	title_label = UIFx.label("", "SectionLabel", true)
	col.add_child(title_label)
	progress_bar = ProgressBar.new()
	progress_bar.custom_minimum_size = Vector2(0, 10)
	progress_bar.show_percentage = false
	progress_bar.max_value = 1.0
	progress_bar.step = 0.0
	col.add_child(progress_bar)
	var info := HBoxContainer.new()
	col.add_child(info)
	progress_label = UIFx.label("", "CaptionLabel")
	progress_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(progress_label)
	reward_label = UIFx.label("", "CaptionLabel")
	reward_label.add_theme_color_override("font_color", UITheme.SUCCESS)
	info.add_child(reward_label)
	claim_button = UIFx.button("MIS_CLAIM", "AccentButton")
	claim_button.custom_minimum_size = Vector2(150, 76)
	claim_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	claim_button.pressed.connect(func() -> void: GameManager.claim_mission(mission_id))
	row.add_child(claim_button)


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.mission_claimed.connect(func(_id: String, _c: float) -> void: refresh())
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var m: Dictionary
	if follow_current:
		m = Missions.current(st, cfg)
		visible = not m.is_empty()
		if m.is_empty():
			return
		mission_id = m["id"]
	else:
		m = Missions.get_def(cfg, mission_id)
	if m.is_empty():
		return
	var target := Missions.target(m)
	var value := minf(Missions.progress(st, m), target)
	var claimed := Missions.is_claimed(st, mission_id)
	var done := Missions.is_complete(st, m)
	title_label.text = tr(m["title_key"])
	progress_bar.value = 1.0 if claimed else value / target
	progress_label.text = "%s / %s" % [_fmt(m, value), _fmt(m, target)]
	reward_label.text = tr("MIS_REWARD").format({"cash": NumberFormat.money(float(m["reward"]["cash"]))})
	claim_button.disabled = claimed or not done
	claim_button.text = tr("MIS_CLAIMED") if claimed else tr("MIS_CLAIM")
	modulate.a = 0.6 if claimed else 1.0


func _fmt(m: Dictionary, v: float) -> String:
	var c: Dictionary = m["condition"]
	if c["type"] == "stat" and MONEY_STATS.has(c["stat"]):
		return NumberFormat.money_short(v)
	if c["type"] == "stat" and LITER_STATS.has(c["stat"]):
		return tr("UNIT_LITERS").format({"value": NumberFormat.compact(v)})
	return NumberFormat.compact(floorf(v))
