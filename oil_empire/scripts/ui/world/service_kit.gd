class_name ServiceKit
extends RefCounted
## Models of the service area, built from Kit's primitives. Fronts face +Z,
## towards the camera.

const COFFEE := Color("#7A4A2B")
const CREAM := Color("#FFE8C7")
const MINT := Color("#BFE8D4")
const GLOW := Color("#FFF1B8")


static func _awning(p: Node3D, w: float, at: Vector3, color: Color) -> void:
	var n := maxi(3, int(w / 0.7))
	for i in n:
		Kit.box(p, Vector3(w / n, 0.12, 1.3), color if i % 2 == 0 else Toon.WHITE, at + Vector3(-w / 2.0 + (i + 0.5) * w / n, 0, 0.5), Vector3(22, 0, 0))


static func _table(p: Node3D, at: Vector3, umbrella: Color) -> void:
	Kit.cyl(p, 0.55, 0.08, Toon.WHITE, at + Vector3(0, 0.8, 0), Vector3.ZERO, -1.0, 12)
	Kit.cyl(p, 0.06, 2.4, Toon.METAL_DARK, at + Vector3(0, 1.2, 0), Vector3.ZERO, -1.0, 6)
	Kit.part(p, Kit.cyl_mesh(0.05, 1.15, 0.5, 8), umbrella, at + Vector3(0, 2.4, 0))
	for x in [-0.85, 0.85]:
		Kit.cyl(p, 0.24, 0.45, COFFEE, at + Vector3(x, 0.25, 0), Vector3.ZERO, -1.0, 8)


## A big coffee cup for the roof.
static func _cup(p: Node3D, at: Vector3, s: float) -> void:
	Kit.cyl(p, 0.5 * s, 1.2 * s, Toon.WHITE, at + Vector3(0, 0.6 * s, 0), Vector3.ZERO, 0.65 * s, 14)
	Kit.cyl(p, 0.62 * s, 0.4 * s, COFFEE, at + Vector3(0, 0.6 * s, 0), Vector3.ZERO, 0.66 * s, 14)
	Kit.cyl(p, 0.7 * s, 0.15 * s, Toon.BRAND, at + Vector3(0, 1.25 * s, 0), Vector3.ZERO, -1.0, 14)


static func _planter(p: Node3D, at: Vector3) -> void:
	Kit.box(p, Vector3(1.2, 0.4, 0.5), COFFEE, at + Vector3(0, 0.2, 0))
	for i in 3:
		Kit.ball(p, 0.26, Toon.LEAF_LIGHT, at + Vector3(-0.35 + i * 0.35, 0.5, 0))
		Kit.ball(p, 0.09, Toon.FLOWER[i], at + Vector3(-0.35 + i * 0.35, 0.72, 0.12))


static func _windows(p: Node3D, w: float, y: float, z: float, n: int, h: float = 1.2) -> void:
	for i in n:
		var x := -w / 2.0 + (i + 0.5) * w / n
		Kit.box(p, Vector3(w / n - 0.3, h + 0.2, 0.08), Toon.WHITE, Vector3(x, y, z))
		Kit.box(p, Vector3(w / n - 0.5, h, 0.12), Toon.GLASS, Vector3(x, y, z))


static func _bulbs(p: Node3D, w: float, at: Vector3) -> void:
	var n := int(w / 0.8)
	for i in n + 1:
		Kit.part(p, Kit.sphere_mesh(0.09), GLOW, at + Vector3(-w / 2.0 + i * w / n, 0.12 * absf(sin(i * 1.7)), 0), Vector3.ZERO, false, true)


## 1 coffee stand, 2 small cafe, 3 roadside cafe, 4 modern, 5 premium.
static func cafe(level: int) -> Node3D:
	var c := Node3D.new()
	Kit.box(c, Vector3(10.5, 0.2, 9.0), Toon.SIDEWALK, Vector3(0, 0.1, 0.5))
	match level:
		1:
			Kit.box(c, Vector3(3.4, 1.2, 2.0), COFFEE, Vector3(0, 0.8, 0))
			Kit.box(c, Vector3(3.6, 0.12, 2.2), CREAM, Vector3(0, 1.45, 0))
			for x in [-1.6, 1.6]:
				Kit.box(c, Vector3(0.14, 1.6, 0.14), Toon.WHITE, Vector3(x, 2.2, 0.9))
			Kit.box(c, Vector3(3.4, 1.7, 0.15), CREAM, Vector3(0, 2.2, -0.9))
			_awning(c, 3.8, Vector3(0, 3.1, 0.2), Toon.BRAND)
			Kit.box(c, Vector3(3.8, 0.15, 1.6), Toon.WHITE, Vector3(0, 3.25, -0.4))
			_cup(c, Vector3(0, 3.3, -0.4), 0.9)
			_table(c, Vector3(3.4, 0.2, 1.8), Toon.BRAND)
		2:
			_house(c, Vector3(6.0, 2.9, 3.8), CREAM, COFFEE)
			_awning(c, 6.0, Vector3(0, 2.6, 1.1), Toon.BRAND)
			_cup(c, Vector3(-1.8, 3.4, -0.8), 1.0)
			_table(c, Vector3(-3.0, 0.2, 3.4), Toon.BRAND)
			_table(c, Vector3(2.8, 0.2, 3.4), Toon.RED)
		3:
			_house(c, Vector3(8.2, 3.2, 4.4), Color("#FFD9C2"), Toon.ROOF_RED)
			_awning(c, 8.2, Vector3(0, 2.8, 1.4), Toon.RED)
			_cup(c, Vector3(-2.6, 3.7, -0.8), 1.2)
			for i in 3:
				_table(c, Vector3(-3.4 + i * 3.4, 0.2, 3.9), [Toon.BRAND, Toon.ROOF_BLUE, Toon.RED][i])
			_planter(c, Vector3(-4.6, 0.2, 2.6))
			_planter(c, Vector3(4.6, 0.2, 2.6))
			_bulbs(c, 9.0, Vector3(0, 3.2, 3.0))
		4:
			_house(c, Vector3(9.4, 3.4, 5.0), Toon.WHITE, Toon.ROOF_DARK, 3)
			Kit.box(c, Vector3(5.0, 2.4, 3.8), MINT, Vector3(-1.8, 5.0, -0.6))
			_front(c, Vector3(-1.8, 5.0, 1.35), 4.6, 2)
			Kit.box(c, Vector3(5.4, 0.3, 4.2), Toon.ROOF_DARK, Vector3(-1.8, 6.3, -0.6))
			_cup(c, Vector3(3.0, 3.8, -0.4), 1.5)
			_awning(c, 9.4, Vector3(0, 2.9, 1.7), Toon.ROOF_GREEN)
			for i in 3:
				_table(c, Vector3(-3.4 + i * 3.4, 0.2, 4.2), Toon.ROOF_GREEN)
			_table(c, Vector3(2.4, 3.7, 1.4), Toon.BRAND)
			_planter(c, Vector3(-4.6, 0.2, 2.9))
			_planter(c, Vector3(4.6, 0.2, 2.9))
			_bulbs(c, 10.0, Vector3(0, 3.5, 3.2))
		_:
			_house(c, Vector3(10.0, 3.6, 5.2), Color("#FFF6E4"), Color("#C99A3A"), 4)
			Kit.box(c, Vector3(8.4, 2.8, 4.2), Color("#FFF6E4"), Vector3(0, 5.3, -0.5))
			_windows(c, 7.8, 5.3, 1.65, 4)
			Kit.box(c, Vector3(8.8, 0.3, 4.6), Color("#C99A3A"), Vector3(0, 6.85, -0.5))
			Kit.box(c, Vector3(10.0, 0.6, 0.1), Color("#E9C46A"), Vector3(0, 4.3, 2.5))
			_cup(c, Vector3(0, 7.0, -0.5), 1.9)
			_awning(c, 10.0, Vector3(0, 3.0, 1.8), Color("#8C2F39"))
			for i in 4:
				_table(c, Vector3(-3.9 + i * 2.6, 0.2, 4.3), Color("#8C2F39") if i % 2 == 0 else Color("#E9C46A"))
			for x in [-4.8, 4.8]:
				_planter(c, Vector3(x, 0.2, 3.0))
				Kit.cyl(c, 0.2, 2.6, Toon.PINE, Vector3(x, 1.4, 4.6), Vector3.ZERO, 0.45, 10)
			_bulbs(c, 10.0, Vector3(0, 3.8, 3.4))
			_bulbs(c, 8.8, Vector3(0, 7.1, 1.7))
	return c


static func _house(p: Node3D, s: Vector3, wall: Color, roof: Color, windows: int = 2) -> void:
	Kit.box(p, s, wall, Vector3(0, s.y / 2.0 + 0.2, 0))
	Kit.box(p, Vector3(s.x + 0.5, 0.35, s.z + 0.5), roof, Vector3(0, s.y + 0.35, 0))
	_windows(p, s.x - 1.8, 1.55, s.z / 2.0 + 0.03, windows)
	Kit.box(p, Vector3(1.1, 2.1, 0.12), Toon.DOOR, Vector3(s.x / 2.0 - 0.8, 1.25, s.z / 2.0 + 0.03))


static func _front(p: Node3D, at: Vector3, w: float, n: int) -> void:
	for i in n:
		Kit.box(p, Vector3(w / n - 0.4, 1.4, 0.1), Toon.GLASS, at + Vector3(-w / 2.0 + (i + 0.5) * w / n, 0, 0))


static func _sign(p: Node3D, at: Vector3, color: Color, size := Vector2(2.6, 0.9)) -> void:
	Kit.box(p, Vector3(size.x, size.y, 0.2), color, at)
	Kit.box(p, Vector3(size.x - 0.5, size.y * 0.35, 0.24), Toon.WHITE, at)


static func bus() -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(7.4, 2.3, 2.2), Color("#F4F7FB"), Vector3(0, 1.75, 0))
	Kit.box(n, Vector3(7.5, 0.5, 2.24), Color("#8456D8"), Vector3(0, 0.95, 0))
	Kit.box(n, Vector3(6.6, 0.9, 2.26), Color("#7CC7EE"), Vector3(0.1, 2.15, 0))
	Kit.box(n, Vector3(0.1, 1.2, 1.9), Color("#7CC7EE"), Vector3(3.72, 1.95, 0))
	for x in [-2.4, 2.4]:
		for z in [-1.05, 1.05]:
			Kit.cyl(n, 0.48, 0.3, Toon.BLACK, Vector3(x, 0.48, z), Vector3(90, 0, 0), -1.0, 12)
	return n


## A lorry with a box body, facing +X.
static func box_truck(color: Color) -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(7.0, 0.3, 1.4), Toon.METAL_DARK, Vector3(-0.3, 0.7, 0))
	Kit.box(n, Vector3(5.0, 2.5, 2.1), Toon.WHITE, Vector3(-1.3, 2.1, 0))
	Kit.box(n, Vector3(5.04, 0.7, 2.14), color, Vector3(-1.3, 1.6, 0))
	Kit.box(n, Vector3(1.6, 1.8, 1.9), color, Vector3(2.35, 1.7, 0))
	Kit.box(n, Vector3(0.1, 0.8, 1.6), Toon.GLASS, Vector3(3.16, 2.1, 0))
	Kit.box(n, Vector3(0.8, 0.7, 1.94), Toon.GLASS, Vector3(2.6, 2.1, 0))
	for x in [2.4, -1.4, -2.7]:
		for z in [-0.85, 0.85]:
			Kit.cyl(n, 0.48, 0.34, Toon.BLACK, Vector3(x, 0.48, z), Vector3(90, 0, 0), -1.0, 10)
	return n


static func van(color: Color) -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(3.0, 1.5, 1.6), color, Vector3(-0.4, 1.15, 0))
	Kit.box(n, Vector3(1.0, 0.8, 1.55), color, Vector3(1.5, 0.8, 0))
	Kit.box(n, Vector3(0.7, 0.6, 1.62), Toon.GLASS, Vector3(0.75, 1.5, 0))
	Kit.box(n, Vector3(1.7, 0.4, 1.64), Toon.WHITE, Vector3(-0.8, 1.2, 0))
	for x in [-1.1, 1.3]:
		for z in [-0.72, 0.72]:
			Kit.cyl(n, 0.38, 0.28, Toon.BLACK, Vector3(x, 0.38, z), Vector3(90, 0, 0), -1.0, 10)
	return n


static func _lit(p: Node3D, size: Vector3, at: Vector3, color: Color = GLOW) -> void:
	Kit.part(p, Kit.box_mesh(size), color, at, Vector3.ZERO, false, true)


static func brush() -> Node3D:
	var b := Node3D.new()
	for i in 6:
		Kit.box(b, Vector3(0.9, 2.2, 0.12), Color("#3E86D0") if i % 2 == 0 else Color("#8FD3F5"), Vector3(0, 1.2, 0), Vector3(0, i * 30, 0))
	return b


## `size` 1..3 grows with the level.
static func site(id: String, size: int) -> Node3D:
	var n := Node3D.new()
	match id:
		"shop":
			Kit.box(n, Vector3(9.5, 0.2, 9.5), Toon.CONCRETE, Vector3(0, 0.1, 1.0))
			_house(n, Vector3(6.0 + size, 3.2, 4.2), Toon.WALL_BLUE, Toon.ROOF_BLUE, 1 + size)
			_awning(n, 6.0 + size, Vector3(0, 2.8, 1.3), Toon.ROOF_BLUE)
			_sign(n, Vector3(0, 4.2, 1.6), Toon.BRAND)
			if size > 1:
				Kit.box(n, Vector3(4.4, 1.8, 3.0), Toon.WALL_BLUE, Vector3(-1.0, 4.6, -0.8))
				Kit.box(n, Vector3(4.8, 0.3, 3.4), Toon.ROOF_BLUE, Vector3(-1.0, 5.6, -0.8))
			for i in size:
				Kit.box(n, Vector3(0.8, 0.8, 0.8), Color("#E9A23B"), Vector3(-3.6 + i * 0.95, 0.6, 2.7))
		"wash":
			Kit.box(n, Vector3(9.0, 0.2, 9.0), Toon.CONCRETE, Vector3(0, 0.1, 1.0))
			for z in [-1.7, 1.7]:
				Kit.box(n, Vector3(5.6, 3.0 if z < 0.0 else 0.7, 0.3), Color("#5EC3E8"), Vector3(0, 1.7 if z < 0.0 else 0.55, z))
			for x in [-2.7, 2.7]:
				Kit.box(n, Vector3(0.3, 3.0, 0.3), Toon.WHITE, Vector3(x, 1.7, 1.7))
			Kit.box(n, Vector3(6.2, 0.4, 4.2), Toon.ROOF_BLUE, Vector3(0, 3.4, 0))
			_sign(n, Vector3(0, 4.1, 1.6), Color("#5EC3E8"))
			for i in 4:
				Kit.ball(n, 0.28 + 0.08 * (i % 2), Toon.WHITE, Vector3(-1.2 + i * 0.8, 4.8 + 0.25 * (i % 2), 1.5))
			for i in size:
				Kit.cyl(n, 0.5, 1.6, Toon.WHITE, Vector3(3.8, 1.0, -2.0 + i * 1.3), Vector3.ZERO, -1.0, 10)
		"service":
			Kit.box(n, Vector3(10.0, 0.2, 9.5), Toon.CONCRETE, Vector3(0, 0.1, 1.0))
			var w := 5.0 + size * 1.5
			Kit.box(n, Vector3(w, 3.6, 4.4), Color("#FFE3A8"), Vector3(0, 2.0, 0))
			Kit.box(n, Vector3(w + 0.5, 0.4, 4.9), Toon.RED, Vector3(0, 3.95, 0))
			var bays := 1 + size
			for i in bays:
				var x := -w / 2.0 + (i + 0.5) * w / bays
				Kit.box(n, Vector3(w / bays - 0.4, 2.5, 0.1), Toon.METAL_DARK, Vector3(x, 1.5, 2.22))
				Kit.box(n, Vector3(w / bays - 0.7, 1.0, 0.14), Toon.METAL, Vector3(x, 0.9, 2.22))
			# A wrench on the roof.
			Kit.box(n, Vector3(2.6, 0.45, 0.35), Toon.METAL, Vector3(0, 5.0, 0.8), Vector3(0, 0, 35))
			Kit.part(n, Kit.cyl_mesh(0.6, 0.6, 0.35, 8), Toon.METAL, Vector3(1.1, 5.75, 0.8), Vector3(90, 0, 0))
			for i in 3:
				Kit.cyl(n, 0.45, 0.3, Toon.BLACK, Vector3(-4.4, 0.35 + i * 0.3, 2.6), Vector3.ZERO, -1.0, 12)
		"ev":
			Kit.box(n, Vector3(10.5, 0.2, 8.0), Color("#C9D6DE"), Vector3(0, 0.1, 0.5))
			for i in 2 + size:
				var x := -4.0 + i * 2.0
				Kit.box(n, Vector3(0.7, 1.9, 0.5), Toon.WHITE, Vector3(x, 1.1, -1.6))
				Kit.part(n, Kit.box_mesh(Vector3(0.45, 0.35, 0.1)), Color("#7CFFB2"), Vector3(x, 1.7, -1.32), Vector3.ZERO, false, true)
				Kit.ground(n, Vector2(0.15, 4.0), Color("#3FD07F"), Vector3(x + 1.0, 0.24, 1.2), 0.04)
			for x in [-4.6, 4.6]:
				Kit.box(n, Vector3(0.25, 3.6, 0.25), Toon.WHITE, Vector3(x, 1.9, -2.2))
			Kit.box(n, Vector3(10.2, 0.2, 3.2), Color("#2C4A7C"), Vector3(0, 3.8, -1.6), Vector3(10, 0, 0))
			for i in 6:
				Kit.box(n, Vector3(0.06, 0.24, 3.2), Toon.METAL, Vector3(-4.4 + i * 1.75, 3.82, -1.6), Vector3(10, 0, 0))
		"truckpark":
			Kit.box(n, Vector3(16.0, 0.2, 10.5), Toon.ROAD, Vector3(0, 0.08, 0.5))
			for i in 5:
				Kit.ground(n, Vector2(0.18, 7.0), Toon.ROAD_EDGE, Vector3(-2.6 + i * 3.2, 0.2, 0.5), 0.05)
			Kit.box(n, Vector3(3.6, 2.6, 3.0), Toon.WALL, Vector3(-5.8, 1.4, -1.8))
			Kit.box(n, Vector3(4.0, 0.3, 3.4), Toon.ROOF_GREEN, Vector3(-5.8, 2.85, -1.8))
			Kit.box(n, Vector3(1.6, 1.0, 0.1), Toon.GLASS, Vector3(-5.4, 1.6, -0.27))
			Kit.box(n, Vector3(0.25, 5.0, 0.25), Toon.METAL_DARK, Vector3(-7.4, 2.5, 4.6))
			Kit.box(n, Vector3(1.8, 1.8, 0.25), Toon.ROOF_BLUE, Vector3(-7.4, 5.0, 4.6))
			Kit.box(n, Vector3(0.35, 1.2, 0.3), Toon.WHITE, Vector3(-7.7, 5.0, 4.6))
			Kit.box(n, Vector3(0.7, 0.3, 0.3), Toon.WHITE, Vector3(-7.4, 5.45, 4.6))
			Kit.box(n, Vector3(0.7, 0.3, 0.3), Toon.WHITE, Vector3(-7.4, 4.95, 4.6))
			for i in size:
				Kit.cyl(n, 0.14, 5.5, Toon.METAL_DARK, Vector3(-1.0 + i * 4.4, 2.8, -4.2), Vector3.ZERO, -1.0, 8)
				Kit.part(n, Kit.box_mesh(Vector3(1.0, 0.2, 0.5)), GLOW, Vector3(-1.0 + i * 4.4, 5.5, -4.0), Vector3.ZERO, false, true)
		"hotel":
			Kit.box(n, Vector3(11.0, 0.2, 9.5), Toon.SIDEWALK, Vector3(0, 0.1, 1.0))
			var floors := 2 + size
			for f in floors:
				var y := 1.4 + f * 2.2
				Kit.box(n, Vector3(8.6, 2.2, 4.6), Color("#FFD0B0") if f % 2 == 0 else Color("#FFE4CE"), Vector3(0, y, 0))
				for i in 5:
					Kit.box(n, Vector3(1.0, 1.2, 0.1), GLOW if (i + f) % 3 == 0 else Toon.GLASS, Vector3(-3.4 + i * 1.7, y, 2.32))
			var top := 0.3 + floors * 2.2
			Kit.box(n, Vector3(9.1, 0.4, 5.1), Color("#8C4A5E"), Vector3(0, top + 0.2, 0))
			_sign(n, Vector3(0, top + 1.0, 1.8), Color("#8C4A5E"), Vector2(4.0, 1.1))
			Kit.box(n, Vector3(3.0, 0.2, 1.8), Toon.BRAND, Vector3(0, 2.4, 3.2))
			for x in [-1.3, 1.3]:
				Kit.box(n, Vector3(0.16, 2.2, 0.16), Toon.WHITE, Vector3(x, 1.3, 3.9))
			Kit.box(n, Vector3(1.6, 2.0, 0.14), Toon.DOOR, Vector3(0, 1.2, 2.34))
			_planter(n, Vector3(-3.6, 0.2, 3.2))
			_planter(n, Vector3(3.6, 0.2, 3.2))
		"rest":
			Kit.box(n, Vector3(11.0, 0.12, 10.0), Toon.GRASS_LIGHT, Vector3(0, 0.08, 0))
			Kit.box(n, Vector3(11.0, 0.14, 1.6), Toon.SIDEWALK, Vector3(0, 0.1, 2.6))
			Kit.box(n, Vector3(1.6, 0.14, 7.0), Toon.SIDEWALK, Vector3(0, 0.1, -0.6))
			# A fountain, a pavilion, picnic tables and trees.
			Kit.cyl(n, 1.5, 0.5, Toon.CONCRETE, Vector3(0, 0.3, -1.4), Vector3.ZERO, -1.0, 16)
			Kit.cyl(n, 1.25, 0.12, Toon.WATER, Vector3(0, 0.55, -1.4), Vector3.ZERO, -1.0, 16)
			Kit.cyl(n, 0.2, 1.3, Toon.WHITE, Vector3(0, 0.9, -1.4), Vector3.ZERO, 0.35, 10)
			for i in size + 1:
				_table(n, Vector3(-4.0 + i * 2.7, 0.15, 0.9), [Toon.ROOF_GREEN, Toon.BRAND, Toon.ROOF_BLUE, Toon.RED][i])
			if size > 1:
				for x in [2.6, 5.0]:
					for z in [-4.0, -2.0]:
						Kit.box(n, Vector3(0.2, 2.4, 0.2), Toon.WHITE, Vector3(x, 1.3, z))
				Kit.part(n, Kit.cyl_mesh(0.1, 2.3, 1.2, 4), Toon.ROOF_RED, Vector3(3.8, 3.1, -3.0), Vector3(0, 45, 0))
			if size > 2:
				Kit.box(n, Vector3(1.6, 0.16, 0.6), Toon.YELLOW, Vector3(-4.0, 1.2, -1.6), Vector3(0, 0, -32))
				Kit.box(n, Vector3(0.7, 1.6, 0.7), Toon.ROOF_BLUE, Vector3(-4.9, 0.9, -1.6))
			for at in [Vector3(-4.4, 0, -3.8), Vector3(-2.4, 0, -4.0), Vector3(4.8, 0, 0.2)]:
				var t := Kit.tree(int(at.x * 3.0), 0.9)
				t.position = at
				n.add_child(t)
		"office":
			Kit.box(n, Vector3(11.0, 0.2, 10.0), Toon.SIDEWALK, Vector3(0, 0.1, 0.5))
			var floors := 1 + size * 2
			for f in floors:
				Kit.box(n, Vector3(6.4, 1.9, 5.0), Color("#2F5FA8"), Vector3(-1.2, 1.15 + f * 2.0, -1.0))
				Kit.box(n, Vector3(6.6, 0.18, 5.2), Toon.WHITE, Vector3(-1.2, 2.15 + f * 2.0, -1.0))
				for i in 4:
					Kit.box(n, Vector3(1.2, 1.2, 0.1), Toon.GLASS if (i * 3 + f) % 4 else GLOW, Vector3(-3.6 + i * 1.6, 1.2 + f * 2.0, 1.53))
					Kit.box(n, Vector3(0.1, 1.2, 0.9), Toon.GLASS, Vector3(2.03, 1.2 + f * 2.0, -2.8 + i * 1.15))
			var top := 0.3 + floors * 2.0
			_sign(n, Vector3(-1.2, top + 0.8, 1.2), Toon.BRAND, Vector2(3.6, 1.1))
			Kit.box(n, Vector3(3.2, 2.2, 3.6), Toon.WHITE, Vector3(3.6, 1.3, -0.4))
			Kit.box(n, Vector3(3.5, 0.3, 3.9), Toon.BRAND, Vector3(3.6, 2.5, -0.4))
			Kit.box(n, Vector3(2.2, 1.5, 0.1), Toon.GLASS, Vector3(3.6, 1.2, 1.43))
			for i in size:
				Kit.box(n, Vector3(0.08, 4.0, 0.08), Toon.METAL, Vector3(-4.8 + i * 0.9, 2.2, 3.4))
				Kit.box(n, Vector3(0.7, 0.5, 0.05), [Toon.BRAND, Toon.ROOF_BLUE, Toon.RED][i], Vector3(-4.4 + i * 0.9, 3.9, 3.4))
			_planter(n, Vector3(1.4, 0.2, 2.6))
		"warehouse":
			Kit.box(n, Vector3(15.0, 0.2, 11.0), Toon.CONCRETE, Vector3(0, 0.1, 0))
			var w := 8.0 + size * 1.8
			Kit.box(n, Vector3(w, 3.8, 4.6), Color("#D8E2EC"), Vector3(0, 2.1, -2.9))
			Kit.part(n, Kit.prism_mesh(Vector3(w + 0.5, 1.4, 5.1)), Color("#C4552F"), Vector3(0, 4.7, -2.9))
			for i in 1 + size:
				var x := -w / 2.0 + (i + 0.5) * w / (1 + size)
				Kit.box(n, Vector3(2.0, 2.5, 0.12), Toon.BRAND, Vector3(x, 1.5, -0.58))
				for k in 4:
					Kit.box(n, Vector3(2.0, 0.06, 0.16), Toon.BRAND_DARK, Vector3(x, 0.7 + k * 0.55, -0.58))
				Kit.box(n, Vector3(2.2, 0.5, 1.0), Toon.METAL_DARK, Vector3(x, 0.4, -0.1))
			for i in size * 2:
				Kit.box(n, Vector3(0.9, 0.9, 0.9), Color("#E9A23B") if i % 2 else Color("#B9804A"), Vector3(6.2 - (i / 2) * 1.0, 0.65 + (i % 2) * 0.9, 3.8))
			# A fork lift.
			Kit.box(n, Vector3(1.2, 0.7, 0.8), Toon.YELLOW, Vector3(-6.0, 0.7, 2.6))
			Kit.box(n, Vector3(0.1, 1.9, 0.7), Toon.METAL_DARK, Vector3(-5.3, 1.2, 2.6))
		"restaurant":
			Kit.box(n, Vector3(11.0, 0.2, 10.0), Toon.SIDEWALK, Vector3(0, 0.1, 0.3))
			_house(n, Vector3(8.6, 3.2, 5.0), Color("#F4E3D0"), Color("#7A2F3A"), 3)
			if size > 1:
				Kit.box(n, Vector3(6.4, 2.2, 3.6), Color("#F4E3D0"), Vector3(-0.6, 4.8, -0.5))
				_windows(n, 5.6, 4.9, 1.35, 3)
				Kit.part(n, Kit.prism_mesh(Vector3(7.0, 1.5, 4.2)), Color("#7A2F3A"), Vector3(-0.6, 6.6, -0.5))
			_awning(n, 8.6, Vector3(0, 2.8, 1.7), Color("#7A2F3A"))
			# Knife, plate and fork on the roof.
			var y := 4.9 if size < 2 else 8.0
			Kit.cyl(n, 0.9, 0.2, Toon.WHITE, Vector3(0, y, 1.6), Vector3(90, 0, 0), -1.0, 18)
			Kit.cyl(n, 0.6, 0.24, Color("#E9C46A"), Vector3(0, y, 1.6), Vector3(90, 0, 0), -1.0, 18)
			for x in [-1.4, 1.4]:
				Kit.box(n, Vector3(0.22, 1.8, 0.18), Toon.METAL, Vector3(x, y, 1.6))
			for i in 1 + size:
				_table(n, Vector3(-3.6 + i * 2.5, 0.2, 3.1), Color("#7A2F3A") if i % 2 == 0 else Color("#E9C46A"))
			_bulbs(n, 9.4, Vector3(0, 3.3, 3.4))
		"dispatch":
			Kit.box(n, Vector3(11.0, 0.2, 10.0), Toon.CONCRETE, Vector3(0, 0.1, 0.3))
			Kit.box(n, Vector3(6.6, 2.8, 4.2), Toon.WHITE, Vector3(1.0, 1.6, -1.6))
			Kit.box(n, Vector3(7.0, 0.3, 4.6), Color("#17A7A3"), Vector3(1.0, 3.1, -1.6))
			_windows(n, 0.0 + 5.6, 1.7, 0.53, 3)
			# The control tower with its glass room and radar.
			var h := 4.0 + size * 1.6
			Kit.box(n, Vector3(2.2, h, 2.2), Color("#DCEBFA"), Vector3(-3.6, h / 2.0 + 0.2, -1.6))
			Kit.part(n, Kit.cyl_mesh(2.0, 1.5, 1.5, 8), Toon.GLASS, Vector3(-3.6, h + 0.95, -1.6))
			Kit.cyl(n, 2.2, 0.3, Color("#17A7A3"), Vector3(-3.6, h + 1.85, -1.6), Vector3.ZERO, -1.0, 8)
			Kit.box(n, Vector3(0.12, 1.6, 0.12), Toon.METAL_DARK, Vector3(-3.6, h + 2.7, -1.6))
			_lit(n, Vector3(0.3, 0.3, 0.3), Vector3(-3.6, h + 3.5, -1.6), Color("#FF5A4A"))
			for i in size:
				Kit.part(n, Kit.cyl_mesh(0.9, 0.1, 0.4, 12), Toon.WHITE, Vector3(-0.6 + i * 1.8, 3.8, -1.8), Vector3(40, 0, 0))
		"tankfarm":
			Kit.box(n, Vector3(15.4, 0.2, 11.4), Toon.CONCRETE, Vector3(0, 0.1, 0))
			for i in 2 + size:
				var t := Kit.storage_tank(1.65, 2.6 + 0.5 * size, Toon.WHITE)
				t.position = Vector3(-5.4 + (i % 4) * 3.7, 0.15, -3.2 if i < 4 else 0.6)
				n.add_child(t)
			Kit.cyl(n, 0.16, 13.6, Toon.YELLOW, Vector3(0, 0.7, -0.9), Vector3(0, 0, 90), -1.0, 8)
			for i in 5:
				Kit.box(n, Vector3(0.2, 0.7, 0.2), Toon.METAL_DARK, Vector3(-6.0 + i * 3.0, 0.4, -0.9))
			for s in [Vector3(0, 0.45, -5.5)]:
				Kit.box(n, Vector3(15.2, 0.6, 0.3), Toon.METAL, s)
			for x in [-7.5, 7.5]:
				Kit.box(n, Vector3(0.3, 0.6, 5.6), Toon.METAL, Vector3(x, 0.45, -2.8))
			# The filling arm for tankers.
			for x in [-3.4, 1.4]:
				Kit.box(n, Vector3(0.3, 4.2, 0.3), Toon.RED, Vector3(x, 2.2, 1.4))
			Kit.box(n, Vector3(5.6, 0.3, 1.6), Toon.RED, Vector3(-1.0, 4.3, 1.8))
		"terminal":
			Kit.box(n, Vector3(15.6, 0.2, 11.6), Toon.ROAD, Vector3(0, 0.1, 0))
			# Loading gantry, a tower crane and stacked containers.
			for x in [-7.0, -2.4, 2.2]:
				for z in [-1.4, 3.6]:
					Kit.box(n, Vector3(0.35, 4.6, 0.35), Toon.WHITE, Vector3(x, 2.4, z))
			Kit.box(n, Vector3(10.4, 0.5, 6.2), Color("#22406E"), Vector3(-2.4, 4.8, 1.1))
			Kit.box(n, Vector3(10.5, 0.24, 6.3), Toon.BRAND, Vector3(-2.4, 4.65, 1.1))
			for i in 3 + size * 2:
				Kit.box(n, Vector3(4.4, 1.5, 1.7), [Toon.RED, Toon.ROOF_BLUE, Toon.BRAND, Toon.ROOF_GREEN][i % 4], Vector3(-5.0 + (i % 3) * 4.7, 0.95 + (i / 3) * 1.55, -4.4))
			Kit.box(n, Vector3(0.7, 9.0, 0.7), Toon.YELLOW, Vector3(5.6, 4.7, -1.4))
			Kit.box(n, Vector3(0.6, 0.6, 8.0), Toon.YELLOW, Vector3(5.6, 9.2, 0.4))
			Kit.box(n, Vector3(0.08, 3.4, 0.08), Toon.BLACK, Vector3(5.6, 7.4, 3.6))
			Kit.box(n, Vector3(3.0, 1.2, 1.4), Toon.ROOF_BLUE, Vector3(5.6, 5.2, 3.6))
			for x in [-4.7, -0.1]:
				_lit(n, Vector3(2.4, 0.08, 0.5), Vector3(x, 4.5, 1.1))
	return n
