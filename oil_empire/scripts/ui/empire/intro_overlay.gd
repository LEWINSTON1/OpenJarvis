class_name IntroOverlay
extends Control
## The first meeting with Mark, once per game: he walks up to the garage and
## sells the business. The world stays visible above the speech card.

signal finished

var buy_button: Button
var more_button: Button
var speech: Label
var _walker: Control
var _pages: Array[String] = ["INTRO_1", "INTRO_2", "INTRO_3"]
var _more: Array[String] = ["INTRO_MORE_1", "INTRO_MORE_2", "INTRO_MORE_3"]
var _page := 0
var _telling_more := false
var _time := 0.0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var col := UIKit.vbox(self, 0)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var view := WorldWindow.new("intro")
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(view)
	var pad := MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	col.add_child(pad)
	var card := UIKit.card(pad, "", 14)
	var h := UIKit.hbox(card, 16)
	h.add_child(Avatar.new(0, "manager", 110))
	var names := UIKit.vbox(h, 2)
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(names, "STAFF_NAME_0", "TitleLabel")
	speech = UIKit.text(card, "", "")
	speech.custom_minimum_size = Vector2(0, 190)
	speech.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	buy_button = UIKit.button(card, "INTRO_NEXT", _on_main, "AccentButton", 88)
	more_button = UIKit.button(card, "INTRO_LISTEN", _on_more, "GhostButton", 70)


func _ready() -> void:
	UIFx.fade_in(self, 0.3)
	if WorldHub.instance:
		WorldHub.instance.garage.mark_arrives()
	_show()


func _show() -> void:
	var list := _more if _telling_more else _pages
	speech.text = list[_page]
	speech.visible_ratio = 0.0
	create_tween().tween_property(speech, "visible_ratio", 1.0, tr(list[_page]).length() * 0.012)
	var last := _page == list.size() - 1
	buy_button.text = "INTRO_BUY" if last else "INTRO_NEXT"
	more_button.visible = last and not _telling_more


func _on_main() -> void:
	var list := _more if _telling_more else _pages
	if speech.visible_ratio < 1.0:
		speech.visible_ratio = 1.0  # the first tap finishes the sentence
	if _page < list.size() - 1:
		_page += 1
		_show()
		return
	GameManager.finish_intro()
	AudioManager.play_sfx("reward")
	finished.emit()
	queue_free()


func _on_more() -> void:
	_telling_more = true
	_page = 0
	_show()
