extends TestCase
## The 3D world mirrors the game: plots, wells, the refinery and trucks follow
## the state; purchases pop in; sideways swipes pan the world; the graphics
## setting turns shadows off; actors do not pile up.

const DIR := "user://test_saves_world"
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


func _hub() -> WorldHub:
	return main.world


func _stage(n: int) -> void:
	GameManager.state.stage = n
	GameManager.stage_unlocked.emit(n)
	await wait_frames(1)


func test_station_plot_follows_ownership_and_pumps() -> void:
	var hub := _hub()
	GameManager.state.cash = 1_000_000.0
	await _stage(2)
	assert_eq(hub.stations._keys.get(0), "for_sale", "stage 2: the first plot is for sale")
	assert_true(GameManager.buy_station("roadside"), "bought")
	await wait_frames(1)
	var cfg: GameConfig = GameManager.config
	var pumps := Stations.pumps(cfg, GameManager.state.stations[0])
	assert_eq(hub.stations._keys.get(0), "station|0|%d|0|0|0" % pumps, "the plot shows the station with its pumps")
	assert_true(hub.actors.any(func(a: Actors.Actor) -> bool: return a is Actors.Pop), "the new station pops in")
	GameManager.upgrade_station(0, "pumps")
	await wait_frames(1)
	assert_eq(hub.stations._keys.get(0), "station|0|%d|0|0|0" % (pumps + 1), "an extra pump shows up")


func test_wells_and_refinery_follow_industry() -> void:
	var hub := _hub()
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.cash = 10_000_000.0
	await _stage(4)
	assert_eq(hub.industry._keys.get("refinery"), "construction", "stage 4 without a refinery: construction site")
	Industry.buy_field(st, cfg, "prairie")
	for i in 3:
		Industry.drill_well(st, cfg, 0)
	GameManager.industry_changed.emit("wells")
	await wait_frames(1)
	var jacks := 0
	for k in hub.industry._keys:
		if str(hub.industry._keys[k]).begins_with("jack|prairie"):
			jacks += 1
	assert_eq(jacks, 3, "one pumpjack per well")
	assert_eq(hub.industry._jacks.size(), 3, "all of them animate")
	Industry.build_refinery(st, cfg)
	GameManager.industry_changed.emit("refinery")
	await wait_frames(1)
	assert_eq(hub.industry._keys.get("refinery"), "refinery", "built refinery replaces the site")
	assert_true(is_instance_valid(hub.industry._flame), "the flare stack has a flame")


func test_pumpjacks_move_only_while_wells_produce() -> void:
	var hub := _hub()
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.cash = 10_000_000.0
	await _stage(3)
	Industry.buy_field(st, cfg, "prairie")
	Industry.drill_well(st, cfg, 0)
	GameManager.industry_changed.emit("wells")
	await wait_frames(1)
	var beam: Node3D = hub.industry._jacks[0]["beam"]
	st.industry["status"]["wells"] = Industry.STATUS_NO_CASH
	var before := beam.rotation.z
	hub.industry.tick(0.5)
	assert_eq(beam.rotation.z, before, "no money: the pumpjack stands still")
	st.industry["status"]["wells"] = Industry.STATUS_OK
	hub.industry.tick(0.5)
	assert_true(beam.rotation.z != before, "producing: the beam rocks")


func test_truck_position_follows_logistics() -> void:
	var hub := _hub()
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.cash = 10_000_000.0
	await _stage(2)
	GameManager.buy_station("roadside")
	await _stage(5)
	assert_true(Logistics.buy_truck(st, cfg)["ok"], "truck bought")
	GameManager.logistics_changed.emit("truck")
	await wait_frames(1)
	var fleet := hub.fleet
	var truck: Dictionary = Logistics.trucks(st)[0]
	assert_eq(fleet.truck_place(0, truck)["pos"], FleetArea.slot(0), "idle: parked at the depot")
	var load_s := cfg.log_sub("truck", "load_s")
	var trip := Logistics.trip_time(st, cfg, 1.0)
	truck["phase"] = Logistics.OUT
	truck["job"] = {"kind": "station", "index": 0}
	truck["t"] = load_s + trip
	assert_eq(fleet.truck_place(0, truck)["pos"], FleetArea.slot(0), "just dispatched: still at the depot")
	truck["t"] = load_s * (1.0 - FleetArea.LOAD_DRIVE) + trip
	assert_near(fleet.truck_place(0, truck)["pos"], FleetArea.REF_BAY, "loading at the refinery")
	truck["t"] = 0.0
	assert_near(fleet.truck_place(0, truck)["pos"], StationsArea.delivery_point(0), "arrived at the station")
	truck["t"] = trip / 2.0
	var mid: Vector3 = fleet.truck_place(0, truck)["pos"]
	assert_true(mid.x < FleetArea.REF_BAY.x and mid.x > StationsArea.delivery_point(0).x, "half way: between refinery and station")
	truck["phase"] = Logistics.BACK
	truck["t"] = 0.0
	assert_near(fleet.truck_place(0, truck)["pos"], FleetArea.slot(0), "back home")
	# On screen, the truck node follows.
	truck["phase"] = Logistics.OUT
	truck["t"] = trip / 2.0
	fleet.tick(0.016)
	assert_eq(fleet._trucks[0].position, mid, "the 3D truck is where the game says")


func assert_near(a: Vector3, b: Vector3, msg: String) -> void:
	assert_true(a.distance_to(b) < 0.01, "%s: %s vs %s" % [msg, a, b])


func test_along_polyline() -> void:
	var pts: Array[Vector3] = [Vector3.ZERO, Vector3(10, 0, 0), Vector3(10, 0, 10)]
	assert_eq(FleetArea.along(pts, 0.0), Vector3.ZERO)
	assert_eq(FleetArea.along(pts, 0.25), Vector3(5, 0, 0))
	assert_eq(FleetArea.along(pts, 0.75), Vector3(10, 0, 5))
	assert_eq(FleetArea.along(pts, 2.0), Vector3(10, 0, 10), "clamped")


func test_sideways_swipe_pans_the_world_not_the_screen() -> void:
	main.show_screen(main.SCREEN_HOME)
	await wait_frames(2)
	var window: WorldWindow = main.game_screen.world_view
	var scroll: TouchScroll = main.game_screen.find_children("*", "TouchScroll", true, false)[0]
	var at := window.get_global_rect().get_center()
	var cam_before := window.camera.global_position
	_press(at, true)
	await wait_frames(1)
	for i in range(1, 11):
		_move(at + Vector2(-20.0 * i, 2.0 * i), Vector2(-20, 2))
		await wait_frames(1)
	_press(at + Vector2(-200, 20), false)
	for i in 20:
		await wait_frames(1)
	assert_true(window.camera.global_position.x > cam_before.x + 1.0, "dragging left moves the view along the road")
	assert_eq(scroll.scroll_vertical, 0, "the screen did not scroll")
	assert_false(main.game_screen.is_drawer_open())
	# A swipe up on the picture pulls the drawer out, a swipe down puts it back.
	var z_before := window.camera.global_position.z
	await _vertical(at, -300.0)
	await wait_frames(20)
	assert_false(main.game_screen.is_drawer_open(), "a swipe up in the middle moves over the land")
	assert_true(window.camera.global_position.z > z_before + 1.0, "southwards")
	await _vertical(Vector2(at.x, window.get_global_rect().position.y + window.size.y * 0.8), -300.0)
	assert_true(main.game_screen.is_drawer_open(), "a swipe up near the dock opens the drawer")
	await wait_frames(30)
	await _vertical(Vector2(at.x, 330), 120.0)
	assert_false(main.game_screen.is_drawer_open(), "a swipe down closes it")


func _vertical(from: Vector2, dy: float) -> void:
	_press(from, true)
	await wait_frames(1)
	for i in range(1, 11):
		_move(from + Vector2(0, dy * i / 10.0), Vector2(0, dy / 10.0))
		await wait_frames(1)
	_press(from + Vector2(0, dy), false)
	await wait_frames(2)


func test_quality_setting_turns_shadows_off() -> void:
	var hub := _hub()
	Settings.set_value("graphics_high", false)
	assert_false(hub.sun.shadow_enabled, "low quality: no shadows")
	assert_eq(main.game_screen.world_view.viewport.msaa_3d, Viewport.MSAA_DISABLED, "low quality: no smoothing")
	Settings.set_value("graphics_high", true)
	assert_true(hub.sun.shadow_enabled, "high quality: shadows")


func test_actors_do_not_pile_up() -> void:
	var hub := _hub()
	var start := hub.actors.size()
	for i in 1200:
		hub._process(0.1)  # two simulated minutes of traffic
	assert_le(hub.actors.size(), start + 40, "passing cars leave the world")
	for c in hub.actors:
		assert_true(is_instance_valid(c.node), "every actor has its model")


# --- 2.1: buying and building by touch on the home map ---


func _home() -> GameScreen:
	main.show_screen(main.SCREEN_HOME)
	GameManager.state.cash = 1e6
	GameManager.state.player["level"] = 12
	GameManager.state.player["bonus_xp"] = Player.xp_for(GameManager.config, 12)
	GameManager.state.brand["reputation"] = 80.0
	return main.game_screen


func test_buy_land_preview_and_build() -> void:
	var home := _home()
	await wait_frames(3)
	var lot := _hub().service
	assert_eq(ServiceLot.plot_state("a2"), "sale")
	var at := home.world_view.camera.unproject_position(ServiceLot.center("a2"))
	home._on_world_tapped(at)
	assert_eq(home.tab, "plot", "a tap on the ground opens the plot")
	assert_eq(home.plot_box.plot_id, "a2")
	home.plot_box.buy_button.pressed.emit()
	assert_true(Land.owned(GameManager.state, "a2"))
	assert_eq(ServiceLot.plot_state("a2"), "site")
	await wait_frames(4)
	home.plot_box.choose_buttons["cafe"].pressed.emit()
	assert_true(lot.ghost_shown(), "the cafe is shown before it is paid")
	assert_eq(Cafe.level(GameManager.state), 0)
	await wait_frames(4)
	home.plot_box.build_button.pressed.emit()
	assert_eq(Land.plot_of(GameManager.state, "cafe"), "a2")
	assert_false(lot.ghost_shown())
	await wait_frames(4)
	assert_true(lot.has_building("cafe"))
	home.close_drawer()
	assert_true(home.world_view._focus.is_empty(), "the camera is free again")


func test_shop_and_wash_get_their_plots_and_visitors() -> void:
	var home := _home()
	GameManager.buy_plot("a2")
	GameManager.buy_plot("a3")
	assert_true(GameManager.build_on("shop", "a3"))
	assert_true(GameManager.build_on("wash", "a2"))
	await wait_frames(3)
	var hub := _hub()
	assert_true(hub.service.has_building("shop") and hub.service.has_building("wash"))
	GameManager.running = true
	var seen := {}
	for i in 1500:
		hub.service.tick(0.1)
		hub.highway.tick(0.1)
		for a in hub.actors.duplicate():
			if not is_instance_valid(a.node) or not a.update(0.1):
				hub.remove_actor(a)
		for id in ["shop", "wash"]:
			if hub.service.visitors(id) > 0:
				seen[id] = true
	assert_eq(seen.size(), 2, "both have customers")
	assert_true(hub.service.visitors("shop") <= ServiceLot.SPOTS * 2, "a few parked, a few driving off")
	assert_true(hub.highway.count() < 45, "motorway traffic stays bounded")
	assert_true(GameManager.move_building("shop", "a2") == false, "taken")
	home.refresh()


func test_camera_pans_zooms_and_is_remembered() -> void:
	var home := _home()
	await wait_frames(3)
	var w := home.world_view
	var width := w.camera.size
	w.zoom_by(1.7)
	await wait_seconds(0.8)
	assert_true(w.camera.size > width * 1.4, "zoomed out")
	assert_true(w.is_moved())
	for i in 20:
		w.zoom_by(0.5)
	assert_true(w._zoom_target * w.view()["size"] > 16.0, "never too close")
	var kept := w.camera_state()
	w.reset_camera()
	w.restore_camera(kept)
	assert_eq(w.camera_state(), kept)
	w.restore_camera(["x", null])
	assert_eq(w.camera_state(), kept, "a broken setting is ignored")
	w.reset_camera()


func test_vehicles_keep_their_distance() -> void:
	var hub := _hub()
	var a := Actors.Vehicle.new(Highway.vehicle(1, 0.0), Vector3(0, 0, 400))
	var b := Actors.Vehicle.new(Highway.vehicle(2, 0.0), Vector3(-6, 0, 400))
	hub.add_actor(a)
	hub.add_actor(b)
	a.speed = 3.0
	b.speed = 12.0
	a.go([Vector3(60, 0, 400)])
	b.go([Vector3(60, 0, 400)])
	for i in 100:
		hub._keep_distance()
		a.update(0.05)
		b.update(0.05)
		assert_true(a.node.position.x - b.node.position.x > 1.8, "no overlap at step %d" % i)
	hub.remove_actor(a)
	hub.remove_actor(b)


## 2.1.1: touches as an iPhone sends them, each with a new number. A drawer
## opened under the finger must not leave that finger "down".
func test_tabs_open_again_after_touches_with_new_numbers() -> void:
	var home := _home()
	await wait_frames(3)
	var number := 100
	for round in 3:
		for id in ["upgrades", "fuel", "lot"]:
			number += 1
			await _finger(home.dock_buttons[id].get_global_rect().get_center(), number)
			assert_eq(home.tab, id, "touch %d opens %s" % [number, id])
			await wait_seconds(0.35)
			home.close_drawer()
			await wait_seconds(0.35)
	assert_true(home.world_view._fingers.is_empty())


## The engine sends the mouse event made from a touch before the touch itself.
func _finger(at: Vector2, number: int) -> void:
	for down in [true, false]:
		_press(at, down)
		var e := InputEventScreenTouch.new()
		e.index = number
		e.position = at
		e.pressed = down
		phone.push_input(e)
		await wait_frames(2)
