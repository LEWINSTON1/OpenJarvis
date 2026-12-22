extends TestCase
## Finger scrolling through real input events: a swipe that starts on a card
## or a button scrolls the screen and never presses the button; a tap still
## presses it; an open dialog keeps the screen beneath still.

const DIR := "user://test_saves_scroll"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_clock: Callable
var now := [2_000_000_000]
var main: Control
## The game runs in a phone-sized viewport so the layout matches a phone.
var phone: SubViewport


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	_orig_clock = GameManager.clock
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.clock = func() -> int: return now[0]
	GameManager.booted = false
	GameManager.running = false
	phone = SubViewport.new()
	phone.size = Vector2i(720, 1280)
	phone.gui_disable_input = false
	host.add_child(phone)
	main = load("res://scenes/main.tscn").instantiate()
	phone.add_child(main)
	await wait_frames(2)
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	veteran(main)
	await wait_frames(1)


func after_each() -> void:
	phone.queue_free()
	await wait_frames(1)
	_wipe()
	SaveManager.save_dir = _orig_dir
	GameManager.state = _orig_state
	GameManager.booted = _orig_booted
	GameManager.running = _orig_running
	GameManager.clock = _orig_clock


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _scroll_of(screen: Control) -> TouchScroll:
	var found := screen.find_children("*", "TouchScroll", true, false)
	assert_eq(found.size(), 1, "screen has one touch scroll area")
	return found[0] as TouchScroll


func _send(ev: InputEvent) -> void:
	phone.push_input(ev)


func _press(pos: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	ev.position = pos
	ev.global_position = pos
	_send(ev)


func _move(pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	_send(ev)


func _swipe(from: Vector2, dy: float) -> void:
	_press(from, true)
	await wait_frames(1)
	var steps := 10
	for i in range(1, steps + 1):
		_move(from + Vector2(0, dy * i / steps), Vector2(0, dy / steps))
		await wait_frames(1)
	_press(from + Vector2(0, dy), false)
	await wait_frames(2)


func _tap(at: Vector2) -> void:
	_press(at, true)
	await wait_frames(1)
	_press(at, false)
	await wait_frames(2)


## The first enabled button whose centre is inside the visible scroll area.
func _visible_button(scroll: TouchScroll) -> Button:
	await wait_frames(2)
	var area := scroll.get_global_rect()
	for node in scroll.find_children("*", "Button", true, false):
		var b := node as Button
		if b.is_visible_in_tree() and not b.disabled and area.has_point(b.get_global_rect().get_center()):
			return b
	return null


func test_swipe_on_a_button_scrolls_and_does_not_press_it() -> void:
	GameManager.state.cash = 1_000_000.0
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.open_tab("fuel")
	await wait_seconds(0.35)
	var scroll := _scroll_of(main.game_screen)
	assert_gt(scroll.get_v_scroll_bar().max_value, scroll.size.y, "Home is taller than the screen")
	var button: Button = await _visible_button(scroll)
	var start := scroll.scroll_vertical
	assert_true(button != null, "a button is on screen")
	var presses := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	var cash: float = GameManager.state.cash
	await _swipe(button.get_global_rect().get_center(), -300.0)
	assert_gt(scroll.scroll_vertical - start, 200, "content followed the finger")
	assert_eq(presses[0], 0, "the swipe did not press the button")
	assert_eq(GameManager.state.cash, cash, "no money spent by the swipe")
	assert_true(button.get_draw_mode() != BaseButton.DRAW_PRESSED and button.get_draw_mode() != BaseButton.DRAW_HOVER_PRESSED, "the button does not stay drawn as pressed")
	# The next tap goes where it lands: the swipe left no button half-pressed.
	var tab: Button = main.game_screen.settings_button
	await _tap(tab.get_global_rect().get_center())
	assert_true(main.settings_screen.visible, "a tap on the Settings tab after a swipe opens Settings")
	assert_eq(presses[0], 0, "the earlier button was not pressed by the later tap")
	main.show_screen(main.SCREEN_HOME)
	await wait_frames(2)
	for i in 8:
		await _swipe(scroll.get_global_rect().get_center(), 300.0)
	assert_eq(scroll.scroll_vertical, 0, "swiping down goes back to the top")


func test_tap_still_presses_the_button() -> void:
	GameManager.state.cash = 1_000_000.0
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.open_tab("fuel")
	await wait_seconds(0.35)
	var scroll := _scroll_of(main.game_screen)
	var button: Button = await _visible_button(scroll)
	var start := scroll.scroll_vertical
	assert_true(button != null, "a button is on screen")
	var presses := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	var at := button.get_global_rect().get_center()
	await _tap(at)
	assert_eq(presses[0], 1, "a tap presses the button")
	# A small wobble while tapping is still a tap (empty the tank so buying
	# is possible again).
	GameManager.state.fuel_l = 0.0
	GameManager.resources_changed.emit()
	await wait_frames(2)
	assert_false(button.disabled, "button can be pressed again")
	_press(at, true)
	await wait_frames(1)
	_move(at + Vector2(0, 6), Vector2(0, 6))
	await wait_frames(1)
	_press(at + Vector2(0, 6), false)
	await wait_frames(2)
	assert_eq(presses[0], 2, "a slightly moving tap presses the button")
	assert_eq(scroll.scroll_vertical, start, "a tap does not scroll")


func test_missions_scroll_from_a_card() -> void:
	main.show_screen(main.SCREEN_MISSIONS)
	await wait_frames(2)
	var scroll := _scroll_of(main.missions_screen)
	var at := Vector2(scroll.get_global_rect().get_center().x, scroll.get_global_rect().end.y - 150)
	assert_true(scroll.get_v_scroll_bar().max_value > scroll.size.y + 400, "missions list is long")
	await _swipe(at, -400.0)
	assert_gt(scroll.scroll_vertical, 300, "missions list scrolled")


func test_tap_on_the_world_closes_the_drawer_and_a_pin_opens_its_page() -> void:
	GameManager.state.fuel_l = 0.0
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.refresh()
	await wait_frames(3)
	var world: WorldWindow = main.game_screen.world_view
	var tank: Dictionary = world.markers[0]
	assert_eq(tank["id"], "tank", "an empty tank has a pin")
	var at := world.camera.unproject_position(tank["pos"])
	assert_eq(world.marker_at(at), "tank")
	main.game_screen._on_world_tapped(at)
	assert_eq(main.game_screen.tab, "fuel", "the pin opens the fuel page")
	await wait_seconds(0.35)
	await _tap(Vector2(300, 330))
	assert_false(main.game_screen.is_drawer_open(), "a tap beside it closes the drawer")


func test_dialog_keeps_the_screen_still() -> void:
	main.show_screen(main.SCREEN_HOME)
	main.game_screen.open_tab("fuel")
	await wait_seconds(0.35)
	var scroll := _scroll_of(main.game_screen)
	var dialog := ConfirmDialog.new("COMMON_OK", "COMMON_OK", "COMMON_OK")
	main.add_child(dialog)
	await wait_frames(2)
	await _swipe(scroll.get_global_rect().get_center(), -300.0)
	assert_eq(scroll.scroll_vertical, 0, "screen under a dialog does not move")
	dialog.queue_free()
	await wait_frames(1)
