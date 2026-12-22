class_name UITheme
extends RefCounted
## Single source of the visual identity: palette, type scale and the Theme
## applied to the whole UI. Screens use the type variations defined here
## instead of per-node style overrides.

# Palette — warm paper background, petrol blue ink, fuel amber accent.
const BG := Color("#EDE8DE")
const BG_DEEP := Color("#E2DBCD")
const CARD := Color("#FFFFFF")
const CARD_ALT := Color("#F7F4EE")
const LINE := Color("#E0D9CB")
const INK := Color("#1F2A36")
const INK_SOFT := Color("#6B7480")
const PRIMARY := Color("#2E4A62")
const PRIMARY_LIGHT := Color("#3D5E7B")
const ACCENT := Color("#E8A33D")
const ACCENT_DARK := Color("#CC8726")
const SUCCESS := Color("#3A9D6E")
const DANGER := Color("#C8553D")
const DISABLED_BG := Color("#D9D3C7")
const DISABLED_FG := Color("#8E949B")

# Type scale (at the 720 px reference width).
const FS_CAPTION := 20
const FS_NAV := 17
const FS_BODY := 24
const FS_LABEL := 26
const FS_VALUE := 30
const FS_TITLE := 36
const FS_HERO := 72

const RADIUS := 18


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = FS_BODY

	# Labels
	t.set_color("font_color", "Label", INK)
	_label_variation(t, "CaptionLabel", FS_CAPTION, INK_SOFT)
	_label_variation(t, "ValueLabel", FS_VALUE, INK)
	_label_variation(t, "TitleLabel", FS_TITLE, INK)
	_label_variation(t, "HeroLabel", FS_HERO, PRIMARY)
	_label_variation(t, "SectionLabel", FS_LABEL, INK)
	_label_variation(t, "WarningLabel", FS_CAPTION, DANGER)

	# Panels / cards
	t.set_stylebox("panel", "PanelContainer", _card(CARD, 20))
	t.set_type_variation("CardAlt", "PanelContainer")
	t.set_stylebox("panel", "CardAlt", _card(CARD_ALT, 16, false))
	t.set_type_variation("NavBar", "PanelContainer")
	var nav := _flat(CARD, 0)
	nav.shadow_color = Color(0, 0, 0, 0.08)
	nav.shadow_size = 10
	nav.set_content_margin_all(10)
	t.set_stylebox("panel", "NavBar", nav)
	t.set_type_variation("Overlay", "PanelContainer")
	t.set_stylebox("panel", "Overlay", _flat(Color(0.08, 0.1, 0.13, 0.55), 0))

	# Buttons
	_button_style(t, "Button", PRIMARY, PRIMARY_LIGHT, PRIMARY.darkened(0.2), Color.WHITE)
	_button_variation(t, "AccentButton", ACCENT, ACCENT.lightened(0.1), ACCENT_DARK, INK)
	_button_variation(t, "DangerButton", DANGER, DANGER.lightened(0.1), DANGER.darkened(0.2), Color.WHITE)
	_button_variation(t, "GhostButton", Color(0, 0, 0, 0), Color(0, 0, 0, 0.04), Color(0, 0, 0, 0.08), PRIMARY)
	var ghost_border := _flat(Color(0, 0, 0, 0), RADIUS)
	ghost_border.border_color = LINE
	ghost_border.set_border_width_all(2)
	ghost_border.set_content_margin_all(14)
	t.set_stylebox("normal", "GhostButton", ghost_border)
	_button_variation(t, "NavButton", Color(0, 0, 0, 0), Color(0, 0, 0, 0.03), Color(0, 0, 0, 0.06), INK_SOFT)
	t.set_color("font_pressed_color", "NavButton", PRIMARY)
	t.set_font_size("font_size", "NavButton", FS_CAPTION)
	_button_variation(t, "NavButtonActive", Color(PRIMARY, 0.1), Color(PRIMARY, 0.14), Color(PRIMARY, 0.18), PRIMARY)
	t.set_font_size("font_size", "NavButtonActive", FS_CAPTION)
	# Up to 6 tabs share 720 px: narrow side padding and a smaller label so
	# "Настройки" / "Промышл." fit without being cut.
	for nav_type in ["NavButton", "NavButtonActive"]:
		t.set_font_size("font_size", nav_type, FS_NAV)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var sb := t.get_stylebox(state, nav_type).duplicate() as StyleBoxFlat
			sb.content_margin_left = 2
			sb.content_margin_right = 2
			t.set_stylebox(state, nav_type, sb)

	# Badge (e.g. rewards waiting on the Missions tab)
	_label_variation(t, "BadgeLabel", FS_CAPTION - 4, Color.WHITE)
	t.set_stylebox("normal", "BadgeLabel", _flat(DANGER, 17))

	# Sliders / toggles
	var track := _flat(LINE, 6)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	var track_fill := _flat(ACCENT, 6)
	track_fill.content_margin_top = 6
	track_fill.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", track_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", track_fill)
	t.set_color("font_color", "CheckButton", INK)
	t.set_color("font_hover_color", "CheckButton", INK)
	t.set_color("font_pressed_color", "CheckButton", INK)
	t.set_color("font_hover_pressed_color", "CheckButton", INK)
	t.set_color("font_focus_color", "CheckButton", INK)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	var on: Texture2D = load("res://assets/icons/toggle_on.svg")
	var off: Texture2D = load("res://assets/icons/toggle_off.svg")
	for icon in ["checked", "checked_mirrored", "checked_disabled", "checked_disabled_mirrored"]:
		t.set_icon(icon, "CheckButton", on)
	for icon in ["unchecked", "unchecked_mirrored", "unchecked_disabled", "unchecked_disabled_mirrored"]:
		t.set_icon(icon, "CheckButton", off)

	# Progress bars
	var bg := _flat(LINE, 8)
	bg.set_content_margin_all(0)
	var fill := _flat(ACCENT, 8)
	fill.set_content_margin_all(0)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_constant("outline_size", "ProgressBar", 0)
	t.set_color("font_color", "ProgressBar", Color(0, 0, 0, 0))
	t.set_font_size("font_size", "ProgressBar", 1)

	# Scroll
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	var grabber := _flat(Color(INK, 0.15), 4)
	t.set_stylebox("grabber", "VScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "VScrollBar", grabber)
	t.set_stylebox("grabber_pressed", "VScrollBar", grabber)

	# Separators
	t.set_constant("separation", "HSeparator", 12)
	var sep := StyleBoxLine.new()
	sep.color = LINE
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	return t


static func _label_variation(t: Theme, name: String, size: int, color: Color) -> void:
	t.set_type_variation(name, "Label")
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)


static func _button_variation(t: Theme, name: String, normal: Color, hover: Color, pressed: Color, fg: Color) -> void:
	t.set_type_variation(name, "Button")
	_button_style(t, name, normal, hover, pressed, fg)


static func _button_style(t: Theme, type: String, normal: Color, hover: Color, pressed: Color, fg: Color) -> void:
	t.set_stylebox("normal", type, _button_box(normal))
	t.set_stylebox("hover", type, _button_box(hover))
	t.set_stylebox("pressed", type, _button_box(pressed))
	t.set_stylebox("hover_pressed", type, _button_box(pressed))
	t.set_stylebox("disabled", type, _button_box(DISABLED_BG))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, type, fg)
	t.set_color("font_disabled_color", type, DISABLED_FG)
	t.set_font_size("font_size", type, FS_BODY)


static func _button_box(color: Color) -> StyleBoxFlat:
	var sb := _flat(color, RADIUS - 4)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


static func _card(color: Color, margin: int, shadow: bool = true) -> StyleBoxFlat:
	var sb := _flat(color, RADIUS)
	sb.set_content_margin_all(margin)
	if shadow:
		sb.shadow_color = Color(0.12, 0.16, 0.2, 0.08)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 3)
	return sb


static func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb
