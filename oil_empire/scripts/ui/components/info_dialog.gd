class_name InfoDialog
extends Control
## Modal information card with a single button (e.g. the offline report).
## `rows` are [label_key_or_text, value_text] pairs shown as a table.

signal closed

var title_label: Label
var body_label: Label
var ok_button: Button
var row_values: Array[Label] = []
var _col: VBoxContainer


func _init(title: String, body: String, rows: Array, button_key: String = "COMMON_OK", icon: String = "news") -> void:
	var m := UIKit.modal(self, title, icon)
	var col: VBoxContainer = m["col"]
	title_label = m["title"]
	_col = col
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
	ok_button = UIFx.button(button_key, "GoldButton")
	ok_button.custom_minimum_size = Vector2(0, 92)
	ok_button.pressed.connect(_on_ok)
	col.add_child(ok_button)


## Puts the player's portrait and a greeting from the manager above the title.
func greet(key: String) -> void:
	var row := UIKit.hbox(_col, 14)
	_col.move_child(row, 0)
	row.add_child(Portrait.of_player(84))
	UIKit.text(row, UIKit.tr_key(key).format({"name": Profile.name_of(GameManager.state)}), "").size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	UIFx.modal_in(self)


func _on_ok() -> void:
	closed.emit()
	queue_free()


## Offline report: a night-blue plate with the money earned, counting up.
func hero(r: Dictionary) -> void:
	var plate := GameCard.new("glass", Color("#3550B8"), 14.0)
	_col.add_child(plate)
	_col.move_child(plate, 1)
	var h := UIKit.hbox(plate, 14)
	h.add_child(ArtPanel.new("station_4", 124, UITheme.GOLD, "coins"))
	var v := UIKit.vbox(h, 0)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(v, "OFF_EARNED", "CaptionLabel")
	var sum := UIKit.text(v, "", "TitleLabel")
	sum.add_theme_font_size_override("font_size", 46)
	sum.add_theme_color_override("font_color", UITheme.GOLD)
	var total := float(r["net_cash"])
	var show := func(k: float) -> void: sum.text = NumberFormat.money(total * k)
	show.call(1.0)
	ready.connect(func() -> void: create_tween().tween_method(show, 0.0, 1.0, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC))
