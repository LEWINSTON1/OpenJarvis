class_name InfoDialog
extends Control
## Modal information card with a single button (e.g. the offline report).
## `rows` are [label_key_or_text, value_text] pairs shown as a table.

signal closed

var title_label: Label
var body_label: Label
var ok_button: Button
var row_values: Array[Label] = []


func _init(title: String, body: String, rows: Array, button_key: String = "COMMON_OK") -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620, 0)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	card.add_child(col)
	title_label = UIFx.label(title, "TitleLabel", true)
	col.add_child(title_label)
	body_label = UIFx.label(body, "", true)
	body_label.add_theme_color_override("font_color", UITheme.INK_SOFT)
	body_label.visible = not body.is_empty()
	col.add_child(body_label)
	if not rows.is_empty():
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 8)
		col.add_child(grid)
		for r in rows:
			var name_label := UIFx.label(str(r[0]), "CaptionLabel", true)
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(name_label)
			var value := UIFx.label(str(r[1]), "SectionLabel")
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			grid.add_child(value)
			row_values.append(value)
	ok_button = UIFx.button(button_key, "AccentButton")
	ok_button.custom_minimum_size = Vector2(0, 84)
	ok_button.pressed.connect(_on_ok)
	col.add_child(ok_button)


## Puts the player's portrait and a greeting from the manager above the title.
func greet(key: String) -> void:
	var row := UIKit.hbox(title_label.get_parent(), 14)
	title_label.get_parent().move_child(row, 0)
	row.add_child(Portrait.of_player(84))
	UIKit.text(row, UIKit.tr_key(key).format({"name": Profile.name_of(GameManager.state)}), "").size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	UIFx.fade_in(self, 0.15)


func _on_ok() -> void:
	closed.emit()
	queue_free()
