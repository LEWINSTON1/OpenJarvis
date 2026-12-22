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

var hub: WorldHub
var _keys := {}
var _parts := {}
## slot -> Array of guest actors or parked cars.
var _guests: Array[Actors.Walker] = []
var _parked := {}
var _brushes: Array[Node3D] = []
var _timer := 0.0
var _foam := 0.0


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
	for id in PLACES:
		var n := 0
		if Sites.level(st, id) > 0:
			var f := Sites.flow(st, cfg, id)
			n = clampi(ceili(float(f["served"]) / maxf(1.0, float(f["capacity"])) * 3.0), 0, 3) if st.sites[id]["open"] else 0
		if int(_parked.get(id, []).size()) == n:
			continue
		for c in _parked.get(id, []):
			c.queue_free()
		var cars: Array[Node3D] = []
		for i in n:
			var c := _vehicle(id, i)
			add_child(c)
			cars.append(c)
		_parked[id] = cars


func _vehicle(id: String, i: int) -> Node3D:
	var at: Vector3 = PLACES[id]
	var k := (i * 4 + absi(hash(id))) % Toon.CAR.size()
	var car := Kit.baked("car|%d|%d" % [k, i % 3], func() -> Node3D: return Kit.car(Toon.CAR[k], i % 3))
	match id:
		"truckpark":
			car.queue_free()
			var t := Kit.baked("lorry|%d" % k, func() -> Node3D: return Kit.tanker(Toon.CAR[k]))
			t.position = at + Vector3(-1.0 + i * 3.2, 0.1, 0.5)
			t.rotation_degrees.y = 90
			return t
		"wash":
			car.position = at + (Vector3(0, 0.15, 0) if i == 0 else Vector3(-1.0 - i * 3.6, 0.1, 4.0))
		"ev":
			car.position = at + Vector3(-3.0 + i * 3.0, 0.1, 1.6)
			car.rotation_degrees.y = 90
		_:
			car.position = at + Vector3(-3.0 + i * 2.6, 0.1, 4.4)
			car.rotation_degrees.y = 90
	return car


func tick(dt: float) -> void:
	_timer += dt
	if _timer >= CHECK_S:
		_timer = 0.0
		_sync_people()
	var washing: bool = not _parked.get("wash", []).is_empty()
	for b in _brushes:
		if is_instance_valid(b) and washing:
			b.rotation.y += dt * 7.0
	if washing and not _brushes.is_empty():
		_foam -= dt
		if _foam <= 0.0:
			_foam = 0.7
			hub.add_actor(Actors.Puff.new(self, PLACES["wash"] + Vector3(randf_range(-1.5, 1.5), 2.6, 1.4), Color("#DDF3FF")))
