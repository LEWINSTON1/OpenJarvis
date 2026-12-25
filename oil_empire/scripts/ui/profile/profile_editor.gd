class_name ProfileEditor
extends VBoxContainer
## Preview, nickname field and the gallery of avatars. Used by the welcome
## screen and by "edit profile"; it changes nothing until apply().

signal changed

var name_field: NameField
var random_button: Button
var error_label: Label
var preview: Portrait
var preview_name: Label
var preview_role: Label
var avatar_buttons: Dictionary = {}
var avatar := ""
var _frames: Dictionary = {}
var _spin: Tween


func _init(columns: int = 5) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	var me: Dictionary = GameManager.state.profile
	avatar = me["avatar"]
	# The new owner's pass.
	var pass_card := GameCard.new("glass", Color("#2E6FD8"), 18.0)
	add_child(pass_card)
	var card := UIKit.vbox(pass_card, 10)
	var row := UIKit.hbox(card, 20)
	preview = Portrait.new(Profile.texture(avatar), 206, false)
	row.add_child(preview)
	var col := UIKit.vbox(row, 6)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	preview_name = UIKit.text(col, "", "TitleLabel", false)
	preview_name.clip_text = true
	preview_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_role = UIKit.text(col, "", "CaptionLabel")
	name_field = NameField.new()
	name_field.placeholder_text = "PROFILE_NAME_HINT"
	name_field.max_length = Profile.NAME_MAX
	name_field.custom_minimum_size = Vector2(0, 76)
	name_field.add_theme_font_size_override("font_size", UITheme.FS_LABEL)
	name_field.text = me["name"]
	name_field.text_changed.connect(func(_t: String) -> void: refresh())
	name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line := UIKit.hbox(col, 8)
	line.add_child(name_field)
	random_button = UIFx.button("", "VioletButton")
	random_button.icon = UIFx.icon("dice")
	random_button.expand_icon = true
	random_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	random_button.custom_minimum_size = Vector2(76, 76)
	random_button.pressed.connect(func() -> void:
		name_field.text = Profile.random_name(tr("PROFILE_RANDOM_NAMES"))
		UIFx.pop(preview_name, 0.1)
		refresh())
	line.add_child(random_button)
	error_label = UIKit.text(card, "", "CaptionLabel")
	UIKit.section(self, "PROFILE_AVATAR", "profile", UITheme.ACCENT)
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	add_child(grid)
	for id in Profile.AVATARS:
		var b := Button.new()
		b.theme_type_variation = "RoundButton"
		b.custom_minimum_size = Vector2(0, 148)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "AVATAR_" + id.to_upper()
		UIFx.press_feedback(b)
		var p := Portrait.new(Profile.texture(id), 124, false, UITheme.LINE)
		p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		p.position = Vector2.ZERO
		var holder := CenterContainer.new()
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(p)
		b.add_child(holder)
		b.pressed.connect(func() -> void: pick(id))
		grid.add_child(b)
		avatar_buttons[id] = b
		_frames[id] = p


func _ready() -> void:
	refresh()


func pick(id: String) -> void:
	avatar = id
	AudioManager.play_sfx("select")
	_turn(id)
	UIFx.pop(avatar_buttons[id], 0.08)
	refresh()


## The portrait turns over like a card and shows the new face.
func _turn(id: String) -> void:
	if not is_inside_tree():
		preview.texture = Profile.texture(id)
		return
	if _spin:
		_spin.kill()
	preview.pivot_offset = preview.size * 0.5
	_spin = create_tween()
	_spin.tween_property(preview, "scale", Vector2(0.05, 1.05), 0.1).set_ease(Tween.EASE_IN)
	_spin.tween_callback(func() -> void:
		preview.texture = Profile.texture(id)
		preview.queue_redraw())
	_spin.tween_property(preview, "scale", Vector2(1.08, 1.08), 0.14).set_ease(Tween.EASE_OUT)
	_spin.tween_property(preview, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func error() -> String:
	return Profile.check_name(name_field.text)


func refresh() -> void:
	var clean := Profile.clean_name(name_field.text)
	preview_name.text = clean if not clean.is_empty() else tr("PROFILE_NO_NAME")
	preview_role.text = tr("AVATAR_" + avatar.to_upper())
	var reason := error()
	var wait := Profile.rename_wait(GameManager.state, GameManager.clock.call())
	var renamed: bool = clean != str(GameManager.state.profile["name"])
	if reason != Profile.R_OK:
		error_label.text = reason_text(reason)
	elif renamed and wait > 0:
		error_label.text = tr("PROFILE_ERR_WAIT").format({"t": NumberFormat.duration(wait)})
	else:
		error_label.text = tr("PROFILE_NAME_OK")
	var good: bool = reason == Profile.R_OK and not (renamed and wait > 0)
	error_label.add_theme_color_override("font_color", Color("#7CF0AE") if good else (UITheme.ON_DARK_SOFT if clean.is_empty() else Color("#FFB0A3")))
	for id in avatar_buttons:
		var on: bool = id == avatar
		avatar_buttons[id].theme_type_variation = "DockButtonActive" if on else "RoundButton"
		_frames[id].frame = UITheme.ACCENT if on else UITheme.LINE
		_frames[id].queue_redraw()
	changed.emit()


## True when Save / Start can work.
func is_good() -> bool:
	var renamed: bool = Profile.clean_name(name_field.text) != str(GameManager.state.profile["name"])
	return error() == Profile.R_OK and not (renamed and Profile.rename_wait(GameManager.state, GameManager.clock.call()) > 0)


static func reason_text(reason: String) -> String:
	return UIKit.tr_key("PROFILE_ERR_" + reason.trim_prefix("name_").to_upper()).format({"min": Profile.NAME_MIN, "max": Profile.NAME_MAX})


## Saves; returns true when it worked.
func apply() -> bool:
	return GameManager.set_profile(name_field.text, avatar) == Profile.R_OK
