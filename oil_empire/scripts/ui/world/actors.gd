class_name Actors
extends RefCounted
## Everything that moves in the 3D world. Each actor owns one node and is
## advanced by WorldHub every frame; `update()` returns false when the actor
## is finished (its node is then freed). Pure presentation: no game state.


## Base: a node that lives until update() says otherwise.
class Actor:
	extends RefCounted
	var node: Node3D

	func update(_dt: float) -> bool:
		return true


## A vehicle driving along a path of points on the ground. Turns smoothly,
## bounces a little, and is removed at the end of the path if `leaving`.
class Vehicle:
	extends Actor
	var path: Array[Vector3] = []
	var speed := 9.0
	var leaving := false
	var id := -1
	var _t := 0.0
	var _heading := 0.0
	var _bounce := 0.0
	## Height of the road (the bridge) and motorway speed: coming, the vehicle
	## does `rush` while more than `rush_left` points remain; leaving, on the
	## last `rush_left` points.
	var _y := 0.0
	var rush := 0.0
	var rush_left := 0
	## Bumper to middle; set by the hub, which also holds a vehicle back while
	## another one drives close ahead of it.
	var half := 1.2
	var held := false
	var held_for := 0.0

	func _init(n: Node3D, at: Vector3, heading_deg: float = 0.0) -> void:
		node = n
		_y = at.y
		node.position = at
		_heading = deg_to_rad(heading_deg)
		node.rotation.y = _heading
		_t = randf() * 10.0

	func go(points: Array, leave: bool = false) -> void:
		path.clear()
		for p in points:
			path.append(p)
		leaving = leave

	func is_stopped() -> bool:
		return path.is_empty()

	func update(dt: float) -> bool:
		_t += dt
		held_for = held_for + dt if held else 0.0
		if held and held_for < 6.0:  # never wait for ever
			return true
		var budget := (rush if rush > 0.0 and (path.size() <= rush_left if leaving else path.size() > rush_left) else speed) * dt
		var moving := false
		while budget > 0.0 and not path.is_empty():
			var to := path[0] - node.position
			to.y = 0.0
			var dist := to.length()
			if dist < 0.001:
				path.pop_front()
				continue
			_y = lerpf(_y, path[0].y, clampf(budget / dist, 0.0, 1.0))
			moving = true
			var want := atan2(-to.z, to.x)
			_heading = lerp_angle(_heading, want, clampf(dt * 8.0, 0.0, 1.0))
			if dist <= budget:
				node.position = Vector3(path[0].x, node.position.y, path[0].z)
				budget -= dist
				path.pop_front()
			else:
				node.position += to / dist * budget
				budget = 0.0
		node.rotation.y = _heading
		# A cartoon suspension bounce while driving.
		_bounce = lerpf(_bounce, 1.0 if moving else 0.0, clampf(dt * 4.0, 0.0, 1.0))
		node.position.y = _y + absf(sin(_t * 14.0)) * 0.06 * _bounce
		node.rotation.z = sin(_t * 9.0) * 0.015 * _bounce
		return not (leaving and path.is_empty())


## A person or animal wandering inside a rectangle on the ground: walks to a
## random point, pauses (an animal may graze), walks on. A cartoon hop and
## waddle stand in for leg animation.
class Walker:
	extends Actor
	var area: Rect2
	var speed := 1.4
	var hop := 0.12
	var graze := false
	var _target := Vector3.ZERO
	var _wait := 0.0
	var _t := 0.0
	var _heading := 0.0
	var _base_y := 0.0
	var _head: Node3D

	func _init(n: Node3D, rect: Rect2, walk_speed: float = 1.4, base_y: float = 0.0) -> void:
		node = n
		area = rect
		speed = walk_speed
		_base_y = base_y
		node.position = Vector3(rect.position.x + randf() * rect.size.x, base_y, rect.position.y + randf() * rect.size.y)
		_heading = randf() * TAU
		_t = randf() * 10.0
		_wait = randf() * 3.0
		_target = node.position
		_head = n.find_child("head", true, false) as Node3D

	func update(dt: float) -> bool:
		_t += dt
		if _wait > 0.0:
			_wait -= dt
			node.position.y = _base_y
			node.rotation.z = 0.0
			if _head and graze:
				_head.rotation.z = lerpf(_head.rotation.z, -0.6, dt * 3.0)
			if _wait <= 0.0:
				_target = Vector3(area.position.x + randf() * area.size.x, _base_y, area.position.y + randf() * area.size.y)
			return true
		if _head:
			_head.rotation.z = lerpf(_head.rotation.z, 0.0, dt * 5.0)
		var to := _target - node.position
		to.y = 0.0
		var dist := to.length()
		if dist < 0.1:
			_wait = 1.0 + randf() * 4.0
			return true
		_heading = lerp_angle(_heading, atan2(-to.z, to.x), clampf(dt * 6.0, 0.0, 1.0))
		node.rotation.y = _heading
		node.position += to / dist * minf(dist, speed * dt)
		node.position.y = _base_y + absf(sin(_t * speed * 5.0)) * hop
		node.rotation.z = sin(_t * speed * 5.0) * 0.08
		return true


## Birds flying in a wide loop with flapping wings.
class Flyer:
	extends Actor
	var center: Vector3
	var radius := 20.0
	var spd := 0.25
	var _a := 0.0
	var _t := 0.0
	var _wings: Array[Node3D] = []

	func _init(n: Node3D, c: Vector3, r: float, angular_speed: float) -> void:
		node = n
		center = c
		radius = r
		spd = angular_speed
		_a = randf() * TAU
		_t = randf() * 5.0
		for w in ["wing_l", "wing_r"]:
			var wn := n.find_child(w, true, false) as Node3D
			if wn:
				_wings.append(wn)

	func update(dt: float) -> bool:
		_t += dt
		_a += spd * dt
		var p := center + Vector3(cos(_a) * radius, sin(_t * 0.7) * 1.2, sin(_a) * radius * 0.6)
		var dir := Vector3(-sin(_a) * radius, 0, cos(_a) * radius * 0.6) * signf(spd)
		node.position = p
		node.rotation.y = atan2(-dir.z, dir.x)
		var flap := sin(_t * 14.0) * 0.7
		if _wings.size() == 2:
			_wings[0].rotation.x = flap
			_wings[1].rotation.x = -flap
		return true


## Drifts along +X and wraps around (clouds, ambient traffic).
class Drifter:
	extends Actor
	var velocity: Vector3
	var x_range: Vector2

	func _init(n: Node3D, v: Vector3, xr: Vector2) -> void:
		node = n
		velocity = v
		x_range = xr

	func update(dt: float) -> bool:
		node.position += velocity * dt
		if velocity.x > 0.0 and node.position.x > x_range.y:
			node.position.x = x_range.x
		elif velocity.x < 0.0 and node.position.x < x_range.x:
			node.position.x = x_range.y
		return true


## A model popping into the world: grows from nothing with a springy bounce.
class Pop:
	extends Actor
	var _t := 0.0
	var _scale := Vector3.ONE

	func _init(n: Node3D) -> void:
		node = n
		_scale = n.scale
		n.scale = Vector3.ONE * 0.01

	func update(dt: float) -> bool:
		_t += dt
		var k := clampf(_t / 0.7, 0.0, 1.0)
		# Elastic ease-out.
		var e := 1.0 if k >= 1.0 else pow(2.0, -10.0 * k) * sin((k * 10.0 - 0.75) * TAU / 3.0) + 1.0
		node.scale = _scale * maxf(0.01, e)
		return k < 1.0

	## Pop does not own its node: the node stays when the pop ends.
	func owns_node() -> bool:
		return false


## Building works: a scaffold with a crane arm rises around the new object,
## dust rolls out, then the scaffold sinks away.
class Builders:
	extends Actor
	const TIME := 1.5
	var _t := 0.0
	var _frame: Node3D
	var _arm: Node3D
	var _dust: Array[Node3D] = []

	func _init(parent: Node3D, at: Vector3) -> void:
		node = Node3D.new()
		parent.add_child(node)
		node.global_position = at
		_frame = Node3D.new()
		node.add_child(_frame)
		for x in [-2.4, 2.4]:
			for z in [-1.8, 1.8]:
				Kit.box(_frame, Vector3(0.16, 4.6, 0.16), Toon.YELLOW, Vector3(x, 2.3, z))
			for y in [1.6, 3.2]:
				Kit.box(_frame, Vector3(0.12, 0.12, 3.6), Toon.YELLOW, Vector3(x, y, 0))
		for y in [1.6, 3.2]:
			for z in [-1.8, 1.8]:
				Kit.box(_frame, Vector3(4.8, 0.12, 0.12), Toon.YELLOW, Vector3(0, y, z))
		_arm = Node3D.new()
		_arm.position = Vector3(-2.4, 4.7, -1.8)
		_frame.add_child(_arm)
		Kit.box(_arm, Vector3(5.0, 0.2, 0.2), Toon.RED, Vector3(1.9, 0, 0))
		Kit.box(_arm, Vector3(0.06, 1.2, 0.06), Toon.METAL_DARK, Vector3(4.0, -0.6, 0))
		for i in 10:
			var d := Node3D.new()
			Kit.ball(d, 0.45, Color("#E9DCC0"), Vector3.ZERO)
			node.add_child(d)
			_dust.append(d)

	func update(dt: float) -> bool:
		_t += dt
		var k := _t / TIME
		_frame.scale.y = maxf(0.01, minf(1.0, k * 6.0) if k < 0.72 else 1.0 - (k - 0.72) / 0.28)
		_arm.rotation.y = -_t * 1.6
		for i in _dust.size():
			var a := TAU * i / _dust.size()
			var r := 2.2 + 2.4 * minf(1.0, k * 1.6)
			_dust[i].position = Vector3(cos(a) * r, 0.3 + 0.5 * k, sin(a) * r)
			_dust[i].scale = Vector3.ONE * maxf(0.01, sin(minf(1.0, k * 1.3) * PI))
		return k < 1.0


## Colourful confetti burst (upgrades, unlocks).
class Burst:
	extends Actor
	var _bits: Array[Dictionary] = []
	var _t := 0.0

	func _init(parent: Node3D, at: Vector3, count: int = 18) -> void:
		node = Node3D.new()
		node.position = at
		parent.add_child(node)
		var colors := [Toon.RED, Toon.YELLOW, Toon.ROOF_BLUE, Toon.LEAF_LIGHT, Color("#FF6B8B"), Toon.WHITE]
		for i in count:
			var mi := MeshInstance3D.new()
			mi.mesh = Kit.box_mesh(Vector3(0.22, 0.22, 0.06))
			mi.material_override = Toon.mat(colors[i % colors.size()], true)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(mi)
			var a := randf() * TAU
			var up := 6.0 + randf() * 5.0
			_bits.append({"mi": mi, "v": Vector3(cos(a) * (2.0 + randf() * 3.0), up, sin(a) * (2.0 + randf() * 3.0)),
				"spin": Vector3(randf(), randf(), randf()) * 12.0})

	func update(dt: float) -> bool:
		_t += dt
		for b in _bits:
			var mi: MeshInstance3D = b["mi"]
			b["v"] += Vector3(0, -14.0, 0) * dt
			b["v"] *= 1.0 - dt * 1.5
			mi.position += b["v"] * dt
			mi.rotation += b["spin"] * dt
			mi.scale = Vector3.ONE * clampf(1.6 - _t, 0.0, 1.0)
		return _t < 1.6


## A gold coin hopping out of a sale.
class Coin:
	extends Actor
	var _t := 0.0
	var _from: Vector3

	func _init(parent: Node3D, at: Vector3) -> void:
		node = Node3D.new()
		_from = at
		node.position = at
		parent.add_child(node)
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.cyl_mesh(0.35, 0.35, 0.1, 14)
		mi.material_override = Toon.mat(Color("#FFCC33"), false, 0.25)
		mi.rotation_degrees.x = 90
		node.add_child(mi)
		var inner := MeshInstance3D.new()
		inner.mesh = Kit.cyl_mesh(0.22, 0.22, 0.12, 12)
		inner.material_override = Toon.mat(Color("#F0A920"))
		inner.rotation_degrees.x = 90
		node.add_child(inner)

	func update(dt: float) -> bool:
		_t += dt
		node.position = _from + Vector3(0, sin(minf(_t, 0.9) / 0.9 * PI) * 2.2 + _t * 1.2, 0)
		node.rotation.y += dt * 9.0
		node.scale = Vector3.ONE * clampf((1.2 - _t) * 3.0, 0.0, 1.0)
		return _t < 1.2


## A puff of smoke rising and growing, then shrinking away.
class Puff:
	extends Actor
	var _t := 0.0
	var _life := 3.0
	var _drift: Vector3

	func _init(parent: Node3D, at: Vector3, color: Color = Color("#E8E8EE")) -> void:
		node = MeshInstance3D.new()
		(node as MeshInstance3D).mesh = Kit.sphere_mesh(0.6, 1.2, 8)
		(node as MeshInstance3D).material_override = Toon.mat(color)
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = at
		parent.add_child(node)
		_drift = Vector3(1.2 + randf() * 0.6, 2.2, -0.3 + randf() * 0.6)
		_life = 2.5 + randf()

	func update(dt: float) -> bool:
		_t += dt
		node.position += _drift * dt
		var k := _t / _life
		node.scale = Vector3.ONE * (0.4 + k * 1.6) * (1.0 - smoothstep(0.7, 1.0, k))
		return _t < _life


## A building going up: it rises from the ground in a cloud of dust, then
## confetti. Like Pop, the node stays when the work is done.
class Build:
	extends Actor
	const TIME := 1.6
	var _t := 0.0
	var _puff := 0.0
	var _parent: Node3D

	func _init(n: Node3D, parent: Node3D) -> void:
		node = n
		_parent = parent
		n.scale = Vector3(1, 0.02, 1)

	func update(dt: float) -> bool:
		_t += dt
		_puff -= dt
		var k := clampf(_t / TIME, 0.0, 1.0)
		if _puff <= 0.0 and k < 0.9 and WorldHub.instance:
			_puff = 0.14
			var at := node.global_position + Vector3(randf_range(-3.5, 3.5), 0.4, randf_range(1.0, 3.0))
			WorldHub.instance.add_actor(Puff.new(_parent, at, Color("#EADFC8")))
		# Rises in four steps, storey by storey, with a small overshoot.
		var step := floorf(k * 4.0) / 4.0
		var part := smoothstep(0.0, 0.7, fmod(k * 4.0, 1.0)) / 4.0
		node.scale = Vector3(1, maxf(0.02, 1.0 if k >= 1.0 else step + part), 1)
		if k >= 1.0:
			if WorldHub.instance:
				WorldHub.instance.burst(node.global_position + Vector3(0, 4, 0), 30)
			return false
		return true

	func owns_node() -> bool:
		return false
