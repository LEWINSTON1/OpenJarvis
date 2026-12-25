class_name StageCard
extends GameCard
## Shows the next business stage: what it unlocks, its requirements with
## progress, and the button that opens it. Hidden at the last stage.

const ART := {2: "station_2", 3: "pumpjack", 4: "refinery", 5: "truck", 6: "office"}

var _art: ArtPanel
var caption_label: Label
var name_label: Label
var desc_label: Label
var conditions_box: VBoxContainer
var unlock_button: Button
var _cond_rows: Array = []  # [[label, value_label, check], ...]


func _init() -> void:
	super("glass", Color("#B26A00"), 14.0)
	var col := UIKit.vbox(self, 10)
	var h := UIKit.art_head(col, "station_4", UITheme.GOLD, "", " ", 148, "level")
	_art = h["art"]
	name_label = h["title"]
	name_label.theme_type_variation = "TitleLabel"
	name_label.add_theme_font_size_override("font_size", 31)
	caption_label = UIKit.text(h["texts"], "", "CaptionLabel")
	caption_label.add_theme_color_override("font_color", UITheme.GOLD)
	h["texts"].move_child(caption_label, 0)
	desc_label = h["caption"]
	desc_label.add_theme_color_override("font_color", Color.WHITE)
	conditions_box = VBoxContainer.new()
	conditions_box.add_theme_constant_override("separation", 6)
	col.add_child(conditions_box)
	unlock_button = UIFx.button("", "GoldButton")
	unlock_button.custom_minimum_size = Vector2(0, 88)
	unlock_button.pressed.connect(func() -> void: GameManager.unlock_next_stage())
	col.add_child(unlock_button)


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.stage_unlocked.connect(func(_n: int) -> void: refresh())
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var next := Progression.next_stage(st, cfg)
	visible = not next.is_empty()
	if next.is_empty():
		return
	caption_label.text = tr("STAGE_NEXT").format({"n": int(next["n"])})
	name_label.text = tr(next["name_key"])
	_art.show_art(ART.get(int(next["n"]), ""), "level")
	desc_label.text = tr(str(next.get("desc_key", "")))
	desc_label.visible = next.has("desc_key")
	var conds: Array = next.get("conditions", [])
	if _cond_rows.size() != conds.size():
		for c in conditions_box.get_children():
			c.queue_free()
		_cond_rows.clear()
		for i in conds.size():
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var check := UIFx.icon_rect("pending", 36)
			check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(check)
			var l := UIFx.label("", "", true)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var v := UIFx.label("", "SectionLabel")
			row.add_child(v)
			conditions_box.add_child(row)
			_cond_rows.append([l, v, check])
	for i in conds.size():
		var met := Conditions.is_met(st, conds[i])
		_cond_rows[i][0].text = ConditionText.label(conds[i])
		_cond_rows[i][1].text = ConditionText.progress_text(st, conds[i])
		_cond_rows[i][2].texture = UIFx.icon("check" if met else "pending")
	var reason := Progression.check_unlock(st, cfg)
	unlock_button.disabled = reason != Progression.R_OK
	unlock_button.text = tr("STAGE_OPEN").format({"cost": NumberFormat.money_short(float(next.get("cost", 0.0)))})
