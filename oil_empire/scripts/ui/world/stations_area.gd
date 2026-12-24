class_name StationsArea
extends Node3D
## The gas station plots west of the garage, one per station type. A plot is
## grass until stage 2, then a lot for sale, then the player's station (its
## pumps match the station's pump count). Customers drive in at the rate the
## station really attracts and fill up at a free pump.

const PLOT_X: Array[float] = [-56.0, -74.0, -92.0]
const PLOT_Z := -4.2
## Position of the pumps relative to the plot centre (see Kit.gas_station).
const CANOPY := Vector3(1.5, 0, 1.8)

var hub: WorldHub
var _keys := {}
var _plots := {}
## Per plot: {"timer": float, "cars": Array[{v: Vehicle, wait: float, pump: int}]}
var _traffic := {}
## Plot -> the station manager walking there.
var _managers := {}


func _init(world: WorldHub) -> void:
	hub = world
	name = "StationsArea"


## Plot index (0..2) for a station type, by its order in the config.
static func plot_of_type(type_id: String) -> int:
	var types: Array = GameManager.config.stations.get("types", [])
	for i in types.size():
		if types[i]["id"] == type_id:
			return i
	return -1


## Where trucks unload for the station at `station_index` in state.stations.
static func delivery_point(station_index: int) -> Vector3:
	var stations: Array = GameManager.state.stations
	if station_index < 0 or station_index >= stations.size():
		return Vector3(PLOT_X[0], 0, WorldHub.LANE_OUT)
	var plot := plot_of_type(str(stations[station_index]["type"]))
	return Vector3(PLOT_X[maxi(plot, 0)] + 5.0, 0, PLOT_Z + 4.2)


func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var owned := {}
	for station in st.stations:
		owned[plot_of_type(str(station["type"]))] = station
	for i in PLOT_X.size():
		var key := "grass"
		var builder: Callable
		if owned.has(i):
			var pumps := Stations.pumps(cfg, owned[i])
			var lv: Dictionary = owned[i]["levels"]
			key = "station|%d|%d|%d|%d|%d" % [i, pumps, int(lv.get("pump_speed", 0)), int(lv.get("traffic", 0)), int(lv.get("storage", 0))]
			builder = func() -> Node3D: return _station(pumps, i, lv)
		elif st.stage >= 2:
			key = "for_sale"
			builder = _for_sale
		if _keys.get(i, "") == key:
			continue
		var had: bool = _keys.has(i)
		if _plots.has(i):
			(_plots[i] as Node3D).queue_free()
			_plots.erase(i)
		_keys[i] = key
		if key == "grass":
			continue
		var node := Kit.baked(key, builder)
		node.position = Vector3(PLOT_X[i], 0, PLOT_Z)
		add_child(node)
		_plots[i] = node
		if celebrate and had:
			hub.pop_in(node, key.begins_with("station"))


func _sync_managers() -> void:
	for station in GameManager.state.stations:
		var plot := plot_of_type(str(station["type"]))
		var hired := not StationManagers.of(station).is_empty()
		if plot < 0 or hired == _managers.has(plot):
			continue
		if hired:
			var node := Kit.baked("station_manager", func() -> Node3D: return Kit.person(52, Color("#33425E"), Toon.BRAND))
			var w := Actors.Walker.new(node, Rect2(PLOT_X[plot] - 4.5, PLOT_Z + 0.4, 5.0, 1.4), 1.0)
			w.hop = 0.06
			_managers[plot] = hub.add_actor(w, self)
		else:
			hub.remove_actor(_managers[plot])
			_managers.erase(plot)


func tick(dt: float) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	_sync_managers()
	for station in st.stations:
		var plot := plot_of_type(str(station["type"]))
		if plot < 0:
			continue
		if not _traffic.has(plot):
			_traffic[plot] = {"timer": randf() * 3.0, "cars": []}
		var tr_state: Dictionary = _traffic[plot]
		var pumps := Stations.pumps(cfg, station)
		tr_state["service_s"] = clampf(Stations.service_time(cfg, station) * 0.6, 2.0, 14.0)
		_serve(plot, tr_state, dt)
		tr_state["timer"] -= dt
		if tr_state["timer"] > 0.0:
			continue
		var interval := Stations.arrival_interval(cfg, station)
		tr_state["timer"] = clampf(interval, 1.5, 12.0) * (0.7 + randf() * 0.6)
		if float(station.get("fuel_l", 0.0)) <= 0.0:
			continue
		var used := {}
		for c in tr_state["cars"]:
			used[c["pump"]] = true
		for p in pumps:
			if not used.has(p):
				_drive_in(plot, tr_state, p, pumps)
				break


func _drive_in(plot: int, tr_state: Dictionary, pump: int, pumps: int) -> void:
	var seed_value := randi()
	var color_index := posmod(seed_value, Toon.CAR.size())
	var kind := posmod(seed_value, 3)
	var node := Kit.baked("car|%d|%d" % [color_index, kind], func() -> Node3D: return Kit.car(Toon.CAR[color_index], kind))
	var base := Vector3(PLOT_X[plot], 0, PLOT_Z) + CANOPY
	var px := -3.0 + (pump + 0.5) * 6.0 / maxi(pumps, 1)
	var spot := base + Vector3(px, 0, 1.5)
	var v := Actors.Vehicle.new(node, Vector3(spot.x - 26.0, 0, WorldHub.LANE_IN))
	v.speed = 10.0
	v.go([Vector3(spot.x - 6.0, 0, WorldHub.LANE_IN), Vector3(spot.x - 2.5, 0, spot.z), spot])
	hub.add_actor(v, self)
	# Filling takes as long as the station's pumps need (faster with the
	# pump speed upgrade), shortened a little to keep the picture lively.
	var service := float(tr_state.get("service_s", 4.0))
	tr_state["cars"].append({"v": v, "wait": service, "total": service, "pump": pump, "spot": spot})


func _serve(_plot: int, tr_state: Dictionary, dt: float) -> void:
	var keep: Array = []
	for c in tr_state["cars"]:
		var v: Actors.Vehicle = c["v"]
		if not v in hub.actors:
			continue
		if v.leaving:
			keep.append(c)
			continue
		if v.is_stopped():
			c["wait"] -= dt
			hub.gauge(v.node, 1.0 - float(c["wait"]) / maxf(0.1, float(c["total"])))
			if c["wait"] <= 0.0:
				var spot: Vector3 = c["spot"]
				if hub.active_view == "stations":
					AudioManager.play_sfx("ding")
				hub.coin(spot + Vector3(0, 2.0, 0))
				v.go([spot + Vector3(4.0, 0, 0), Vector3(spot.x + 7.0, 0, WorldHub.LANE_IN), Vector3(WorldHub.X_MAX, 0, WorldHub.LANE_IN)], true)
		keep.append(c)
	# Leaving cars no longer hold a pump.
	tr_state["cars"] = keep.filter(func(c: Dictionary) -> bool: return not (c["v"] as Actors.Vehicle).leaving)


static func _for_sale() -> Node3D:
	var n := Node3D.new()
	Kit.ground(n, Vector2(13, 9), Toon.DIRT, Vector3(0, 0.08, 0), 0.1)
	for i in 6:
		Kit.ground(n, Vector2(1.2 + i * 0.2, 0.8), Toon.DIRT_DARK, Vector3(-5 + i * 2.0, 0.12, -2 + (i % 3) * 1.5), 0.06)
	var f := Kit.fence(13.0, Toon.WHITE)
	f.position = Vector3(0, 0, -4.6)
	n.add_child(f)
	var s := Kit.sale_sign()
	s.position = Vector3(4.5, 0, 3.6)
	n.add_child(s)
	var cone := Kit.group(n, "", Vector3(-4, 0, 3.5))
	for k in 3:
		Kit.part(cone, Kit.cyl_mesh(0.02, 0.25, 0.7, 8), Toon.BRAND, Vector3(k * 1.2, 0.35, 0))
	return n


## A station with its upgrades on show: green lamps on the canopy for faster
## pumps, flags along the road for advertising, tanks at the side for storage.
static func _station(pumps: int, index: int, lv: Dictionary) -> Node3D:
	var s := Kit.gas_station(pumps, Toon.BRAND, index)
	for i in mini(int(lv.get("pump_speed", 0)), 15):
		Kit.part(s, Kit.sphere_mesh(0.14), Color("#5CFF9A"), Vector3(-2.1 + i * 0.5, 4.22, 3.85), Vector3.ZERO, false, true)
	for i in mini(int(lv.get("traffic", 0)), 10):
		var x := -6.7 + i * 0.75
		Kit.box(s, Vector3(0.08, 2.2, 0.08), Toon.WHITE, Vector3(x, 1.2, 4.7))
		Kit.box(s, Vector3(0.5, 0.45, 0.06), Toon.CAR[i % Toon.CAR.size()], Vector3(x + 0.27, 2.0, 4.7))
	for i in mini(int(lv.get("storage", 0)), 8):
		var t := Kit.storage_tank(0.5, 1.4)
		t.position = Vector3(2.4 + (i % 4) * 1.15, 0.15, -4.2 + (i / 4) * 1.2)
		s.add_child(t)
	return s
