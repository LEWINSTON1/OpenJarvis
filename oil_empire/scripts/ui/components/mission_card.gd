class_name MissionCard
extends GameCard
## One mission: title, progress bar, reward and a Claim button. Works for
## tutorial missions and achievements (Missions) and daily missions (Daily).
## `follow_current` makes the card always show the first unclaimed tutorial
## mission (the "Current goal" card on the home screen). It has three looks:
## a ticket with a tear-off reward (daily and weekly tasks), a paper order
## (tutorial, current goal) and a medal (achievements, long-term goals).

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
var medal_art: Medal
var _calling := false


func _init(id: String = "", follow: bool = false, card_kind: String = KIND_MISSION, icon_name: String = "") -> void:
	mission_id = id
	follow_current = follow
	kind = card_kind
	var medal := icon_name in ["trophy", "globe"]
	var color := UITheme.accent("missions")
	if medal:
		color = Color("#3D3F86") if icon_name == "trophy" else Color("#1F6E86")
	elif card_kind == KIND_MISSION:
		color = UITheme.ACCENT
	super("glass" if medal else "paper", color, 14.0)
	var row := UIKit.hbox(self, 14)
	if medal:
		medal_art = Medal.new(icon_name, 104)
		row.add_child(medal_art)
	else:
		row.add_child(UIFx.icon_tile("calendar" if card_kind == KIND_DAILY else "missions", 76))
	var col := UIKit.vbox(row, 5)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	caption_label = UIKit.text(col, "MIS_CURRENT_GOAL", "CaptionLabel")
	caption_label.visible = follow
	title_label = UIKit.text(col, "", "SectionLabel")
	title_label.add_theme_font_size_override("font_size", 23)
	progress_bar = UIKit.bar(col, 18)
	progress_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD if medal else (color if card_kind == KIND_DAILY else Color("#35D07A"))))
	progress_label = UIKit.text(col, "", "CaptionLabel")
	# The reward: on a ticket it is the stub behind the perforation.
	var stub := UIKit.vbox(row, 6)
	stub.size_flags_horizontal = Control.SIZE_SHRINK_END
	stub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stub.custom_minimum_size.x = 176
	reward_label = UIKit.text(stub, "", "CaptionLabel")
	reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reward_label.add_theme_color_override("font_color", UITheme.GOLD if medal else UITheme.SUCCESS)
	claim_button = UIKit.button(stub, "MIS_CLAIM", func() -> void:
		if kind == KIND_DAILY:
			GameManager.claim_daily(mission_id)
		else:
			GameManager.claim_mission(mission_id), "GoldButton", 66)
	claim_button.add_theme_font_size_override("font_size", 21)
	if card_kind == KIND_DAILY:
		draw.connect(_draw_ticket.bind(stub))


## Perforation and the two half-round cuts of a ticket.
func _draw_ticket(stub: Control) -> void:
	var x := stub.position.x + 6.0
	var ground := UITheme.SECTION["missions"][1] as Color
	draw_dashed_line(Vector2(x, 20), Vector2(x, size.y - 24), UITheme.LINE.darkened(0.15), 3.0, 9.0)
	for y in [0.0, size.y - 6.0]:
		draw_circle(Vector2(x, y), 13.0, ground, true, -1.0, true)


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
	claim_button.visible = done or not claimed
	if medal_art:
		medal_art.earned = claimed or done
	modulate.a = 1.0 if medal_art or not claimed else 0.62
	# Something is waiting to be taken: the card invites.
	if done and not claimed and is_visible_in_tree() and not _calling:
		_calling = true
		var tw := claim_button.create_tween().set_loops(3)
		tw.tween_property(claim_button, "modulate", Color(1.25, 1.2, 1.05), 0.35)
		tw.tween_property(claim_button, "modulate", Color.WHITE, 0.35)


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
