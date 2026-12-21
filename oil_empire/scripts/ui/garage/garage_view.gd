class_name GarageView
extends Control
## Isometric view of the Stage 1 garage. Pure presentation: it mirrors the
## simulation through GameManager signals (cars arriving, queueing, pumping,
## paying, leaving) and never changes game state.
##
## With `live = false` it renders an ambient "attract" scene for the menu.

const CAR_SPEED := 4.0  # tiles per second
const CAR_COLORS: Array[Color] = [
	Color("#C8553D"), Color("#3D7EA6"), Color("#E8A33D"), Color("#5B8C5A"),
	Color("#8A6FB0"), Color("#E6E1D6"), Color("#41505E"),
]
const ENTRY := Vector2(-4.0, 8.5)
const EXIT := Vector2(12.0, 8.5)
const FAR_LANE_Y := 9.25
const PUMP_SLOT := Vector2(4.2, 6.2)
const QUEUE_SLOTS: Array[Vector2] = [Vector2(2.6, 6.7), Vector2(1.15, 6.7), Vector2(-0.3, 6.7)]
const LEAVE_WAYPOINTS: Array[Vector2] = [Vector2(6.3, 6.5), Vector2(7.6, 8.5)]
## World-space box (x0, y0, x1, y1) that must stay visible.
const VIEW_BOUNDS := Rect2(-0.6, -0.2, 9.2, 10.2)

const GROUND := Color("#DCD4C4")
const GROUND_EDGE := Color("#C9BFAC")
const ASPHALT := Color("#5A6068")
const CURB := Color("#EFEAE1")
const WALL := Color("#F3EEE6")
const ROOF := Color("#4A5560")
const DOOR := Color("#8D949C")
const GLASS := Color("#9DB7C7")
const CONCRETE := Color("#D2CBBE")
const TANK := Color("#D7DCE1")
const TREE := Color("#6E9C6A")
const PIPE := Color("#8B8F94")

@export var live := true

var iso := Iso.new()
var _cars: Array[Dictionary] = []
var _queue_cars: Array[Dictionary] = []
var _pump_car: Dictionary = {}
var _floaters: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _time := 0.0
var _attract_timer := 0.0
var _attract_id := 0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if live:
		GameManager.game_started.connect(reconcile)
		GameManager.customer_arrived.connect(_on_arrived)
		GameManager.customer_service_started.connect(_on_service_started)
		GameManager.customer_served.connect(_on_served)
		GameManager.customer_lost.connect(_on_lost)
		GameManager.upgrade_purchased.connect(_on_upgrade)
		GameManager.fuel_purchased.connect(_on_fuel_purchased)
		visibility_changed.connect(func() -> void: if is_visible_in_tree(): reconcile())
		reconcile()


## Rebuilds the cars from the current simulation state (after load, or when
## the view becomes visible again).
func reconcile() -> void:
	_cars.clear()
	_queue_cars.clear()
	_pump_car = {}
	if not live:
		return
	var sim: Dictionary = GameManager.state.sim
	var queue: Array = sim.get("queue", [])
	for i in mini(queue.size(), QUEUE_SLOTS.size()):
		var car := _new_car(int(queue[i]["id"]), QUEUE_SLOTS[i])
		_queue_cars.append(car)
	var serving: Dictionary = sim.get("serving", {})
	if not serving.is_empty():
		_pump_car = _new_car(int(serving["id"]), PUMP_SLOT)


func car_count() -> int:
	return _cars.size()


# --- Simulation event handlers ---------------------------------------------

func _on_arrived(id: int) -> void:
	var slot_index := mini(_queue_cars.size(), QUEUE_SLOTS.size() - 1)
	var slot := QUEUE_SLOTS[slot_index]
	var car := _new_car(id, ENTRY)
	car["path"] = [Vector2(slot.x - 1.2, ENTRY.y), slot]
	_queue_cars.append(car)


func _on_service_started(id: int) -> void:
	var car := _take_queue_car(id)
	if car.is_empty():
		car = _new_car(id, PUMP_SLOT)
	car["path"] = [PUMP_SLOT]
	_pump_car = car
	_shift_queue()


func _on_served(id: int, _liters: float, revenue: float) -> void:
	var car := _pump_car if not _pump_car.is_empty() and _pump_car["id"] == id else {}
	_pump_car = {}
	if car.is_empty():
		return
	_send_away(car, LEAVE_WAYPOINTS)
	_floaters.append({"pos": Vector3(PUMP_SLOT.x, PUMP_SLOT.y, 1.2), "text": "+" + NumberFormat.money(revenue), "t": 0.0, "color": UITheme.SUCCESS})


func _on_lost(id: int, _reason: String) -> void:
	var car := _take_queue_car(id)
	if not car.is_empty():
		_shift_queue()
		_send_away(car, [Vector2(car["pos"].x + 1.2, ENTRY.y)])
		return
	# Passing car that never stopped.
	var passing := _new_car(id, Vector2(ENTRY.x, FAR_LANE_Y))
	_send_away(passing, [Vector2(EXIT.x, FAR_LANE_Y)])


func _on_upgrade(upgrade_id: String, _level: int) -> void:
	var at := Vector3(4.55, 5.0, 1.0) if upgrade_id == "dispenser_speed" else Vector3(6.3, 1.9, 1.6)
	_rings.append({"pos": at, "t": 0.0})


func _on_fuel_purchased(liters: float, _cost: float) -> void:
	_floaters.append({"pos": Vector3(6.3, 1.9, 2.6), "text": "+" + tr("UNIT_LITERS").format({"value": NumberFormat.compact(liters)}), "t": 0.0, "color": UITheme.ACCENT_DARK})


func _take_queue_car(id: int) -> Dictionary:
	for i in _queue_cars.size():
		if _queue_cars[i]["id"] == id:
			var car: Dictionary = _queue_cars[i]
			_queue_cars.remove_at(i)
			return car
	return {}


func _shift_queue() -> void:
	for i in _queue_cars.size():
		var slot := QUEUE_SLOTS[mini(i, QUEUE_SLOTS.size() - 1)]
		var car: Dictionary = _queue_cars[i]
		var path: Array = car["path"]
		if path.is_empty():
			car["path"] = [slot]
		else:
			path[path.size() - 1] = slot


func _send_away(car: Dictionary, waypoints: Array) -> void:
	var path: Array = []
	path.append_array(waypoints)
	path.append(Vector2(EXIT.x, waypoints[-1].y if waypoints[-1].y > 8.0 else ENTRY.y))
	car["path"] = path
	car["leaving"] = true


func _new_car(id: int, at: Vector2) -> Dictionary:
	var car := {"id": id, "pos": at, "path": [], "leaving": false, "color": CAR_COLORS[id % CAR_COLORS.size()]}
	_cars.append(car)
	return car


# --- Frame update ----------------------------------------------------------

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	if not live:
		_attract_timer -= delta
		if _attract_timer <= 0.0:
			_attract_timer = 2.6
			_attract_id += 1
			var lane := ENTRY.y if _attract_id % 2 == 0 else FAR_LANE_Y
			var car := _new_car(_attract_id, Vector2(ENTRY.x, lane))
			_send_away(car, [Vector2(EXIT.x, lane)])
	for car in _cars.duplicate():
		_move_car(car, delta)
	for f in _floaters:
		f["t"] += delta
	_floaters = _floaters.filter(func(f: Dictionary) -> bool: return f["t"] < 1.4)
	for r in _rings:
		r["t"] += delta
	_rings = _rings.filter(func(r: Dictionary) -> bool: return r["t"] < 0.8)
	queue_redraw()


func _move_car(car: Dictionary, delta: float) -> void:
	var path: Array = car["path"]
	var budget := CAR_SPEED * delta
	while budget > 0.0 and not path.is_empty():
		var target: Vector2 = path[0]
		var pos: Vector2 = car["pos"]
		var to: Vector2 = target - pos
		var dist: float = to.length()
		if dist <= budget:
			car["pos"] = target
			budget -= dist
			path.pop_front()
		else:
			car["pos"] = pos + to / dist * budget
			budget = 0.0
	if path.is_empty() and car["leaving"]:
		_cars.erase(car)


# --- Drawing ---------------------------------------------------------------

func _update_projection() -> void:
	var b := VIEW_BOUNDS
	var corners := [Vector3(b.position.x, b.position.y, 0), Vector3(b.end.x, b.position.y, 0),
		Vector3(b.end.x, b.end.y, 0), Vector3(b.position.x, b.end.y, 0), Vector3(b.position.x, b.position.y, 2.4)]
	iso.origin = Vector2.ZERO
	iso.zoom = 1.0
	var rect := Rect2(iso.project(corners[0]), Vector2.ZERO)
	for c in corners:
		rect = rect.expand(iso.project(c))
	var margin := 12.0
	iso.zoom = minf((size.x - margin * 2.0) / rect.size.x, (size.y - margin * 2.0) / rect.size.y)
	iso.zoom = maxf(iso.zoom, 0.1)
	iso.origin = size * 0.5 - (rect.position + rect.size * 0.5) * iso.zoom


func _draw() -> void:
	if size.x < 10.0 or size.y < 10.0:
		return
	_update_projection()
	_draw_ground()
	_draw_garage()
	_draw_tank()
	_draw_island()
	_draw_trees()
	var cars := _cars.duplicate()
	cars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pos"].x + a["pos"].y < b["pos"].x + b["pos"].y)
	for car in cars:
		_draw_car(car)
	_draw_hose()
	_draw_effects()


func _draw_ground() -> void:
	# Road with lane markings.
	iso.draw_tile(self, -6.0, 7.9, 22.0, 2.0, ASPHALT)
	var x := -6.0
	while x < 16.0:
		iso.draw_tile(self, x, 8.86, 0.7, 0.08, Color(1, 1, 1, 0.55))
		x += 1.4
	# Curb and lot slab.
	iso.draw_tile(self, -6.0, 7.5, 22.0, 0.4, CURB)
	iso.draw_box(self, 0.0, 0.0, -0.12, 8.4, 7.5, 0.12, GROUND_EDGE)
	iso.draw_tile(self, 0.0, 0.0, 8.4, 7.5, GROUND)
	# Driveway apron.
	iso.draw_tile(self, -0.8, 5.8, 7.8, 1.7, CONCRETE)
	# Parking lines.
	for qx in [1.9, 0.45]:
		iso.draw_tile(self, qx, 6.1, 0.05, 1.2, Color(1, 1, 1, 0.7))


func _draw_garage() -> void:
	iso.draw_shadow(self, 0.5, 0.6, 3.4, 2.8, 1.9)
	iso.draw_box(self, 0.5, 0.6, 0.0, 3.4, 2.8, 1.9, WALL)
	# Door (on the +y face) with shutter lines.
	iso.draw_left_face_rect(self, 3.4, 1.0, 3.0, 0.0, 1.3, DOOR)
	for i in 5:
		var z := 0.2 + i * 0.22
		draw_line(iso.pt(1.0, 3.4, z), iso.pt(3.0, 3.4, z), DOOR.darkened(0.15), maxf(1.0, iso.zoom))
	# Window on the +x face.
	iso.draw_right_face_rect(self, 3.9, 1.2, 2.5, 0.8, 1.45, GLASS)
	# Roof slab and sign.
	iso.draw_box(self, 0.35, 0.45, 1.9, 3.7, 3.1, 0.18, ROOF)
	iso.draw_box(self, 1.4, 1.6, 2.08, 1.6, 0.25, 0.45, UITheme.ACCENT)


func _draw_tank() -> void:
	var lvl := Upgrades.level(GameManager.state, "tank_capacity") if live else 0
	var h := minf(1.3 + 0.07 * lvl, 2.7)
	var r := minf(0.85 + 0.015 * lvl, 1.15)
	# Pipe to the dispenser island.
	draw_line(iso.pt(6.3, 1.9 + r), iso.pt(5.0, 4.9), PIPE, maxf(2.0, 3.0 * iso.zoom))
	iso.draw_shadow(self, 6.3 - r, 1.9 - r, r * 2.0, r * 2.0, h, 0.1)
	iso.draw_cylinder(self, 6.3, 1.9, r, h, TANK)
	# Fill gauge on the front of the tank.
	var ratio := 0.6
	if live:
		ratio = clampf(GameManager.state.fuel_l / maxf(GameManager.tank_capacity(), 1.0), 0.0, 1.0)
	var base := iso.pt(6.3 + r * 0.7071, 1.9 + r * 0.7071, 0.18)
	var top := iso.pt(6.3 + r * 0.7071, 1.9 + r * 0.7071, h - 0.2)
	var w := 9.0 * iso.zoom
	draw_rect(Rect2(top.x - w * 0.5, top.y, w, base.y - top.y), Color.WHITE)
	var fill_h := (base.y - top.y) * ratio
	var fill_color := UITheme.DANGER if ratio < 0.15 else UITheme.ACCENT
	draw_rect(Rect2(top.x - w * 0.5, base.y - fill_h, w, fill_h), fill_color)


func _draw_island() -> void:
	iso.draw_box(self, 3.7, 4.6, 0.0, 1.8, 0.8, 0.12, CONCRETE.lightened(0.2))
	var lvl := Upgrades.level(GameManager.state, "dispenser_speed") if live else 0
	iso.draw_shadow(self, 4.3, 4.8, 0.5, 0.35, 1.0)
	iso.draw_box(self, 4.3, 4.8, 0.12, 0.5, 0.35, 0.95, UITheme.PRIMARY)
	var pumping := _is_pumping()
	var glow := 0.5 + 0.5 * sin(_time * 8.0) if pumping else 0.0
	iso.draw_left_face_rect(self, 5.15, 4.38, 4.72, 0.62, 0.88, UITheme.ACCENT.lightened(0.25 * glow))
	# Upgrade pips on the dispenser top (one per 5 levels, max 5).
	for i in mini(int(ceil(lvl / 5.0)), 5):
		var p := iso.pt(4.36 + i * 0.09, 4.97, 1.08)
		draw_circle(p, 2.5 * iso.zoom, UITheme.ACCENT)


func _draw_trees() -> void:
	for t in [Vector2(7.6, 4.4), Vector2(7.7, 6.0), Vector2(0.2, 4.6)]:
		iso.draw_shadow(self, t.x - 0.25, t.y - 0.25, 0.5, 0.5, 1.2, 0.1)
		iso.draw_box(self, t.x - 0.06, t.y - 0.06, 0.0, 0.12, 0.12, 0.35, Color("#7A5E45"))
		iso.draw_box(self, t.x - 0.32, t.y - 0.32, 0.35, 0.64, 0.64, 0.75, TREE)


func _draw_car(car: Dictionary) -> void:
	var p: Vector2 = car["pos"]
	var color: Color = car["color"]
	iso.draw_shadow(self, p.x - 0.6, p.y - 0.3, 1.2, 0.6, 0.45, 0.16)
	iso.draw_box(self, p.x - 0.6, p.y - 0.3, 0.06, 1.2, 0.6, 0.3, color)
	iso.draw_box(self, p.x - 0.32, p.y - 0.26, 0.36, 0.62, 0.52, 0.22, GLASS)
	iso.draw_box(self, p.x - 0.28, p.y - 0.24, 0.58, 0.54, 0.48, 0.02, color.lightened(0.1))


func _is_pumping() -> bool:
	if not live:
		return false
	var serving: Dictionary = GameManager.state.sim.get("serving", {})
	return not serving.is_empty() and float(serving.get("overhead_left", 0.0)) <= 0.0 \
		and not _pump_car.is_empty() and (_pump_car["path"] as Array).is_empty()


func _draw_hose() -> void:
	if not _is_pumping():
		return
	var a := iso.pt(4.72, 5.0, 0.7)
	var b := iso.pt(PUMP_SLOT.x - 0.1, PUMP_SLOT.y - 0.3, 0.3)
	draw_line(a, b, UITheme.INK, maxf(2.0, 2.5 * iso.zoom))
	for k in 4:
		var t := fmod(_time * 1.6 + k * 0.25, 1.0)
		draw_circle(a.lerp(b, t), 2.6 * iso.zoom, UITheme.ACCENT)


func _draw_effects() -> void:
	var font := get_theme_default_font()
	var fs := int(UITheme.FS_LABEL * clampf(iso.zoom, 0.8, 1.4))
	for f in _floaters:
		var t: float = f["t"]
		var p := iso.project(f["pos"]) - Vector2(0, t * 46.0 * iso.zoom)
		var c: Color = f["color"]
		c.a = clampf(1.4 - t, 0.0, 1.0)
		var text: String = f["text"]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(font, p - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(1, 1, 1, c.a))
		draw_string(font, p - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
	for r in _rings:
		var t: float = r["t"]
		var c := UITheme.ACCENT
		c.a = 1.0 - t / 0.8
		draw_arc(iso.project(r["pos"]), (14.0 + t * 70.0) * iso.zoom, 0.0, TAU, 40, c, 4.0 * iso.zoom, true)
