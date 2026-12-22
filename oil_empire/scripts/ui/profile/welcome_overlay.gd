class_name WelcomeOverlay
extends Control
## First launch: "Welcome to Petroleum Empire", nickname and avatar. Shown
## once; also once to players who started before profiles existed.

signal finished

var editor: ProfileEditor
var start_button: Button


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	add_child(WorldWindow.full_screen("menu", true))
	var veil := ColorRect.new()
	veil.color = Color(UITheme.BG, 0.72)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)
	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 30 + int(UINav.safe_top()))
	pad.add_theme_constant_override("margin_bottom", 22)
	add_child(pad)
	var col := UIKit.vbox(pad, 12)
	var hello := UIKit.text(col, "WELCOME_TO", "SectionLabel")
	hello.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(GameLogo.new(116))
	var scroll := TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	editor = ProfileEditor.new()
	scroll.add_child(editor)
	start_button = UIKit.button(col, "WELCOME_START", _on_start, "AccentButton", 92)
	start_button.add_theme_font_size_override("font_size", UITheme.FS_VALUE)
	editor.changed.connect(func() -> void: start_button.disabled = not editor.is_good())
	UIKit.text(col, "WELCOME_NOTE", "CaptionLabel").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _ready() -> void:
	UIFx.fade_in(self, 0.35)
	start_button.disabled = not editor.is_good()
	# The parts drop in one after another.
	var i := 0
	for part in editor.get_children():
		part.modulate.a = 0.0
		part.create_tween().tween_property(part, "modulate:a", 1.0, 0.3).set_delay(0.25 + 0.12 * i)
		i += 1


func _on_start() -> void:
	if not editor.apply():
		return
	AudioManager.play_sfx("reward")
	finished.emit()
	queue_free()
