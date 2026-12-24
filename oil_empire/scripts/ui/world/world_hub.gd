class_name WorldHub
extends SubViewport
## The one 3D world of the game. In the background runs the motorway
## (Highway); a slip road leads down to the access road, along which lie the
## gas stations, the garage, the truck depot, the oil fields and the
## refinery; south of it is the player's own land (ServiceLot).
##
## The hub owns the world and its actors; screens look at it through
## WorldWindow cameras that share this viewport's World3D. It mirrors game
## state through GameManager signals and never changes it.

const ROAD_Z := 6.0
## Customer lane (towards +X) and the opposite lane (towards -X).
const LANE_IN := 4.6
const LANE_OUT := 7.4
const X_MIN := -130.0
const X_MAX := 160.0

## Camera presets: centre on the ground, ortho height, how far the finger may
## pan along the road from the centre.
const VIEWS := {
	"menu": {"pos": Vector3(-12, 0, -1.0), "size": 22.0, "pan": 6.0, "width": 26.0, "full_pos": Vector3(-12, 0, -4.0)},
	# "z": how far north and south the finger may pan, "zoom": least and most width.
	"home": {"pos": Vector3(-12.5, 0, -2.0), "size": 16.0, "pan": 46.0, "width": 29.0, "full_pos": Vector3(-11.0, 0, -5.0), "z": Vector2(-32, 64), "zoom": Vector2(17, 54)},
	"intro": {"pos": Vector3(-13, 0, -0.5), "size": 21.0, "pan": 0.0, "width": 23.0, "full_pos": Vector3(-13, 0, 8.0)},
	"stations": {"pos": Vector3(-60, 0, -2.5), "size": 20.0, "pan": 22.0, "width": 34.0},
	"industry": {"pos": Vector3(64, 0, -3.0), "size": 27.0, "pan": 36.0, "width": 40.0},
	"refinery": {"pos": Vector3(80, 0, -3.0), "size": 20.0, "pan": 10.0, "width": 30.0},
	"oilfield": {"pos": Vector3(42, 0, -3.0), "size": 18.0, "pan": 10.0, "width": 30.0},
	"depot": {"pos": Vector3(15, 0, -2.0), "size": 16.0, "pan": 10.0, "width": 26.0},
	"company": {"pos": Vector3(10, 0, 0.0), "size": 58.0, "pan": 60.0, "width": 60.0},
}

static var instance: WorldHub

var world_root: Node3D
var sun: DirectionalLight3D
var actors: Array = []
## Floating texts: {pos: Vector3, text, color, t}. Windows draw them.
var floaters: Array[Dictionary] = []
## Refuelling gauges drawn over the cars this frame: {node, progress (0..1),
## height}. Rebuilt every frame by the areas (see gauge()).
var gauges: Array[Dictionary] = []
## What the player looks at along the road, and how far to both sides
## (WorldWindow); the motorway traffic keeps to it.
var focus_x := -11.0
var _beat := 0
var focus_reach := 45.0
## The view the player is looking at (set by the visible WorldWindow), so
## local sounds play only where they can be seen.
var active_view := ""

var garage: GarageLot
var service: ServiceLot
var sky: WorldSky
var _env: Environment
var stations: StationsArea
var industry: IndustryArea
var fleet: FleetArea
var highway: Highway
## While the main menu shows, customers come and go at the garage on their
## own (the game is not running yet).
var attract := false
var _live := true


func _init(live: bool = true) -> void:
	_live = live
	name = "WorldHub"
	own_world_3d = true
	size = Vector2i(2, 2)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	world_root = Node3D.new()
	world_root.name = "World"
	add_child(world_root)


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_build_environment()
	_build_scenery()
	var glows: Array[Vector3] = []
	var lamp_x := X_MIN + 6.0
	while lamp_x < X_MAX:
		glows.append(Vector3(lamp_x, 9.0, ROAD_Z - 3.4))
		lamp_x += 26.0
	for at in [Vector3(-10, 9, 0.5), Vector3(-17, 7, -3), Vector3(-60, 14, -2), Vector3(-38, 12, -2), Vector3(-82, 12, -2), Vector3(15, 10, -1), Vector3(80, 20, -3)]:
		glows.append(at)
	for x in Highway.lamp_x():
		glows.append(Vector3(x, 17.0, -24.5))
		glows.append(Vector3(x, 17.0, -35.5))
	sky = WorldSky.new(sun, _env, glows)
	world_root.add_child(sky)
	if _live:
		Toon.set_brand(Brand.color(GameManager.state))
	_build_areas()
	if _live:
		GameManager.game_started.connect(func() -> void:
			_apply_brand()
			refresh(false))
		GameManager.empire_changed.connect(func(what: String) -> void:
			if what == "brand":
				_apply_brand()
			refresh(true))
		GameManager.stage_unlocked.connect(func(_s: int) -> void: refresh(true))
		GameManager.station_bought.connect(func(_i: int) -> void: refresh(true))
		GameManager.station_upgraded.connect(func(_i: int, _u: String, _l: int) -> void: refresh(true))
		GameManager.upgrade_purchased.connect(func(_u: String, _l: int) -> void: refresh(true))
		GameManager.industry_changed.connect(func(_w: String) -> void: refresh(true))
		GameManager.logistics_changed.connect(func(_w: String) -> void: refresh(true))
		GameManager.prestige_done.connect(func(_p: int) -> void: refresh(false))
		GameManager.event_result.connect(func(r: Dictionary) -> void:
			if r["id"] == "tour_bus":
				service.bring_bus()
			elif r["id"] == "festival" and r["option"] != "pass":
				for i in 5:
					burst(Vector3(-24.0 + i * 6.0, 5.0, 2.0), 22))
	Settings.changed.connect(_on_setting)
	set_quality(bool(Settings.get_value("graphics_high")))
	refresh(false)


func _build_areas() -> void:
	garage = GarageLot.new(self, _live)
	stations = StationsArea.new(self)
	industry = IndustryArea.new(self)
	fleet = FleetArea.new(self)
	service = ServiceLot.new(self)
	if highway == null:
		highway = Highway.new(self)
		world_root.add_child(highway)
	for area in [garage, stations, industry, fleet, service]:
		world_root.add_child(area)


## Repaints everything in the company's colour by building the lots anew.
func _apply_brand() -> void:
	if not Toon.set_brand(Brand.color(GameManager.state)):
		return
	for area in [garage, stations, industry, fleet, service]:
		area.get_parent().remove_child(area)
		area.queue_free()
	_build_areas()
	refresh(false)


## Camera preset for a window; the home view widens as the business grows.
static func view_of(id: String) -> Dictionary:
	if ServiceLot.KINDS.has(id):  # one business of the player's land
		return {"pos": ServiceLot.place_of(id), "size": 13.0, "pan": 26.0 if id == "cafe" else 0.0}
	if id == "home" and GameManager.booted:
		var rows := ServiceLot.rows_owned()
		if rows > 0:
			var v: Dictionary = VIEWS["home"].duplicate()
			v["width"] = [0.0, 31.0, 34.0, 38.0, 42.0][rows]
			v["full_pos"] = Vector3(-11.0, 0, [0.0, -1.0, 3.0, 8.0, 14.0][rows])
			return v
	return VIEWS.get(id, VIEWS["home"])


func _on_setting(key: String) -> void:
	if key == "graphics_high":
		set_quality(bool(Settings.get_value("graphics_high")))


## Brings every location up to date with the game. With `celebrate`, models
## that appear now pop in with confetti (a purchase); otherwise they just
## appear (loading a game).
func refresh(celebrate: bool) -> void:
	for area in [garage, stations, industry, fleet, service]:
		area.sync(celebrate)


func world_3d_shared() -> World3D:
	return find_world_3d()


# --- Actors -------------------------------------------------------------------

func add_actor(actor: Actors.Actor, parent: Node3D = null) -> Actors.Actor:
	if actor.node and actor.node.get_parent() == null:
		(parent if parent else world_root).add_child(actor.node)
	if actor is Actors.Vehicle:
		(actor as Actors.Vehicle).half = _half_length(actor.node)
	actors.append(actor)
	return actor


static func _half_length(node: Node3D) -> float:
	var out := 1.2
	for m in node.find_children("*", "MeshInstance3D", true, false) + [node]:
		if m is MeshInstance3D and m.mesh:
			out = maxf(out, m.get_aabb().size.x / 2.0)
	return minf(out, 4.0)


## Vehicles keep their distance: one waits while another drives (or waits in
## the same line) right in front of it. Each is looked at every fourth frame.
func _keep_distance() -> void:
	_beat = (_beat + 1) % 4
	var cars: Array[Actors.Vehicle] = []
	for a in actors:
		if a is Actors.Vehicle and is_instance_valid(a.node):
			cars.append(a)
	for i in range(_beat, cars.size(), 4):
		var me := cars[i]
		me.held = false
		if me.is_stopped():
			continue
		var pos := me.node.position
		var ahead := me.node.basis.x
		for other in cars:
			if other == me or other.is_stopped():
				continue
			var d := other.node.position - pos
			var gap := me.half + other.half + 0.7
			if absf(d.x) > gap or absf(d.z) > gap or absf(d.y) > 2.0:
				continue
			var along := d.x * ahead.x + d.z * ahead.z
			if along > 0.3 and along < gap and absf(d.x * ahead.z - d.z * ahead.x) < 1.3 and ahead.dot(other.node.basis.x) > 0.3:
				me.held = true
				break


func remove_actor(actor: Actors.Actor) -> void:
	actors.erase(actor)
	if is_instance_valid(actor.node) and not actor.has_method("owns_node"):
		actor.node.queue_free()


func pop_in(node: Node3D, confetti: bool = true) -> void:
	add_actor(Actors.Pop.new(node))
	if confetti:
		add_actor(Actors.Builders.new(world_root, node.global_position))
	AudioManager.play_sfx("pop")
	if confetti:
		add_actor(Actors.Burst.new(world_root, node.global_position + Vector3(0, 3, 0), 26))


func burst(at: Vector3, count: int = 18) -> void:
	add_actor(Actors.Burst.new(world_root, at, count))


func coin(at: Vector3) -> void:
	add_actor(Actors.Coin.new(world_root, at))


## Shows a service bubble over `node` this frame; `progress` 0..1.
func gauge(node: Node3D, progress: float, height: float = 3.4, icon: String = "fuel") -> void:
	if is_instance_valid(node):
		gauges.append({"node": node, "progress": clampf(progress, 0.0, 1.0), "height": height, "icon": icon})


func float_text(at: Vector3, text: String, color: Color) -> void:
	floaters.append({"pos": at, "text": text, "color": color, "t": 0.0})


func _process(delta: float) -> void:
	# A long pause (app in background) must not make things jump.
	var dt := minf(delta, 0.1)
	_keep_distance()
	for a in actors.duplicate():
		# A model replaced meanwhile (e.g. an upgrade rebuilt it) ends its actor.
		if not is_instance_valid(a.node) or a.node.is_queued_for_deletion() or not a.update(dt):
			remove_actor(a)
	for f in floaters:
		f["t"] += dt
	floaters = floaters.filter(func(f: Dictionary) -> bool: return f["t"] < 1.5)
	gauges.clear()
	highway.tick(dt)
	garage.tick(dt)
	stations.tick(dt)
	industry.tick(dt)
	fleet.tick(dt)
	service.tick(dt)
	sky.tick(dt, attract or not _live)


## How busy the road is: 1 on an ordinary day; the demand of the hour, the
## weather and the events make it fuller or emptier.
func road_life() -> float:
	return clampf(1.0 + GameManager.config.mod("demand") * 1.4, 0.45, 2.2) if _live and GameManager.booted else 1.0


# --- Environment ------------------------------------------------------------

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Toon.SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#B8D4FF")
	e.ambient_light_energy = 0.32
	env.environment = e
	_env = e
	world_root.add_child(env)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 0.64
	sun.light_color = Color("#FFF4E0")
	sun.shadow_enabled = Toon.high_quality
	sun.shadow_opacity = 0.5
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 140.0
	world_root.add_child(sun)


## High: shadows and smooth edges. Low (weak phones): neither, about half
## the drawing work.
signal quality_changed(high: bool)


func set_quality(high: bool) -> void:
	Toon.high_quality = high
	sun.shadow_enabled = high
	quality_changed.emit(high)


# --- Scenery: ground, road, nature, neighbours ------------------------------

func _build_scenery() -> void:
	var s := Node3D.new()
	s.name = "Scenery"
	world_root.add_child(s)
	var ground := Node3D.new()
	# Base grass with darker and lighter patches.
	Kit.ground(ground, Vector2(X_MAX - X_MIN + 100, 240), Toon.GRASS, Vector3((X_MIN + X_MAX) / 2.0, -0.02, 0), 0.2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 120:
		var c: Color = Toon.GRASS_DARK if i % 2 == 0 else Toon.GRASS_LIGHT
		var w := 4.0 + rng.randf() * 9.0
		var x := rng.randf_range(X_MIN, X_MAX)
		var z := rng.randf_range(-85, 90)
		if absf(z - ROAD_Z) < 8.0 or absf(z - Highway.Z) < 20.0:
			continue
		var tile := Kit.ground(ground, Vector2(w, w * (0.5 + rng.randf() * 0.6)), c, Vector3(x, 0.0, z), 0.04)
		tile.rotation_degrees.y = rng.randf() * 90.0
	# Road with curbs, sidewalks and dashed centre line.
	Kit.ground(ground, Vector2(X_MAX - X_MIN + 60, 6.0), Toon.ROAD, Vector3((X_MIN + X_MAX) / 2.0, 0.03, ROAD_Z), 0.1)
	for z in [ROAD_Z - 3.2, ROAD_Z + 3.2]:
		Kit.ground(ground, Vector2(X_MAX - X_MIN + 60, 0.4), Toon.ROAD_EDGE, Vector3((X_MIN + X_MAX) / 2.0, 0.08, z), 0.14)
	for z in [ROAD_Z - 4.2, ROAD_Z + 4.2]:
		Kit.ground(ground, Vector2(X_MAX - X_MIN + 60, 1.6), Toon.SIDEWALK, Vector3((X_MIN + X_MAX) / 2.0, 0.05, z), 0.1)
	var x := X_MIN
	while x < X_MAX:
		Kit.ground(ground, Vector2(2.2, 0.22), Toon.ROAD_LINE, Vector3(x, 0.09, ROAD_Z), 0.1)
		x += 5.0
	# Pond with a little beach, south of the road.
	Kit.ground(ground, Vector2(26, 14), Toon.SAND, Vector3(-68, 0.02, 24), 0.08)
	Kit.ground(ground, Vector2(23, 11), Toon.WATER, Vector3(-68, 0.04, 24), 0.08)
	# Sea for the offshore field, far south-east.
	Kit.ground(ground, Vector2(110, 30), Toon.SAND, Vector3(95, 0.02, 40), 0.08)
	Kit.ground(ground, Vector2(110, 26), Toon.WATER, Vector3(95, 0.04, 43), 0.08)
	var decor := Node3D.new()
	Highway.build(ground, decor)
	var baked := MeshInstance3D.new()
	baked.name = "Ground"
	baked.mesh = Kit.bake_mesh(ground)
	baked.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.add_child(baked)
	ground.free()

	# Static decoration is merged into chunks along the road: one draw call
	# per chunk instead of one per tree (chunks out of view are still culled).
	_build_nature(decor, rng)
	_build_neighbours(decor, rng)
	_merge_chunks(decor, s)
	decor.free()
	_build_life(s, rng)


const CHUNK := 30.0


## Moves static MeshInstances of `decor` into one baked mesh per chunk.
## Nodes with children (animated) are moved over as they are.
func _merge_chunks(decor: Node3D, into: Node3D) -> void:
	var chunks := {}
	for child in decor.get_children():
		var n := child as Node3D
		if n is MeshInstance3D and n.get_child_count() == 0:
			# Two rows of chunks: the motorway side and the rest.
			var k := int(floor((n.position.x - X_MIN) / CHUNK)) * 2 + int(n.position.z > -15.0)
			if not chunks.has(k):
				chunks[k] = Node3D.new()
			decor.remove_child(n)
			(chunks[k] as Node3D).add_child(n)
		else:
			decor.remove_child(n)
			into.add_child(n)
	for k in chunks:
		var mi := MeshInstance3D.new()
		mi.name = "Decor%d" % k
		mi.mesh = Kit.bake_mesh(chunks[k])
		into.add_child(mi)
		(chunks[k] as Node3D).free()


## Trees, bushes, rocks and flowers everywhere outside the lots.
func _build_nature(s: Node3D, rng: RandomNumberGenerator) -> void:
	var keep_out: Array[Rect2] = [
		Rect2(-100, -12, 76, 14),  # station plots
		Rect2(-24, -10, 26, 13),   # garage
		Rect2(4, -10, 22, 13),     # depot
		Rect2(26, -18, 76, 21),    # oil fields and refinery
		Rect2(-83, 15, 30, 18),    # pond
		Rect2(-46, 10, 70, 64),    # the player's land
		Rect2(X_MIN - 40, -43.5, X_MAX - X_MIN + 80, 27),  # motorway
		Rect2(-70, -18, 34, 22),   # slip roads and bridge
		Rect2(2, -18, 26, 20),
		Rect2(-52, -72, 40, 30),
		Rect2(40, 26, 120, 40),    # sea
		Rect2(X_MIN - 40, ROAD_Z - 5.5, X_MAX - X_MIN + 80, 11),  # road and sidewalks
	]
	var placed := 0
	var tries := 0
	while placed < 230 and tries < 3000:
		tries += 1
		var p := Vector2(rng.randf_range(X_MIN - 10, X_MAX + 10), rng.randf_range(-80, 88))
		var blocked := false
		for r in keep_out:
			if r.has_point(p):
				blocked = true
				break
		if blocked:
			continue
		placed += 1
		var kind := rng.randi() % 10
		var seed_value := rng.randi() % 6
		var node: Node3D
		if kind < 4:
			node = Kit.baked("tree|%d" % seed_value, func() -> Node3D: return Kit.tree(seed_value))
		elif kind < 6:
			node = Kit.baked("pine|%d" % seed_value, func() -> Node3D: return Kit.pine(seed_value))
		elif kind < 8:
			node = Kit.baked("bush|%d" % seed_value, func() -> Node3D: return Kit.bush(seed_value))
		elif kind < 9:
			node = Kit.baked("rock|%d" % seed_value, func() -> Node3D: return Kit.rock(seed_value))
		else:
			node = Kit.baked("flowers|%d" % seed_value, func() -> Node3D: return Kit.flowers(seed_value), false)
		node.position = Vector3(p.x, 0, p.y)
		node.rotation.y = rng.randf() * TAU
		s.add_child(node)
	# Street lamps along the north sidewalk.
	var x := X_MIN + 6.0
	while x < X_MAX:
		var lamp := Kit.baked("lamp", Kit.lamp)
		lamp.position = Vector3(x, 0, ROAD_Z - 4.6)
		lamp.rotation_degrees.y = -90
		s.add_child(lamp)
		x += 26.0


## Houses north of the lots and a windmill on the hill.
func _build_neighbours(s: Node3D, rng: RandomNumberGenerator) -> void:
	for i in 14:
		var seed_value := i
		var h := Kit.baked("house|%d" % (i % 8), func() -> Node3D: return Kit.house(seed_value % 8))
		h.position = Vector3(X_MIN + 12 + i * 20 + rng.randf_range(-3, 3), 0, -52 - rng.randf_range(0, 14))
		h.rotation_degrees.y = rng.randf_range(-15, 15)
		s.add_child(h)
		var f := Kit.baked("fence|10", func() -> Node3D: return Kit.fence(10.0))
		f.position = h.position + Vector3(0, 0, 4.5)
		s.add_child(f)
	var mill := Node3D.new()
	mill.name = "Windmill"
	mill.position = Vector3(-24, 0, -50)
	var tower := Kit.baked("mill_tower", _mill_tower)
	mill.add_child(tower)
	var blades := Node3D.new()
	blades.name = "blades"
	blades.position = Vector3(0, 7.6, 1.0)
	var blade_mesh := Kit.baked("mill_blades", _mill_blades)
	blades.add_child(blade_mesh)
	mill.add_child(blades)
	s.add_child(mill)
	add_actor(_Spinner.new(blades, Vector3(0, 0, -0.8)))


## Clouds, birds, the pond's ducks, a dog and pedestrians.
func _build_life(s: Node3D, rng: RandomNumberGenerator) -> void:
	for i in 9:
		var seed_value := i
		var c := Kit.baked("cloud|%d" % (i % 4), func() -> Node3D: return Kit.cloud(seed_value % 4))
		# Over the far background, so they never hide the lots; their
		# shadows drift over the neighbourhood.
		c.position = Vector3(rng.randf_range(X_MIN, X_MAX), 13 + rng.randf() * 4, rng.randf_range(-92, -70))
		c.scale = Vector3.ONE * (0.8 + rng.randf() * 0.6)
		add_actor(Actors.Drifter.new(c, Vector3(1.2 + rng.randf() * 0.8, 0, 0), Vector2(X_MIN - 20, X_MAX + 20)), s)
	for flock in [Vector3(-20, 9, -4), Vector3(50, 11, -8), Vector3(-75, 10, 10)]:
		for k in 4:
			var b := Kit.bird(k + int(flock.x))
			add_actor(Actors.Flyer.new(b, flock + Vector3(k * 1.3, k * 0.4, k * 0.8), 14.0 + k, 0.22 if k % 2 == 0 else 0.24), s)
	# Ducks on the pond.
	for k in 5:
		var d := Kit.baked("duck", _duck, false)
		var w := Actors.Walker.new(d, Rect2(-77, 20, 18, 8), 0.7, 0.04)
		w.hop = 0.02
		add_actor(w, s)
	# A dog and its owner walking by the garage.
	add_actor(Actors.Walker.new(Kit.baked("dog|1", func() -> Node3D: return Kit.dog(1)), Rect2(-24, 9.6, 24, 1.2), 2.2), s)
	add_actor(Actors.Walker.new(Kit.baked("dog|2", func() -> Node3D: return Kit.dog(2)), Rect2(-82, 12, 20, 3), 1.8), s)
	# Pedestrians on both sidewalks.
	for k in 10:
		var seed_value := k
		var p := Kit.baked("person|%d" % k, func() -> Node3D: return Kit.person(seed_value))
		var z := ROAD_Z - 4.4 if k % 2 == 0 else ROAD_Z + 4.4
		var x0 := X_MIN + 10 + k * 26.0
		var w := Actors.Walker.new(p, Rect2(x0, z - 0.4, 30, 0.8), 1.3)
		w.hop = 0.06
		add_actor(w, s)
	# Sheep and chickens near the farmhouses.
	for k in 6:
		var seed_value := k
		var sh := Kit.baked("sheep|%d" % (k % 3), func() -> Node3D: return Kit.sheep(seed_value % 3))
		var w := Actors.Walker.new(sh, Rect2(-82, 38, 30, 9), 0.6)
		w.graze = true
		w.hop = 0.04
		add_actor(w, s)
	for k in 6:
		var seed_value := k
		var ch := Kit.baked("chicken|%d" % (k % 2), func() -> Node3D: return Kit.chicken(seed_value % 2))
		var w := Actors.Walker.new(ch, Rect2(16, -58, 14, 6), 1.0)
		w.graze = true
		add_actor(w, s)
	var fence := Kit.baked("fence|22", func() -> Node3D: return Kit.fence(22.0))
	fence.position = Vector3(-67, 0, 48.0)
	s.add_child(fence)
	# Cows grazing on the pasture by the prairie field.
	for k in 5:
		var seed_value := k
		var cw := Kit.baked("cow|%d" % (k % 3), func() -> Node3D: return Kit.cow(seed_value % 3))
		var w := Actors.Walker.new(cw, Rect2(26, 13.5, 16, 8), 0.5)
		w.graze = true
		w.hop = 0.03
		add_actor(w, s)
	var pasture := Kit.baked("fence|24", func() -> Node3D: return Kit.fence(24.0))
	pasture.position = Vector3(35, 0, 23.5)
	s.add_child(pasture)
	var trough := Kit.baked("trough", _trough)
	trough.position = Vector3(42, 0, 14.5)
	s.add_child(trough)


static func _mill_tower() -> Node3D:
	var t := Node3D.new()
	Kit.cyl(t, 1.1, 8.0, Toon.WHITE, Vector3(0, 4, 0), Vector3.ZERO, 0.6, 10)
	Kit.part(t, Kit.cyl_mesh(0.0, 1.0, 1.4, 10), Toon.ROOF_RED, Vector3(0, 8.6, 0))
	Kit.box(t, Vector3(0.6, 1.2, 0.1), Toon.DOOR, Vector3(0, 0.6, 1.05))
	return t


static func _mill_blades() -> Node3D:
	var b := Node3D.new()
	for k in 4:
		var arm := Kit.group(b)
		arm.rotation_degrees.z = k * 90
		Kit.box(arm, Vector3(0.25, 4.2, 0.08), Toon.TRUNK, Vector3(0, 2.1, 0))
		Kit.box(arm, Vector3(0.9, 3.0, 0.05), Toon.WHITE, Vector3(0.55, 2.6, 0))
	Kit.ball(b, 0.3, Toon.ROOF_RED, Vector3.ZERO)
	return b


static func _trough() -> Node3D:
	var t := Node3D.new()
	Kit.box(t, Vector3(2.4, 0.6, 0.9), Toon.TRUNK, Vector3(0, 0.3, 0))
	Kit.box(t, Vector3(2.1, 0.1, 0.6), Toon.WATER, Vector3(0, 0.58, 0))
	Kit.box(t, Vector3(1.0, 0.5, 1.0), Color("#E9C46A"), Vector3(-2.2, 0.25, 0.3))
	return t


static func _duck() -> Node3D:
	var n := Node3D.new()
	Kit.ball(n, 0.32, Toon.WHITE, Vector3(0, 0.15, 0), 0.7)
	Kit.ball(n, 0.18, Toon.LEAF, Vector3(0.28, 0.4, 0))
	Kit.box(n, Vector3(0.16, 0.06, 0.12), Toon.YELLOW, Vector3(0.46, 0.38, 0))
	Kit.box(n, Vector3(0.2, 0.12, 0.3), Toon.shade(Toon.WHITE, -0.1), Vector3(-0.3, 0.28, 0), Vector3(0, 0, 30))
	return n


## Turns a node forever (windmill blades).
class _Spinner:
	extends Actors.Actor
	var spin: Vector3

	func _init(n: Node3D, s: Vector3) -> void:
		node = n
		spin = s

	func update(dt: float) -> bool:
		node.rotation += spin * dt
		return true

	func owns_node() -> bool:
		return false
