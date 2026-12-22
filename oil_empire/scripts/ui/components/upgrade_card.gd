class_name UpgradeCard
extends PanelContainer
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

var upgrade_id: String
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
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	row.add_child(UIFx.icon_tile(icon_name, 78))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)
	var title_row := HBoxContainer.new()
	col.add_child(title_row)
	name_label = UIFx.label("", "SectionLabel", true)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(name_label)
	level_label = UIFx.label("", "CaptionLabel")
	title_row.add_child(level_label)
	desc_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(desc_label)
	effect_label = UIFx.label("", "", true)
	effect_label.add_theme_color_override("font_color", UITheme.PRIMARY)
	col.add_child(effect_label)
	profit_label = UIFx.label("", "CaptionLabel", true)
	profit_label.add_theme_color_override("font_color", UITheme.SUCCESS)
	col.add_child(profit_label)
	level_bar = UIKit.bar(col, 8)
	req_label = UIFx.label("", "WarningLabel", true)
	col.add_child(req_label)
	buy_button = UIFx.button("", "AccentButton")
	buy_button.custom_minimum_size = Vector2(170, 88)
	buy_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy_button.pressed.connect(_on_buy_pressed)
	row.add_child(buy_button)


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
	level_label.visible = int(def["max_level"]) > 1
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
	self_modulate = Color(1, 1, 1, 0.75) if status.begins_with("locked") else Color.WHITE
	if maxed:
		buy_button.text = tr(str(def.get("maxed_key", "UPG_MAX")))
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
