class_name GuideOverlay
extends Control
## The first steps with Mark, done with the real buttons: each step lights
## one control and waits until the player has really used it. Nothing is
## blocked, and the whole thing can be skipped at any time.

signal finished

var skip_button: Button
var step := 0
var _game: Control
var _steps: Array[Dictionary] = []
var _panel: PanelContainer
var _text: Label
var _ok: Button
var _hand: TextureRect
var _time := 0.0
var _start_bought := 0.0
var _hole := Rect2()


func _init(game: Control) -> void:
	_game = game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 40
	_start_bought = GameManager.state.stat("fuel_purchased_l")
	var up: UpgradeCard = game.upgrade_cards[0]
	_steps = [
		{"text": "GUIDE_1", "target": func() -> Control: return null, "ok": true},
		{"text": "GUIDE_2", "target": func() -> Control: return game.dock_buttons["fuel"], "done": func() -> bool: return game.tab == "fuel"},
		{"text": "GUIDE_3", "target": func() -> Control: return game.fill_button if not game.fill_button.disabled else game.buy_batch_button,
			"done": func() -> bool: return GameManager.state.stat("fuel_purchased_l") > _start_bought or (game.fill_button.disabled and game.buy_batch_button.disabled)},
		{"text": "GUIDE_4", "target": func() -> Control: return game.dock_buttons["upgrades"], "done": func() -> bool: return game.tab == "upgrades"},
		{"text": "GUIDE_5", "target": func() -> Control: return up.buy_button, "done": func() -> bool: return Upgrades.level(GameManager.state, "dispenser_speed") > 0},
		{"text": "GUIDE_6", "target": func() -> Control: return game.goal_chip if game.tab.is_empty() else game.dock_buttons["upgrades"], "ok": true},
	]
	_hand = UIFx.icon_rect("hand", 84)
	add_child(_hand)
	_panel = GameCard.new("paper", UITheme.GOLD, 16.0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_panel.offset_left = 18
	_panel.offset_right = -18
	add_child(_panel)
	var col := UIKit.vbox(_panel, 8)
	var h := UIKit.hbox(col, 14)
	h.add_child(Avatar.new(0, "manager", 92))
	_text = UIKit.text(h, "", "")
	_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := UIKit.hbox(col, 10)
	skip_button = UIKit.button(row, "GUIDE_SKIP", finish, "GhostButton", 64)
	_ok = UIKit.button(row, "COMMON_OK", _next, "BuyButton", 64)


func _ready() -> void:
	_show()


func _show() -> void:
	_text.text = tr(_steps[step]["text"]).format({"name": Profile.name_of(GameManager.state)})
	_ok.visible = _steps[step].get("ok", false)
	UIFx.pop(_panel, 0.03)
	AudioManager.play_sfx("pop")


func _next() -> void:
	if step + 1 >= _steps.size():
		finish()
	else:
		step += 1
		_show()


func _process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	# Not over dialogs, and only on the screen it talks about.
	var busy: bool = not _game.is_visible_in_tree() or (is_instance_valid(UINav.main) and UINav.main.top_dialog() != null)
	visible = not busy
	if busy:
		return
	_time += delta
	var s := _steps[step]
	if s.has("done") and s["done"].call():
		_next()
		return
	var target: Control = s["target"].call()
	_hand.visible = target != null and target.is_visible_in_tree()
	_hole = target.get_global_rect().grow(8) if _hand.visible else Rect2()
	if _hand.visible:
		_hand.global_position = _hole.get_center() + Vector2(-18, 6 + 12.0 * sin(_time * 5.0))
	# The words stay in the upper half, clear of the drawer and the dock.
	_panel.position.y = 236.0 + UINav.safe_top()
	_panel.size.y = 0.0
	queue_redraw()


func _draw() -> void:
	if _hole.size == Vector2.ZERO:
		return
	var sb := UITheme._flat(Color(0, 0, 0, 0), 26)
	sb.border_color = Color(UITheme.ACCENT, 0.65 + 0.35 * sin(_time * 5.0))
	sb.set_border_width_all(6)
	draw_style_box(sb, Rect2(_hole.position - global_position, _hole.size))


func finish() -> void:
	if is_queued_for_deletion():
		return
	GameManager.finish_guide()
	finished.emit()
	queue_free()
