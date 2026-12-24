extends Node
## Renders the game's own 3D models to transparent pictures for cards.
## xvfb-run godot --path . res://tools/art/render_models.tscn -- --out=<dir> [--only=a,b]
## then: python3 tools/art/pack_models.py <dir>

const PX := 640
const PAD := Color("#A9B7C9")
const DUNE := Color("#E8C078")
var _root: Node3D
var _vp: SubViewport
var _cam: Camera3D


func _ready() -> void:
	await get_tree().process_frame
	var out := "user://art"
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	_setup()
	var items := _items()
	for id in items:
		if only.is_empty() or id in only:
			await _shoot(items[id].call(), out.path_join(id + ".png"))
	get_tree().quit()


func _setup() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(PX, PX)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_root = Node3D.new()
	_vp.add_child(_root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#B8D4FF")
	e.ambient_light_energy = 0.42
	env.environment = e
	_root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_energy = 0.62
	sun.light_color = Color("#FFF1D6")
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.75
	sun.directional_shadow_max_distance = 200
	_root.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.near = 0.5
	_cam.far = 300.0
	_vp.add_child(_cam)
	_cam.current = true


static func _bounds(n: Node, xf := Transform3D.IDENTITY) -> AABB:
	var box := AABB()
	var first := true
	if n is MeshInstance3D and n.mesh:
		box = xf * n.mesh.get_aabb()
		first = false
	for c in n.get_children():
		if not c is Node3D:
			continue
		var b := _bounds(c, xf * c.transform)
		if b.size == Vector3.ZERO:
			continue
		box = b if first else box.merge(b)
		first = false
	return box


## The model on a small island of its own.
func _shoot(model: Node3D, path: String) -> void:
	var holder := Node3D.new()
	_root.add_child(holder)
	holder.add_child(model)
	var top: Color = model.get_meta("ground", Toon.GRASS)
	var b := _bounds(model, model.transform)
	var pad := maxf(b.size.x, b.size.z) * 0.1 + 0.25
	var sx := b.size.x + pad * 2.0
	var sz := b.size.z + pad * 2.0
	var mid := b.get_center()
	var thick := maxf(sx, sz) * 0.07
	if not model.has_meta("bare"):
		Kit.box(holder, Vector3(sx, thick, sz), top, Vector3(mid.x, -thick * 0.5, mid.z))
		Kit.box(holder, Vector3(sx * 0.985, thick * 1.5, sz * 0.985), Toon.DIRT_DARK.darkened(0.12) if top != Toon.WATER else Color("#2E7FB0"), Vector3(mid.x, -thick * 1.7, mid.z))
	b = _bounds(holder)
	_cam.position = b.get_center() + Vector3(60, 52, 60)
	_cam.look_at(b.get_center(), Vector3.UP)
	# Fit the projected corners into the square.
	var inv := _cam.global_transform.affine_inverse()
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in 8:
		var p := inv * b.get_endpoint(i)
		lo = lo.min(Vector2(p.x, p.y))
		hi = hi.max(Vector2(p.x, p.y))
	_cam.size = maxf(hi.x - lo.x, hi.y - lo.y) * 1.03
	_cam.position += _cam.global_transform.basis * Vector3((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, 0)
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_vp.get_texture().get_image().save_png(path)
	print("saved ", path.get_file())
	holder.free()


static func _base(n: Node3D, ground: Color) -> Node3D:
	n.set_meta("ground", ground)
	return n


static func _group(parts: Array, ground: Color = Toon.GRASS) -> Node3D:
	var n := Node3D.new()
	for p in parts:
		p[0].position = p[1]
		if p.size() > 2:
			p[0].rotation_degrees.y = p[2]
		n.add_child(p[0])
	return _base(n, ground)


## An office tower with lit windows.
static func _tower(w: float, h: float, wall: Color, glass := Color("#8FD3F5")) -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(w, h, w), wall, Vector3(0, h * 0.5, 0))
	Kit.box(n, Vector3(w + 0.2, 0.3, w + 0.2), wall.darkened(0.25), Vector3(0, h, 0))
	Kit.box(n, Vector3(w * 0.4, 0.7, w * 0.4), wall.darkened(0.12), Vector3(0, h + 0.4, 0))
	var y := 0.9
	while y < h - 0.5:
		Kit.box(n, Vector3(w * 0.82, 0.55, w + 0.06), glass, Vector3(0, y, 0))
		Kit.box(n, Vector3(w + 0.06, 0.55, w * 0.82), glass, Vector3(0, y, 0))
		y += 1.1
	return n


static func _ship() -> Node3D:
	var n := Node3D.new()
	Kit.box(n, Vector3(3.0, 1.3, 9.0), Toon.RED, Vector3(0, 0.6, 0))
	Kit.box(n, Vector3(3.1, 0.35, 9.1), Toon.WHITE, Vector3(0, 1.3, 0))
	var colors := [Toon.ROOF_BLUE, Toon.YELLOW, Toon.ROOF_GREEN, Toon.BRAND]
	for i in 6:
		Kit.box(n, Vector3(1.2, 1.0, 2.2), colors[i % 4], Vector3(-0.65 + (i % 2) * 1.3, 1.95 + float(i / 4) * 1.02, -2.6 + (i / 2 % 2) * 2.3))
	Kit.box(n, Vector3(2.4, 2.6, 1.8), Toon.WHITE, Vector3(0, 2.7, 3.2))
	Kit.box(n, Vector3(2.5, 0.6, 1.9), Toon.GLASS, Vector3(0, 3.3, 3.2))
	Kit.box(n, Vector3(0.9, 1.0, 0.9), Toon.BRAND, Vector3(0, 4.4, 3.4))
	return n


static func _crane() -> Node3D:
	var n := Node3D.new()
	for x in [-1.2, 1.2]:
		Kit.box(n, Vector3(0.35, 6.0, 0.35), Toon.YELLOW, Vector3(x, 3.0, 0))
	Kit.box(n, Vector3(3.0, 0.4, 0.5), Toon.YELLOW, Vector3(0, 5.2, 0))
	Kit.box(n, Vector3(0.5, 0.5, 8.0), Toon.YELLOW.darkened(0.08), Vector3(0, 6.1, 1.6))
	Kit.box(n, Vector3(0.08, 1.6, 0.08), Toon.BLACK, Vector3(0, 5.1, 4.6))
	return n


func _items() -> Dictionary:
	var out := {
		"garage": func() -> Node3D: return _group([[Kit.garage_building(), Vector3.ZERO]], PAD),
		"dispenser": func() -> Node3D: return _group([[GarageLot._island(0), Vector3.ZERO]], PAD),
		"canopy": func() -> Node3D: return _group([[GarageLot._island(2), Vector3.ZERO], [Kit.car(Toon.CAR[0], 1), Vector3(0, 0, 2.2), 0.0]], PAD),
		"tank": func() -> Node3D: return _group([[Kit.storage_tank(1.5, 3.4), Vector3.ZERO]], PAD),
		"billboard": func() -> Node3D: return _group([[GarageLot._billboard(3), Vector3.ZERO], [Kit.bush(2), Vector3(1.4, 0, 0.8)]]),
		"attendant": func() -> Node3D: return _group([[Kit.person(4, Toon.BRAND, Toon.BRAND), Vector3.ZERO, 40.0]], PAD),
		"parking": func() -> Node3D: return _group([[GarageLot._parking(2), Vector3.ZERO], [Kit.car(Toon.CAR[1], 2), Vector3(-2.6, 0.1, 0)], [Kit.car(Toon.CAR[2], 3), Vector3(-6.9, 0.1, 0)]]),
		"modern": func() -> Node3D: return _group([[GarageLot._modern(3), Vector3.ZERO]], PAD),
		"checkout": func() -> Node3D: return _group([[GarageLot._checkout(2), Vector3.ZERO]], PAD),
		"pumpjack": func() -> Node3D: return _group([[Kit.pumpjack(), Vector3.ZERO]], DUNE),
		"platform": func() -> Node3D: return _group([[IndustryArea._platform(), Vector3.ZERO], [Kit.pumpjack(Toon.RED), Vector3(0.8, 2.8, 0)]], Toon.WATER),
		"field": func() -> Node3D: return _group([[Kit.pumpjack(), Vector3(-3, 0, -2)], [Kit.pumpjack(Toon.RED), Vector3(4, 0, 2)], [Kit.barrel(Toon.BRAND), Vector3(3, 0, -4)], [Kit.barrel(Toon.ROOF_BLUE), Vector3(4.2, 0, -4.4)]], DUNE),
		"refinery": func() -> Node3D: return _group([[Kit.refinery(), Vector3.ZERO]], PAD),
		"crude_tanks": func() -> Node3D: return _group([[IndustryArea._crude_tanks(3), Vector3.ZERO]], PAD),
		"depot": func() -> Node3D: return _group([[Kit.depot(), Vector3.ZERO]], PAD),
		"truck": func() -> Node3D: return _group([[Kit.tanker(), Vector3.ZERO]], Toon.ROAD),
		"barrels": func() -> Node3D: return _group([[Kit.barrel(Toon.BRAND), Vector3.ZERO], [Kit.barrel(Toon.ROOF_BLUE), Vector3(1.25, 0, 0.2)], [Kit.barrel(Toon.YELLOW), Vector3(0.5, 0, 1.2)]], PAD),
		"office": func() -> Node3D: return _group([[_tower(3.4, 9.5, Color("#22406E"), Color("#FFD77A")), Vector3.ZERO], [_tower(2.8, 5.5, Color("#FF9F1C")), Vector3(3.4, 0, 0.8)], [Kit.tree(1, 0.8), Vector3(0.4, 0, 3.4)]]),
		"for_sale": func() -> Node3D: return _group([[Kit.sale_sign(), Vector3.ZERO], [Kit.flowers(3), Vector3(1.4, 0, 0.8)], [Kit.bush(1), Vector3(-1.6, 0, 0.4)]]),
		"city_suburb": func() -> Node3D: return _group([[Kit.house(1), Vector3(-3, 0, -2)], [Kit.house(2), Vector3(4.2, 0, 0)], [Kit.tree(1), Vector3(0.6, 0, 3)], [Kit.tree(2), Vector3(-4, 0, 3)], [Kit.car(Toon.CAR[3], 1), Vector3(3, 0, 4.4)]]),
		"city_industrial": func() -> Node3D: return _group([[Kit.refinery(), Vector3.ZERO], [Kit.tanker(), Vector3(0, 0, 7.5)]], PAD),
		"city_metro": func() -> Node3D: return _group([[_tower(3.2, 11, Color("#2F5FA8")), Vector3(-2.5, 0, -2.5)], [_tower(3.0, 7.5, Color("#EE7B3B")), Vector3(2.2, 0, -2.8)], [_tower(2.8, 5.2, Color("#8A63D2")), Vector3(-2.6, 0, 2.2)], [_tower(2.6, 8.4, Color("#1FA7A0")), Vector3(2.2, 0, 1.8)]], Toon.ROAD),
		"city_oil": func() -> Node3D: return _group([[Kit.pumpjack(), Vector3(-4, 0, -2)], [Kit.pumpjack(Toon.RED), Vector3(4.5, 0, -1)], [Kit.house(3), Vector3(0, 0, 4.6)]], DUNE),
		"city_port": func() -> Node3D: return _group([[_ship(), Vector3(1.5, 0, 0)], [_crane(), Vector3(-3.0, 0, -1), 90.0]], Toon.WATER),
		"city_highway": func() -> Node3D: return _group([[Kit.gas_station(2), Vector3(-1.6, 0, -2.4)], [Kit.car(Toon.CAR[0], 0), Vector3(-3.4, 0, 3.2), 90.0], [Kit.car(Toon.CAR[2], 1), Vector3(1.2, 0, 4.6), -90.0], [Kit.tanker(), Vector3(3.6, 0, 1.0), 90.0]], Toon.ROAD),
		"city_hub": func() -> Node3D: return _group([[Kit.house(2), Vector3(-4, 0, -3)], [Kit.tanker(), Vector3(-1.5, 0, 0.5)], [Kit.tanker(), Vector3(1.8, 0, 0.5)], [Kit.tanker(), Vector3(5.1, 0, 0.5)], [_crane(), Vector3(2.5, 0, -4.5), 90.0]], PAD),
		"city_finance": func() -> Node3D: return _group([[_tower(3.2, 13, Color("#C99A2E"), Color("#FFF3C4")), Vector3(-1.8, 0, -1.8)], [_tower(3.2, 9.5, Color("#22406E")), Vector3(2.4, 0, -1.2)], [_tower(3.0, 6.5, Color("#E9EEF6"), Color("#5EC3E8")), Vector3(-0.8, 0, 2.6)]], PAD),
	}
	for lv in range(1, 6):
		out["cafe_%d" % lv] = func() -> Node3D: return _group([[ServiceKit.cafe(lv), Vector3.ZERO]])
	for id in ServiceLot.KINDS:
		if id == Land.CAFE:
			continue
		out["site_" + id] = func() -> Node3D: return _group([[ServiceKit.site(id, 2), Vector3.ZERO]])
	for n in [1, 2, 4]:
		out["station_%d" % n] = func() -> Node3D: return _group([[Kit.gas_station(n), Vector3.ZERO], [Kit.car(Toon.CAR[n], n), Vector3(0.5, 0, 5.0)]], PAD)
	return out
