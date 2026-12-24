class_name ServiceLot
extends Node3D
## Across the road from the garage: the cafe (five looks) and the six other
## objects of the service area. Buildings appear when bought and grow with
## their level; guests and parked vehicles follow the real number of
## customers served.

const CAFE_AT := Vector3(-13, 0, 15.5)
## Site id -> position of its lot.
const PLACES := {
	"shop": Vector3(-23.5, 0, 15.5), "wash": Vector3(-3.0, 0, 15.0), "service": Vector3(7.5, 0, 15.5),
	"ev": Vector3(17.0, 0, 14.5), "truckpark": Vector3(-20, 0, 27), "hotel": Vector3(0, 0, 27.5),
}
const CHECK_S := 2.0
## Parking places per site, and the x of the lane that leads there from the road.
const SPOTS := 3
## Sites where the work on the car itself is worth watching.
const GAUGED: Array[String] = ["wash", "ev", "service"]
const GATES := {"shop": -18.3, "wash": 2.3, "service": 2.3, "ev": 12.4, "truckpark": -18.3, "hotel": 2.3}
## Role -> [where they walk, looks, shirt, cap].
const STAFF_AT := {
	"mechanic": [Rect2(-7.0, 18.0, 8.0, 2.0), 21, Color("#2F6FD1"), Color("#F0A020")],
	"operator": [Rect2(-13.5, -4.0, 8.0, 1.2), 33, Color("#2EA36B"), Color("#2EA36B")],
	"manager": [Rect2(-20.0, -2.6, 6.0, 1.2), 45, Color("#33425E"), Color.TRANSPARENT],
}

var hub: WorldHub
var _keys := {}
var _parts := {}
var _guests: Array[Actors.Walker] = []
## Site id -> {timer, cars [{v, wait, total, spot, here}]}.
var _visits := {}
var _served := {}
var _staff := {}
var _brushes: Array[Node3D] = []
var _timer := 0.0
var _foam := 0.0
var _cups := 3.0


func _init(world: WorldHub) -> void:
	hub = world
	name = "ServiceLot"


func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var lv := Cafe.level(st)
	if lv > 0:
		_place("cafe", "cafe|%d" % lv, func() -> Node3D: return ServiceKit.cafe(lv), CAFE_AT, celebrate)
	elif LockInfo.is_open("cafe"):
		_place("cafe", "for_sale", StationsArea._for_sale, CAFE_AT, false)
	else:
		_place("cafe", "meadow|0", _meadow.bind(0), CAFE_AT, false)
	var i := 0
	for s in Sites.all(cfg):
		var id: String = s["id"]
		var n := Sites.level(st, id)
		if n > 0:
			var size := 1 + mini(2, (n - 1) / 2)
			_place(id, "site|%s|%d" % [id, size], func() -> Node3D: return ServiceKit.site(id, size), PLACES[id], celebrate)
		elif Sites.check_upgrade(st, cfg, id) in [Sites.R_OK, Sites.R_NO_CASH]:
			_place(id, "lot|small", _free_lot, PLACES[id], false)
		else:
			_place(id, "meadow|%d" % (i % 3 + 1), _meadow.bind(i % 3 + 1), PLACES[id], false)
		i += 1
	_sync_people()


func _place(slot: String, key: String, builder: Callable, at: Vector3, celebrate: bool) -> void:
	if _keys.get(slot, "") == key:
		return
	_drop(slot)
	var node := Kit.baked(key, builder)
	node.position = at
	add_child(node)
	_parts[slot] = node
	_keys[slot] = key
	if slot == "wash":
		for x in [-1.5, 1.5]:
			var b := Kit.baked("brush", ServiceKit.brush)
			b.position = Vector3(x, 0.2, 0)
			node.add_child(b)
			_brushes.append(b)
	if celebrate:
		AudioManager.play_sfx("pop")
		hub.add_actor(Actors.Build.new(node, self))


## Land nobody has built on yet: trees, bushes and flowers.
static func _meadow(kind: int) -> Node3D:
	var n := Node3D.new()
	var spots := [Vector2(-3, -2), Vector2(2.6, -1.4), Vector2(-1, 2.2), Vector2(3.4, 2.6), Vector2(-3.8, 1.4), Vector2(0.4, -0.2), Vector2(1.6, 3.2)]
	for i in spots.size():
		var s: Node3D
		match (i + kind) % 5:
			0: s = Kit.tree(i + kind * 7, 1.0)
			1: s = Kit.bush(i + kind)
			2: s = Kit.flowers(i + kind)
			3: s = Kit.pine(i + kind * 3, 0.9)
			_: s = Kit.rock(i + kind)
		s.position = Vector3(spots[i].x, 0, spots[i].y)
		n.add_child(s)
	return n


## A lot that can be bought now: bare ground with a sign.
static func _free_lot() -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, Vector2(7.5, 6.5), Toon.DIRT, Vector3(0, 0.06, 0), 0.08)
	var s := Kit.sale_sign()
	s.position = Vector3(0.6, 0, 1.4)
	n.add_child(s)
	return n


func _drop(slot: String) -> void:
	if _parts.has(slot):
		if slot == "wash":
			_brushes.clear()
		(_parts[slot] as Node3D).queue_free()
		_parts.erase(slot)
		_keys.erase(slot)


func has_building(slot: String) -> bool:
	return _parts.has(slot) and not (_keys[slot] == "for_sale" or _keys[slot] == "lot|small" or _keys[slot].begins_with("meadow"))


## Guests at the cafe and vehicles at the other objects.
func _sync_people() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var want := 0
	if Cafe.level(st) > 0:
		want = clampi(ceili(float(Cafe.flow(st, cfg)["rate"]) / 4.0), 0, 6)
	while _guests.size() < want:
		var i := _guests.size()
		var p := Kit.baked("person|%d" % (i + 10), func() -> Node3D: return Kit.person(i + 10))
		var w := Actors.Walker.new(p, Rect2(CAFE_AT.x - 4.5, CAFE_AT.z + 2.6, 9.0, 2.6), 1.1)
		w.hop = 0.06
		hub.add_actor(w, self)
		_guests.append(w)
	while _guests.size() > want:
		hub.remove_actor(_guests.pop_back())
	_sync_staff()


## People on duty: the mechanic at the wash and workshop, the operator and
## the manager by the garage. They are the employees really hired.
func _sync_staff() -> void:
	var st: GameState = GameManager.state
	for role in STAFF_AT:
		var want := 0
		if not Personnel.in_role(st, role).is_empty() and (role != "mechanic" or Sites.level(st, "wash") > 0):
			want = 1
		var have: Actors.Walker = _staff.get(role)
		if want == 1 and have == null:
			var look: Array = STAFF_AT[role]
			var node := Kit.baked("staff|" + role, func() -> Node3D: return Kit.person(int(look[1]), look[2], look[3]))
			have = Actors.Walker.new(node, look[0], 1.0)
			have.hop = 0.06
			hub.add_actor(have, self)
			_staff[role] = have
		elif want == 0 and have != null:
			hub.remove_actor(have)
			_staff.erase(role)


# --- Visitors ----------------------------------------------------------------

## Seconds between two arrivals, from the customers the site really serves;
## the picture shows a part of them.
static func visit_interval(served_per_min: float) -> float:
	return clampf(24.0 / maxf(0.1, served_per_min), 3.0, 14.0)


## Vehicles drive in from the road, stay as long as the service takes and
## leave. At the wash they go through the tunnel.
func _run_visits(dt: float) -> void:
	var st: GameState = GameManager.state
	for id in PLACES:
		if not _visits.has(id):
			_visits[id] = {"timer": randf() * 4.0, "cars": []}
		var v: Dictionary = _visits[id]
		v["cars"] = v["cars"].filter(func(c: Dictionary) -> bool: return c["v"] in hub.actors)
		for c in v["cars"]:
			var car: Actors.Vehicle = c["v"]
			if car.leaving or not car.is_stopped():
				continue
			if not c["here"]:
				c["here"] = true
				_arrived(id)
			c["wait"] -= dt
			if id in GAUGED:
				hub.gauge(car.node, 1.0 - float(c["wait"]) / float(c["total"]), 3.4, id)
			if c["wait"] <= 0.0:
				hub.coin(car.node.position + Vector3(0, 2.4, 0))
				car.go(_way_out(id, car.node.position), true)
		if Sites.level(st, id) < 1 or not st.sites[id]["open"]:
			continue
		v["timer"] -= dt
		if v["timer"] > 0.0:
			continue
		v["timer"] = visit_interval(float(_served.get(id, 1.0))) * randf_range(0.8, 1.2)
		var places := 1 if id == "wash" else SPOTS
		var used: Array = v["cars"].filter(func(c: Dictionary) -> bool: return not (c["v"] as Actors.Vehicle).leaving).map(func(c: Dictionary) -> int: return c["spot"])
		for i in places:
			if not i in used:
				_drive_in(id, i, v["cars"])
				break


func _arrived(id: String) -> void:
	if id == hub.active_view or hub.active_view in ["home", "cafe"]:
		AudioManager.play_sfx({"wash": "wash", "truckpark": "brake", "service": "wrench"}.get(id, ""))


static func _spot(id: String, i: int) -> Vector3:
	var at: Vector3 = PLACES[id]
	match id:
		"wash":
			return at + Vector3(0, 0.15, 0)
		"truckpark":
			return at + Vector3(-1.0 + i * 3.2, 0.1, 0.5)
		"ev":
			return at + Vector3(-3.0 + i * 3.0, 0.1, 1.6)
	return at + Vector3(-3.0 + i * 2.6, 0.1, 4.4)


func _drive_in(id: String, i: int, list: Array) -> void:
	var k := randi() % Toon.CAR.size()
	var kind := randi() % 3
	var node: Node3D = Kit.baked("lorry|%d" % k, func() -> Node3D: return Kit.tanker(Toon.CAR[k])) if id == "truckpark" \
		else Kit.baked("car|%d|%d" % [k, kind], func() -> Node3D: return Kit.car(Toon.CAR[k], kind))
	var spot := _spot(id, i)
	var gate: float = GATES[id]
	var car := Actors.Vehicle.new(node, Vector3(gate + 45.0, 0, WorldHub.LANE_OUT), 180.0)
	car.speed = 9.0
	car.go([Vector3(gate, 0, WorldHub.LANE_OUT), Vector3(gate, 0, spot.z), spot] if id in ["wash", "ev"] else
		[Vector3(gate, 0, WorldHub.LANE_OUT), Vector3(gate, 0, spot.z + 1.6), Vector3(spot.x + 0.6, 0, spot.z + 1.6), spot])
	hub.add_actor(car, self)
	var stay := {"wash": 5.0, "shop": 6.0, "ev": 12.0, "service": 9.0, "truckpark": 14.0, "hotel": 16.0}[id] as float
	list.append({"v": car, "wait": stay, "total": stay, "spot": i, "here": false})


static func _way_out(id: String, from: Vector3) -> Array:
	var gate: float = GATES[id]
	if id == "wash":  # out at the other end of the tunnel
		gate = -8.2
	return [Vector3(gate, 0, from.z), Vector3(gate, 0, WorldHub.LANE_OUT), Vector3(gate - 60.0, 0, WorldHub.LANE_OUT)]


## Vehicles of a site on screen now.
func visitors(id: String) -> int:
	return _visits.get(id, {"cars": []})["cars"].size()


## The bus of the event "tour_bus" comes to the cafe and leaves again.
func bring_bus() -> void:
	var node := Kit.baked("bus", ServiceKit.bus)
	var bus := Actors.Vehicle.new(node, Vector3(40, 0, WorldHub.LANE_OUT), 180.0)
	bus.speed = 9.0
	bus.go([Vector3(CAFE_AT.x + 2.0, 0, WorldHub.LANE_OUT + 1.6)])
	hub.add_actor(bus, self)
	AudioManager.play_sfx("horn")
	get_tree().create_timer(40.0).timeout.connect(func() -> void:
		if bus in hub.actors:
			bus.go([Vector3(CAFE_AT.x - 8.0, 0, WorldHub.LANE_OUT), Vector3(WorldHub.X_MIN, 0, WorldHub.LANE_OUT)], true))


func tick(dt: float) -> void:
	_timer += dt
	if _timer >= CHECK_S:
		_timer = 0.0
		_sync_people()
		for id in PLACES:
			if Sites.level(GameManager.state, id) > 0:
				_served[id] = float(Sites.flow(GameManager.state, GameManager.config, id)["served"])
	_run_visits(dt)
	_cups -= dt
	if _cups <= 0.0:
		_cups = randf_range(6.0, 11.0)
		if hub.active_view == "cafe" and not _guests.is_empty():
			AudioManager.play_sfx("cups")
	var washing: bool = _visits["wash"]["cars"].any(func(c: Dictionary) -> bool: return c["here"] and not (c["v"] as Actors.Vehicle).leaving)
	for b in _brushes:
		if is_instance_valid(b) and washing:
			b.rotation.y += dt * 7.0
	if washing and not _brushes.is_empty():
		_foam -= dt
		if _foam <= 0.0:
			_foam = 0.35
			hub.add_actor(Actors.Puff.new(self, PLACES["wash"] + Vector3(randf_range(-1.5, 1.5), 2.6, 1.4), Color("#DDF3FF")))
