class_name UITheme
extends RefCounted
## Single source of the visual identity: palette, type scale and the Theme
## applied to the whole UI. Screens use the type variations defined here
## instead of per-node style overrides.

# Palette — cartoon: warm cream background, navy ink, bright fuel orange,
# sky blue and grass green. Chunky buttons and cards have a darker "lip".
const BG := Color("#FBF1DE")
const BG_DEEP := Color("#F3E3C4")
const CARD := Color("#FFFFFF")
const CARD_ALT := Color("#FFF8EA")
const LINE := Color("#EADBC0")
const INK := Color("#22314A")
const INK_SOFT := Color("#76809A")
const PRIMARY := Color("#2F7DE1")
const PRIMARY_LIGHT := Color("#4A92EE")
const ACCENT := Color("#FF9F1C")
const ACCENT_DARK := Color("#E07800")
const SUCCESS := Color("#28A960")
const DANGER := Color("#EE5440")
const DISABLED_BG := Color("#E6DCCB")
const DISABLED_FG := Color("#A39A8A")
## Tints for the resource counters.
const TINT_CASH := Color("#E3F7E9")
const TINT_FUEL := Color("#FFEBD1")
const TINT_INCOME := Color("#E1EEFF")

# Type scale (at the 720 px reference width).
const FS_CAPTION := 20
const FS_NAV := 17
const FS_BODY := 24
const FS_LABEL := 26
const FS_VALUE := 30
const FS_TITLE := 36
const FS_HERO := 72

const RADIUS := 24
## Height of the darker lip under buttons and cards (pressed buttons sink).
const LIP := 6

const FONT_PATH := "res://assets/fonts/Nunito-Variable.ttf"
static var _fonts: Dictionary = {}


## The game font (Nunito, SIL OFL) at a weight: 600 body, 800 bold, 900 black.
static func font(weight: int = 700) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var base: FontFile = load(FONT_PATH)
	var v := FontVariation.new()
	v.base_font = base
	var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	v.variation_opentype = {tag: weight}
	_fonts[weight] = v
	return v


static func build() -> Theme:
	var t := Theme.new()
	t.default_font = font(700)
	t.default_font_size = FS_BODY

	# Labels
	t.set_color("font_color", "Label", INK)
	_label_variation(t, "CaptionLabel", FS_CAPTION, INK_SOFT)
	_label_variation(t, "ValueLabel", FS_VALUE, INK)
	_label_variation(t, "TitleLabel", FS_TITLE, INK)
	_label_variation(t, "HeroLabel", FS_HERO, ACCENT)
	_label_variation(t, "SectionLabel", FS_LABEL, INK)
	for heavy in ["TitleLabel", "SectionLabel", "ValueLabel"]:
		t.set_font("font", heavy, font(850))
	t.set_font("font", "HeroLabel", font(950))
	t.set_color("font_outline_color", "HeroLabel", Color("#B85A00"))
	t.set_constant("outline_size", "HeroLabel", 14)
	t.set_color("font_shadow_color", "HeroLabel", Color(0.45, 0.2, 0.0, 0.35))
	t.set_constant("shadow_offset_y", "HeroLabel", 6)
	t.set_constant("shadow_offset_x", "HeroLabel", 0)
	_label_variation(t, "WarningLabel", FS_CAPTION, DANGER)

	# Panels / cards
	t.set_stylebox("panel", "PanelContainer", _card(CARD, 20))
	t.set_type_variation("CardAlt", "PanelContainer")
	t.set_stylebox("panel", "CardAlt", _card(CARD_ALT, 16, false))
	t.set_type_variation("NavBar", "PanelContainer")
	var nav := _flat(CARD, 0)
	nav.border_color = LINE
	nav.border_width_top = 3
	nav.expand_margin_bottom = 200
	nav.shadow_color = Color(0, 0, 0, 0.08)
	nav.shadow_size = 10
	nav.set_content_margin_all(10)
	t.set_stylebox("panel", "NavBar", nav)
	t.set_type_variation("Overlay", "PanelContainer")
	t.set_stylebox("panel", "Overlay", _flat(Color(0.08, 0.1, 0.13, 0.55), 0))

	# Buttons
	_button_style(t, "Button", PRIMARY, PRIMARY_LIGHT, PRIMARY.darkened(0.1), Color.WHITE)
	_button_variation(t, "AccentButton", ACCENT, ACCENT.lightened(0.1), ACCENT.darkened(0.05), Color.WHITE)
	_button_variation(t, "DangerButton", DANGER, DANGER.lightened(0.1), DANGER.darkened(0.1), Color.WHITE)
	for chunky in ["Button", "AccentButton", "DangerButton"]:
		_chunky(t, chunky)
	_button_variation(t, "GhostButton", Color(0, 0, 0, 0), Color(0, 0, 0, 0.04), Color(0, 0, 0, 0.08), PRIMARY)
	var ghost_border := _flat(Color(0, 0, 0, 0), RADIUS)
	ghost_border.border_color = LINE
	ghost_border.set_border_width_all(2)
	ghost_border.set_content_margin_all(14)
	t.set_stylebox("normal", "GhostButton", ghost_border)
	_button_variation(t, "NavButton", Color(0, 0, 0, 0), Color(0, 0, 0, 0.03), Color(0, 0, 0, 0.06), INK_SOFT)
	t.set_color("font_pressed_color", "NavButton", PRIMARY)
	t.set_font_size("font_size", "NavButton", FS_CAPTION)
	_button_variation(t, "NavButtonActive", Color(ACCENT, 0.18), Color(ACCENT, 0.22), Color(ACCENT, 0.28), ACCENT_DARK)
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

	# Chips (page and filter choices)
	for chip in [["Chip", CARD, INK_SOFT], ["ChipActive", ACCENT, Color.WHITE]]:
		_button_variation(t, chip[0], chip[1], (chip[1] as Color).darkened(0.03), (chip[1] as Color).darkened(0.08), chip[2])
		t.set_font_size("font_size", chip[0], FS_CAPTION)
		t.set_font("font", chip[0], font(850))
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var sb := t.get_stylebox(state, chip[0]).duplicate() as StyleBoxFlat
			sb.set_corner_radius_all(24)
			sb.border_color = LINE if chip[0] == "Chip" else ACCENT_DARK
			sb.set_border_width_all(2)
			t.set_stylebox(state, chip[0], sb)
	t.set_stylebox("normal", "LineEdit", _field(LINE))
	t.set_stylebox("focus", "LineEdit", _field(ACCENT))
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("caret_color", "LineEdit", ACCENT_DARK)
	t.set_color("font_placeholder_color", "LineEdit", INK_SOFT)

	# Pills and round buttons that float over the game world.
	_button_variation(t, "RoundButton", CARD, CARD, CARD_ALT, INK)
	_button_variation(t, "DockButton", CARD, CARD, CARD_ALT, INK)
	_button_variation(t, "DockButtonActive", Color("#FFE4BC"), Color("#FFE4BC"), Color("#FFDCA8"), ACCENT_DARK)
	for kind in ["RoundButton", "DockButton", "DockButtonActive"]:
		_chunky(t, kind)
		t.set_color("font_shadow_color", kind, Color(0, 0, 0, 0))
		t.set_font_size("font_size", kind, FS_NAV + 1)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var sb := t.get_stylebox(state, kind).duplicate() as StyleBoxFlat
			sb.border_color = Color("#E3CFA8") if kind != "DockButtonActive" else ACCENT
			sb.set_corner_radius_all(26)
			for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP]:
				sb.set_border_width(side, 2)
				sb.set_content_margin(side, 8)
			sb.shadow_color = Color(0.2, 0.15, 0.05, 0.2)
			sb.shadow_size = 7
			sb.shadow_offset = Vector2(0, 3)
			t.set_stylebox(state, kind, sb)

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
	var fill := _flat(SUCCESS, 8)
	fill.set_content_margin_all(0)
	fill.border_width_bottom = 3
	fill.border_color = SUCCESS.darkened(0.2)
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
		# A soft cartoon "lip" under the card instead of a blurry shadow.
		sb.set_border_width_all(2)
		sb.border_width_bottom = 7
		sb.border_color = Color(LINE, 1.0)
		sb.content_margin_bottom = margin + 5
		sb.shadow_color = Color(0.45, 0.3, 0.1, 0.06)
		sb.shadow_size = 6
		sb.shadow_offset = Vector2(0, 4)
	return sb


## Chunky button: a darker lip under it; when pressed the lip shrinks and
## the face moves down, like a real button. White text with an outline.
static func _chunky(t: Theme, type: String) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := t.get_stylebox(state, type).duplicate() as StyleBoxFlat
		var pressed: bool = state == "pressed" or state == "hover_pressed"
		var base_color: Color = sb.bg_color
		sb.border_color = base_color.darkened(0.28) if state != "disabled" else DISABLED_BG.darkened(0.12)
		sb.border_width_bottom = 2 if pressed else LIP
		# Same total height in every state (no layout jump); pressed, the face
		# is drawn lower and the text follows it.
		sb.content_margin_top = 14 + (LIP - 2 if pressed else 0)
		sb.content_margin_bottom = 14 + (2 if pressed else LIP)
		sb.expand_margin_top = -(LIP - 2) if pressed else 0.0
		t.set_stylebox(state, type, sb)
	t.set_font("font", type, font(850))
	t.set_color("font_shadow_color", type, Color(0, 0, 0, 0.22))
	t.set_constant("shadow_offset_x", type, 0)
	t.set_constant("shadow_offset_y", type, 2)


static func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb


## A text field: white with a visible border.
static func _field(border: Color) -> StyleBoxFlat:
	var s := _flat(CARD, 14)
	s.set_border_width_all(3)
	s.border_color = border
	s.content_margin_left = 18
	s.content_margin_right = 18
	return s
