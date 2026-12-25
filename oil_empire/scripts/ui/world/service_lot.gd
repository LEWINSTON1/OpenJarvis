class_name ServiceLot
extends Node3D
## The player's land south of the access road (see Land): a grid of plots
## along an avenue. A plot is wild meadow, then for sale, then a cleared
## building site, then a business that grows with its level. Avenue, lanes,
## lamps and parking appear only where land was bought.
##
## Guests and vehicles follow the customers really served, arrive from the
## motorway and drive back onto it. Everything about a kind of building that
## is not a rule stands in KINDS, so a new one needs an entry there, a model
## in ServiceKit.site and a row in sites.json.

const CHECK_S := 2.0
const SPOTS := 3
## stay: seconds a vehicle stays; vehicle: car, lorry, box or coach; spots:
## first parking place and step, relative to the plot; people: where guests
## walk [x, z, w, d]; gauge: show the work on the car; sound on arrival;
## back: how far the model stands back from the plot's centre.
const KINDS := {
	"cafe": {"stay": 9.0, "spots": [-3.2, 3.2, 4.9], "people": [-4.6, 1.0, 9.0, 2.2], "crowd": 6, "back": 1.3},
	"shop": {"stay": 6.0, "spots": [-3.2, 3.0, 4.5], "people": [-4.4, 2.5, 8.6, 0.6], "crowd": 1},
	"rest": {"stay": 13.0, "spots": [-3.4, 3.2, 5.2], "people": [-4.6, 1.6, 9.0, 1.6], "crowd": 3},
	"wash": {"stay": 5.0, "spots": [0.0, 0.0, 0.0], "one": true, "gauge": true, "sound": "wash"},
	"warehouse": {"stay": 14.0, "spots": [-4.0, 4.0, 3.4], "vehicle": "box", "people": [-5.0, 0.6, 10.0, 1.4], "crowd": 2, "sound": "brake"},
	"office": {"stay": 18.0, "spots": [-3.2, 3.2, 4.9], "people": [-3.0, 2.6, 6.0, 1.0], "crowd": 2},
	"truckpark": {"stay": 14.0, "spots": [-1.0, 3.2, 0.7], "vehicle": "lorry", "sound": "brake"},
	"service": {"stay": 9.0, "spots": [-2.8, 2.8, 4.5], "gauge": true, "sound": "wrench"},
	"restaurant": {"stay": 15.0, "spots": [-3.4, 3.4, 5.2], "people": [-4.4, 2.6, 8.8, 1.4], "crowd": 4, "back": 0.6},
	"dispatch": {"stay": 9.0, "spots": [-2.6, 3.4, 2.4], "vehicle": "tanker", "sound": "brake"},
	"hotel": {"stay": 16.0, "spots": [-3.4, 3.2, 5.2], "people": [-4.0, 3.0, 8.0, 1.0], "crowd": 2, "coach": true, "back": 0.8},
	"tankfarm": {"stay": 12.0, "spots": [-3.6, 4.0, 3.6], "vehicle": "tanker", "gauge": true, "sound": "brake"},
	"ev": {"stay": 12.0, "spots": [-3.0, 3.0, 1.8], "gauge": true},
	"terminal": {"stay": 14.0, "spots": [-4.7, 4.6, 1.6], "vehicle": "tanker", "sound": "horn"},
}
## Drivers who filled up at the garage may stop here on their way out.
const AFTER_FUEL: Array[String] = ["cafe", "shop", "restaurant"]
## Role -> [where they walk, looks, shirt, cap]; the mechanic is at the wash.
const STAFF_AT := {
	"mechanic": [Rect2(-5.0, 3.6, 9.0, 1.6), 21, Color("#2F6FD1"), Color("#F0A020")],
	"operator": [Rect2(-13.5, -4.0, 8.0, 1.2), 33, Color("#2EA36B"), Color("#2EA36B")],
	"manager": [Rect2(-20.0, -2.6, 6.0, 1.2), 45, Color("#33425E"), Color.TRANSPARENT],
}
## The avenue: middle, and its lanes away from the road and back.
const AVENUE := -11.0
const AV_IN := -12.4
const AV_OUT := -9.6

var hub: WorldHub
var _keys := {}
var _parts := {}
## Building -> its guests [Walker].
var _guests := {}
## Building -> {timer, cars [{v, wait, total, spot, here}]}.
var _visits := {}
var _served := {}
var _staff := {}
var _brushes: Array[Node3D] = []
var _timer := 0.0
var _foam := 0.0
var _cups := 3.0
var _ghost: Node3D
var _ring: Node3D
var _time := 0.0


func _init(world: WorldHub) -> void:
	hub = world
	name = "ServiceLot"


# --- Places --------------------------------------------------------------------

static func center(plot_id: String) -> Vector3:
	var p := Land.plot(GameManager.config, plot_id)
	return Vector3(float(p.get("x", -20.0)), 0, float(p.get("z", 18.0)))


static func plot_size(plot_id: String) -> Vector2:
	var land: Dictionary = GameManager.config.emp("land")
	var s: Dictionary = land["sizes"][Land.plot(GameManager.config, plot_id)["size"]]
	return Vector2(float(s["w"]), float(s["d"]))


## Centre of the plot a building stands on, else where it would be built.
static func place_of(building: String) -> Vector3:
	var st: GameState = GameManager.state
	var id := Land.plot_of(st, building)
	if id.is_empty():
		id = str(Land.best_plot(st, GameManager.config, building).get("plot", "a2"))
	return center(id)


## The plot under a point of the ground, or "".
static func plot_at(at: Vector3) -> String:
	for p in Land.plots(GameManager.config):
		var half := plot_size(p["id"]) / 2.0
		if absf(at.x - float(p["x"])) <= half.x and absf(at.z - float(p["z"])) <= half.y:
			return p["id"]
	return ""


## Farthest row with own land: 0 none, 1 the row by the road ... 4.
static func rows_owned() -> int:
	var far := 0
	for id in GameManager.state.land["owned"]:
		far = maxi(far, "abcd".find(id[0]) + 1)
	return far


## "wild", "locked" (next in line), "sale", "site" or "built".
static func plot_state(plot_id: String) -> String:
	var st: GameState = GameManager.state
	if Land.owned(st, plot_id):
		return "site" if Land.is_free(st, plot_id) else "built"
	match Land.check_buy(st, GameManager.config, plot_id):
		Land.R_OK, Land.R_NO_CASH: return "sale"
		Land.R_LEVEL:
			var near: Array = Land.plot(GameManager.config, plot_id)["next_to"]
			if near.is_empty() or near.any(func(n: String) -> bool: return Land.owned(st, n)):
				return "locked"
	return "wild"


# --- Buildings -------------------------------------------------------------------

func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var lights: Array[Vector3] = []
	var i := 0
	for p in Land.plots(GameManager.config):
		i += 1
		var id: String = p["id"]
		var big: bool = p["size"] == "L"
		var at := center(id)
		var look := plot_state(id)
		if look == "built":
			var b := Land.building_on(st, id)
			var lv := Land.level_of(st, b)
			var size := lv if b == Land.CAFE else 1 + mini(2, (lv - 1) / 2)
			_place(id, "b|%s|%d|%s" % [b, size, p["size"]], _business.bind(b, size, plot_size(id)), at, celebrate, b)
			lights.append(at + Vector3(0, 13, 2))
		elif look == "site":
			_place(id, "site|" + p["size"], _cleared.bind(plot_size(id)), at, celebrate)
		elif look == "sale":
			_place(id, "sale|" + p["size"], _for_sale.bind(plot_size(id)), at, false)
		else:
			_place(id, "wild|%d|%s|%s" % [i % 4, big, look == "locked"], _meadow.bind(i % 4, plot_size(id), look == "locked"), at, false)
	_sync_roads(lights, celebrate)
	hub.sky.set_lights(lights)
	_sync_people()
	_sync_staff()


func _place(slot: String, key: String, builder: Callable, at: Vector3, celebrate: bool, building: String = "") -> void:
	if _keys.get(slot, "") == key:
		return
	_drop(slot)
	var node := Kit.baked("land|" + key, builder)
	node.position = at
	add_child(node)
	_parts[slot] = node
	_keys[slot] = key
	if building == "wash":
		for x in [-1.5, 1.5]:
			var b := Kit.baked("brush", ServiceKit.brush)
			b.position = Vector3(x, 0.2, 0)
			node.add_child(b)
			_brushes.append(b)
	if celebrate:
		AudioManager.play_sfx("pop")
		if building.is_empty():
			hub.pop_in(node, slot != "roads")
		else:
			hub.add_actor(Actors.Build.new(node, self))


func _drop(slot: String) -> void:
	if _parts.has(slot):
		if str(_keys[slot]).begins_with("b|wash"):
			_brushes.clear()
		(_parts[slot] as Node3D).queue_free()
		_parts.erase(slot)
		_keys.erase(slot)


func has_building(building: String) -> bool:
	return str(_keys.get(Land.plot_of(GameManager.state, building), "")).begins_with("b|%s|" % building)


## Key of what a plot shows now (for tests and tools).
func look_of(plot_id: String) -> String:
	return _keys.get(plot_id, "")


## A business with its yard: asphalt, kerb, parking bays, lamps and greenery.
static func _business(b: String, size: int, plot: Vector2) -> Node3D:
	var n := Node3D.new()
	var kind: Dictionary = KINDS[b]
	Kit.ground(n, plot - Vector2(0.4, 0.4), Toon.CONCRETE, Vector3(0, 0.04, 0), 0.1)
	Kit.ground(n, Vector2(plot.x - 0.4, 0.25), Toon.ROAD_EDGE, Vector3(0, 0.1, plot.y / 2.0 - 0.3), 0.06)
	Kit.ground(n, Vector2(3.6, 1.0), Toon.ROAD, Vector3(0, 0.08, plot.y / 2.0), 0.08)
	var model := ServiceKit.cafe(size) if b == Land.CAFE else ServiceKit.site(b, size)
	model.position.z = -float(kind.get("back", 0.0))
	n.add_child(model)
	if kind.get("vehicle", "car") == "car" and not kind.has("one"):
		var spots: Array = kind["spots"]
		for i in SPOTS + 1:
			Kit.ground(n, Vector2(0.12, 2.4), Toon.WHITE, Vector3(spots[0] + (i - 0.5) * spots[1], 0.24, spots[2] + 0.1), 0.04)
	# Along the back and in the corners: hedge and lamps, more with the size.
	for i in int(plot.x / 1.5):
		Kit.ball(n, 0.5, Toon.LEAF if i % 2 else Toon.LEAF_LIGHT, Vector3(-plot.x / 2.0 + 0.9 + i * 1.5, 0.35, -plot.y / 2.0 + 0.45), 0.9)
	for x in [-plot.x / 2.0 + 0.5, plot.x / 2.0 - 0.5]:
		var lamp := Kit.lamp()
		lamp.position = Vector3(x, 0, plot.y / 2.0 - 0.7)
		lamp.rotation_degrees.y = 0 if x < 0.0 else 180
		n.add_child(lamp)
	return n


## Land nobody owns: trees, bushes, rocks. `next`: a post marks it as the
## next plot to come.
static func _meadow(kind: int, plot: Vector2, next: bool) -> Node3D:
	var n := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = kind * 31 + int(plot.x)
	for i in 4:
		Kit.ground(n, Vector2(rng.randf_range(2, 5), rng.randf_range(2, 4)), Toon.GRASS_LIGHT if i % 2 else Toon.GRASS_DARK,
			Vector3(rng.randf_range(-0.3, 0.3) * plot.x, 0.03, rng.randf_range(-0.3, 0.3) * plot.y), 0.04)
	for i in 10 if plot.x < 14.0 else 13:
		var s: Node3D
		match (i + kind) % 5:
			0: s = Kit.tree(i + kind * 7, 1.0)
			1: s = Kit.bush(i + kind)
			2: s = Kit.flowers(i + kind)
			3: s = Kit.pine(i + kind * 3, 0.9)
			_: s = Kit.rock(i + kind)
		s.position = Vector3(rng.randf_range(-0.43, 0.43) * plot.x, 0, rng.randf_range(-0.43, 0.43) * plot.y)
		if next and s.position.z > 1.0:
			s.position.z = -s.position.z
		n.add_child(s)
	if next:
		_stakes(n, plot, Toon.METAL_DARK)
	return n


## Four corner posts with tape between them.
static func _stakes(n: Node3D, plot: Vector2, color: Color) -> void:
	var h := plot / 2.0 - Vector2(0.4, 0.4)
	for x in [-h.x, h.x]:
		for z in [-h.y, h.y]:
			Kit.box(n, Vector3(0.2, 1.1, 0.2), Toon.WHITE, Vector3(x, 0.55, z))
			Kit.box(n, Vector3(0.24, 0.25, 0.24), color, Vector3(x, 1.0, z))
	for z in [-h.y, h.y]:
		Kit.box(n, Vector3(h.x * 2.0, 0.09, 0.05), color, Vector3(0, 0.8, z))
	for x in [-h.x, h.x]:
		Kit.box(n, Vector3(0.05, 0.09, h.y * 2.0), color, Vector3(x, 0.8, 0))


static func _for_sale(plot: Vector2) -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, plot - Vector2(0.6, 0.6), Color("#A9C46A"), Vector3(0, 0.05, 0), 0.06)
	_stakes(n, plot, Toon.BRAND)
	for i in 4:
		var b := Kit.bush(i) if i % 2 else Kit.flowers(i)
		b.position = Vector3((i - 1.5) * plot.x * 0.24, 0, -plot.y * 0.3)
		n.add_child(b)
	var s := Kit.sale_sign()
	s.scale = Vector3.ONE * 1.9
	s.position = Vector3(0, 0, 1.6)
	n.add_child(s)
	return n


## Own land waiting for a building: levelled ground, digger, material.
static func _cleared(plot: Vector2) -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, plot - Vector2(0.4, 0.4), Toon.DIRT, Vector3(0, 0.05, 0), 0.1)
	for i in 5:
		Kit.ground(n, Vector2(plot.x * 0.7, 0.35), Toon.DIRT_DARK, Vector3(0.4 * (i % 2), 0.09, -4.0 + i * 1.7), 0.06)
	_stakes(n, plot, Toon.YELLOW)
	Kit.box(n, Vector3(3.2, 0.12, 3.2), Color("#5BD98A"), Vector3(0, 0.16, 0.6))
	Kit.box(n, Vector3(2.2, 0.14, 0.55), Toon.WHITE, Vector3(0, 0.2, 0.6))
	Kit.box(n, Vector3(0.55, 0.14, 2.2), Toon.WHITE, Vector3(0, 0.2, 0.6))
	var digger := Kit.group(n, "", Vector3(-plot.x / 2.0 + 2.6, 0, -3.4))
	Kit.box(digger, Vector3(2.2, 0.6, 1.5), Toon.BLACK, Vector3(0, 0.4, 0))
	Kit.box(digger, Vector3(1.6, 1.2, 1.3), Toon.YELLOW, Vector3(-0.2, 1.3, 0))
	Kit.box(digger, Vector3(0.6, 0.8, 1.1), Toon.GLASS, Vector3(0.35, 1.5, 0))
	Kit.box(digger, Vector3(2.0, 0.3, 0.3), Toon.YELLOW, Vector3(1.6, 2.1, 0), Vector3(0, 0, 25))
	Kit.box(digger, Vector3(0.3, 1.8, 0.3), Toon.YELLOW, Vector3(2.5, 1.7, 0))
	Kit.box(digger, Vector3(0.7, 0.6, 0.8), Toon.METAL_DARK, Vector3(2.5, 0.7, 0))
	for i in 5:
		Kit.box(n, Vector3(2.4, 0.3, 0.9), Toon.TRUNK, Vector3(plot.x / 2.0 - 2.4, 0.3 + i * 0.3, -3.8), Vector3(0, i * 5, 0))
	return n


# --- Avenue and lanes ----------------------------------------------------------------

## Lane in front of a plot: this far south of the plot's centre.
static func lane_z(at: Vector3) -> float:
	return at.z + float(GameManager.config.emp("land")["road_offset"])


func _sync_roads(lights: Array[Vector3], celebrate: bool) -> void:
	# Row -> [west end, east end] of its lane.
	var rows := {}
	for id in GameManager.state.land["owned"]:
		var at := center(id)
		var half := plot_size(id).x / 2.0
		var r: Array = rows.get(at.z, [AVENUE, AVENUE])
		rows[at.z] = [minf(r[0], at.x - half + 1.0) if at.x < AVENUE else r[0], maxf(r[1], at.x + half - 1.0) if at.x > AVENUE else r[1]]
	var built: int = GameManager.state.land["on"].size()
	var title := str(GameManager.state.brand.get("name", "")) if built >= 3 else ""
	if rows.is_empty():
		_drop("roads")
		return
	for z in rows:
		lights.append(Vector3(AVENUE, 8, float(z) + 3.0))
	_place("roads", "roads|%s|%s|%s" % [rows, title, built >= 3], _roads.bind(rows, title, built >= 3), Vector3.ZERO, celebrate and _keys.has("roads"))


static func _roads(rows: Dictionary, title: String, arch: bool) -> Node3D:
	var n := Node3D.new()
	var south := 0.0
	for z in rows:
		south = maxf(south, float(z) + 10.0)
	var north := WorldHub.ROAD_Z + 3.0
	var mid := (north + south) / 2.0
	Kit.ground(n, Vector2(6.0, south - north), Toon.ROAD, Vector3(AVENUE, 0.06, mid), 0.14)
	for x in [AVENUE - 2.9, AVENUE + 2.9]:
		Kit.ground(n, Vector2(0.2, south - north - 1.6), Toon.ROAD_EDGE, Vector3(x, 0.12, mid + 0.8), 0.06)
	var z := north + 1.0
	while z < south - 2.0:
		Kit.ground(n, Vector2(0.2, 1.6), Toon.ROAD_LINE, Vector3(AVENUE, 0.12, z + 0.8), 0.06)
		z += 3.6
	for row in rows:
		var r: Array = rows[row]
		var lz := float(row) + 8.0
		if r[1] - r[0] > 0.1:
			Kit.ground(n, Vector2(r[1] - r[0], 3.9), Toon.ROAD, Vector3((r[0] + r[1]) / 2.0, 0.05, lz), 0.14)
		for side in [-1.0, 1.0]:
			var lamp := Kit.lamp()
			lamp.position = Vector3(AVENUE + side * 3.3, 0, float(row) - 4.0)
			lamp.rotation_degrees.y = 0 if side < 0.0 else 180
			n.add_child(lamp)
	if arch:  # the way in under the company's own sign
		for x in [AVENUE - 3.4, AVENUE + 3.4]:
			Kit.box(n, Vector3(0.5, 5.4, 0.5), Color("#22406E"), Vector3(x, 2.7, north + 1.8))
		Kit.box(n, Vector3(8.6, 1.6, 0.5), Toon.BRAND, Vector3(AVENUE, 5.8, north + 1.8))
		Kit.box(n, Vector3(8.2, 1.2, 0.56), Color("#22406E"), Vector3(AVENUE, 5.8, north + 1.8))
		var word := title if not title.is_empty() else "PETROLEUM"
		Highway.text(n, word.to_upper(), minf(1.0, 11.5 / maxf(8.0, word.length())), Toon.WHITE, Vector3(AVENUE, 5.8, north + 2.12))
	return n


# --- Choosing a plot --------------------------------------------------------------------

## A glowing frame around the plot the player is looking at ("" for none).
func select(plot_id: String) -> void:
	if _ring:
		_ring.queue_free()
		_ring = null
	if plot_id.is_empty():
		show_ghost("", "")
		return
	var s := plot_size(plot_id)
	_ring = Node3D.new()
	for z in [-s.y / 2.0, s.y / 2.0]:
		Kit.part(_ring, Kit.box_mesh(Vector3(s.x + 0.4, 0.35, 0.4)), Color("#FFD23F"), Vector3(0, 0.3, z), Vector3.ZERO, false, true)
	for x in [-s.x / 2.0, s.x / 2.0]:
		Kit.part(_ring, Kit.box_mesh(Vector3(0.4, 0.35, s.y + 0.4)), Color("#FFD23F"), Vector3(x, 0.3, 0), Vector3.ZERO, false, true)
	_ring.position = center(plot_id)
	add_child(_ring)


## A see-through model of `building` on the plot, before it is paid for.
func show_ghost(building: String, plot_id: String) -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	if building.is_empty() or plot_id.is_empty():
		return
	_ghost = Kit.baked("ghost|" + building, func() -> Node3D: return ServiceKit.cafe(1) if building == Land.CAFE else ServiceKit.site(building, 1), false)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.75, 1.0, 0.85, 0.62)
	(_ghost as MeshInstance3D).material_override = m
	_ghost.position = center(plot_id) + Vector3(0, 0.15, -float(KINDS[building].get("back", 0.0)))
	add_child(_ghost)


func ghost_shown() -> bool:
	return _ghost != null


# --- People ----------------------------------------------------------------------

## Guests: at the cafe by its real flow, elsewhere by the workers and level.
func _sync_people() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	for b in KINDS:
		var kind: Dictionary = KINDS[b]
		if not kind.has("people"):
			continue
		var want := 0
		var plot := Land.plot_of(st, b)
		if not plot.is_empty():
			if b == Land.CAFE:
				want = clampi(ceili(float(Cafe.flow(st, cfg)["rate"]) / 4.0), 0, 6)
			elif st.sites[b]["open"]:
				want = mini(int(kind["crowd"]), Sites.workers(st, b))
		var have: Array = _guests.get(b, [])
		if not have.is_empty() and have[0].has_meta("plot") and have[0].get_meta("plot") != plot:
			want = 0  # moved: they come again at the new place
		while have.size() < want:
			var look := 10 + have.size() + str(b).length() * 3
			var p := Kit.baked("person|%d" % look, func() -> Node3D: return Kit.person(look))
			var at := center(plot)
			var r: Array = kind["people"]
			var w := Actors.Walker.new(p, Rect2(at.x + r[0], at.z + r[1], r[2], r[3]), 1.1, 0.15)
			w.hop = 0.06
			w.set_meta("plot", plot)
			hub.add_actor(w, self)
			have.append(w)
		while have.size() > want:
			hub.remove_actor(have.pop_back())
		_guests[b] = have


## People on duty: the mechanic at the wash and workshop, the operator and
## the manager by the garage. They are the employees really hired.
func _sync_staff() -> void:
	var st: GameState = GameManager.state
	for role in STAFF_AT:
		var place := "home"
		if role == "mechanic":
			place = Land.plot_of(st, "wash")
		var wanted := not Personnel.in_role(st, role).is_empty() and not place.is_empty()
		var have: Actors.Walker = _staff.get(role)
		if have != null and (not wanted or have.get_meta("plot") != place):
			hub.remove_actor(have)
			_staff.erase(role)
			have = null
		if wanted and have == null:
			var look: Array = STAFF_AT[role]
			var node := Kit.baked("staff|" + role, func() -> Node3D: return Kit.person(int(look[1]), look[2], look[3]))
			var rect: Rect2 = look[0]
			if role == "mechanic":
				var at := center(place)
				rect.position += Vector2(at.x, at.z)
			have = Actors.Walker.new(node, rect, 1.0)
			have.hop = 0.06
			have.set_meta("plot", place)
			hub.add_actor(have, self)
			_staff[role] = have


# --- Visitors ----------------------------------------------------------------

## Seconds between two arrivals, from the customers the site really serves;
## the picture shows a part of them.
static func visit_interval(served_per_min: float) -> float:
	return clampf(24.0 / maxf(0.1, served_per_min), 3.0, 14.0)


func _is_open(b: String) -> bool:
	var st: GameState = GameManager.state
	if Land.plot_of(st, b).is_empty():
		return false
	if b == Land.CAFE:
		return float(_served.get(b, 0.0)) > 0.0
	return st.sites.has(b) and st.sites[b]["open"] and Sites.workers(st, b) > 0


## Vehicles turn off the motorway, stay as long as the service takes and
## drive back onto it. At the wash they go through the tunnel.
func _run_visits(dt: float) -> void:
	for id in KINDS:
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
			if KINDS[id].has("gauge"):
				hub.gauge(car.node, 1.0 - float(c["wait"]) / float(c["total"]), 3.4, _gauge_icon(id))
			if c["wait"] <= 0.0:
				hub.coin(car.node.position + Vector3(0, 2.4, 0))
				car.go(_way_out(id, c["plot"], car.node.position), true)
				car.speed = 10.0
				car.rush = 18.0
				car.rush_left = 8
		if not _is_open(id):
			continue
		v["timer"] -= dt
		if v["timer"] > 0.0:
			continue
		v["timer"] = visit_interval(float(_served.get(id, 1.0))) * randf_range(0.8, 1.2) * maxf(1.0, _open_count() * 0.33)
		var spot := _free_spot(id)
		if spot >= 0:
			var node := _vehicle_for(id)
			var way := Highway.way_in(randf() < 0.3)
			var car := Actors.Vehicle.new(node, way[0], 0.0 if way[0].z > Highway.Z else 180.0)
			hub.add_actor(car, self)
			_send(car, id, spot, way.slice(1) + [Vector3(AV_IN - 2.5, 0, WorldHub.LANE_IN)])


## The more businesses are open, the rarer the cars of each one, so that the
## avenue never jams.
func _open_count() -> int:
	var n := 0
	for id in KINDS:
		n += int(_is_open(id))
	return n


static func _gauge_icon(id: String) -> String:
	return "fuel" if id == "tankfarm" else id


func _free_spot(id: String) -> int:
	var used: Array = _visits[id]["cars"].filter(func(c: Dictionary) -> bool: return not (c["v"] as Actors.Vehicle).leaving) \
		.map(func(c: Dictionary) -> int: return c["spot"])
	for i in 1 if KINDS[id].has("one") else SPOTS:
		if not i in used:
			return i
	return -1


func _vehicle_for(id: String) -> Node3D:
	var k := randi() % Toon.CAR.size()
	match KINDS[id].get("vehicle", "car"):
		"lorry":
			return Highway.vehicle(k + 7 * 100 + 701 * (2 + randi() % 2), 1.1)
		"box":
			return Kit.baked("box_truck|%d" % k, ServiceKit.box_truck.bind(Toon.CAR[k]))
		"tanker":
			return Kit.baked("tanker", func() -> Node3D: return Kit.tanker())
	return Highway.vehicle(randi(), 0.0)


## Sends a car that is on the access road (after `first`) to a parking spot.
func _send(car: Actors.Vehicle, id: String, spot: int, first: Array) -> void:
	var plot := Land.plot_of(GameManager.state, id)
	var at := center(plot)
	var west := at.x < AVENUE
	var lz := lane_z(at) + (-0.9 if west else 0.9)
	var to := _spot(id, spot, at)
	var path := first.duplicate()
	path.append_array([Vector3(AV_IN, 0, 9.5), Vector3(AV_IN, 0, lz - 1.5)])
	if id == "wash":
		path.append_array([Vector3(at.x + 5.2, 0, lz), Vector3(at.x + 5.2, 0, at.z)])
	else:
		path.append(Vector3(to.x + (1.2 if west else -1.2), 0, lz))
	path.append(to)
	car.speed = 10.0
	car.rush = 21.0
	car.rush_left = 6
	car.go(path)
	var stay: float = KINDS[id]["stay"]
	_visits[id]["cars"].append({"v": car, "wait": stay, "total": stay, "spot": spot, "here": false, "plot": plot})


## A driver who has filled up at the garage: true when they stay for the
## cafe, the shop or the restaurant instead of leaving at once.
func take_visitor(car: Actors.Vehicle) -> bool:
	for id in AFTER_FUEL:
		if not _visits.has(id) or not _is_open(id) or float(_visits[id]["timer"]) > 5.0:
			continue
		var spot := _free_spot(id)
		if spot < 0:
			continue
		_visits[id]["timer"] = visit_interval(float(_served.get(id, 1.0)))
		_send(car, id, spot, [Vector3(-5.0, 0, 0.6), Vector3(-2.6, 0, WorldHub.LANE_IN), Vector3(-4.0, 0, WorldHub.LANE_OUT), Vector3(-9.0, 0, WorldHub.LANE_OUT)])
		car.rush = 0.0
		return true
	return false


func _arrived(id: String) -> void:
	if id == hub.active_view or hub.active_view == "home":
		AudioManager.play_sfx(KINDS[id].get("sound", ""))


static func _spot(id: String, i: int, at: Vector3) -> Vector3:
	var s: Array = KINDS[id]["spots"]
	return at + Vector3(s[0] + i * s[1], 0.15, s[2])


static func _way_out(id: String, plot: String, from: Vector3) -> Array:
	var at := center(plot)
	var lz := lane_z(at) + (0.9 if at.x < AVENUE else -0.9)
	var out: Array = []
	if id == "wash":  # out at the other end of the tunnel
		out = [Vector3(at.x - 5.2, 0, from.z), Vector3(at.x - 5.2, 0, lz)]
	else:
		out = [Vector3(from.x + (1.0 if at.x < AVENUE else -1.0), 0, lz)]
	out.append_array([Vector3(AV_OUT, 0, lz), Vector3(AV_OUT, 0, 9.5), Vector3(AV_OUT + 2.5, 0, WorldHub.LANE_IN)])
	out.append_array(Highway.way_out())
	return out


## Vehicles of a building on screen now.
func visitors(id: String) -> int:
	return _visits.get(id, {"cars": []})["cars"].size()


## The bus of the event "tour_bus" stops by the land and leaves again.
func bring_bus() -> void:
	var way := Highway.way_in()
	var bus := Actors.Vehicle.new(Kit.baked("bus", ServiceKit.bus), way[0])
	bus.speed = 11.0
	bus.go(way.slice(1) + [Vector3(-16.0, 0, WorldHub.LANE_IN)])
	hub.add_actor(bus, self)
	AudioManager.play_sfx("horn")
	get_tree().create_timer(40.0).timeout.connect(func() -> void:
		if bus in hub.actors:
			bus.go(Highway.way_out(), true))


func tick(dt: float) -> void:
	_time += dt
	_timer += dt
	if _timer >= CHECK_S:
		_timer = 0.0
		var st: GameState = GameManager.state
		var cfg: GameConfig = GameManager.config
		_sync_people()
		_served[Land.CAFE] = float(Cafe.flow(st, cfg)["rate"]) if Cafe.level(st) > 0 else 0.0
		for id in st.sites:
			if KINDS.has(id):
				var d := Sites.get_def(cfg, id)
				_served[id] = float(Sites.flow(st, cfg, id)["served"]) if not d.has("mods") else Sites.workers(st, id) * 1.2
	_run_visits(dt)
	if _ring:
		_ring.scale = Vector3(1, 1.0 + 0.8 * absf(sin(_time * 3.0)), 1)
	if _ghost:
		_ghost.position.y = 0.2 + 0.15 * sin(_time * 3.0)
	_cups -= dt
	if _cups <= 0.0:
		_cups = randf_range(6.0, 11.0)
		if hub.active_view == "cafe" and not _guests.get("cafe", []).is_empty():
			AudioManager.play_sfx("cups")
	var washing: bool = _visits["wash"]["cars"].any(func(c: Dictionary) -> bool: return c["here"] and not (c["v"] as Actors.Vehicle).leaving)
	for b in _brushes:
		if is_instance_valid(b) and washing:
			b.rotation.y += dt * 7.0
	if washing and not _brushes.is_empty():
		_foam -= dt
		if _foam <= 0.0:
			_foam = 0.35
			hub.add_actor(Actors.Puff.new(self, place_of("wash") + Vector3(randf_range(-1.5, 1.5), 2.6, 1.4), Color("#DDF3FF")))
