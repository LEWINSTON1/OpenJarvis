class_name ScreenBar
extends PanelContainer
## The orange sign above every screen except Home: where you are, and the
## money at hand. On Settings it also leads back.

const NAMES := {"missions": ["missions", "MIS_TITLE"], "stations": ["station", "STATIONS_TITLE"], "industry": ["industry", "IND_TITLE"],
	"company": ["company", "COMPANY_TITLE"], "map": ["map", "MAP_TITLE"], "settings": ["settings", "SETTINGS_TITLE"]}

var title_label: Label
var cash: ResourceCounter
var back_button: Button
var profile_button: Button
var _tile: IconTile
var _portrait: Portrait


func _init() -> void:
	var sb := UITheme._flat(UITheme.ACCENT, 0)
	sb.corner_radius_bottom_left = 28
	sb.corner_radius_bottom_right = 28
	sb.border_color = Color("#C96A00")
	sb.border_width_bottom = 6
	sb.expand_margin_top = 200
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 16
	add_theme_stylebox_override("panel", sb)
	var row := UIKit.hbox(self, 12)
	back_button = UIFx.button("‹", "RoundButton")
	back_button.custom_minimum_size = Vector2(72, 72)
	back_button.add_theme_font_size_override("font_size", 40)
	row.add_child(back_button)
	_tile = UIFx.icon_tile("home", 72)
	row.add_child(_tile)
	title_label = UIFx.label("", "TitleLabel")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.add_theme_color_override("font_color", Color.WHITE)
	title_label.add_theme_color_override("font_shadow_color", Color(0.4, 0.2, 0.0, 0.5))
	title_label.add_theme_constant_override("shadow_offset_y", 3)
	title_label.add_theme_constant_override("shadow_offset_x", 0)
	title_label.add_theme_font_size_override("font_size", 31)
	row.add_child(title_label)
	cash = ResourceCounter.new("cash", "", false, UITheme.TINT_CASH)
	cash.size_flags_horizontal = Control.SIZE_SHRINK_END
	cash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cash.custom_minimum_size.x = 188
	row.add_child(cash)
	profile_button = UIFx.button("", "GhostButton")
	profile_button.flat = true
	profile_button.custom_minimum_size = Vector2(76, 76)
	profile_button.pressed.connect(func() -> void: UINav.open(ProfileSheet.new()))
	row.add_child(profile_button)


func _ready() -> void:
	_portrait = Portrait.of_player(76)
	_portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_button.add_child(_portrait)
	GameManager.resources_changed.connect(refresh)
	GameManager.game_started.connect(refresh)


func show_for(screen: String) -> void:
	visible = NAMES.has(screen)
	if not visible:
		return
	back_button.visible = screen == "settings"
	_tile.set_icon(NAMES[screen][0])
	title_label.text = NAMES[screen][1]
	refresh()


func refresh() -> void:
	cash.visible = GameManager.booted
	profile_button.visible = GameManager.booted
	if GameManager.booted and is_visible_in_tree():
		cash.set_money(GameManager.state.cash)
		var p := Player.progress(GameManager.state, GameManager.config)
		_portrait.follow_player()
		_portrait.set_level(Player.level(GameManager.state), p["ratio"])
