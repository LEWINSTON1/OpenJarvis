class_name ScreenBar
extends PanelContainer
## The sign above every screen except Home, in the colour of the section:
## where you are, and the money at hand. On Settings it also leads back.

const NAMES := {"missions": ["missions", "MIS_TITLE"], "stations": ["station", "STATIONS_TITLE"], "industry": ["industry", "IND_TITLE"],
	"company": ["company", "COMPANY_TITLE"], "map": ["map", "MAP_TITLE"], "settings": ["settings", "SETTINGS_TITLE"]}

var title_label: Label
var cash: ResourceCounter
var back_button: Button
var profile_button: Button
var _pic: TextureRect
var _portrait: Portrait


func _init() -> void:
	theme = UITheme.dark_labels()
	var row := UIKit.hbox(self, 10)
	back_button = UIFx.button("‹", "RoundButton")
	back_button.custom_minimum_size = Vector2(72, 72)
	back_button.add_theme_font_size_override("font_size", 40)
	row.add_child(back_button)
	_pic = UIFx.icon_rect("home", 74)
	row.add_child(_pic)
	title_label = UIFx.label("", "TitleLabel")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.add_theme_font_override("font", UITheme.font(950))
	title_label.add_theme_font_size_override("font_size", 32)
	title_label.add_theme_constant_override("outline_size", 10)
	row.add_child(title_label)
	cash = ResourceCounter.new("cash", "")
	cash.size_flags_horizontal = Control.SIZE_SHRINK_END
	cash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cash.custom_minimum_size.x = 196
	row.add_child(cash)
	profile_button = UIFx.button("", "NavButton")
	profile_button.custom_minimum_size = Vector2(80, 80)
	profile_button.pressed.connect(func() -> void: UINav.open(ProfileSheet.new()))
	row.add_child(profile_button)


func _ready() -> void:
	_portrait = Portrait.of_player(80)
	_portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_button.add_child(_portrait)
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)


func show_for(screen: String) -> void:
	visible = NAMES.has(screen)
	if not visible:
		return
	var c := UITheme.accent(screen)
	add_theme_stylebox_override("panel", UISkin.box(c.lightened(0.1), c.darkened(0.22), {"radius": 30, "lip": 9, "lip_color": UITheme.GOLD.darkened(0.08),
		"square_top": true, "margin": 10, "margin_x": 14, "shadow": 1.0, "gloss": 0.0}))
	title_label.add_theme_color_override("font_outline_color", c.darkened(0.6))
	back_button.visible = screen == "settings"
	_pic.texture = UIFx.icon(NAMES[screen][0])
	title_label.text = NAMES[screen][1]
	UIFx.pop(_pic, 0.2)
	refresh()


func refresh() -> void:
	cash.visible = GameManager.booted
	profile_button.visible = GameManager.booted
	if GameManager.booted and is_visible_in_tree():
		cash.set_money(GameManager.state.cash)
		var p := Player.progress(GameManager.state, GameManager.config)
		_portrait.follow_player()
		_portrait.set_level(Player.level(GameManager.state), p["ratio"])
