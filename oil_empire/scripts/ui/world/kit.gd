class_name Kit
extends RefCounted
## Builders for every model in the 3D world: buildings, vehicles, people,
## animals and props, made of Godot's primitive meshes in a cartoon style.
## All original; meshes are shared by size and materials by colour.
##
## Units: 1 = about one metre. +Y is up; models face +X unless noted.
## Parts that animate are named (e.g. "beam", "wheels") so actors can find them.

static var _meshes: Dictionary = {}


# --- Primitive helpers ------------------------------------------------------

static func box_mesh(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = size
		_meshes[key] = m
	return _meshes[key]


static func cyl_mesh(top: float, bottom: float, height: float, sides: int = 14) -> CylinderMesh:
	var key := "c%s|%s|%s|%d" % [top, bottom, height, sides]
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = height
		m.radial_segments = sides
		m.rings = 1
		_meshes[key] = m
	return _meshes[key]


static func sphere_mesh(radius: float, height: float = -1.0, segments: int = 10) -> SphereMesh:
	var h := radius * 2.0 if height < 0.0 else height
	var key := "s%s|%s|%d" % [radius, h, segments]
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = h
		m.radial_segments = segments
		m.rings = maxi(4, segments / 2)
		_meshes[key] = m
	return _meshes[key]


static func capsule_mesh(radius: float, height: float) -> CapsuleMesh:
	var key := "k%s|%s" % [radius, height]
	if not _meshes.has(key):
		var m := CapsuleMesh.new()
		m.radius = radius
		m.height = height
		m.radial_segments = 10
		m.rings = 3
		_meshes[key] = m
	return _meshes[key]


static func prism_mesh(size: Vector3) -> PrismMesh:
	var key := "p%s" % size
	if not _meshes.has(key):
		var m := PrismMesh.new()
		m.size = size
		_meshes[key] = m
	return _meshes[key]


static func part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3 = Vector3.ZERO,
		rot_deg: Vector3 = Vector3.ZERO, shadow: bool = true, unshaded: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Toon.mat(color, unshaded)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, color: Color, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	return part(parent, box_mesh(size), color, pos, rot_deg)


static func cyl(parent: Node3D, radius: float, height: float, color: Color, pos: Vector3,
		rot_deg := Vector3.ZERO, top: float = -1.0, sides: int = 14) -> MeshInstance3D:
	return part(parent, cyl_mesh(radius if top < 0.0 else top, radius, height, sides), color, pos, rot_deg)


static func ball(parent: Node3D, radius: float, color: Color, pos: Vector3, squash: float = 1.0) -> MeshInstance3D:
	return part(parent, sphere_mesh(radius, radius * 2.0 * squash), color, pos)


static func group(parent: Node3D, node_name: String = "", pos := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	if node_name != "":
		n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n


## A flat tile on the ground (no shadow, so tiles never shade each other).
static func ground(parent: Node3D, size: Vector2, color: Color, pos: Vector3, height: float = 0.1) -> MeshInstance3D:
	var mi := part(parent, box_mesh(Vector3(size.x, height, size.y)), color, pos + Vector3(0, -height / 2.0, 0), Vector3.ZERO, false)
	return mi


# --- Nature -----------------------------------------------------------------

## Round cartoon tree. Its crown is named "crown" (it sways in the wind).
static func tree(seed_value: int = 0, scale_f: float = 1.0) -> Node3D:
	var t := Node3D.new()
	t.name = "Tree"
	var s := scale_f * (0.85 + 0.3 * _rand(seed_value, 1))
	cyl(t, 0.18 * s, 1.2 * s, Toon.TRUNK, Vector3(0, 0.6 * s, 0), Vector3.ZERO, 0.13 * s, 8)
	var crown := group(t, "crown", Vector3(0, 1.2 * s, 0))
	var leaf: Color = Toon.LEAF if _rand(seed_value, 2) < 0.7 else (Toon.LEAF_LIGHT if _rand(seed_value, 3) < 0.7 else Toon.LEAF_AUTUMN)
	ball(crown, 0.9 * s, leaf, Vector3(0, 0.55 * s, 0), 0.9)
	ball(crown, 0.6 * s, Toon.shade(leaf, 0.12), Vector3(0.45 * s, 0.85 * s, 0.25 * s))
	ball(crown, 0.55 * s, Toon.shade(leaf, -0.08), Vector3(-0.4 * s, 0.4 * s, -0.3 * s))
	return t


static func pine(seed_value: int = 0, scale_f: float = 1.0) -> Node3D:
	var t := Node3D.new()
	t.name = "Pine"
	var s := scale_f * (0.85 + 0.35 * _rand(seed_value, 4))
	cyl(t, 0.14 * s, 0.6 * s, Toon.TRUNK, Vector3(0, 0.3 * s, 0), Vector3.ZERO, -1.0, 8)
	var crown := group(t, "crown", Vector3(0, 0.5 * s, 0))
	for i in 3:
		var r := (0.95 - i * 0.25) * s
		part(crown, cyl_mesh(0.02, r, 0.9 * s, 9), Toon.shade(Toon.PINE, i * 0.07), Vector3(0, (0.4 + i * 0.5) * s, 0))
	return t


static func bush(seed_value: int = 0) -> Node3D:
	var b := Node3D.new()
	var c: Color = Toon.LEAF_LIGHT if _rand(seed_value, 5) < 0.5 else Toon.LEAF
	ball(b, 0.45, c, Vector3(0, 0.3, 0), 0.8)
	ball(b, 0.32, Toon.shade(c, 0.1), Vector3(0.35, 0.25, 0.1), 0.8)
	if _rand(seed_value, 6) < 0.5:
		for i in 3:
			ball(b, 0.07, Toon.pick(Toon.FLOWER, seed_value + i), Vector3(-0.2 + i * 0.2, 0.55, 0.25 - i * 0.12))
	return b


static func rock(seed_value: int = 0) -> Node3D:
	var r := Node3D.new()
	var s := 0.3 + 0.35 * _rand(seed_value, 7)
	var m := part(r, sphere_mesh(s, s * 1.2, 7), Toon.ROCK, Vector3(0, s * 0.35, 0))
	m.rotation_degrees = Vector3(0, _rand(seed_value, 8) * 360.0, 10)
	return r


static func flowers(seed_value: int = 0) -> Node3D:
	var f := Node3D.new()
	for i in 5:
		var a := _rand(seed_value, 20 + i) * TAU
		var d := 0.15 + 0.35 * _rand(seed_value, 30 + i)
		var p := Vector3(cos(a) * d, 0, sin(a) * d)
		box(f, Vector3(0.03, 0.25, 0.03), Toon.LEAF, p + Vector3(0, 0.12, 0))
		ball(f, 0.08, Toon.pick(Toon.FLOWER, seed_value + i), p + Vector3(0, 0.27, 0))
	return f


## A puffy cloud; it casts a soft moving shadow over the world.
static func cloud(seed_value: int = 0) -> Node3D:
	var c := Node3D.new()
	c.name = "Cloud"
	var n := 3 + int(_rand(seed_value, 9) * 3)
	for i in n:
		var r := 1.1 + 0.8 * _rand(seed_value, 10 + i)
		part(c, sphere_mesh(r, r * 1.5, 10), Toon.WHITE, Vector3(i * 1.4 - n * 0.7, r * 0.1, (_rand(seed_value, 40 + i) - 0.5) * 1.5), Vector3.ZERO, true, true)
	return c


# --- People and animals -----------------------------------------------------

## A cartoon person (about 1.7 m). Legs "leg_l"/"leg_r" and arms
## "arm_l"/"arm_r" swing while walking. Faces +X.
static func person(seed_value: int = 0, shirt: Color = Color.TRANSPARENT, hat: Color = Color.TRANSPARENT) -> Node3D:
	var p := Node3D.new()
	p.name = "Person"
	var skin := Toon.pick(Toon.SKIN, seed_value)
	var top: Color = shirt if shirt.a > 0.0 else Toon.pick(Toon.SHIRT, seed_value * 7 + 3)
	var pants := Toon.shade(Toon.pick([Color("#3B4A6B"), Color("#5A4636"), Color("#2F3A44")], seed_value), 0.0)
	for side in [-1, 1]:
		var leg := group(p, "leg_l" if side < 0 else "leg_r", Vector3(0, 0.75, 0.13 * side))
		box(leg, Vector3(0.18, 0.7, 0.17), pants, Vector3(0, -0.36, 0))
		box(leg, Vector3(0.26, 0.1, 0.18), Toon.BLACK, Vector3(0.04, -0.7, 0))
	part(p, capsule_mesh(0.27, 0.8), top, Vector3(0, 1.08, 0))
	for side in [-1, 1]:
		var arm := group(p, "arm_l" if side < 0 else "arm_r", Vector3(0, 1.32, 0.32 * side))
		part(arm, capsule_mesh(0.08, 0.55), top, Vector3(0, -0.24, 0))
		ball(arm, 0.08, skin, Vector3(0, -0.52, 0))
	var head := group(p, "head", Vector3(0, 1.72, 0))
	ball(head, 0.26, skin, Vector3.ZERO)
	ball(head, 0.035, Toon.BLACK, Vector3(0.23, 0.04, 0.09))
	ball(head, 0.035, Toon.BLACK, Vector3(0.23, 0.04, -0.09))
	if hat.a > 0.0:
		cyl(head, 0.28, 0.14, hat, Vector3(0, 0.2, 0), Vector3.ZERO, 0.24)
		box(head, Vector3(0.22, 0.03, 0.36), hat, Vector3(0.24, 0.14, 0))
	else:
		part(head, sphere_mesh(0.27, 0.3), Toon.pick(Toon.HAIR, seed_value * 3 + 1), Vector3(-0.03, 0.12, 0))
	return p


static func dog(seed_value: int = 0) -> Node3D:
	var d := Node3D.new()
	d.name = "Dog"
	var fur: Color = Toon.pick([Color("#C98A4B"), Color("#F2E2C4"), Color("#3B3B3B"), Color("#E6B36A")], seed_value)
	box(d, Vector3(0.7, 0.32, 0.3), fur, Vector3(0, 0.42, 0))
	var head := group(d, "head", Vector3(0.42, 0.62, 0))
	box(head, Vector3(0.3, 0.28, 0.28), fur, Vector3.ZERO)
	box(head, Vector3(0.14, 0.12, 0.16), Toon.shade(fur, 0.15), Vector3(0.2, -0.06, 0))
	ball(head, 0.04, Toon.BLACK, Vector3(0.28, -0.02, 0))
	for side in [-1, 1]:
		box(head, Vector3(0.08, 0.18, 0.06), Toon.shade(fur, -0.25), Vector3(-0.04, 0.12, 0.13 * side), Vector3(0, 0, 15))
	var legs := group(d, "legs")
	for x in [-0.25, 0.25]:
		for z in [-0.1, 0.1]:
			box(legs, Vector3(0.1, 0.3, 0.1), Toon.shade(fur, -0.1), Vector3(x, 0.15, z))
	var tail := group(d, "tail", Vector3(-0.35, 0.55, 0))
	box(tail, Vector3(0.06, 0.28, 0.06), fur, Vector3(-0.04, 0.12, 0), Vector3(0, 0, 30))
	return d


static func cow(seed_value: int = 0) -> Node3D:
	var c := Node3D.new()
	c.name = "Cow"
	box(c, Vector3(1.4, 0.75, 0.7), Toon.WHITE, Vector3(0, 0.95, 0))
	for i in 3:
		box(c, Vector3(0.38, 0.4, 0.72), Toon.BLACK, Vector3(-0.4 + i * 0.4 + _rand(seed_value, i) * 0.15, 1.0 + (_rand(seed_value, i + 5) - 0.5) * 0.2, 0))
	var head := group(c, "head", Vector3(0.8, 1.15, 0))
	box(head, Vector3(0.45, 0.42, 0.42), Toon.WHITE, Vector3(0.1, 0, 0))
	box(head, Vector3(0.18, 0.26, 0.4), Color("#F5A9B8"), Vector3(0.36, -0.08, 0))
	for side in [-1, 1]:
		box(head, Vector3(0.06, 0.16, 0.06), Toon.SAND, Vector3(0, 0.27, 0.16 * side))
		ball(head, 0.035, Toon.BLACK, Vector3(0.3, 0.08, 0.14 * side))
	var legs := group(c, "legs")
	for x in [-0.5, 0.5]:
		for z in [-0.22, 0.22]:
			box(legs, Vector3(0.18, 0.6, 0.18), Toon.WHITE, Vector3(x, 0.3, z))
	return c


static func sheep(seed_value: int = 0) -> Node3D:
	var s := Node3D.new()
	s.name = "Sheep"
	for i in 5:
		ball(s, 0.32, Toon.WHITE, Vector3(-0.3 + (i % 3) * 0.3, 0.62 + (i / 3) * 0.18, (_rand(seed_value, i) - 0.5) * 0.3))
	var head := group(s, "head", Vector3(0.48, 0.7, 0))
	box(head, Vector3(0.28, 0.3, 0.26), Toon.BLACK, Vector3.ZERO)
	ball(head, 0.15, Toon.WHITE, Vector3(-0.05, 0.16, 0))
	var legs := group(s, "legs")
	for x in [-0.25, 0.25]:
		for z in [-0.14, 0.14]:
			box(legs, Vector3(0.09, 0.4, 0.09), Toon.BLACK, Vector3(x, 0.2, z))
	return s


static func chicken(seed_value: int = 0) -> Node3D:
	var c := Node3D.new()
	c.name = "Chicken"
	var feather: Color = Toon.WHITE if _rand(seed_value, 1) < 0.6 else Color("#C9793A")
	ball(c, 0.2, feather, Vector3(0, 0.3, 0), 0.9)
	var head := group(c, "head", Vector3(0.16, 0.5, 0))
	ball(head, 0.11, feather, Vector3.ZERO)
	box(head, Vector3(0.08, 0.05, 0.05), Toon.YELLOW, Vector3(0.11, -0.01, 0))
	box(head, Vector3(0.06, 0.08, 0.03), Toon.RED, Vector3(0.0, 0.12, 0))
	box(c, Vector3(0.12, 0.14, 0.18), Toon.shade(feather, -0.1), Vector3(-0.2, 0.42, 0), Vector3(0, 0, -30))
	for z in [-0.06, 0.06]:
		box(c, Vector3(0.03, 0.16, 0.03), Toon.YELLOW, Vector3(0, 0.08, z))
	return c


## A small bird; "wing_l"/"wing_r" flap.
static func bird(seed_value: int = 0) -> Node3D:
	var b := Node3D.new()
	b.name = "Bird"
	var c: Color = Toon.pick([Color("#3E86D0"), Color("#FBFBF8"), Color("#2B2D35"), Color("#EC4C3C")], seed_value)
	ball(b, 0.14, c, Vector3.ZERO, 0.8)
	ball(b, 0.09, c, Vector3(0.14, 0.05, 0))
	box(b, Vector3(0.07, 0.03, 0.04), Toon.YELLOW, Vector3(0.24, 0.04, 0))
	for side in [-1, 1]:
		var w := group(b, "wing_l" if side < 0 else "wing_r", Vector3(0, 0.03, 0.06 * side))
		box(w, Vector3(0.18, 0.02, 0.32), Toon.shade(c, -0.1), Vector3(0, 0, 0.16 * side))
	return b


# --- Vehicles ---------------------------------------------------------------

## A rounded cartoon car (about 3.2 m long), facing +X. Wheels: "wheels".
static func car(color: Color, seed_value: int = 0) -> Node3D:
	var c := Node3D.new()
	c.name = "Car"
	var body := group(c, "body")
	box(body, Vector3(3.0, 0.55, 1.5), color, Vector3(0, 0.62, 0))
	box(body, Vector3(2.9, 0.18, 1.42), Toon.shade(color, -0.2), Vector3(0, 0.3, 0))
	var kind := int(_rand(seed_value, 11) * 3)
	var cabin_len := 1.6 if kind != 2 else 2.2
	var cabin_x := -0.15 if kind != 2 else -0.35
	box(body, Vector3(cabin_len, 0.55, 1.3), Toon.GLASS, Vector3(cabin_x, 1.15, 0))
	box(body, Vector3(cabin_len - 0.2, 0.12, 1.36), color, Vector3(cabin_x, 1.46, 0))
	box(body, Vector3(0.12, 0.5, 1.36), color, Vector3(cabin_x, 1.15, 0))
	for z in [-0.5, 0.5]:
		ball(body, 0.12, Color("#FFF7C2"), Vector3(1.48, 0.68, z), 0.8)
		box(body, Vector3(0.06, 0.12, 0.25), Toon.RED, Vector3(-1.52, 0.68, z))
	if kind == 1:
		box(body, Vector3(0.9, 0.08, 1.0), Toon.BLACK, Vector3(-0.15, 1.56, 0))
	var wheels := group(c, "wheels")
	for x in [-0.95, 0.95]:
		for z in [-0.72, 0.72]:
			var w := cyl(wheels, 0.36, 0.26, Toon.BLACK, Vector3(x, 0.36, z), Vector3(90, 0, 0), -1.0, 12)
			cyl(w, 0.17, 0.28, Toon.METAL, Vector3.ZERO, Vector3.ZERO, -1.0, 8)
	return c


## A fuel tanker truck (about 7 m), facing +X. Tank colour = company brand.
static func tanker(brand: Color = Toon.BRAND) -> Node3D:
	var t := Node3D.new()
	t.name = "Tanker"
	box(t, Vector3(6.6, 0.3, 1.3), Toon.METAL_DARK, Vector3(-0.4, 0.7, 0))
	var cab := group(t, "cab", Vector3(2.3, 0, 0))
	box(cab, Vector3(1.6, 1.5, 1.8), Toon.WHITE, Vector3(0, 1.55, 0))
	box(cab, Vector3(0.08, 0.7, 1.5), Toon.GLASS, Vector3(0.8, 1.85, 0))
	box(cab, Vector3(1.62, 0.25, 1.82), brand, Vector3(0, 1.0, 0))
	ball(cab, 0.12, Color("#FFF7C2"), Vector3(0.82, 1.05, 0.65), 0.8)
	ball(cab, 0.12, Color("#FFF7C2"), Vector3(0.82, 1.05, -0.65), 0.8)
	var tank := cyl(t, 0.95, 4.4, brand, Vector3(-1.1, 1.85, 0), Vector3(0, 0, 90), -1.0, 16)
	tank.name = "tank"
	for x in [-3.3, 1.1]:
		ball(t, 0.95, brand, Vector3(x - 1.1 + 1.1, 1.85, 0), 0.4).scale = Vector3(0.35, 1, 1)
	box(t, Vector3(4.0, 0.12, 0.3), Toon.WHITE, Vector3(-1.1, 2.82, 0))
	box(t, Vector3(4.42, 0.28, 1.94), Toon.WHITE, Vector3(-1.1, 1.85, 0))
	var wheels := group(t, "wheels")
	for x in [2.4, -0.6, -1.5, -2.9]:
		for z in [-0.78, 0.78]:
			var w := cyl(wheels, 0.48, 0.34, Toon.BLACK, Vector3(x, 0.48, z), Vector3(90, 0, 0), -1.0, 12)
			cyl(w, 0.22, 0.36, Toon.METAL, Vector3.ZERO, Vector3.ZERO, -1.0, 8)
	return t


# --- Buildings and props ----------------------------------------------------

## The player's first garage with a small shop window and a roll-up door.
## `era` 1 the old garage, 2 renovated with a shop, 3 a modern station house.
static func garage_building(era: int = 1) -> Node3D:
	var g := Node3D.new()
	g.name = "Garage"
	if era >= 3:
		box(g, Vector3(9.6, 0.3, 5.6), Toon.CONCRETE, Vector3(0.8, 0.15, 0))
		box(g, Vector3(9.0, 3.6, 4.8), Toon.WHITE, Vector3(0.8, 2.1, 0))
		box(g, Vector3(9.6, 0.5, 5.4), Toon.BRAND, Vector3(0.8, 4.1, 0))
		box(g, Vector3(5.4, 2.4, 4.0), Toon.WALL_BLUE, Vector3(-0.6, 5.5, -0.3))
		box(g, Vector3(5.8, 0.35, 4.4), Color("#22406E"), Vector3(-0.6, 6.8, -0.3))
		for i in 4:
			box(g, Vector3(1.6, 2.3, 0.12), Toon.GLASS, Vector3(-2.4 + i * 1.8, 1.6, 2.42))
		for i in 3:
			box(g, Vector3(1.4, 1.2, 0.12), Color("#FFF1B8"), Vector3(-2.2 + i * 1.6, 5.6, 1.74))
		box(g, Vector3(1.1, 2.4, 0.14), Color("#22406E"), Vector3(4.6, 1.5, 2.42))
		box(g, Vector3(5.2, 1.2, 0.3), Color("#22406E"), Vector3(0.8, 4.6, 2.75))
		box(g, Vector3(4.6, 0.5, 0.34), Color("#FFE9B0"), Vector3(0.8, 4.6, 2.75))
		return g
	if era <= 1:
		return _old_garage(g)
	if era == 2:
		box(g, Vector3(3.0, 2.6, 4.2), Toon.WALL_BLUE, Vector3(4.4, 1.6, 0))
		box(g, Vector3(3.3, 0.3, 4.6), Toon.ROOF_BLUE, Vector3(4.4, 3.0, 0))
		box(g, Vector3(2.2, 1.5, 0.12), Toon.GLASS, Vector3(4.4, 1.6, 2.14))
		box(g, Vector3(2.4, 0.5, 0.2), Toon.BRAND, Vector3(4.4, 3.4, 2.0))
	box(g, Vector3(7.0, 0.3, 5.0), Toon.CONCRETE, Vector3(0, 0.15, 0))
	box(g, Vector3(6.6, 3.2, 4.6), Toon.WALL, Vector3(0, 1.9, 0))
	box(g, Vector3(7.2, 0.35, 5.2), Toon.ROOF_RED, Vector3(0, 3.65, 0))
	box(g, Vector3(6.9, 0.25, 4.9), Toon.shade(Toon.ROOF_RED, 0.15), Vector3(0, 3.95, 0))
	# Roll-up door on the road side (+Z) and a shop window.
	box(g, Vector3(2.8, 2.3, 0.1), Toon.METAL, Vector3(-1.4, 1.45, 2.32))
	for i in 6:
		box(g, Vector3(2.8, 0.04, 0.12), Toon.METAL_DARK, Vector3(-1.4, 0.55 + i * 0.36, 2.34))
	box(g, Vector3(1.9, 1.3, 0.1), Toon.GLASS, Vector3(1.9, 1.9, 2.32))
	box(g, Vector3(2.1, 0.12, 0.25), Toon.WHITE, Vector3(1.9, 1.2, 2.38))
	# Striped awning over the window.
	for i in 5:
		box(g, Vector3(0.42, 0.1, 0.9), Toon.RED if i % 2 == 0 else Toon.WHITE, Vector3(1.06 + i * 0.42, 2.75, 2.7), Vector3(-20, 0, 0))
	# Sign board on the roof.
	box(g, Vector3(3.6, 1.0, 0.25), Toon.BRAND, Vector3(0, 4.7, 1.4))
	box(g, Vector3(3.3, 0.7, 0.27), Toon.WHITE, Vector3(0, 4.7, 1.4))
	box(g, Vector3(2.4, 0.22, 0.29), Toon.BRAND_DARK, Vector3(0, 4.7, 1.4))
	for x in [-1.4, 1.4]:
		box(g, Vector3(0.12, 0.6, 0.12), Toon.METAL_DARK, Vector3(x, 4.15, 1.4))
	return g


## The garage as it was bought: faded walls, a patched rusty roof, a boarded
## window and a crooked sign.
static func _old_garage(g: Node3D) -> Node3D:
	var wall := Color("#D8C7A3")
	var rust := Color("#A8623F")
	var wood := Color("#8B6039")
	box(g, Vector3(7.0, 0.25, 5.0), Color("#B9B3A6"), Vector3(0, 0.12, 0))
	box(g, Vector3(6.6, 2.9, 4.6), wall, Vector3(0, 1.7, 0))
	box(g, Vector3(6.64, 0.6, 4.64), Color("#B79F78"), Vector3(0, 0.55, 0))
	box(g, Vector3(7.2, 0.25, 5.3), rust, Vector3(0, 3.3, 0), Vector3(4, 0, 0))
	for i in 7:  # corrugated sheets, some of them newer
		box(g, Vector3(0.12, 0.12, 5.3), Toon.shade(rust, 0.18), Vector3(-3.1 + i * 1.03, 3.46, 0), Vector3(4, 0, 0))
	box(g, Vector3(1.5, 0.08, 1.7), Toon.METAL, Vector3(-1.9, 3.49, 1.0), Vector3(4, 12, 0))
	box(g, Vector3(1.2, 0.08, 1.4), Color("#C98A5B"), Vector3(1.8, 3.42, -1.0), Vector3(4, -9, 0))
	# A dented door, half open.
	box(g, Vector3(2.8, 2.2, 0.1), Color("#3A3F4B"), Vector3(-1.4, 1.35, 2.31))
	box(g, Vector3(2.8, 1.3, 0.14), Color("#8E97A3"), Vector3(-1.4, 1.85, 2.34), Vector3(0, 0, 2.5))
	for i in 3:
		box(g, Vector3(2.8, 0.05, 0.17), Color("#6D7682"), Vector3(-1.4, 1.45 + i * 0.36, 2.35), Vector3(0, 0, 2.5))
	box(g, Vector3(1.8, 1.2, 0.1), Color("#6F8791"), Vector3(1.9, 1.8, 2.32))
	box(g, Vector3(2.2, 0.26, 0.1), wood, Vector3(1.9, 1.95, 2.4), Vector3(0, 0, 14))
	box(g, Vector3(2.2, 0.26, 0.1), Toon.shade(wood, 0.12), Vector3(1.9, 1.6, 2.42), Vector3(0, 0, -11))
	box(g, Vector3(3.2, 0.85, 0.2), wood, Vector3(0.3, 4.0, 1.7), Vector3(0, 0, -5))
	box(g, Vector3(2.7, 0.5, 0.22), Color("#EBDDB8"), Vector3(0.3, 4.0, 1.71), Vector3(0, 0, -5))
	box(g, Vector3(1.8, 0.16, 0.24), rust, Vector3(0.3, 4.0, 1.72), Vector3(0, 0, -5))
	# Odds and ends around it.
	for i in 3:
		cyl(g, 0.42, 0.26, Toon.BLACK, Vector3(4.0, 0.15 + i * 0.27, 1.3))
	box(g, Vector3(0.9, 0.7, 0.7), wood, Vector3(4.2, 0.35, -0.2), Vector3(0, 18, 0))
	cyl(g, 0.35, 0.9, Color("#5F7F8C"), Vector3(-3.9, 0.45, 1.6))
	return g


## A fuel dispenser; the nozzle hose is "hose".
static func dispenser(brand: Color = Toon.BRAND) -> Node3D:
	var d := Node3D.new()
	d.name = "Dispenser"
	box(d, Vector3(1.6, 0.25, 1.0), Toon.CONCRETE, Vector3(0, 0.12, 0))
	box(d, Vector3(0.7, 1.6, 0.55), Toon.WHITE, Vector3(0, 1.05, 0))
	box(d, Vector3(0.72, 0.35, 0.57), brand, Vector3(0, 1.7, 0))
	box(d, Vector3(0.5, 0.35, 0.58), Color("#1F3A4D"), Vector3(0, 1.25, 0))
	box(d, Vector3(0.3, 0.1, 0.59), Color("#7CFFB2"), Vector3(0, 1.28, 0))
	var hose := group(d, "hose", Vector3(0, 1.0, 0.3))
	box(hose, Vector3(0.06, 0.6, 0.06), Toon.BLACK, Vector3(0, -0.3, 0.05))
	box(hose, Vector3(0.12, 0.22, 0.1), Toon.YELLOW, Vector3(0, -0.05, 0.08))
	return d


## A fuel storage tank. Height grows with the storage upgrade.
static func storage_tank(radius: float = 1.3, height: float = 2.2, color: Color = Toon.WHITE) -> Node3D:
	var t := Node3D.new()
	t.name = "Tank"
	box(t, Vector3(radius * 2.4, 0.25, radius * 2.4), Toon.CONCRETE, Vector3(0, 0.12, 0))
	cyl(t, radius, height, color, Vector3(0, height / 2.0 + 0.25, 0), Vector3.ZERO, -1.0, 18)
	part(t, sphere_mesh(radius, radius * 0.7, 18), Toon.shade(color, -0.06), Vector3(0, height + 0.25, 0))
	cyl(t, radius + 0.02, 0.25, Toon.BRAND, Vector3(0, height * 0.7 + 0.25, 0), Vector3.ZERO, -1.0, 18)
	# Ladder.
	box(t, Vector3(0.06, height, 0.4), Toon.METAL_DARK, Vector3(radius + 0.05, height / 2.0 + 0.3, 0))
	return t


## A gas station: canopy over pumps and a small shop. `pumps` 1..4.
static func gas_station(pumps: int = 2, roof: Color = Toon.BRAND, seed_value: int = 0) -> Node3D:
	var s := Node3D.new()
	s.name = "Station"
	box(s, Vector3(14, 0.2, 10), Toon.CONCRETE, Vector3(0, 0.1, 0))
	# Shop at the back.
	box(s, Vector3(6.0, 3.0, 3.6), Toon.WALL_BLUE if seed_value % 2 else Toon.WALL, Vector3(-2.5, 1.7, -3.0))
	box(s, Vector3(6.4, 0.35, 4.0), roof, Vector3(-2.5, 3.35, -3.0))
	box(s, Vector3(3.6, 1.4, 0.1), Toon.GLASS, Vector3(-2.5, 1.7, -1.17))
	box(s, Vector3(1.0, 2.0, 0.1), Toon.DOOR, Vector3(-0.2, 1.2, -1.17))
	box(s, Vector3(4.0, 0.7, 0.2), Toon.WHITE, Vector3(-2.5, 4.0, -1.5))
	box(s, Vector3(3.6, 0.4, 0.22), roof, Vector3(-2.5, 4.0, -1.5))
	# Canopy and pumps in front.
	var canopy := group(s, "canopy", Vector3(1.5, 0, 1.8))
	for x in [-3.0, 3.0]:
		for z in [-1.2, 1.2]:
			box(canopy, Vector3(0.3, 3.6, 0.3), Toon.WHITE, Vector3(x, 1.9, z))
	box(canopy, Vector3(8.0, 0.5, 4.0), Toon.WHITE, Vector3(0, 3.9, 0))
	box(canopy, Vector3(8.06, 0.25, 4.06), roof, Vector3(0, 3.78, 0))
	var n := clampi(pumps, 1, 4)
	for i in n:
		var d := dispenser(roof)
		d.position = Vector3(-3.0 + (i + 0.5) * 6.0 / n, 0.2, 0)
		d.rotation_degrees.y = 90
		canopy.add_child(d)
	# Price sign by the road.
	var sign := group(s, "sign", Vector3(6.0, 0, 3.8))
	box(sign, Vector3(0.25, 4.5, 0.25), Toon.METAL_DARK, Vector3(0, 2.25, 0))
	box(sign, Vector3(1.6, 1.8, 0.3), roof, Vector3(0, 4.4, 0))
	box(sign, Vector3(1.3, 0.35, 0.32), Toon.WHITE, Vector3(0, 4.7, 0))
	box(sign, Vector3(1.3, 0.35, 0.32), Toon.BLACK, Vector3(0, 4.15, 0))
	box(sign, Vector3(0.9, 0.18, 0.34), Color("#7CFFB2"), Vector3(0, 4.15, 0))
	return s


## An oil pumpjack. "beam" rocks, "crank" turns. Faces +X.
static func pumpjack(color: Color = Toon.YELLOW) -> Node3D:
	var p := Node3D.new()
	p.name = "Pumpjack"
	box(p, Vector3(4.2, 0.3, 1.6), Toon.CONCRETE, Vector3(0, 0.15, 0))
	box(p, Vector3(3.6, 0.2, 0.9), Toon.METAL_DARK, Vector3(0, 0.4, 0))
	# A-frame.
	for z in [-0.35, 0.35]:
		box(p, Vector3(0.18, 2.6, 0.18), Toon.METAL_DARK, Vector3(-0.35, 1.6, z), Vector3(0, 0, -12))
		box(p, Vector3(0.18, 2.6, 0.18), Toon.METAL_DARK, Vector3(0.35, 1.6, z), Vector3(0, 0, 12))
	var beam := group(p, "beam", Vector3(0, 2.85, 0))
	box(beam, Vector3(3.6, 0.32, 0.36), color, Vector3(0.2, 0, 0))
	# Horse head at the well end.
	box(beam, Vector3(0.45, 1.3, 0.42), color, Vector3(2.05, -0.35, 0))
	box(beam, Vector3(0.12, 1.0, 0.44), Toon.shade(color, -0.25), Vector3(2.3, -0.45, 0))
	# Polished rod down to the wellhead.
	var rod := box(beam, Vector3(0.06, 1.8, 0.06), Toon.METAL, Vector3(2.32, -1.6, 0))
	rod.name = "rod"
	# Crank with a counterweight at the back.
	var crank := group(p, "crank", Vector3(-1.4, 1.1, 0))
	box(crank, Vector3(1.3, 0.25, 0.25), Toon.METAL_DARK, Vector3(0, 0, 0.5))
	box(crank, Vector3(0.55, 0.55, 0.3), Toon.RED, Vector3(0.55, 0, 0.5))
	box(crank, Vector3(1.3, 0.25, 0.25), Toon.METAL_DARK, Vector3(0, 0, -0.5))
	box(crank, Vector3(0.55, 0.55, 0.3), Toon.RED, Vector3(0.55, 0, -0.5))
	box(p, Vector3(1.0, 0.8, 0.8), Toon.METAL_DARK, Vector3(-1.4, 0.8, 0))
	# Wellhead.
	cyl(p, 0.22, 0.7, Toon.RED, Vector3(2.35, 0.6, 0), Vector3.ZERO, -1.0, 10)
	return p


## A refinery: distillation columns, tanks, pipes and a flare stack.
## Flame: "flame"; smoke spawns at "smoke_point".
static func refinery() -> Node3D:
	var r := Node3D.new()
	r.name = "Refinery"
	box(r, Vector3(18, 0.25, 13), Toon.CONCRETE, Vector3(0, 0.12, 0))
	# Columns.
	for i in 3:
		var x := -5.5 + i * 2.6
		var h := 9.0 - i * 1.6
		cyl(r, 0.9 - i * 0.1, h, Toon.METAL, Vector3(x, h / 2.0 + 0.25, -3.0), Vector3.ZERO, -1.0, 14)
		for k in int(h / 1.8):
			cyl(r, 0.98 - i * 0.1, 0.18, Toon.METAL_DARK, Vector3(x, 1.2 + k * 1.8, -3.0), Vector3.ZERO, -1.0, 14)
		part(r, sphere_mesh(0.9 - i * 0.1, 0.8, 12), Toon.METAL, Vector3(x, h + 0.25, -3.0))
		box(r, Vector3(0.08, h, 0.5), Toon.YELLOW, Vector3(x + 0.95 - i * 0.1, h / 2.0 + 0.3, -3.0))
	# Tanks.
	for i in 2:
		var t := storage_tank(1.8, 2.8, Toon.WHITE)
		t.position = Vector3(4.5 + i * 4.2, 0.1, -3.2)
		r.add_child(t)
	# Process block with chimney stripes.
	box(r, Vector3(5.0, 2.6, 3.0), Toon.WALL_BLUE, Vector3(-2.8, 1.5, 3.2))
	box(r, Vector3(5.2, 0.3, 3.2), Toon.ROOF_BLUE, Vector3(-2.8, 2.9, 3.2))
	for k in 4:
		cyl(r, 0.45, 1.5, Toon.RED if k % 2 == 0 else Toon.WHITE, Vector3(-4.3, 3.8 + k * 1.5, 3.2), Vector3.ZERO, 0.42, 12)
	var smoke := group(r, "smoke_point", Vector3(-4.3, 9.9, 3.2))
	smoke.visible = true
	# Pipes connecting everything.
	for z in [0.4, 0.9]:
		cyl(r, 0.15, 14.0, Toon.METAL_DARK if z < 0.5 else Toon.YELLOW, Vector3(0.5, 0.9, z), Vector3(0, 0, 90), -1.0, 8)
	for x in [-5.5, -2.9, -0.3]:
		cyl(r, 0.15, 3.4, Toon.METAL_DARK, Vector3(x, 0.9, -1.3), Vector3(90, 0, 0), -1.0, 8)
	# Flare stack.
	cyl(r, 0.22, 11.0, Toon.METAL_DARK, Vector3(7.5, 5.75, 3.8), Vector3.ZERO, 0.18, 8)
	var flame := group(r, "flame", Vector3(7.5, 11.5, 3.8))
	part(flame, cyl_mesh(0.0, 0.45, 1.4, 8), Color("#FF9F1C"), Vector3(0, 0.6, 0), Vector3.ZERO, false, true)
	part(flame, cyl_mesh(0.0, 0.25, 0.9, 8), Color("#FFE66D"), Vector3(0, 0.45, 0), Vector3.ZERO, false, true)
	return r


## Depot hall for the truck fleet.
static func depot() -> Node3D:
	var d := Node3D.new()
	d.name = "Depot"
	box(d, Vector3(14, 0.2, 10), Toon.CONCRETE, Vector3(0, 0.1, 0))
	box(d, Vector3(8.0, 4.0, 4.0), Toon.WALL_BLUE, Vector3(-2.0, 2.2, -3.0))
	part(d, prism_mesh(Vector3(8.4, 1.2, 4.4)), Toon.ROOF_BLUE, Vector3(-2.0, 4.8, -3.0), Vector3(0, 0, 0))
	for i in 3:
		box(d, Vector3(2.0, 2.8, 0.1), Toon.METAL, Vector3(-4.6 + i * 2.6, 1.6, -0.95))
	# Parking lines.
	for i in 5:
		box(d, Vector3(0.15, 0.03, 4.0), Toon.WHITE, Vector3(-6.0 + i * 3.0, 0.22, 2.6))
	return d


## A small house for background neighbourhoods.
static func house(seed_value: int = 0) -> Node3D:
	var h := Node3D.new()
	var wall: Color = Toon.pick([Toon.WALL, Toon.WALL_BLUE, Color("#FFE0E0"), Color("#E6F5D9")], seed_value)
	var roof: Color = Toon.pick([Toon.ROOF_RED, Toon.ROOF_BLUE, Toon.ROOF_GREEN, Color("#9B6BD8")], seed_value * 3 + 1)
	box(h, Vector3(3.6, 2.4, 3.0), wall, Vector3(0, 1.2, 0))
	part(h, prism_mesh(Vector3(4.0, 1.4, 3.4)), roof, Vector3(0, 3.1, 0))
	box(h, Vector3(0.8, 1.4, 0.1), Toon.DOOR, Vector3(-0.8, 0.7, 1.52))
	box(h, Vector3(0.9, 0.8, 0.1), Toon.GLASS, Vector3(0.8, 1.4, 1.52))
	box(h, Vector3(0.4, 1.0, 0.4), Toon.shade(wall, -0.2), Vector3(1.1, 3.5, -0.5))
	return h


static func fence(length: float, color: Color = Toon.WHITE) -> Node3D:
	var f := Node3D.new()
	var posts := int(length / 1.2) + 1
	for i in posts:
		box(f, Vector3(0.12, 0.8, 0.12), color, Vector3(-length / 2.0 + i * length / (posts - 1), 0.4, 0))
	for y in [0.35, 0.65]:
		box(f, Vector3(length, 0.08, 0.06), color, Vector3(0, y, 0))
	return f


static func lamp() -> Node3D:
	var l := Node3D.new()
	box(l, Vector3(0.14, 4.0, 0.14), Toon.METAL_DARK, Vector3(0, 2.0, 0))
	box(l, Vector3(1.0, 0.1, 0.14), Toon.METAL_DARK, Vector3(0.45, 3.95, 0))
	part(l, box_mesh(Vector3(0.4, 0.12, 0.3)), Color("#FFF3B0"), Vector3(0.85, 3.86, 0), Vector3.ZERO, false, true)
	return l


## "For sale" sign for a plot the player can buy later.
static func sale_sign() -> Node3D:
	var s := Node3D.new()
	box(s, Vector3(0.12, 1.6, 0.12), Toon.TRUNK, Vector3(0, 0.8, 0))
	box(s, Vector3(1.3, 0.8, 0.1), Toon.WHITE, Vector3(0, 1.5, 0))
	box(s, Vector3(1.1, 0.22, 0.12), Toon.RED, Vector3(0, 1.62, 0))
	box(s, Vector3(0.7, 0.12, 0.12), Toon.BLACK, Vector3(0, 1.35, 0))
	return s


static func barrel(color: Color = Toon.BRAND) -> Node3D:
	var b := Node3D.new()
	cyl(b, 0.35, 0.9, color, Vector3(0, 0.45, 0), Vector3.ZERO, -1.0, 10)
	for y in [0.2, 0.7]:
		cyl(b, 0.37, 0.06, Toon.shade(color, -0.25), Vector3(0, y, 0), Vector3.ZERO, -1.0, 10)
	return b


# --- Baking ----------------------------------------------------------------

static var _baked: Dictionary = {}


## Merges every mesh under `root` (not root's own transform) into one mesh
## with the colours stored in the vertices: one draw call instead of dozens.
## Lit and unshaded parts become two surfaces. Children that are not meshes
## (e.g. named animation pivots) are merged too, so bake only static parts.
static func bake_mesh(root: Node3D) -> ArrayMesh:
	var buckets := {}
	_collect(root, Transform3D.IDENTITY, buckets)
	var mesh := ArrayMesh.new()
	for unshaded in [false, true]:
		if not buckets.has(unshaded):
			continue
		var b: Dictionary = buckets[unshaded]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b["v"]
		arrays[Mesh.ARRAY_NORMAL] = b["n"]
		arrays[Mesh.ARRAY_COLOR] = b["c"]
		arrays[Mesh.ARRAY_INDEX] = b["i"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, Toon.vertex_mat(unshaded))
	return mesh


## A baked copy of the model `builder` makes, shared by `key`: the first call
## builds and bakes, later calls reuse the same mesh.
static func baked(key: String, builder: Callable, shadow: bool = true) -> MeshInstance3D:
	# Models with the company colour in them are kept per colour.
	key += "|" + Toon.BRAND.to_html(false)
	if not _baked.has(key):
		var src: Node3D = builder.call()
		_baked[key] = bake_mesh(src)
		src.free()
	var mi := MeshInstance3D.new()
	mi.mesh = _baked[key]
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Replaces the static children of `model` by one baked mesh, keeping the
## named pivots listed in `keep` (each baked on its own) so they can animate.
static func bake_keep(model: Node3D, keep: Array = []) -> Node3D:
	var out := Node3D.new()
	out.name = model.name
	out.transform = model.transform
	var kept: Array[Node3D] = []
	for name in keep:
		var n := model.find_child(name, true, false) as Node3D
		if n:
			kept.append(n)
			n.get_parent().remove_child(n)
	var body := MeshInstance3D.new()
	body.name = "body"
	body.mesh = bake_mesh(model)
	out.add_child(body)
	for n in kept:
		var pivot := Node3D.new()
		pivot.name = n.name
		pivot.transform = n.transform
		var mi := MeshInstance3D.new()
		mi.mesh = bake_mesh(n)
		pivot.add_child(mi)
		out.add_child(pivot)
		n.free()
	model.free()
	return out


static func _collect(node: Node, xf: Transform3D, buckets: Dictionary) -> void:
	for child in node.get_children():
		if not child is Node3D:
			continue
		var c := child as Node3D
		var cxf := xf * c.transform
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			_append(c as MeshInstance3D, cxf, buckets)
		_collect(c, cxf, buckets)


static func _append(mi: MeshInstance3D, xf: Transform3D, buckets: Dictionary) -> void:
	var nb := xf.basis.inverse().transposed()
	for s in mi.mesh.get_surface_count():
		# Already baked meshes carry their colours in the vertices.
		var mat := (mi.material_override if mi.material_override else mi.mesh.surface_get_material(s)) as StandardMaterial3D
		var color := mat.albedo_color if mat else Color.WHITE
		var unshaded := mat != null and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
		if not buckets.has(unshaded):
			buckets[unshaded] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()}
		var b: Dictionary = buckets[unshaded]
		var arr := mi.mesh.surface_get_arrays(s)
		var colors = arr[Mesh.ARRAY_COLOR]
		var has_colors: bool = colors is PackedColorArray and colors.size() > 0
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx = arr[Mesh.ARRAY_INDEX]
		var base: int = b["v"].size()
		for k in verts.size():
			b["v"].append(xf * verts[k])
			b["n"].append((nb * norms[k]).normalized() if k < norms.size() else Vector3.UP)
			b["c"].append(colors[k] if has_colors else color)
		if idx is PackedInt32Array and idx.size() > 0:
			for k in idx.size():
				b["i"].append(base + idx[k])
		else:
			for k in verts.size():
				b["i"].append(base + k)


## Deterministic pseudo-random in [0, 1) from a seed and a channel.
static func _rand(seed_value: int, channel: int) -> float:
	var h := hash(Vector2i(seed_value, channel))
	return float(posmod(h, 10007)) / 10007.0
