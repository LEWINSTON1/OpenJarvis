class_name MissionCard
extends PanelContainer
## One mission: title, progress bar, reward and a Claim button. Works for
## tutorial missions and achievements (Missions) and daily missions (Daily).
## `follow_current` makes the card always show the first unclaimed tutorial
## mission (the "Current goal" card on the home screen).

const KIND_MISSION := "mission"  # tutorial missions and achievements
const KIND_DAILY := "daily"
const MONEY_STATS: Array[String] = ["lifetime_revenue", "lifetime_profit", "mission_rewards", "best_capitalization"]
const LITER_STATS: Array[String] = ["fuel_purchased_l", "liters_sold"]

var mission_id := ""
var kind := KIND_MISSION
var follow_current := false
var caption_label: Label
var title_label: Label
var progress_bar: ProgressBar
var progress_label: Label
var reward_label: Label
var claim_button: Button


func _init(id: String = "", follow: bool = false, card_kind: String = KIND_MISSION, icon_name: String = "") -> void:
	mission_id = id
	follow_current = follow
	kind = card_kind
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	if icon_name.is_empty():
		icon_name = "calendar" if card_kind == KIND_DAILY else "missions"
	row.add_child(UIFx.icon_tile(icon_name, 64))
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
	reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(reward_label)
	claim_button = UIFx.button("MIS_CLAIM", "AccentButton")
	claim_button.custom_minimum_size = Vector2(150, 76)
	claim_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	claim_button.pressed.connect(func() -> void:
		if kind == KIND_DAILY:
			GameManager.claim_daily(mission_id)
		else:
			GameManager.claim_mission(mission_id))
	row.add_child(claim_button)


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.mission_claimed.connect(func(_id: String, _c: float) -> void: refresh())
	GameManager.daily_claimed.connect(func(_id: String, _c: float) -> void: refresh())
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	if kind == KIND_DAILY:
		_refresh_daily()
		return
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
	var c: Dictionary = m["condition"]
	_show(tr(m["title_key"]), Missions.progress(st, m), Missions.target(m), m["reward"],
		Missions.is_claimed(st, mission_id), Missions.is_complete(st, m),
		str(c.get("stat", "")) if c["type"] == "stat" else "")


func _refresh_daily() -> void:
	var st: GameState = GameManager.state
	var t := Daily.template(GameManager.config, mission_id)
	if t.is_empty() or not (mission_id in st.daily.get("picks", []) or mission_id in st.weekly.get("picks", [])):
		visible = false
		return
	visible = true
	var target := Daily.target(st, t)
	_show(tr(t["title_key"]).format({"n": _fmt_value(t["stat"], target)}), Daily.progress(st, t), target,
		_daily_reward(st, t), Daily.is_claimed(st, mission_id), Daily.is_complete(st, t), t["stat"])


func _show(title: String, value: float, target: float, reward: Dictionary, claimed: bool, done: bool, stat: String) -> void:
	value = minf(value, target)
	title_label.text = title
	progress_bar.value = 1.0 if claimed else value / target
	progress_label.text = "%s / %s" % [_fmt_value(stat, value), _fmt_value(stat, target)]
	reward_label.text = _reward_text(reward)
	claim_button.disabled = claimed or not done
	claim_button.text = tr("MIS_CLAIMED") if claimed else tr("MIS_CLAIM")
	modulate.a = 0.6 if claimed else 1.0


func _daily_reward(st: GameState, t: Dictionary) -> Dictionary:
	return {"cash": Daily.reward(st, t), "xp": t.get("xp", 0), "tokens": t.get("tokens", 0)}


func _reward_text(reward: Dictionary) -> String:
	var cash := NumberFormat.money_short(float(reward["cash"]))
	var out := ""
	if float(reward.get("xp", 0.0)) > 0.0:
		out = tr("MIS_REWARD_XP").format({"cash": cash, "xp": int(reward["xp"])})
	else:
		out = tr("MIS_REWARD").format({"cash": cash})
	if int(reward.get("tokens", 0)) > 0:
		out += tr("MIS_REWARD_TOKENS").format({"n": int(reward["tokens"])})
	if reward.has("bonus"):
		out += "\n" + BonusText.text(reward["bonus"]["stat"], float(reward["bonus"]["value"]))
	return out


func _fmt_value(stat: String, v: float) -> String:
	if MONEY_STATS.has(stat):
		return NumberFormat.money_short(v)
	if LITER_STATS.has(stat):
		return tr("UNIT_LITERS").format({"value": NumberFormat.compact(v)})
	if stat.ends_with("_share"):
		return UIKit.pct(v)
	return NumberFormat.compact(floorf(v))
