class_name Highway
extends Node3D
## The motorway behind the player's land: two carriageways with three lanes
## each, a barrier, rails, lamps, signs, billboards, a slip road down to the
## access road, one back up, and a bridge for drivers from the other side.
##
## Passing traffic lives on its own around the place the player looks at.
## Customers use the same roads: way_in() and way_out() are their routes.

const Z := -30.0
## Lane centres, the slow lane first.
const EAST: Array[float] = [-20.6, -24.0, -27.4]
const WEST: Array[float] = [-39.4, -36.0, -32.6]
## One speed per lane, so nobody drives into the car ahead.
const SPEEDS: Array[float] = [15.0, 20.0, 25.0]
const NORTH_EDGE := -41.4
const SOUTH_EDGE := -18.6
## The slip roads, as points on the ground.
const OFF_RAMP: Array[Vector3] = [Vector3(-68, 0, -20.6), Vector3(-54, 0, -17.6), Vector3(-44.5, 0, -12.5), Vector3(-41, 0, -5), Vector3(-41, 0, 3.2)]
const ON_RAMP: Array[Vector3] = [Vector3(5, 0, 3.2), Vector3(5, 0, -8), Vector3(9.5, 0, -13.6), Vector3(23, 0, -17.6), Vector3(38, 0, -20.6)]
const BRIDGE_X := -47.0
const BRIDGE_H := 5.4
const BRIDGE: Array[Vector3] = [Vector3(-47, 0, -58), Vector3(-47, 5.4, -43.5), Vector3(-47, 5.4, -16.5), Vector3(-47, 0, -4), Vector3(-47, 0, 3.2)]
## From the westbound slow lane up to the bridge.
const LOOP: Array[Vector3] = [Vector3(-18, 0, -39.4), Vector3(-30, 0, -43.4), Vector3(-40, 0, -52), Vector3(-45, 0, -58), Vector3(-47, 0, -58)]

var hub: WorldHub
var _cars: Array[Cruiser] = []
var _timers: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _seen_x := INF


func _init(world: WorldHub) -> void:
	hub = world
	name = "Highway"


## The road surfaces go into `ground`, everything standing into `decor`
## (both are merged by the hub).
static func build(ground: Node3D, decor: Node3D) -> void:
	var length := WorldHub.X_MAX - WorldHub.X_MIN + 60.0
	var mid := (WorldHub.X_MIN + WorldHub.X_MAX) / 2.0
	Kit.ground(ground, Vector2(length, 27.0), Toon.GRASS_DARK, Vector3(mid, 0.02, Z), 0.05)
	for z in [-23.9, -36.1]:
		Kit.ground(ground, Vector2(length, 10.6), Toon.ROAD, Vector3(mid, 0.03, z), 0.1)
	for z in [-18.9, -28.9, -31.1, -41.1]:
		Kit.ground(ground, Vector2(length, 0.22), Toon.ROAD_EDGE, Vector3(mid, 0.1, z), 0.05)
	var x := WorldHub.X_MIN - 20.0
	while x < WorldHub.X_MAX + 20.0:
		for z in [-22.3, -25.7, -34.3, -37.7]:
			Kit.ground(ground, Vector2(2.6, 0.2), Toon.ROAD_EDGE, Vector3(x, 0.1, z), 0.05)
		x += 6.5
	for path in [OFF_RAMP, ON_RAMP, LOOP]:
		strip(ground, smooth(path), 4.0, Toon.ROAD, 0.075)
	Kit.ground(ground, Vector2(4.2, 8.0), Toon.ROAD, Vector3(BRIDGE_X, 0.05, -0.5), 0.1)
	Kit.ground(ground, Vector2(4.2, 14.0), Toon.ROAD, Vector3(BRIDGE_X, 0.05, -64.0), 0.1)
	# Barrier in the middle and rails outside, open at the slip roads.
	_long(decor, WorldHub.X_MIN - 20, WorldHub.X_MAX + 20, func(p: Node3D, w: float) -> void:
		Kit.box(p, Vector3(w, 0.75, 0.5), Toon.CONCRETE, Vector3(0, 0.45, Z))
		Kit.box(p, Vector3(w, 0.2, 0.3), Toon.WHITE, Vector3(0, 0.9, Z)))
	for part in [[WorldHub.X_MIN - 20, -70.0, SOUTH_EDGE], [-40.0, 22.0, SOUTH_EDGE], [42.0, WorldHub.X_MAX + 20, SOUTH_EDGE],
			[WorldHub.X_MIN - 20, -34.0, NORTH_EDGE], [-14.0, WorldHub.X_MAX + 20, NORTH_EDGE]]:
		_long(decor, part[0], part[1], func(p: Node3D, w: float) -> void:
			Kit.box(p, Vector3(w, 0.28, 0.12), Toon.METAL, Vector3(0, 0.75, part[2]))
			for i in int(w / 3.0):
				Kit.box(p, Vector3(0.14, 0.75, 0.14), Toon.METAL_DARK, Vector3(-w / 2.0 + 1.5 + i * 3.0, 0.37, part[2])))
	for lx in lamp_x():
		var lamp := Kit.baked("hw_lamp", _lamp)
		lamp.position = Vector3(lx, 0, Z)
		decor.add_child(lamp)
	for g in [[-20.0, false], [-88.0, false], [52.0, true], [112.0, false]]:
		var gantry := Kit.baked("gantry|%s" % g[1], _gantry.bind(g[1]))
		gantry.position = Vector3(g[0], 0, Z)
		decor.add_child(gantry)
	for i in 6:
		var b := Kit.baked("hw_board|%d" % i, _board.bind(i))
		b.position = Vector3([-104.0, -70.0, -8.0, 16.0, 48.0, 92.0][i], 0, -45.0)
		decor.add_child(b)
	for s in [[-60.0, -14.8, "exit"], [-37.6, 0.6, "fuel"], [8.2, 1.4, "highway"]]:
		var sign := Kit.baked("hw_sign|" + s[2], _sign.bind(s[2]))
		sign.position = Vector3(s[0], 0, s[1])
		decor.add_child(sign)
	var bridge := Kit.baked("hw_bridge", _bridge)
	decor.add_child(bridge)


static func lamp_x() -> Array[float]:
	var out: Array[float] = []
	var x := WorldHub.X_MIN + 5.0
	while x < WorldHub.X_MAX:
		out.append(x)
		x += 22.0
	return out


## A long thing cut into pieces of 30, so parts out of view are not drawn.
static func _long(decor: Node3D, from: float, to: float, piece: Callable) -> void:
	var x := from
	while x < to - 0.1:
		var w := minf(30.0, to - x)
		var src := Node3D.new()
		piece.call(src, w)
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.bake_mesh(src)
		src.free()
		mi.position = Vector3(x + w / 2.0, 0, 0)
		decor.add_child(mi)
		x += w


## A path with round bends (Catmull-Rom through the points).
static func smooth(points: Array, steps: int = 6) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in points.size() - 1:
		var a: Vector3 = points[maxi(i - 1, 0)]
		var d: Vector3 = points[mini(i + 2, points.size() - 1)]
		for k in steps:
			out.append((points[i] as Vector3).cubic_interpolate(points[i + 1], a, d, float(k) / steps))
	out.append(points[-1])
	return out


## A strip of road along a path.
static func strip(p: Node3D, path: Array[Vector3], w: float, color: Color, y: float) -> void:
	for i in path.size():
		Kit.cyl(p, w / 2.0, 0.1, color, path[i] + Vector3(0, y - 0.004, 0), Vector3.ZERO, -1.0, 16)
		if i > 0:
			var d := path[i] - path[i - 1]
			Kit.box(p, Vector3(d.length(), 0.1, w), color, (path[i] + path[i - 1]) / 2.0 + Vector3(0, y, 0), Vector3(0, rad_to_deg(atan2(-d.z, d.x)), 0))


# --- Routes of customers ---------------------------------------------------------

## From the motorway to the access road (heading east at its end).
static func way_in(from_north: bool = false) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if from_north:
		out.append(Vector3(6, 0, WEST[0]))
		out.append_array(smooth(LOOP, 3))
		out.append_array(BRIDGE.slice(1))
		out.append(Vector3(BRIDGE_X + 2.0, 0, WorldHub.LANE_IN))
	else:
		out.append(Vector3(-92, 0, EAST[0]))
		out.append_array(smooth(OFF_RAMP, 3))
		out.append(Vector3(OFF_RAMP[-1].x + 2.0, 0, WorldHub.LANE_IN))
	return out


## From the access road back onto the motorway and away.
static func way_out() -> Array[Vector3]:
	var out: Array[Vector3] = [Vector3(ON_RAMP[0].x - 2.5, 0, WorldHub.LANE_IN)]
	out.append_array(smooth(ON_RAMP, 3))
	out.append(Vector3(110, 0, EAST[0]))
	return out


# --- Passing traffic ----------------------------------------------------------------

## Keeps an even flow around `focus_x`, `reach` to both sides.
func tick(dt: float) -> void:
	var focus := hub.focus_x
	var reach := hub.focus_reach
	_cars = _cars.filter(func(c: Cruiser) -> bool: return c in hub.actors)
	var fill := absf(focus - _seen_x) > reach
	_seen_x = focus if fill else move_toward(_seen_x, focus, dt * 30.0)
	for i in 6:
		var dir := 1.0 if i < 3 else -1.0
		var z: float = EAST[i] if i < 3 else WEST[i - 3]
		var speed: float = SPEEDS[i % 3]
		if fill:
			var x := focus - reach + randf() * 20.0
			while x < focus + reach:
				_spawn(i % 3, x, z, dir, speed)
				x += _gap(i % 3)
			_timers[i] = randf() * 1.5
			continue
		_timers[i] -= dt
		if _timers[i] <= 0.0:
			_timers[i] = _gap(i % 3) / speed
			_spawn(i % 3, focus - dir * reach, z, dir, speed)


func _gap(lane: int) -> float:
	return randf_range(15.0, 38.0) * (1.25 if lane == 2 else 1.0) * (1.0 if Toon.high_quality else 1.7) / minf(1.5, hub.road_life())


func _spawn(lane: int, x: float, z: float, dir: float, speed: float) -> void:
	for c in _cars:
		if c.node.position.z == z and absf(c.node.position.x - x) < 10.0:
			return
	var node := vehicle(randi(), [0.5, 0.12, 0.0][lane])
	node.position = Vector3(x, 0, z)
	node.rotation.y = 0.0 if dir > 0.0 else PI
	var c := Cruiser.new(node, dir * speed, hub)
	_cars.append(c)
	hub.add_actor(c)


func count() -> int:
	return _cars.size()


## A car, or with the chance `heavy` a lorry, a tanker or a coach.
static func vehicle(seed_value: int, heavy: float) -> Node3D:
	var k := posmod(seed_value, Toon.CAR.size())
	if float(posmod(seed_value / 7, 100)) < heavy * 100.0:
		match posmod(seed_value / 701, 5):
			0: return Kit.baked("bus", ServiceKit.bus)
			1: return Kit.baked("lorry|%d" % k, func() -> Node3D: return Kit.tanker(Toon.CAR[k]))
		return Kit.baked("box_truck|%d" % k, ServiceKit.box_truck.bind(Toon.CAR[k]))
	var kind := posmod(seed_value / 13, 4)
	if kind == 3:
		return Kit.baked("van|%d" % k, ServiceKit.van.bind(Toon.CAR[k]))
	return Kit.baked("car|%d|%d" % [k, kind], func() -> Node3D: return Kit.car(Toon.CAR[k], kind))


## A vehicle that keeps its lane and speed until it is out of sight.
class Cruiser:
	extends Actors.Actor
	var v := 0.0
	var hub: WorldHub
	var _t := 0.0

	func _init(n: Node3D, velocity: float, world: WorldHub) -> void:
		node = n
		v = velocity
		hub = world
		_t = randf() * 10.0

	func update(dt: float) -> bool:
		_t += dt
		node.position.x += v * dt
		node.position.y = absf(sin(_t * 13.0)) * 0.05
		var off := node.position.x - hub.focus_x
		return absf(off) < hub.focus_reach * 2.2 and not (absf(off) > hub.focus_reach + 4.0 and signf(off) == signf(v))


# --- Models --------------------------------------------------------------------------

static func _lamp() -> Node3D:
	var l := Node3D.new()
	Kit.cyl(l, 0.13, 8.0, Toon.METAL_DARK, Vector3(0, 4.0, 0), Vector3.ZERO, 0.09, 8)
	for s in [-1.0, 1.0]:
		Kit.box(l, Vector3(0.12, 0.12, 3.0), Toon.METAL_DARK, Vector3(0, 7.9, s * 1.5), Vector3(s * 6.0, 0, 0))
		Kit.part(l, Kit.box_mesh(Vector3(0.45, 0.12, 0.9)), Color("#FFF3B0"), Vector3(0, 7.7, s * 2.9), Vector3.ZERO, false, true)
	return l


static func text(p: Node3D, value: String, size: float, color: Color, at: Vector3) -> void:
	var m := TextMesh.new()
	m.text = value
	m.font = ThemeDB.fallback_font  # its outlines never cross, as a mesh needs
	m.font_size = 32
	m.pixel_size = size / 32.0
	m.depth = 0.06
	m.curve_step = 4.0
	Kit.part(p, m, color, at)


## Direction signs over both carriageways.
static func _gantry(oil: bool) -> Node3D:
	var g := Node3D.new()
	for z in [-11.9, 0.0, 11.9]:
		Kit.box(g, Vector3(0.35, 6.6, 0.35), Toon.METAL_DARK, Vector3(0, 3.3, z))
	Kit.box(g, Vector3(0.3, 0.3, 24.0), Toon.METAL_DARK, Vector3(0, 6.6, 0))
	Kit.box(g, Vector3(0.3, 0.2, 24.0), Toon.METAL_DARK, Vector3(0, 5.6, 0))
	var green := Color("#1E8E5A")
	for s in [[-6.2, green], [6.2, Color("#2F6FD1") if oil else green]]:
		var panel := Kit.group(g, "", Vector3(0, 6.3, s[0]))
		panel.rotation_degrees.y = 90
		Kit.box(panel, Vector3(8.6, 2.5, 0.25), Toon.WHITE, Vector3.ZERO)
		Kit.box(panel, Vector3(8.2, 2.1, 0.3), s[1], Vector3.ZERO)
		for i in 3:
			Kit.box(panel, Vector3(0.28, 0.9, 0.34), Toon.WHITE, Vector3(-2.7 + i * 2.7, 0.0, 0))
			Kit.part(panel, Kit.prism_mesh(Vector3(0.9, 0.55, 0.34)), Toon.WHITE, Vector3(-2.7 + i * 2.7, 0.65, 0))
	return g


## Advertising along the far side, facing the player.
static func _board(i: int) -> Node3D:
	var b := Node3D.new()
	for x in [-2.8, 2.8]:
		Kit.box(b, Vector3(0.35, 5.0, 0.35), Toon.METAL_DARK, Vector3(x, 2.5, 0))
	var color: Color = [Color("#17A7A3"), Color("#F4523F"), Color("#22406E"), Color("#8456D8"), Color("#FF9226"), Color("#2FA45F")][i]
	Kit.box(b, Vector3(9.4, 4.4, 0.4), Toon.WHITE, Vector3(0, 6.4, 0))
	Kit.box(b, Vector3(9.0, 4.0, 0.5), color, Vector3(0, 6.4, 0))
	var word: String = ["24/7", "BURGER", "OIL & CO", "HOTEL", "TYRES", "GO!"][i]
	text(b, word, 1.7, Toon.WHITE, Vector3(0.8, 6.5, 0.28))
	Kit.box(b, Vector3(4.4, 0.25, 0.54), Toon.YELLOW, Vector3(0.8, 5.1, 0))
	match i % 3:
		0: Kit.ball(b, 0.8, Toon.YELLOW, Vector3(-3.4, 6.5, 0.3))
		1:
			for k in 3:
				Kit.box(b, Vector3(1.6 - k * 0.2, 0.4, 0.6), [Color("#E9A23B"), Toon.LEAF, Color("#7A4A2B")][k], Vector3(-3.4, 5.9 + k * 0.5, 0.2))
		2:
			Kit.cyl(b, 0.6, 1.5, Toon.BLACK, Vector3(-3.4, 6.4, 0.4), Vector3.ZERO, -1.0, 12)
			Kit.cyl(b, 0.64, 0.3, Toon.YELLOW, Vector3(-3.4, 6.4, 0.4), Vector3.ZERO, -1.0, 12)
	for x in [-3.0, 0.0, 3.0]:
		Kit.part(b, Kit.box_mesh(Vector3(0.7, 0.14, 0.3)), Color("#FFF3B0"), Vector3(x, 8.8, 0.7), Vector3.ZERO, false, true)
	return b


static func _sign(kind: String) -> Node3D:
	var s := Node3D.new()
	Kit.box(s, Vector3(0.18, 2.8, 0.18), Toon.METAL_DARK, Vector3(0, 1.4, 0))
	Kit.box(s, Vector3(2.7, 1.5, 0.16), Toon.WHITE, Vector3(0, 3.3, 0))
	Kit.box(s, Vector3(2.5, 1.3, 0.2), {"exit": Color("#1E8E5A"), "fuel": Color("#2F6FD1"), "highway": Color("#1E8E5A")}[kind], Vector3(0, 3.3, 0))
	text(s, {"exit": "EXIT 7", "fuel": "500 m", "highway": "A1"}[kind], 0.75, Toon.WHITE, Vector3(0, 3.3, 0.11))
	return s


static func _bridge() -> Node3D:
	var b := Node3D.new()
	for i in range(1, BRIDGE.size() - 1):
		var a := BRIDGE[i - 1]
		var c := BRIDGE[i]
		var d := c - a
		var slope := Kit.group(b, "", (a + c) / 2.0)
		slope.rotation.x = -atan2(d.y, d.z)
		Kit.box(slope, Vector3(4.6, 0.5, d.length() + 0.2), Toon.CONCRETE, Vector3(0, -0.22, 0))
		Kit.box(slope, Vector3(4.0, 0.1, d.length() + 0.2), Toon.ROAD, Vector3(0, 0.05, 0))
		for x in [-2.2, 2.2]:
			Kit.box(slope, Vector3(0.22, 0.75, d.length()), Toon.WHITE, Vector3(x, 0.4, 0))
	for z in [-43.0, -30.0, -17.2]:
		Kit.box(b, Vector3(3.6, BRIDGE_H - 0.4, 0.9), Toon.CONCRETE, Vector3(BRIDGE_X, (BRIDGE_H - 0.4) / 2.0, z))
	# Earth under the slopes.
	for s in [[-47.4, 3.4], [-12.6, 3.4]]:
		Kit.box(b, Vector3(3.8, s[1] * 0.8, 4.5), Toon.GRASS_DARK, Vector3(BRIDGE_X, s[1] * 0.4, s[0]))
	return b
