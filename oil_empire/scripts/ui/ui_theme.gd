class_name UITheme
extends RefCounted
## Single source of the visual identity: palette, type scale and the Theme
## applied to the whole UI. Screens use the type variations defined here
## instead of per-node style overrides.

# Palette: petroleum navy is the ground of every screen, cream paper and
# coloured glass lie on it, gold and orange mark what matters. Each section
# has its own accent (SECTION). Panels and buttons are drawn by UISkin.
const NAVY := Color("#17305A")
const NAVY_DEEP := Color("#0D1C38")
const NAVY_SOFT := Color("#2A4C83")
const TURQUOISE := Color("#19BDB9")
const GOLD := Color("#FFC93C")
const VIOLET := Color("#8B5CF6")
const SKY := Color("#2F8DFF")
const GREEN := Color("#22B463")
const CREAM := Color("#FFF1D8")
const SLATE := Color("#5A6F92")
## Text on the navy ground.
const ON_DARK := Color("#FFFFFF")
const ON_DARK_SOFT := Color("#B9CBEA")
## Section -> [accent, top of the backdrop, bottom of the backdrop].
const SECTION := {
	"home": [Color("#FF9226"), Color("#20457F"), Color("#0F2143")],
	"menu": [Color("#FF9226"), Color("#20457F"), Color("#0F2143")],
	"stations": [Color("#2F8DFF"), Color("#1D5FB4"), Color("#0E2A5A")],
	"map": [Color("#19BDB9"), Color("#127C8B"), Color("#0A3350")],
	"industry": [Color("#9A6BFF"), Color("#4A3590"), Color("#1D1A47")],
	"company": [Color("#FFB321"), Color("#2D4377"), Color("#141F42")],
	"missions": [Color("#F2517E"), Color("#8A2D6B"), Color("#331748")],
	"settings": [Color("#5E86B8"), Color("#35527F"), Color("#16294B")],
}
static var section := "home"
const BG := Color("#FBF1DE")
const BG_DEEP := Color("#F3E3C4")
const CARD := Color("#FFFFFF")
const CARD_ALT := Color("#FFF8EA")
const LINE := Color("#E6D3B0")
const INK := Color("#22314A")
const INK_SOFT := Color("#66718C")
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

	# Labels (white: the ground is navy; cards switch to ink)
	t.set_color("font_color", "Label", ON_DARK)
	_label_variation(t, "CaptionLabel", FS_CAPTION, ON_DARK_SOFT)
	_label_variation(t, "ValueLabel", FS_VALUE, ON_DARK)
	_label_variation(t, "TitleLabel", FS_TITLE, ON_DARK)
	_label_variation(t, "HeroLabel", FS_HERO, GOLD)
	_label_variation(t, "SectionLabel", FS_LABEL, ON_DARK)
	for heavy in ["TitleLabel", "SectionLabel", "ValueLabel"]:
		t.set_font("font", heavy, font(900))
	t.set_font("font", "HeroLabel", font(950))
	t.set_color("font_outline_color", "HeroLabel", Color("#B85A00"))
	t.set_constant("outline_size", "HeroLabel", 14)
	t.set_color("font_shadow_color", "HeroLabel", Color(0.45, 0.2, 0.0, 0.35))
	t.set_constant("shadow_offset_y", "HeroLabel", 6)
	t.set_constant("shadow_offset_x", "HeroLabel", 0)
	_label_variation(t, "WarningLabel", FS_CAPTION, Color("#FF9C8C"))

	# Panels
	t.set_stylebox("panel", "PanelContainer", UISkin.paper(ACCENT))
	for v in ["CardAlt", "NavBar", "Overlay", "GlassPanel"]:
		t.set_type_variation(v, "PanelContainer")
	t.set_stylebox("panel", "CardAlt", UISkin.box(Color("#FFF9EC"), Color("#FBE9CB"), {"radius": 20, "lip": 0, "rim": LINE, "rim_w": 2.0, "margin": 14}))
	t.set_stylebox("panel", "GlassPanel", UISkin.glass(NAVY))
	t.set_stylebox("panel", "NavBar", UISkin.box(Color("#24477F"), NAVY_DEEP, {"radius": 28, "lip": 0, "rim": Color("#4D7CC4"), "rim_w": 3.0,
		"square_bottom": true, "margin": 8, "shadow": 1.0}))
	t.set_stylebox("panel", "Overlay", _flat(Color(0.03, 0.07, 0.16, 0.72), 0))

	# Buttons. Green buys, orange leads on, blue informs, red warns.
	_skin_button(t, "Button", SKY)
	for v in [["AccentButton", ACCENT], ["BuyButton", GREEN], ["DangerButton", DANGER], ["GoldButton", Color("#FFB321")],
			["GhostButton", SLATE], ["VioletButton", VIOLET], ["TealButton", TURQUOISE]]:
		t.set_type_variation(v[0], "Button")
		_skin_button(t, v[0], v[1])
	for v in [["NavButton", Color(0, 0, 0, 0)], ["NavButtonActive", Color(0, 0, 0, 0)]]:
		t.set_type_variation(v[0], "Button")
		_skin_button(t, v[0], SKY)
		for state in STATES:
			var none := StyleBoxEmpty.new()
			none.content_margin_top = 8
			none.content_margin_bottom = 8
			t.set_stylebox(state, v[0], none)
		t.set_font_size("font_size", v[0], FS_NAV)
	for c in FONT_STATES:
		t.set_color(c, "NavButton", ON_DARK_SOFT)

	# Chips (page and filter choices)
	for chip in [["Chip", Color("#3A5C94")], ["ChipActive", Color("#FFA51F")]]:
		t.set_type_variation(chip[0], "Button")
		_skin_button(t, chip[0], chip[1], 26.0, 8.0)
		t.set_font_size("font_size", chip[0], FS_CAPTION)
	for c in FONT_STATES:
		t.set_color(c, "Chip", Color("#DCE8FF"))
	t.set_stylebox("normal", "LineEdit", _field(LINE))
	t.set_stylebox("focus", "LineEdit", _field(ACCENT))
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("caret_color", "LineEdit", ACCENT_DARK)
	t.set_color("font_placeholder_color", "LineEdit", INK_SOFT)

	# Buttons and bubbles that float over the game world.
	for v in [["RoundButton", NAVY_SOFT], ["DockButton", NAVY_SOFT], ["DockButtonActive", ACCENT]]:
		t.set_type_variation(v[0], "Button")
		_skin_button(t, v[0], v[1], 28.0, 8.0)
		t.set_font_size("font_size", v[0], FS_NAV + 1)

	# Badge (e.g. rewards waiting on the Missions tab)
	_label_variation(t, "BadgeLabel", FS_CAPTION - 4, Color.WHITE)
	var badge := UISkin.own(UISkin.box(Color("#FF7A5C"), Color("#E2331F"), {"radius": 17, "lip": 0, "rim": Color.WHITE, "rim_w": 3.0, "margin": 2, "margin_x": 8}))
	t.set_stylebox("normal", "BadgeLabel", badge)
	t.set_font("font", "BadgeLabel", font(950))

	# Sliders / toggles
	var track := _flat(Color("#33507F"), 10)
	track.content_margin_top = 10
	track.content_margin_bottom = 10
	var track_fill := _flat(ACCENT, 10)
	track_fill.content_margin_top = 10
	track_fill.content_margin_bottom = 10
	for name in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(name, "HSlider", load("res://assets/icons/slider_knob.svg"))
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", track_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", track_fill)
	t.set_color("font_color", "CheckButton", INK)
	t.set_color("font_hover_color", "CheckButton", INK)
	t.set_color("font_pressed_color", "CheckButton", INK)
	t.set_color("font_hover_pressed_color", "CheckButton", INK)
	t.set_color("font_focus_color", "CheckButton", INK)
	t.set_constant("outline_size", "CheckButton", 0)
	t.set_font("font", "CheckButton", font(800))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		t.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	var on: Texture2D = load("res://assets/icons/toggle_on.svg")
	var off: Texture2D = load("res://assets/icons/toggle_off.svg")
	for icon in ["checked", "checked_mirrored", "checked_disabled", "checked_disabled_mirrored"]:
		t.set_icon(icon, "CheckButton", on)
	for icon in ["unchecked", "unchecked_mirrored", "unchecked_disabled", "unchecked_disabled_mirrored"]:
		t.set_icon(icon, "CheckButton", off)

	# Progress bars: a dark groove with a glossy fill
	t.set_stylebox("background", "ProgressBar", bar_groove())
	t.set_stylebox("fill", "ProgressBar", bar_fill(Color("#35D07A")))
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


const STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled"]
const FONT_STATES := ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]


## White outlined text on a glossy face.
static func _skin_button(t: Theme, type: String, c: Color, radius: float = 22.0, margin: float = 12.0) -> void:
	for state in STATES:
		t.set_stylebox(state, type, UISkin.button(c, state, radius, margin))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for k in FONT_STATES:
		t.set_color(k, type, Color.WHITE)
	t.set_color("font_disabled_color", type, Color("#E6ECF5"))
	t.set_color("font_outline_color", type, Color(c.darkened(0.62), 0.85))
	t.set_constant("outline_size", type, 7)
	t.set_font("font", type, font(900))
	t.set_font_size("font_size", type, FS_BODY)
	t.set_constant("h_separation", type, 8)


static var _paper: Theme
static var _dark: Theme


## Label colours for cream cards (ink) and for the navy ground (white). The
## theme of the nearest card wins, so a page never has to care.
static func paper_labels() -> Theme:
	if _paper == null:
		_paper = _labels(INK, INK_SOFT, DANGER)
	return _paper


static func dark_labels() -> Theme:
	if _dark == null:
		_dark = _labels(ON_DARK, ON_DARK_SOFT, Color("#FF9C8C"))
	return _dark


static func _labels(main: Color, soft: Color, warn: Color) -> Theme:
	var t := Theme.new()
	for v in ["Label", "ValueLabel", "TitleLabel", "SectionLabel"]:
		t.set_color("font_color", v, main)
	t.set_color("font_color", "CaptionLabel", soft)
	t.set_color("font_color", "WarningLabel", warn)
	t.set_color("font_color", "HeroLabel", GOLD)
	t.set_color("font_color", "BadgeLabel", Color.WHITE)
	for k in FONT_STATES:
		t.set_color(k, "CheckButton", main)
	return t


static func accent(id: String = "") -> Color:
	return SECTION.get(section if id.is_empty() else id, SECTION["home"])[0]


## The colour the 3D window melts into on the current screen.
static func ground() -> Color:
	return SECTION.get(section, SECTION["home"])[1]


static func bar_groove() -> StyleBoxFlat:
	var sb := _flat(Color("#1B2C4D"), 10)
	sb.border_color = Color("#0B1730")
	sb.set_border_width_all(2)
	sb.set_content_margin_all(0)
	return sb


## The fill of a bar: a light upper edge and a darker lower one.
static func bar_fill(c: Color) -> StyleBoxFlat:
	var sb := _flat(c, 10)
	sb.border_blend = true
	sb.border_color = c.lightened(0.45)
	sb.border_width_top = 5
	sb.set_content_margin_all(0)
	sb.expand_margin_left = -2
	sb.expand_margin_right = -2
	sb.expand_margin_top = -2
	sb.expand_margin_bottom = -2
	return sb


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
