class_name HomeCard
extends LiveBox
## Top of the Home screen: Mark and his tip, the company's stage, totals,
## and what opens next.

var tip_label: Label
var era_label: Label
var profit_label: Label
var _tip_target := ""


func _init() -> void:
	super(14)


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	# Mark
	var talk := GameCard.new("glass", UITheme.NAVY_SOFT, 14.0)
	add_child(talk)
	var col := UIKit.vbox(talk, 10)
	var h := UIKit.hbox(col, 14)
	h.add_child(Avatar.new(0, "manager", 116))
	var texts := UIKit.vbox(h, 2)
	var mark := Personnel.find(st, Personnel.MARK)
	var name_text := tr("STAFF_NAME_0")
	if not mark.is_empty():
		name_text += " · " + tr("ROLE_" + str(mark["role"]).to_upper())
	UIKit.text(texts, name_text, "CaptionLabel")
	tip_label = UIKit.text(texts, "", "")
	var go := UIKit.button(col, "MARK_GO", func() -> void: UINav.go(_tip_target), "AccentButton", 68)
	live(func() -> void:
		var t := Advisor.tip(GameManager.state, GameManager.config)
		tip_label.text = tr(t["key"]).format(_translated(t["params"]))
		_tip_target = t["target"]
		go.visible = not _tip_target.is_empty())

	# The company at a glance
	era_label = UIKit.section(self, "", "company", UITheme.VIOLET)
	var g := UIKit.grid(self, 2, 10)
	profit_label = UIKit.plaque(g, "income", tr("HOME_PROFIT"), "", Color("#1F7A54"))
	var count := UIKit.plaque(g, "company", tr("HOME_ENTERPRISES"), "", Color("#2E5FA8"))
	var rep := UIKit.plaque(g, "star", tr("HOME_REPUTATION"), "", Color("#A8328A"))
	var tasks := UIKit.plaque(g, "missions", tr("HOME_TASKS"), "", Color("#6A3FA0"))
	live(func() -> void:
		var s: GameState = GameManager.state
		var n := Player.era(s, GameManager.config)
		era_label.text = tr("HOME_ERA").format({"n": n, "name": tr(Player.era_def(GameManager.config, n).get("name_key", ""))})
		profit_label.text = tr("UNIT_PER_MIN_CASH").format({"value": NumberFormat.money_short(Business.total_profit(s, GameManager.config))})
		count.text = str(Business.enterprise_count(s, GameManager.config))
		rep.text = "%d / 100" % roundi(Brand.reputation(s))
		tasks.text = _tasks_text())
	UIKit.button(self, "LVLS_TITLE", func() -> void: UINav.open(LevelSheet.new()), "VioletButton", 76)

	# What opens next
	var next: Array = cfg.features().filter(func(f: Dictionary) -> bool: return not LockInfo.is_open(f["id"]))
	if not next.is_empty():
		UIKit.section(self, "HOME_NEXT", "lock", UITheme.SLATE)
		LockInfo.card(self, next[0]["id"])


## Done / total of today's and this week's tasks.
func _tasks_text() -> String:
	var st: GameState = GameManager.state
	var done := 0
	var total := 0
	for box in [st.daily, st.weekly]:
		for id in box.get("picks", []):
			total += 1
			done += int(Daily.is_claimed(st, id))
	return "%d / %d" % [done, total]


func _translated(params: Dictionary) -> Dictionary:
	var out := params.duplicate()
	for k in out:
		if out[k] is String:
			out[k] = tr(out[k])
	return out
