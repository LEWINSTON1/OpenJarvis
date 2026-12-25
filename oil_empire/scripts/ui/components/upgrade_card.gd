class_name UpgradeCard
extends GameCard
## Reusable card for one upgrade definition. Reads everything from
## GameManager and performs the real purchase on press.

const EFFECT_FORMAT := {
	"pump_rate_bonus": "UNIT_LPS",
	"tank_capacity_bonus_l": "UNIT_LITERS",
	"arrival_rate_bonus": "UNIT_PER_MIN",
	"overhead_cut_s": "UNIT_SECONDS",
}
## Icon per effect stat.
const ICONS := {
	"pump_rate_bonus": "dispenser", "tank_capacity_bonus_l": "tank",
	"arrival_rate_bonus": "car", "auto_restock": "worker",
	"queue_bonus": "truckpark", "overhead_cut_s": "cash",
}

const COLORS := {"dispenser": Color("#FF8A2B"), "tank": Color("#2F8DFF"), "car": Color("#19B8B4"), "worker": Color("#8B5CF6"),
	"truckpark": Color("#F2517E"), "cash": Color("#22B463")}
const ART := {"dispenser_speed": "dispenser", "tank_capacity": "tank", "customer_traffic": "billboard", "fuel_attendant": "attendant",
	"parking": "parking", "modern_equipment": "modern", "auto_checkout": "checkout"}

var upgrade_id: String
var art: ArtPanel
var name_label: Label
var level_label: Label
var desc_label: Label
var effect_label: Label
var req_label: Label
## What the next level changes in the garage's profit, and its payback.
var profit_label: Label
var level_bar: ProgressBar
## can_buy, no_cash, locked_level, locked_upgrade, bought or max.
var status := ""
var buy_button: Button
var _icon_name: String


static func icon_for(def: Dictionary) -> String:
	return ICONS.get(str(def["effect"]["stat"]), "dispenser")


func _init(id: String, icon_name: String) -> void:
	upgrade_id = id
	_icon_name = icon_name
	super("paper", COLORS.get(icon_name, UITheme.SKY), 14.0)
	var col := UIKit.vbox(self, 10)
	var row := UIKit.hbox(col, 14)
	art = ArtPanel.new(ART.get(id, ""), 156, COLORS.get(icon_name, UITheme.SKY), icon_name)
	art.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(art)
	var texts := UIKit.vbox(row, 3)
	name_label = UIKit.text(texts, "", "SectionLabel")
	desc_label = UIKit.text(texts, "", "CaptionLabel")
	effect_label = UIKit.text(texts, "", "")
	effect_label.add_theme_font_override("font", UITheme.font(900))
	effect_label.add_theme_color_override("font_color", UITheme.PRIMARY)
	profit_label = UIKit.text(texts, "", "CaptionLabel")
	profit_label.add_theme_font_override("font", UITheme.font(900))
	profit_label.add_theme_color_override("font_color", Color("#178A4B"))
	req_label = UIKit.text(col, "", "WarningLabel")
	var foot := UIKit.hbox(col, 14)
	var progress := UIKit.vbox(foot, 5)
	progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	level_label = UIKit.text(progress, "", "CaptionLabel", false)
	level_bar = UIKit.bar(progress, 18)
	level_bar.add_theme_stylebox_override("fill", UITheme.bar_fill(accent))
	buy_button = UIFx.button("", "BuyButton")
	buy_button.custom_minimum_size = Vector2(286, 90)
	buy_button.add_theme_constant_override("icon_max_width", 44)
	buy_button.pressed.connect(_on_buy_pressed)
	foot.add_child(buy_button)


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.upgrade_purchased.connect(_on_upgrade_purchased)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var def := cfg.get_upgrade(upgrade_id)
	if def.is_empty():
		return
	var lvl := Upgrades.level(st, upgrade_id)
	var maxed := Upgrades.is_maxed(st, cfg, upgrade_id)
	name_label.text = tr(def["name_key"])
	desc_label.text = tr(def["desc_key"])
	level_label.text = tr("UPG_LEVEL_OF").format({"level": lvl, "max": int(def["max_level"])})
	level_bar.visible = int(def["max_level"]) > 1
	level_bar.value = float(lvl) / float(def["max_level"])
	var stat := str(def["effect"]["stat"])
	var cur := _stat_text(stat, lvl)
	if stat == "auto_restock":
		var params := {
			"cur": "%d%%" % roundi(cfg.sub("employee", "restock_below_ratio") * 100.0),
			"next": tr("UNIT_WAGE").format({"value": NumberFormat.money(cfg.sub("employee", "wage_per_min"))}),
		}
		effect_label.text = tr(("UPG_EFFECT_MAXED_" if maxed else "UPG_EFFECT_") + stat.to_upper()).format(params)
	elif maxed:
		effect_label.text = tr("UPG_EFFECT_MAXED_" + stat.to_upper()).format({"cur": cur})
	else:
		effect_label.text = tr("UPG_EFFECT_" + stat.to_upper()).format({"cur": cur, "next": _stat_text(stat, lvl + 1)})
	var missing := Upgrades.unmet_prerequisite(st, cfg, upgrade_id)
	req_label.visible = not missing.is_empty()
	if not missing.is_empty():
		var other := cfg.get_upgrade(str(missing["upgrade"]))
		req_label.text = tr("UPG_REQUIRES").format({"name": tr(other["name_key"]), "level": int(missing["level"])})
	var need := Upgrades.min_level(cfg, upgrade_id)
	if Player.level(st) < need:
		req_label.visible = true
		req_label.text = "%s · %s" % [tr("LOCK_NEED").format({"n": need}), tr("LOCK_NOW").format({"n": Player.level(st)})]
	_refresh_profit(cfg, st, maxed)
	if maxed:
		status = "bought" if int(def["max_level"]) == 1 else "max"
	elif Player.level(st) < need:
		status = "locked_level"
	elif not missing.is_empty():
		status = "locked_upgrade"
	else:
		status = "can_buy" if Upgrades.check(st, cfg, upgrade_id) == Upgrades.R_OK else "no_cash"
	if status == "no_cash":
		req_label.visible = true
		req_label.text = tr("UPG_NO_CASH").format({"left": NumberFormat.money_short(Upgrades.next_cost(st, cfg, upgrade_id) - st.cash)})
	buy_button.icon = UIFx.icon("lock") if status.begins_with("locked") else null
	art.set_state(tr("LVL_SHORT").format({"n": lvl}) if lvl > 0 else "", status.begins_with("locked"))
	if maxed:
		buy_button.text = tr(str(def.get("maxed_key", "UPG_MAX")))
		buy_button.icon = UIFx.icon("check")
	else:
		var action := tr(str(def.get("action_key", "UPG_UPGRADE")))
		buy_button.text = "%s\n%s" % [action, NumberFormat.money(Upgrades.next_cost(st, cfg, upgrade_id))]
	buy_button.disabled = Upgrades.check(st, cfg, upgrade_id) != Upgrades.R_OK


## The effect in money, from the same formula as the financial report.
func _refresh_profit(cfg: GameConfig, st: GameState, maxed: bool) -> void:
	profit_label.visible = not maxed
	if maxed:
		return
	var levels := st.upgrade_levels
	var now := Business.garage_profit(st, cfg)
	st.upgrade_levels = levels.duplicate()
	st.upgrade_levels[upgrade_id] = Upgrades.level(st, upgrade_id) + 1
	var gain := Business.garage_profit(st, cfg) - now
	st.upgrade_levels = levels
	if gain > 0.005:
		profit_label.text = tr("UPG_PROFIT").format({"v": NumberFormat.money(gain), "m": ceili(Upgrades.next_cost(st, cfg, upgrade_id) / gain)})
	else:
		profit_label.visible = false


## Human-readable value of the stat this upgrade drives at `at_level`.
func _stat_text(stat: String, at_level: int) -> String:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var total := Upgrades.effect_total(st, cfg, stat, {"id": upgrade_id, "level": at_level})
	var value := 0.0
	match stat:
		"pump_rate_bonus":
			value = cfg.num("base_pump_rate_lps") * (1.0 + total)
			return tr(EFFECT_FORMAT[stat]).format({"value": "%.2f" % value})
		"tank_capacity_bonus_l":
			value = cfg.num("base_tank_capacity_l") + total
			return tr(EFFECT_FORMAT[stat]).format({"value": NumberFormat.compact(value)})
		"arrival_rate_bonus":
			value = 60.0 / cfg.num("customer_interval_s") * (1.0 + total)
			return tr(EFFECT_FORMAT[stat]).format({"value": "%.1f" % value})
		"queue_bonus":
			return str(int(cfg.num("queue_max") + total))
		"overhead_cut_s":
			return tr(EFFECT_FORMAT[stat]).format({"value": "%.1f" % maxf(0.2, cfg.num("service_overhead_s") - total)})
	return str(total)


func _on_buy_pressed() -> void:
	GameManager.purchase_upgrade(upgrade_id)


func _on_upgrade_purchased(id: String, _level: int) -> void:
	if id == upgrade_id:
		UIFx.pop(self, 0.04)
		UIFx.pop(art, 0.12)
