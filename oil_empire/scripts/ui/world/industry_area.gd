class_name IndustryArea
extends Node3D
## Oil fields and the refinery east of the depot. Each bought field shows its
## wells as pumpjacks (offshore wells stand on platforms at sea); they pump
## only while the wells really produce. Crude storage tanks follow the
## storage level. The refinery burns its flare and smokes while it refines;
## before it is built its lot is a construction site.

const FIELDS := {
	"prairie": {"center": Vector3(37, 0, -8.5), "size": Vector2(18, 15), "ground": "prairie",
		"slots": [Vector3(32, 0, -4), Vector3(41, 0, -4), Vector3(32, 0, -12), Vector3(41, 0, -12)]},
	"desert": {"center": Vector3(60, 0, -8.5), "size": Vector2(26, 15), "ground": "desert",
		"slots": [Vector3(51, 0, -4), Vector3(59.5, 0, -4), Vector3(68, 0, -4), Vector3(51, 0, -12), Vector3(59.5, 0, -12), Vector3(68, 0, -12)]},
	"offshore": {"center": Vector3(86, 0, 21), "size": Vector2(60, 10), "ground": "sea",
		"slots": [Vector3(60, 0, 19), Vector3(68, 0, 23), Vector3(76, 0, 19), Vector3(84, 0, 23),
			Vector3(92, 0, 19), Vector3(100, 0, 23), Vector3(108, 0, 19), Vector3(116, 0, 23)]},
}
const REFINERY_AT := Vector3(88, 0, -6.5)
const CRUDE_TANKS_AT := Vector3(76, 0, -2.5)

var hub: WorldHub
var _keys := {}
var _nodes := {}
## Animated pumpjack parts: {beam: Node3D, crank: Node3D, phase: float}
var _jacks: Array[Dictionary] = []
var _flame: Node3D
var _smoke_at := Vector3.ZERO
var _sound := 0.0
var _smoke_timer := 0.0
var _crane: Node3D
var _workers: Array = []
var _time := 0.0


func _init(world: WorldHub) -> void:
	hub = world
	name = "IndustryArea"


func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var ind: Dictionary = st.industry
	var bought := {}
	for f in ind.get("fields", []):
		bought[str(f["type"])] = f
	for type_id in FIELDS:
		var info: Dictionary = FIELDS[type_id]
		var ground_key := "grass"
		if bought.has(type_id):
			ground_key = "field_ground|" + type_id
		elif st.stage >= 3:
			ground_key = "field_sale|" + type_id
		_set_node("ground|" + type_id, ground_key, func() -> Node3D: return _field_ground(type_id, not bought.has(type_id)), info["center"], celebrate)
		var wells: Array = bought[type_id]["wells"] if bought.has(type_id) else []
		var slots: Array = info["slots"]
		for k in slots.size():
			var has := k < wells.size()
			var tier := 0 if not has else (0 if int(wells[k]) < 5 else (1 if int(wells[k]) < 10 else 2))
			var key := "none" if not has else "jack|%s|%d" % [type_id, tier]
			_set_well("well|%s|%d" % [type_id, k], key, type_id, tier, slots[k], celebrate)
	# Crude storage: one tank, plus one per two storage levels (max 4).
	var tanks := 0
	if bought.size() > 0:
		tanks = mini(1 + int(ind.get("crude_storage_level", 0)) / 2, 4)
	_set_node("crude_tanks", "crude_tanks|%d" % tanks if tanks > 0 else "none", func() -> Node3D: return _crude_tanks(tanks), CRUDE_TANKS_AT, celebrate)
	var built: bool = ind.get("refinery", {}).get("built", false)
	var ref_key := "none"
	if built:
		ref_key = "refinery"
	elif st.stage >= 4:
		ref_key = "construction"
	_set_refinery(ref_key, celebrate)
	_rebuild_jacks()


func _set_node(slot: String, key: String, builder: Callable, at: Vector3, celebrate: bool) -> void:
	if _keys.get(slot, "") == key:
		return
	var had: bool = _keys.has(slot)
	if _nodes.has(slot):
		(_nodes[slot] as Node3D).queue_free()
		_nodes.erase(slot)
	_keys[slot] = key
	if key == "none" or key == "grass":
		return
	var node := Kit.baked(key, builder, not key.begins_with("field_ground") and not key.begins_with("field_sale"))
	node.position = at
	add_child(node)
	_nodes[slot] = node
	if celebrate and had:
		hub.pop_in(node, not key.begins_with("field_sale"))


## A well: an animated pumpjack (body baked, beam and crank as pivots).
func _set_well(slot: String, key: String, type_id: String, tier: int, at: Vector3, celebrate: bool) -> void:
	if _keys.get(slot, "") == key:
		return
	var had: bool = _keys.has(slot)
	if _nodes.has(slot):
		(_nodes[slot] as Node3D).queue_free()
		_nodes.erase(slot)
	_keys[slot] = key
	if key == "none":
		return
	var colors: Array[Color] = [Toon.YELLOW, Toon.BRAND, Toon.RED]
	var jack := Kit.pumpjack(colors[tier])
	var model: Node3D
	if type_id == "offshore":
		model = Node3D.new()
		model.add_child(_platform())
		jack.position = Vector3(0, 2.6, 0)
		model.add_child(jack)
	else:
		model = jack
	var node := Kit.bake_keep(model, ["beam", "crank"])
	node.position = at
	node.rotation_degrees.y = 180.0 if int(at.z) % 2 == 0 else 0.0
	add_child(node)
	_nodes[slot] = node
	if celebrate and had:
		hub.pop_in(node)


func _rebuild_jacks() -> void:
	_jacks.clear()
	for slot in _nodes:
		if str(slot).begins_with("well|"):
			var n: Node3D = _nodes[slot]
			if not is_instance_valid(n) or n.is_queued_for_deletion():
				continue
			_jacks.append({"beam": n.get_node_or_null("beam"), "crank": n.get_node_or_null("crank"), "phase": randf() * TAU})


func _set_refinery(key: String, celebrate: bool) -> void:
	if _keys.get("refinery", "") == key:
		return
	var had: bool = _keys.has("refinery")
	if _nodes.has("refinery"):
		(_nodes["refinery"] as Node3D).queue_free()
		_nodes.erase("refinery")
	for w in _workers:
		hub.remove_actor(w)
	_workers.clear()
	_flame = null
	_crane = null
	_keys["refinery"] = key
	if key == "none":
		return
	var node: Node3D
	if key == "refinery":
		node = Kit.bake_keep(Kit.refinery(), ["flame", "smoke_point"])
		_flame = node.get_node_or_null("flame")
		var smoke := node.get_node_or_null("smoke_point") as Node3D
		_smoke_at = REFINERY_AT + (smoke.position if smoke else Vector3(0, 10, 0))
		for k in 3:
			var p := Kit.baked("worker|%d" % k, func() -> Node3D: return Kit.person(k + 20, Toon.BRAND, Toon.YELLOW))
			var w := Actors.Walker.new(p, Rect2(REFINERY_AT.x - 7, REFINERY_AT.z + 0.5, 14, 4.5), 1.0)
			w.hop = 0.05
			hub.add_actor(w, self)
			_workers.append(w)
	else:
		node = Node3D.new()
		node.add_child(Kit.baked("construction", _construction))
		var crane := _crane_model()
		crane.position = Vector3(-4, 0, -2)
		node.add_child(crane)
		_crane = crane.get_node("jib")
	node.position = REFINERY_AT
	add_child(node)
	_nodes["refinery"] = node
	if celebrate and had:
		hub.pop_in(node)


func tick(dt: float) -> void:
	_time += dt
	var status: Dictionary = GameManager.state.industry.get("status", {})
	var pumping: bool = status.get("wells", "") == Industry.STATUS_OK
	var refining: bool = status.get("refinery", "") == Industry.STATUS_OK
	_sound -= dt
	if _sound <= 0.0:
		_sound = 3.2
		if pumping and not _jacks.is_empty() and hub.active_view in ["industry", "oilfield"]:
			AudioManager.play_sfx("pumpjack")
		if refining and hub.active_view in ["industry", "refinery"]:
			AudioManager.play_sfx("steam")
	if pumping:
		for j in _jacks:
			j["phase"] += dt * 2.2
			var beam := j["beam"] as Node3D
			var crank := j["crank"] as Node3D
			if is_instance_valid(beam):
				beam.rotation.z = sin(j["phase"]) * 0.22
			if is_instance_valid(crank):
				crank.rotation.z = -j["phase"]
	if is_instance_valid(_flame):
		var k := 1.0 if refining else 0.45
		_flame.scale = Vector3(1, (0.85 + 0.25 * sin(_time * 17.0) + 0.1 * sin(_time * 31.0)) * k, 1) * Vector3(k, 1, k)
		if refining:
			_smoke_timer -= dt
			if _smoke_timer <= 0.0:
				_smoke_timer = 0.45
				hub.add_actor(Actors.Puff.new(hub.world_root, _smoke_at + Vector3(randf() * 0.4, 0, randf() * 0.4)))
	if is_instance_valid(_crane):
		_crane.rotation.y = sin(_time * 0.3) * 1.2


# --- Models -------------------------------------------------------------------

static func _field_ground(type_id: String, for_sale: bool) -> Node3D:
	var n := Node3D.new()
	var info: Dictionary = FIELDS[type_id]
	var size: Vector2 = info["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(type_id)
	match info["ground"]:
		"prairie":
			Kit.ground(n, size, Toon.DIRT, Vector3(0, 0.06, 0), 0.1)
			for i in 10:
				Kit.ground(n, Vector2(rng.randf_range(2, 4), rng.randf_range(1, 3)), Toon.GRASS_LIGHT, Vector3(rng.randf_range(-size.x / 2 + 2, size.x / 2 - 2), 0.1, rng.randf_range(-size.y / 2 + 1, size.y / 2 - 1)), 0.06)
		"desert":
			Kit.ground(n, size, Toon.SAND, Vector3(0, 0.06, 0), 0.1)
			for i in 7:
				var cactus := Kit.group(n, "", Vector3(rng.randf_range(-size.x / 2 + 1, size.x / 2 - 1), 0, rng.randf_range(-size.y / 2 + 1, size.y / 2 - 1)))
				if (cactus.position - Vector3(0, 0, -4.5)).length() < 3.0:
					continue
				Kit.cyl(cactus, 0.28, 2.2, Toon.PINE, Vector3(0, 1.1, 0), Vector3.ZERO, -1.0, 8)
				Kit.cyl(cactus, 0.18, 0.9, Toon.PINE, Vector3(0.45, 1.3, 0), Vector3(0, 0, -90), -1.0, 8)
				Kit.cyl(cactus, 0.18, 0.8, Toon.PINE, Vector3(0.7, 1.7, 0), Vector3.ZERO, -1.0, 8)
				Kit.ball(cactus, 0.12, Color("#FF6B8B"), Vector3(0, 2.25, 0))
		"sea":
			pass
	if info["ground"] != "sea":
		var f := Kit.fence(size.x, Toon.WHITE)
		f.position = Vector3(0, 0, -size.y / 2.0)
		n.add_child(f)
	if for_sale:
		var s := Kit.sale_sign()
		s.position = Vector3(size.x / 2.0 - 1.5, 0 if info["ground"] != "sea" else 0, size.y / 2.0 - 1.0)
		n.add_child(s)
	return n


static func _platform() -> Node3D:
	var p := Node3D.new()
	for x in [-2.2, 2.2]:
		for z in [-1.5, 1.5]:
			Kit.cyl(p, 0.3, 3.0, Toon.METAL_DARK, Vector3(x, 1.2, z), Vector3.ZERO, -1.0, 8)
	Kit.box(p, Vector3(6.0, 0.4, 4.0), Toon.BRAND, Vector3(0, 2.5, 0))
	Kit.box(p, Vector3(6.2, 0.15, 4.2), Toon.METAL, Vector3(0, 2.75, 0))
	Kit.box(p, Vector3(1.6, 1.3, 1.4), Toon.WHITE, Vector3(-2.0, 3.4, -1.0))
	Kit.cyl(p, 0.9, 0.08, Color("#F2D16B"), Vector3(-2.0, 4.1, -1.0), Vector3.ZERO, -1.0, 12)
	return p


static func _crude_tanks(count: int) -> Node3D:
	var n := Node3D.new()
	for i in count:
		var t := Kit.storage_tank(1.5, 2.6, Toon.OIL)
		t.position = Vector3(0, 0, -i * 3.6)
		n.add_child(t)
	return n


static func _construction() -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, Vector2(17, 12), Toon.DIRT, Vector3(0, 0.08, 0), 0.1)
	for x in [-8.5, 8.5]:
		var f := Kit.fence(12.0, Toon.BRAND)
		f.position = Vector3(x, 0, 0)
		f.rotation_degrees.y = 90
		n.add_child(f)
	var back := Kit.fence(17.0, Toon.BRAND)
	back.position = Vector3(0, 0, -6)
	n.add_child(back)
	for i in 4:
		Kit.box(n, Vector3(3.0, 0.3, 1.0), Toon.TRUNK, Vector3(2 + (i % 2) * 0.4, 0.3 + i * 0.3, 2.0), Vector3(0, i * 8, 0))
	for k in 3:
		Kit.part(n, Kit.cyl_mesh(0.02, 0.3, 0.8, 8), Toon.BRAND, Vector3(-5 + k * 2.2, 0.4, 4.5))
	var s := Kit.sale_sign()
	s.position = Vector3(6.5, 0, 4.5)
	n.add_child(s)
	return n


static func _crane_model() -> Node3D:
	var c := Node3D.new()
	c.add_child(Kit.baked("crane_tower", _crane_tower))
	var jib := Node3D.new()
	jib.name = "jib"
	jib.position = Vector3(0, 12.0, 0)
	jib.add_child(Kit.baked("crane_jib", _crane_jib))
	c.add_child(jib)
	return c


static func _crane_tower() -> Node3D:
	var t := Node3D.new()
	Kit.box(t, Vector3(1.6, 0.6, 1.6), Toon.CONCRETE, Vector3(0, 0.3, 0))
	for k in 7:
		Kit.box(t, Vector3(0.8, 1.6, 0.8), Toon.YELLOW if k % 2 == 0 else Toon.shade(Toon.YELLOW, -0.15), Vector3(0, 1.4 + k * 1.6, 0))
	return t


static func _crane_jib() -> Node3D:
	var j := Node3D.new()
	Kit.box(j, Vector3(12.0, 0.6, 0.7), Toon.YELLOW, Vector3(3.0, 0.3, 0))
	Kit.box(j, Vector3(1.6, 1.4, 1.2), Toon.WHITE, Vector3(-0.2, 1.0, 0))
	Kit.box(j, Vector3(1.4, 1.0, 1.0), Toon.CONCRETE, Vector3(-2.4, -0.2, 0))
	Kit.box(j, Vector3(0.06, 4.0, 0.06), Toon.BLACK, Vector3(7.5, -2.0, 0))
	Kit.box(j, Vector3(1.2, 0.5, 1.2), Toon.TRUNK, Vector3(7.5, -4.2, 0))
	return j
