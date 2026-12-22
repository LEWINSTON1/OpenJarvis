class_name FleetArea
extends Node3D
## The truck depot and the fuel tankers. Every truck's place on the road is
## computed from the logistics state each frame: parked at the depot while
## idle, driving to the refinery and loading, on the road to a station (or
## out east to a contract client), and back. What you see is where the game
## says the truck is.

const DEPOT_AT := Vector3(15, 0, -4.2)
const REF_BAY := Vector3(80, 0, 1.4)
const MAX_SHOWN := 6
const LOAD_DRIVE := 0.7

var hub: WorldHub
var _depot: Node3D
var _depot_key := ""
var _trucks: Array[Node3D] = []
var _headings: Array[float] = []
## Where each truck went on its last trip (the job is cleared on the way back).
var _last_job: Dictionary = {}


func _init(world: WorldHub) -> void:
	hub = world
	name = "FleetArea"


static func slot(i: int) -> Vector3:
	return Vector3(10.0 + i * 2.7, 0, -1.6)


func sync(celebrate: bool) -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var key := "none"
	if Progression.has_feature(st, cfg, "logistics"):
		key = "depot"
	elif st.stage >= 4:
		key = "for_sale"
	if key != _depot_key:
		var had := _depot_key != ""
		if _depot:
			_depot.queue_free()
			_depot = null
		_depot_key = key
		if key != "none":
			_depot = Kit.baked("depot" if key == "depot" else "for_sale", Kit.depot if key == "depot" else StationsArea._for_sale)
			_depot.position = DEPOT_AT
			add_child(_depot)
			if celebrate and had:
				hub.pop_in(_depot, key == "depot")
	var want := mini(Logistics.trucks(st).size(), MAX_SHOWN)
	while _trucks.size() < want:
		var t := Kit.baked("tanker", func() -> Node3D: return Kit.tanker())
		t.position = slot(_trucks.size())
		t.rotation_degrees.y = -90
		add_child(t)
		_trucks.append(t)
		_headings.append(deg_to_rad(-90.0))
		if celebrate:
			hub.pop_in(t)
	while _trucks.size() > want:
		_trucks.pop_back().queue_free()
		_headings.pop_back()


## Last seen phase per truck (a departure toots the horn).
var _phases := {}


func tick(dt: float) -> void:
	var st: GameState = GameManager.state
	var trucks := Logistics.trucks(st)
	for i in _trucks.size():
		if i >= trucks.size():
			break
		var phase := str(trucks[i].get("phase", Logistics.IDLE))
		if phase == Logistics.OUT and _phases.get(i, phase) == Logistics.IDLE \
				and hub.active_view in ["industry", "company"]:
			AudioManager.play_sfx("horn")  # off on a delivery
		_phases[i] = phase
		var place := truck_place(i, trucks[i])
		var node := _trucks[i]
		var pos: Vector3 = place["pos"]
		var moved := Vector2(pos.x - node.position.x, pos.z - node.position.z)
		if moved.length() > 0.02:
			_headings[i] = lerp_angle(_headings[i], atan2(-moved.y, moved.x), clampf(dt * 8.0, 0.0, 1.0))
		node.position = pos
		node.rotation.y = _headings[i]
		node.visible = pos.x < WorldHub.X_MAX + 5.0


## Position of truck `i` from its logistics state: {pos: Vector3}.
func truck_place(i: int, truck: Dictionary) -> Dictionary:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var phase: String = truck.get("phase", Logistics.IDLE)
	var home := slot(i)
	if phase == Logistics.OUT:
		var job: Dictionary = truck.get("job", {})
		_last_job[i] = job.duplicate()
		var load_s := cfg.log_sub("truck", "load_s")
		var trip := Logistics.trip_time(st, cfg, Logistics._job_distance(st, cfg, job))
		var elapsed := clampf(load_s + trip - float(truck.get("t", 0.0)), 0.0, load_s + trip)
		if elapsed < load_s:
			return {"pos": along(_load_path(home), elapsed / maxf(load_s * LOAD_DRIVE, 0.001))}
		return {"pos": along(_trip_path(job), (elapsed - load_s) / maxf(trip, 0.001))}
	if phase == Logistics.BACK:
		var job: Dictionary = _last_job.get(i, {"kind": "contract"})
		var trip := Logistics.trip_time(st, cfg, Logistics._job_distance(st, cfg, job))
		var k := 1.0 - float(truck.get("t", 0.0)) / maxf(trip, 0.001)
		return {"pos": along(_back_path(job, home), k)}
	return {"pos": home}


func _load_path(home: Vector3) -> Array[Vector3]:
	return [home, Vector3(home.x, 0, 2.6), Vector3(home.x + 3.0, 0, WorldHub.LANE_IN),
		Vector3(REF_BAY.x - 6.0, 0, WorldHub.LANE_IN), REF_BAY]


func _trip_path(job: Dictionary) -> Array[Vector3]:
	if job.get("kind") == "station":
		var dp := StationsArea.delivery_point(int(job.get("index", 0)))
		return [REF_BAY, Vector3(REF_BAY.x - 5.0, 0, WorldHub.LANE_OUT), Vector3(dp.x + 7.0, 0, WorldHub.LANE_OUT), dp]
	return [REF_BAY, Vector3(REF_BAY.x + 5.0, 0, WorldHub.LANE_IN), Vector3(WorldHub.X_MAX + 30.0, 0, WorldHub.LANE_IN)]


func _back_path(job: Dictionary, home: Vector3) -> Array[Vector3]:
	if job.get("kind") == "station":
		var dp := StationsArea.delivery_point(int(job.get("index", 0)))
		return [dp, Vector3(dp.x + 5.0, 0, WorldHub.LANE_IN), Vector3(home.x - 5.0, 0, WorldHub.LANE_IN),
			Vector3(home.x, 0, 2.6), home]
	return [Vector3(WorldHub.X_MAX + 30.0, 0, WorldHub.LANE_OUT), Vector3(home.x + 5.0, 0, WorldHub.LANE_OUT),
		Vector3(home.x, 0, 2.6), home]


## Point at fraction `k` (0..1) of the length of a polyline.
static func along(points: Array[Vector3], k: float) -> Vector3:
	k = clampf(k, 0.0, 1.0)
	var total := 0.0
	for j in range(1, points.size()):
		total += points[j - 1].distance_to(points[j])
	var want := total * k
	for j in range(1, points.size()):
		var seg := points[j - 1].distance_to(points[j])
		if want <= seg and seg > 0.0:
			return points[j - 1].lerp(points[j], want / seg)
		want -= seg
	return points[points.size() - 1]
