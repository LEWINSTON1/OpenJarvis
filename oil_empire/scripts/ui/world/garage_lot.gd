class_name GarageLot
extends Node3D
## The player's first garage in the 3D world. Customer cars mirror the
## garage simulation exactly: they arrive when a customer arrives, queue in
## the order of the queue, pump at the dispenser while the customer is
## served and drive off when they pay (or give up).
##
## Upgrades show on the lot: the tank grows with storage, the dispenser gets
## a canopy, a billboard appears with customer traffic, a hired attendant
## works by the pump.

const PUMP := Vector3(-10.0, 0, 0.2)
const QUEUE: Array[Vector3] = [Vector3(-14.4, 0, 0.2), Vector3(-18.6, 0, 0.2), Vector3(-22.8, 0, 0.2), Vector3(-27.0, 0, 0.2), Vector3(-31.2, 0, 0.2)]
const ISLAND := Vector3(-10.0, 0, -2.0)
const TANK_AT := Vector3(-3.5, 0, -6.0)
const CUSTOMER_SPEED := 12.0

var hub: WorldHub
var live := true
var _cars: Array[Actors.Vehicle] = []
var _queue: Array[Actors.Vehicle] = []
var _pump_car: Actors.Vehicle
var _keys := {}
var _parts := {}
var _attendant: Actors.Walker
var _hose: Node3D
var _time := 0.0
var _attract := 0.0
var _attract_id := 0


func _init(world: WorldHub, is_live: bool) -> void:
	hub = world
	live = is_live
	name = "GarageLot"


func _ready() -> void:
	var pad := Kit.baked("garage_pad", _pad, false)
	add_child(pad)
	if live:
		GameManager.game_started.connect(reconcile)
		GameManager.customer_arrived.connect(_on_arrived)
		GameManager.customer_service_started.connect(_on_service_started)
		GameManager.customer_served.connect(_on_served)
		GameManager.customer_lost.connect(_on_lost)
		GameManager.fuel_purchased.connect(_on_fuel_purchased)
		GameManager.auto_restocked.connect(_on_fuel_purchased)
		reconcile()


## Number of customer cars on screen (queue, pump, arriving and leaving).
func car_count() -> int:
	return _cars.size()


## Rebuilds the parts that depend on upgrades. Changed parts pop in.
func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var tank_lv := Upgrades.level(st, "tank_capacity") if live else 2
	var pump_lv := Upgrades.level(st, "dispenser_speed") if live else 3
	var sign_lv := Upgrades.level(st, "customer_traffic") if live else 1
	var hired := live and Upgrades.level(st, "fuel_attendant") > 0
	var era := 1
	if live:
		var bought := 0
		for id in st.upgrade_levels:
			bought += int(st.upgrade_levels[id])
		era = 3 if bought >= 24 else (2 if bought >= 9 else 1)
	_place("garage", "garage|%d" % era, func() -> Node3D: return Kit.garage_building(era), Vector3(-17, 0, -6.5), celebrate)
	var tank_h := minf(1.8 + tank_lv * 0.45, 5.4)
	var tank_r := minf(1.2 + tank_lv * 0.08, 1.7)
	_place("tank", "tank|%d" % tank_lv, _tanks.bind(tank_r, tank_h, tank_lv), TANK_AT, celebrate)
	var canopy := 0 if pump_lv < 3 else (1 if pump_lv < 6 else (2 if pump_lv < 12 else 3))
	_place("island", "island|%d" % pump_lv, func() -> Node3D: return _island(canopy, pump_lv), ISLAND, celebrate)
	if sign_lv > 0:
		var big := mini(1 + sign_lv / 3, 3)
		_place("sign", "billboard|%d" % sign_lv, func() -> Node3D: return _billboard(big, sign_lv), Vector3(-25.5, 0, -1.5), celebrate)
	else:
		_remove("sign")
	var places := Upgrades.level(st, "parking") if live else 0
	if places > 0:
		_place("parking", "parking|%d" % places, func() -> Node3D: return _parking(places), Vector3(-24.2, 0, 0.2), celebrate)
	else:
		_remove("parking")
	var modern := Upgrades.level(st, "modern_equipment") if live else 0
	if modern > 0:
		_place("modern", "modern|%d" % modern, func() -> Node3D: return _modern(modern), Vector3(-6.3, 0, -2.6), celebrate)
	else:
		_remove("modern")
	if live and Upgrades.level(st, "auto_checkout") > 0:
		var tills := Upgrades.level(st, "auto_checkout")
		_place("checkout", "checkout|%d" % tills, func() -> Node3D: return _checkout(tills), Vector3(-12.6, 0, -2.0), celebrate)
	else:
		_remove("checkout")
	if _hose == null:
		_hose = Node3D.new()
		_hose.name = "Hose"
		add_child(_hose)
	if hired and _attendant == null:
		var p := Kit.baked("attendant", func() -> Node3D: return Kit.person(4, Toon.BRAND, Toon.BRAND))
		_attendant = Actors.Walker.new(p, Rect2(-12.5, -4.2, 6.0, 1.4), 1.1)
		_attendant.hop = 0.06
		hub.add_actor(_attendant, self)
		if celebrate:
			hub.pop_in(p)
	elif not hired and _attendant != null:
		hub.remove_actor(_attendant)
		_attendant = null


func _place(slot: String, key: String, builder: Callable, at: Vector3, celebrate: bool) -> void:
	if _keys.get(slot, "") == key:
		return
	var old: Node3D = _parts.get(slot)
	var had := old != null
	if had:
		old.queue_free()
	var node := Kit.baked(key, builder)
	node.position = at
	add_child(node)
	_parts[slot] = node
	_keys[slot] = key
	if celebrate:
		hub.pop_in(node, had or slot != "garage")


func _remove(slot: String) -> void:
	if _parts.has(slot):
		(_parts[slot] as Node3D).queue_free()
		_parts.erase(slot)
		_keys.erase(slot)


# --- Simulation mirror ------------------------------------------------------

func reconcile() -> void:
	for c in _cars:
		hub.remove_actor(c)
	_cars.clear()
	_queue.clear()
	_pump_car = null
	if not live:
		return
	var sim: Dictionary = GameManager.state.sim
	var queue: Array = sim.get("queue", [])
	for i in mini(queue.size(), QUEUE.size()):
		_queue.append(_new_car(int(queue[i]["id"]), QUEUE[i]))
	var serving: Dictionary = sim.get("serving", {})
	if not serving.is_empty():
		_pump_car = _new_car(int(serving["id"]), PUMP)


func _new_car(id: int, at: Vector3) -> Actors.Vehicle:
	var color_index := posmod(id, Toon.CAR.size())
	var kind := posmod(id, 3)
	var node := Kit.baked("car|%d|%d" % [color_index, kind], func() -> Node3D: return Kit.car(Toon.CAR[color_index], kind))
	var v := Actors.Vehicle.new(node, at)
	v.id = id
	v.speed = CUSTOMER_SPEED
	hub.add_actor(v, self)
	_cars.append(v)
	return v


func _on_arrived(id: int) -> void:
	var slot := QUEUE[mini(_queue.size(), QUEUE.size() - 1)]
	var way := Highway.way_in().slice(1)  # from the slip road of the motorway
	var car := _new_car(id, way[0])
	car.rush = 24.0
	car.rush_left = 3
	car.go(way.slice(1) + [Vector3(slot.x - 3.5, 0, WorldHub.LANE_IN), Vector3(slot.x - 1.0, 0, 1.6), slot])
	_queue.append(car)


func _on_service_started(id: int) -> void:
	var car := _take_queue(id)
	if car == null:
		car = _new_car(id, PUMP)
	if car.path.size() > 2:  # still on the way: straight to the pump
		car.path[car.path.size() - 1] = PUMP
	else:
		car.go([Vector3(car.node.position.x + 0.5, 0, PUMP.z), PUMP])
	_pump_car = car
	_shift_queue()


func _on_served(id: int, _liters: float, revenue: float) -> void:
	var car := _pump_car if _pump_car != null and _pump_car.id == id else null
	_pump_car = null
	if car == null:
		return
	hub.coin(PUMP + Vector3(0, 2.0, 0))
	if hub.active_view == "home":
		AudioManager.play_sfx("ding")  # the pump's bell: tank full
	hub.float_text(PUMP + Vector3(0, 3.2, 0), "+" + NumberFormat.money(revenue), UITheme.SUCCESS)
	if hub.service.take_visitor(car):
		return
	_leave(car, [Vector3(-5.0, 0, PUMP.z), Vector3(-1.5, 0, WorldHub.LANE_IN)])


func _on_lost(id: int, _reason: String) -> void:
	var car := _take_queue(id)
	if car != null:
		_shift_queue()
		_leave(car, [Vector3(car.node.position.x + 3.0, 0, WorldHub.LANE_IN)])
		return
	# A driver who saw the queue and never stopped.
	var way := Highway.way_in().slice(1)
	_leave(_new_car(id, way[0]), way.slice(1))


func _on_fuel_purchased(liters: float, _cost: float) -> void:
	if liters <= 0.0:
		return
	hub.float_text(TANK_AT + Vector3(0, 6.0, 0), "+" + tr("UNIT_LITERS").format({"value": NumberFormat.compact(liters)}), UITheme.ACCENT_DARK)
	hub.burst(TANK_AT + Vector3(0, 4.0, 0), 8)


func _leave(car: Actors.Vehicle, waypoints: Array) -> void:
	var path := waypoints.duplicate()
	path.append_array(Highway.way_out())
	car.rush = 18.0
	car.rush_left = 8
	car.go(path, true)
	car.speed = CUSTOMER_SPEED


func _take_queue(id: int) -> Actors.Vehicle:
	for i in _queue.size():
		if _queue[i].id == id:
			var car := _queue[i]
			_queue.remove_at(i)
			return car
	return null


func _shift_queue() -> void:
	for i in _queue.size():
		var car := _queue[i]
		var slot := QUEUE[mini(i, QUEUE.size() - 1)]
		if car.path.is_empty():
			car.go([slot])
		else:
			car.path[car.path.size() - 1] = slot


func is_pumping() -> bool:
	if not live or _pump_car == null:
		return false
	var serving: Dictionary = GameManager.state.sim.get("serving", {})
	return not serving.is_empty() and float(serving.get("overhead_left", 0.0)) <= 0.0 and _pump_car.is_stopped()


func tick(dt: float) -> void:
	_time += dt
	# Cars that finished leaving were removed by the hub: forget them.
	_cars = _cars.filter(func(c: Actors.Vehicle) -> bool: return c in hub.actors)
	if not live or hub.attract:
		_attract_loop(dt)
	_update_hose()
	_update_gauge()


## The bubble over the car at the pump: fills as the fuel goes in, so a
## faster dispenser (upgrades) fills it faster.
func _update_gauge() -> void:
	if not live or hub.attract or _pump_car == null or not _pump_car.is_stopped():
		return
	var serving: Dictionary = GameManager.state.sim.get("serving", {})
	if serving.is_empty() or int(serving.get("id", -1)) != _pump_car.id:
		return
	var demand := maxf(0.001, float(serving.get("demand", 1.0)))
	hub.gauge(_pump_car.node, float(serving.get("dispensed", 0.0)) / demand)


## Menu: a customer every few seconds, without the simulation.
func _attract_loop(dt: float) -> void:
	_attract -= dt
	if _attract > 0.0:
		return
	_attract = 3.0
	_attract_id += 1
	var way := Highway.way_in().slice(3)
	var car := _new_car(_attract_id, way[0])
	_cars.erase(car)  # scenery, not a customer of the simulation
	_leave(car, way.slice(1) + [Vector3(PUMP.x - 4.5, 0, WorldHub.LANE_IN), Vector3(PUMP.x - 1.0, 0, 1.6), PUMP, Vector3(-5.0, 0, PUMP.z), Vector3(-1.5, 0, WorldHub.LANE_IN)])
	car.speed = 8.0


## While a car is filling up: fuel drops travel along the hose to the car.
func _update_hose() -> void:
	if _hose == null:
		return
	var pumping := is_pumping()
	_hose.visible = pumping
	if not pumping:
		return
	if _hose.get_child_count() == 0:
		for k in 5:
			var drop := MeshInstance3D.new()
			drop.mesh = Kit.sphere_mesh(0.13, 0.26, 8)
			drop.material_override = Toon.mat(Toon.BRAND, true)
			drop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_hose.add_child(drop)
		var line := MeshInstance3D.new()
		line.name = "line"
		line.mesh = Kit.box_mesh(Vector3(0.08, 0.08, 1.0))
		line.material_override = Toon.mat(Toon.BLACK)
		_hose.add_child(line)
	var a := ISLAND + Vector3(0, 1.1, 0.6)
	var b := PUMP + Vector3(-0.9, 0.9, -0.6)
	var line_node := _hose.get_node("line") as MeshInstance3D
	line_node.position = (a + b) / 2.0
	line_node.basis = Basis.looking_at(b - a, Vector3.UP)
	line_node.scale = Vector3(1, 1, a.distance_to(b))
	for k in 5:
		var t := fmod(_time * 1.4 + k * 0.2, 1.0)
		var drop := _hose.get_child(k) as Node3D
		drop.position = a.lerp(b, t) + Vector3(0, sin(t * PI) * 0.3, 0)


## The storage tank; a second and a third stand beside it at high levels.
static func _tanks(r: float, h: float, level: int) -> Node3D:
	var n := Node3D.new()
	n.add_child(Kit.storage_tank(r, h))
	for i in mini(level / 8, 2):
		var t := Kit.storage_tank(0.95, h * 0.7)
		t.position = Vector3(3.4 if i == 0 else 0.9, 0, 0.2 if i == 0 else 2.9)
		n.add_child(t)
	return n


# --- Models -------------------------------------------------------------------

static func _pad() -> Node3D:
	var p := Node3D.new()
	Kit.ground(p, Vector2(26, 12.5), Toon.CONCRETE, Vector3(-11, 0.06, -4.0), 0.1)
	Kit.ground(p, Vector2(26, 0.3), Toon.WHITE, Vector3(-11, 0.1, 2.2), 0.1)
	# Parking stripes for the queue.
	for q in QUEUE:
		Kit.ground(p, Vector2(0.18, 2.2), Toon.WHITE, q + Vector3(2.1, 0.1, 0), 0.1)
	# Flower beds at the corners.
	for x in [-23.0, 1.0]:
		Kit.ground(p, Vector2(1.6, 1.6), Toon.DIRT, Vector3(x, 0.1, -9.0), 0.12)
		var f := Kit.flowers(int(x))
		f.position = Vector3(x, 0.1, -9.0)
		p.add_child(f)
	return p


## Pump island; `canopy` 0 none, 1 small roof, 2 big branded roof with lights.
## `level`: one more dispenser every four levels (up to four), and a green
## lamp on the island for each level in between, so every purchase shows.
static func _island(canopy: int, level: int = 1) -> Node3D:
	var n := Node3D.new()
	var count := mini(1 + level / 4, 4)
	var wide := maxf(3.4, count * 1.5 + 1.2)
	Kit.box(n, Vector3(wide, 0.25, 1.4), Toon.CONCRETE, Vector3(0, 0.12, 0))
	for i in count:
		var d := Kit.dispenser()
		d.position = Vector3((i - (count - 1) * 0.5) * 1.5, 0.1, 0)
		n.add_child(d)
	for x in [-wide * 0.5 + 0.3, wide * 0.5 - 0.3]:
		Kit.cyl(n, 0.12, 0.9, Toon.YELLOW, Vector3(x, 0.55, 0.5), Vector3.ZERO, -1.0, 8)
	for i in level % 4:
		Kit.part(n, Kit.sphere_mesh(0.13), Color("#5CFF9A"), Vector3((i - 1) * 0.5, 0.3, 0.62), Vector3.ZERO, false, true)
	if canopy >= 1:
		var w := 5.5 if canopy == 1 else 8.0
		for x in [-w / 2.0 + 0.3, w / 2.0 - 0.3]:
			Kit.box(n, Vector3(0.28, 3.8, 0.28), Toon.WHITE, Vector3(x, 1.9, 0.6))
		Kit.box(n, Vector3(w, 0.45, 4.6), Toon.WHITE, Vector3(0, 3.95, 1.0))
		Kit.box(n, Vector3(w + 0.05, 0.22, 4.65), Toon.BRAND, Vector3(0, 3.85, 1.0))
		if canopy == 3:  # the grand canopy: second fascia, light band, crown
			Kit.box(n, Vector3(w + 1.0, 0.3, 5.6), Color("#22406E"), Vector3(0, 4.3, 1.0))
			Kit.part(n, Kit.box_mesh(Vector3(w + 1.04, 0.1, 5.64)), Color("#FFF7C2"), Vector3(0, 4.12, 1.0), Vector3.ZERO, false, true)
			Kit.box(n, Vector3(4.2, 1.3, 0.3), Color("#22406E"), Vector3(0, 5.2, 3.4))
			Highway.text(n, "PETROL", 0.8, Toon.WHITE, Vector3(0, 5.2, 3.57))
		if canopy >= 2:
			for x in [-2.5, 0.0, 2.5]:
				Kit.part(n, Kit.box_mesh(Vector3(0.9, 0.06, 0.5)), Color("#FFF7C2"), Vector3(x, 3.7, 1.0), Vector3.ZERO, false, true)
		if canopy == 2:
			Kit.box(n, Vector3(2.4, 0.8, 0.2), Toon.BRAND, Vector3(0, 4.6, 3.2))
			Kit.box(n, Vector3(2.0, 0.5, 0.22), Toon.WHITE, Vector3(0, 4.6, 3.2))
	return n


## Roadside billboard; `big` 1..3 grows with customer traffic upgrades.
static func _billboard(big: int, level: int = 0) -> Node3D:
	var b := Node3D.new()
	var w := 2.6 + big * 0.9
	var h := 1.6 + big * 0.4
	for x in [-w / 3.0, w / 3.0]:
		Kit.box(b, Vector3(0.2, 3.2 + big * 0.4, 0.2), Toon.METAL_DARK, Vector3(x, (3.2 + big * 0.4) / 2.0, 0))
	var top := 3.2 + big * 0.4
	Kit.box(b, Vector3(w, h, 0.25), Toon.BRAND, Vector3(0, top + h / 2.0 - 0.2, 0))
	Kit.box(b, Vector3(w - 0.4, h - 0.4, 0.27), Toon.WHITE, Vector3(0, top + h / 2.0 - 0.2, 0))
	# A cartoon drop of fuel and a big price on the board.
	Kit.ball(b, 0.35 + big * 0.06, Toon.BRAND, Vector3(-w / 4.0, top + h / 2.0 - 0.2, 0.15))
	Kit.box(b, Vector3(w / 2.4, 0.3, 0.29), Toon.BLACK, Vector3(w / 6.0, top + h / 2.0 - 0.1, 0))
	Kit.box(b, Vector3(w / 3.0, 0.2, 0.29), Toon.RED, Vector3(w / 6.0, top + h / 2.0 - 0.5, 0))
	# A lamp along the top for every level.
	for i in mini(level, 10):
		Kit.part(b, Kit.sphere_mesh(0.13), Color("#FFF7C2"), Vector3(-w / 2.0 + w * (i + 0.5) / mini(level, 10), top + h - 0.12, 0.3), Vector3.ZERO, false, true)
	return b


## Extra waiting places west of the lot.
static func _parking(places: int) -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, Vector2(4.4 * places + 0.6, 4.4), Toon.CONCRETE, Vector3(-2.2 * places, 0.06, 0), 0.12)
	for i in places + 1:
		Kit.ground(n, Vector2(0.15, 3.4), Toon.ROAD_EDGE, Vector3(-4.4 * i, 0.14, 0), 0.04)
	Kit.box(n, Vector3(0.18, 2.8, 0.18), Toon.METAL_DARK, Vector3(-0.6, 1.4, -2.0))
	Kit.box(n, Vector3(1.1, 1.1, 0.16), Toon.ROOF_BLUE, Vector3(-0.6, 2.8, -2.0))
	Kit.box(n, Vector3(0.2, 0.7, 0.2), Toon.WHITE, Vector3(-0.8, 2.8, -2.0))
	return n


## Modern equipment: a digital price totem, air pump and more with the level.
static func _modern(lv: int) -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(1.2, 4.2, 0.4), Toon.BLACK, Vector3(0, 2.1, 0))
	Kit.box(n, Vector3(1.3, 0.8, 0.44), Toon.BRAND, Vector3(0, 3.9, 0))
	for i in lv:
		Kit.part(n, Kit.box_mesh(Vector3(0.9, 0.45, 0.46)), [Color("#7CFFB2"), Color("#FFE66D"), Color("#8FD3F5")][i], Vector3(0, 3.0 - i * 0.7, 0), Vector3.ZERO, false, true)
	if lv >= 2:
		Kit.box(n, Vector3(0.7, 1.3, 0.5), Toon.RED, Vector3(1.6, 0.65, 0))
		Kit.ball(n, 0.28, Toon.WHITE, Vector3(1.6, 1.45, 0))
	return n


## Self-service pay terminals beside the pump.
static func _checkout(tills: int) -> Node3D:
	var n := Node3D.new()
	for i in tills:
		Kit.box(n, Vector3(0.6, 1.5, 0.5), Toon.WHITE, Vector3(-i * 1.0, 0.75, 0))
		Kit.part(n, Kit.box_mesh(Vector3(0.45, 0.5, 0.1)), Color("#8FD3F5"), Vector3(-i * 1.0, 1.2, 0.27), Vector3.ZERO, false, true)
		Kit.box(n, Vector3(0.7, 0.15, 0.6), Toon.BRAND, Vector3(-i * 1.0, 1.55, 0))
	return n


## The intro: Mark walks from the road to the garage door and stays there.
func mark_arrives() -> void:
	var node := Kit.baked("mark", func() -> Node3D: return Kit.person(1, Toon.BRAND, Toon.BRAND_DARK))
	node.scale = Vector3.ONE * 1.35
	var v := Actors.Vehicle.new(node, Vector3(-1.0, 0, 2.6), 180.0)
	v.speed = 2.2
	v.go([Vector3(-11.0, 0, 2.6), Vector3(-13.0, 0, 1.4)])
	hub.add_actor(v, self)
	get_tree().create_timer(60.0).timeout.connect(func() -> void:
		if is_instance_valid(node):
			hub.remove_actor(v))
