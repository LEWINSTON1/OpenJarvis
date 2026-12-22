class_name MissionsScreen
extends Control
## All tutorial missions with their progress and Claim buttons.

var cards: Array[MissionCard] = []
var summary_label: Label


func _init() -> void:
	name = "Missions"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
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
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	pad.add_child(col)
	col.add_child(UIFx.label("MIS_TITLE", "TitleLabel"))
	summary_label = UIFx.label("", "CaptionLabel", true)
	col.add_child(summary_label)
	for m in GameManager.config.missions:
		var card := MissionCard.new(str(m["id"]))
		cards.append(card)
		col.add_child(card)


func _ready() -> void:
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)
	GameManager.mission_claimed.connect(func(_id: String, _c: float) -> void: refresh())
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	var st: GameState = GameManager.state
	summary_label.text = tr("MIS_SUMMARY").format({
		"done": st.claimed_missions.size(), "total": GameManager.config.missions.size()})
