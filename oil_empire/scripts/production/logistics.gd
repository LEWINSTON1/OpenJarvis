class_name Logistics
extends RefCounted
## Stage 5: fuel trucks, the delivery queue and contracts.
##
## Trucks load gasoline or diesel from the refinery's tanks and drive to
## (a) your own stations switched to "own supply" (they then pay no
## wholesale price) or (b) contract clients in a region, who pay a premium
## per liter and a bonus when the whole volume arrives before the deadline.
##
## Each step:
##  1. The fleet pays its running cost; if it cannot, trucks stand still.
##  2. Contract timers run; expired contracts leave (nothing more is paid).
##  3. Jobs are queued: an own-supply station whose tank (with fuel already
##     on the way) is below the restock ratio, or an accepted contract with
##     volume not yet loaded. The queue is first come, first served.
##  4. Idle trucks take the first job they can load (at least min_load_l,
##     or the whole remaining need). Loading takes load_s, the trip
##     trip_s * distance / speed each way. Cargo that cannot be delivered
##     (tank filled meanwhile, contract expired) comes back to the refinery.
## Nothing is created: every liter delivered was taken from the refinery.

const R_OK := ""
const R_STAGE := "stage_locked"
const R_NO_CASH := Economy.R_NO_CASH
const R_MAX := "max_level"
const R_FLEET_FULL := "fleet_full"
const R_UNKNOWN := "unknown"
const R_CONTRACTS_FULL := "contracts_full"

const IDLE := "idle"
const OUT := "out"
const BACK := "back"
const STATUS_OK := "ok"
const STATUS_NO_CASH := "no_cash"
const PRODUCTS: Array[String] = ["gasoline", "diesel"]


static func empty() -> Dictionary:
	return {
		"trucks": [], "depot_level": 0, "levels": {}, "queue": [],
		"contracts": {"seq": 0, "board": [], "active": []},
		"status": STATUS_OK, "events": [],
	}


static func parse(raw: Variant, station_count: int) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	if raw.get("trucks") is Array:
		for t in raw["trucks"]:
			if not t is Dictionary:
				continue
			var truck := {"phase": IDLE, "t": 0.0, "job": {}, "product": "", "cargo": 0.0}
			var job := _parse_job(t.get("job"), station_count)
			var phase := str(t.get("phase", IDLE))
			if phase in [OUT, BACK] and str(t.get("product", "")) in PRODUCTS:
				truck["phase"] = phase
				truck["t"] = maxf(0.0, _f(t.get("t")))
				truck["product"] = t["product"]
				truck["cargo"] = maxf(0.0, _f(t.get("cargo")))
				truck["job"] = job if phase == OUT else {}
				if phase == OUT and job.is_empty():
					truck["phase"] = BACK  # unknown target: drive home with the cargo
			out["trucks"].append(truck)
	out["depot_level"] = maxi(0, int(_f(raw.get("depot_level"))))
	if raw.get("levels") is Dictionary:
		for k in raw["levels"]:
			out["levels"][str(k)] = maxi(0, int(_f(raw["levels"][k])))
	if raw.get("queue") is Array:
		for j in raw["queue"]:
			var job := _parse_job(j, station_count)
			if not job.is_empty():
				out["queue"].append(job)
	var c: Variant = raw.get("contracts", {})
	if c is Dictionary:
		out["contracts"]["seq"] = maxi(0, int(_f(c.get("seq"))))
		for key in ["board", "active"]:
			if c.get(key) is Array:
				for o in c[key]:
					var parsed := _parse_contract(o, key == "active")
					if not parsed.is_empty():
						out["contracts"][key].append(parsed)
	return out


static func _parse_job(j: Variant, station_count: int) -> Dictionary:
	if not j is Dictionary:
		return {}
	if j.get("kind") == "station":
		var i := int(_f(j.get("index"), -1.0))
		return {"kind": "station", "index": i} if i >= 0 and i < station_count else {}
	if j.get("kind") == "contract" and j.get("id") is String:
		var job := {"kind": "contract", "id": j["id"]}
		if j.get("region") is String:
			job["region"] = j["region"]
		return job
	return {}


static func _parse_contract(o: Variant, active: bool) -> Dictionary:
	if not o is Dictionary or not o.get("id") is String or not str(o.get("product", "")) in PRODUCTS \
			or not o.get("region") is String:
		return {}
	var volume := _f(o.get("volume"))
	var price := _f(o.get("price"))
	if volume <= 0.0 or price <= 0.0:
		return {}
	var c := {"id": o["id"], "product": o["product"], "region": o["region"], "volume": volume,
		"duration": maxf(1.0, _f(o.get("duration"), 1.0)), "price": price}
	if active:
		c["delivered"] = clampf(_f(o.get("delivered")), 0.0, volume)
		c["loaded"] = clampf(_f(o.get("loaded")), c["delivered"], volume)
		c["time_left"] = maxf(0.0, _f(o.get("time_left")))
	return c


static func _f(v: Variant, fallback: float = 0.0) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) else fallback


# --- Fleet ----------------------------------------------------------------------

static func trucks(state: GameState) -> Array:
	return state.logistics["trucks"]


static func level(state: GameState, id: String) -> int:
	return int(state.logistics["levels"].get(id, 0))


static func _upgrade_effect(state: GameState, cfg: GameConfig, stat: String) -> float:
	var total := 0.0
	for u in cfg.logistics_upgrades():
		if u["stat"] == stat:
			total += float(u["per_level"]) * level(state, u["id"])
	return total


static func truck_capacity(state: GameState, cfg: GameConfig) -> float:
	return cfg.log_sub("truck", "capacity_l") * (1.0 + _upgrade_effect(state, cfg, "capacity_bonus") + cfg.mod("truck_capacity"))


static func speed_multiplier(state: GameState, cfg: GameConfig) -> float:
	return maxf(0.2, 1.0 + _upgrade_effect(state, cfg, "speed_bonus") + cfg.mod("truck_speed"))


## One-way driving time to a place `distance` times as far as a station.
static func trip_time(state: GameState, cfg: GameConfig, distance: float) -> float:
	return cfg.log_sub("truck", "trip_s") * distance / speed_multiplier(state, cfg)


static func fleet_capacity(state: GameState, cfg: GameConfig) -> float:
	if cfg.logistics.is_empty() or state.logistics.is_empty():
		return 0.0
	return trucks(state).size() * truck_capacity(state, cfg)


static func max_trucks(state: GameState, cfg: GameConfig) -> int:
	return int(cfg.log_sub("depot", "base_trucks") + cfg.log_sub("depot", "trucks_per_level") * int(state.logistics["depot_level"]) + cfg.mod("extra_trucks"))


static func truck_price(state: GameState, cfg: GameConfig) -> float:
	return Economy.upgrade_cost(cfg.log_sub("truck", "price"), cfg.log_sub("truck", "price_growth"), trucks(state).size())


static func depot_cost(state: GameState, cfg: GameConfig) -> float:
	return Economy.upgrade_cost(cfg.log_sub("depot", "base_cost"), cfg.log_sub("depot", "growth"), int(state.logistics["depot_level"]))


static func upgrade_cost(state: GameState, cfg: GameConfig, id: String) -> float:
	var u := cfg.get_logistics_upgrade(id)
	return Economy.upgrade_cost(float(u.get("base_cost", 0.0)), float(u.get("growth", 1.0)), level(state, id))


static func cost_per_second(state: GameState, cfg: GameConfig) -> float:
	return trucks(state).size() * cfg.log_sub("truck", "cost_per_min") / 60.0 * cfg.cost_factor(["running_costs", "transport_costs"])


static func check_buy_truck(state: GameState, cfg: GameConfig) -> String:
	if not Progression.has_feature(state, cfg, "logistics"):
		return R_STAGE
	if trucks(state).size() >= max_trucks(state, cfg):
		return R_FLEET_FULL
	if state.cash + Economy.EPS < truck_price(state, cfg):
		return R_NO_CASH
	return R_OK


static func buy_truck(state: GameState, cfg: GameConfig) -> Dictionary:
	var reason := check_buy_truck(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, truck_price(state, cfg))
	trucks(state).append({"phase": IDLE, "t": 0.0, "job": {}, "product": "", "cargo": 0.0})
	return {"ok": true, "reason": R_OK}


static func upgrade_depot(state: GameState, cfg: GameConfig) -> Dictionary:
	if not Progression.has_feature(state, cfg, "logistics"):
		return {"ok": false, "reason": R_STAGE}
	if int(state.logistics["depot_level"]) >= int(cfg.log_sub("depot", "max_level")):
		return {"ok": false, "reason": R_MAX}
	if not Economy.spend(state, depot_cost(state, cfg)):
		return {"ok": false, "reason": R_NO_CASH}
	state.logistics["depot_level"] = int(state.logistics["depot_level"]) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK}


static func upgrade(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var u := cfg.get_logistics_upgrade(id)
	if u.is_empty():
		return {"ok": false, "reason": R_UNKNOWN}
	if not Progression.has_feature(state, cfg, "logistics"):
		return {"ok": false, "reason": R_STAGE}
	if level(state, id) >= int(u["max_level"]):
		return {"ok": false, "reason": R_MAX}
	if not Economy.spend(state, upgrade_cost(state, cfg, id)):
		return {"ok": false, "reason": R_NO_CASH}
	state.logistics["levels"][id] = level(state, id) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK}


# --- Contracts --------------------------------------------------------------------

static func board(state: GameState) -> Array:
	return state.logistics["contracts"]["board"]


static func active(state: GameState) -> Array:
	return state.logistics["contracts"]["active"]


static func get_active(state: GameState, id: String) -> Dictionary:
	for c in active(state):
		if c["id"] == id:
			return c
	return {}


## Offer number `seq`, the same on every device (seeded).
static func generate_offer(cfg: GameConfig, seq: int) -> Dictionary:
	var c: Dictionary = cfg.logistics["contracts"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("contract:%d" % seq)
	var product: String = PRODUCTS[rng.randi_range(0, PRODUCTS.size() - 1)]
	var regions := cfg.regions()
	var region: Dictionary = regions[rng.randi_range(0, regions.size() - 1)]
	var step := float(c["volume_step_l"])
	var volume := maxf(step, roundf(rng.randf_range(float(c["volume_l"][0]), float(c["volume_l"][1])) / step) * step)
	var duration := maxf(60.0, roundf(rng.randf_range(float(c["duration_s"][0]), float(c["duration_s"][1])) / 60.0) * 60.0)
	# Farther regions get more time for the extra driving.
	duration = roundf(duration * (1.0 + (float(region["distance"]) - 1.0) * 0.25) / 60.0) * 60.0
	return {"id": "c%d" % seq, "product": product, "region": region["id"], "volume": volume,
		"duration": duration, "price": float(c["base_price"][product]) * (1.0 + float(region["price_bonus"]))}


static func ensure_board(state: GameState, cfg: GameConfig) -> void:
	if cfg.logistics.is_empty():
		return
	var c: Dictionary = state.logistics["contracts"]
	while c["board"].size() < int(cfg.logistics["contracts"]["board_size"]):
		c["board"].append(generate_offer(cfg, int(c["seq"])))
		c["seq"] = int(c["seq"]) + 1


## Price paid per liter, with research and reputation bonuses.
static func pay_price(cfg: GameConfig, contract: Dictionary) -> float:
	return float(contract["price"]) * (1.0 + cfg.mod("contract_price")) * (1.0 + cfg.mod("revenue"))


static func check_accept(state: GameState, cfg: GameConfig, offer_id: String) -> String:
	if not Progression.has_feature(state, cfg, "logistics"):
		return R_STAGE
	var found := false
	for o in board(state):
		found = found or o["id"] == offer_id
	if not found:
		return R_UNKNOWN
	if active(state).size() >= int(cfg.logistics["contracts"]["max_active"]):
		return R_CONTRACTS_FULL
	return R_OK


static func accept(state: GameState, cfg: GameConfig, offer_id: String) -> Dictionary:
	var reason := check_accept(state, cfg, offer_id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var b := board(state)
	for i in b.size():
		if b[i]["id"] == offer_id:
			var c: Dictionary = b[i].duplicate()
			c["delivered"] = 0.0
			c["loaded"] = 0.0
			c["time_left"] = float(c["duration"])
			active(state).append(c)
			b.remove_at(i)
			break
	ensure_board(state, cfg)
	return {"ok": true, "reason": R_OK}


## Swaps an offer for a new one (free).
static func decline(state: GameState, cfg: GameConfig, offer_id: String) -> bool:
	var b := board(state)
	for i in b.size():
		if b[i]["id"] == offer_id:
			b.remove_at(i)
			ensure_board(state, cfg)
			return true
	return false


# --- Simulation -------------------------------------------------------------------

## True when the business needs the stepped offline model (trucks or
## contracts exist).
static func is_active(state: GameState) -> bool:
	return not state.logistics.is_empty() and (not trucks(state).is_empty() or not active(state).is_empty())


static func incoming(state: GameState, job: Dictionary) -> float:
	var total := 0.0
	for t in trucks(state):
		if t["phase"] == OUT and _same_job(t["job"], job):
			total += float(t["cargo"])
	return total


static func _same_job(a: Dictionary, b: Dictionary) -> bool:
	if a.get("kind") != b.get("kind"):
		return false
	return a.get("index") == b.get("index") if a.get("kind") == "station" else a.get("id") == b.get("id")


static func _queued(state: GameState, job: Dictionary) -> bool:
	for j in state.logistics["queue"]:
		if _same_job(j, job):
			return true
	return false


## Liters a job still needs loaded, its product and its distance.
static func _job_need(state: GameState, cfg: GameConfig, job: Dictionary) -> Dictionary:
	if job["kind"] == "station":
		var i: int = job["index"]
		if i >= state.stations.size() or not Stations.own_supply(state.stations[i]):
			return {}
		var st: Dictionary = state.stations[i]
		var need := Stations.tank_capacity(cfg, st) - float(st["fuel_l"]) - incoming(state, job)
		return {"need": need, "product": "gasoline", "distance": 1.0}
	var c := get_active(state, job["id"])
	if c.is_empty():
		return {}
	return {"need": float(c["volume"]) - float(c["loaded"]), "product": c["product"],
		"distance": float(cfg.get_region(c["region"]).get("distance", 1.0))}


static func _enqueue(state: GameState, cfg: GameConfig) -> void:
	var ratio := cfg.station_num("restock_below_ratio")
	for i in state.stations.size():
		var st: Dictionary = state.stations[i]
		if not Stations.own_supply(st):
			continue
		var job := {"kind": "station", "index": i}
		if float(st["fuel_l"]) + incoming(state, job) < Stations.tank_capacity(cfg, st) * ratio and not _queued(state, job):
			state.logistics["queue"].append(job)
	for c in active(state):
		var job := {"kind": "contract", "id": c["id"]}
		if float(c["volume"]) - float(c["loaded"]) > Economy.EPS and not _queued(state, job):
			state.logistics["queue"].append(job)


## Gives an idle truck the first job it can load. Returns true if it left.
static func _dispatch(state: GameState, cfg: GameConfig, truck: Dictionary) -> bool:
	var q: Array = state.logistics["queue"]
	var cap := truck_capacity(state, cfg)
	var min_load := cfg.log_sub("truck", "min_load_l")
	var i := 0
	while i < q.size():
		var job: Dictionary = q[i]
		var info := _job_need(state, cfg, job)
		if info.is_empty() or float(info["need"]) <= 1.0:
			q.remove_at(i)
			continue
		var need: float = info["need"]
		var product: String = info["product"]
		var amount := minf(minf(cap, need), Industry.stock(state, product))
		if amount >= minf(min_load, need) - Economy.EPS and amount > Economy.EPS:
			state.industry[product + "_l"] = Industry.stock(state, product) - amount
			truck["phase"] = OUT
			truck["t"] = cfg.log_sub("truck", "load_s") + trip_time(state, cfg, float(info["distance"]))
			truck["job"] = job.duplicate()
			truck["product"] = product
			truck["cargo"] = amount
			if job["kind"] == "contract":
				var c := get_active(state, job["id"])
				c["loaded"] = float(c["loaded"]) + amount
			if need - amount <= 1.0:
				q.remove_at(i)
			return true
		i += 1
	return false


## Truck reached its target. Returns revenue (contracts).
static func _arrive(state: GameState, cfg: GameConfig, truck: Dictionary) -> float:
	var job: Dictionary = truck["job"]
	var cargo: float = truck["cargo"]
	var delivered := 0.0
	var revenue := 0.0
	if job.get("kind") == "station" and int(job["index"]) < state.stations.size():
		var st: Dictionary = state.stations[job["index"]]
		delivered = clampf(Stations.tank_capacity(cfg, st) - float(st["fuel_l"]), 0.0, cargo)
		st["fuel_l"] = float(st["fuel_l"]) + delivered
	elif job.get("kind") == "contract":
		var c := get_active(state, str(job["id"]))
		if not c.is_empty():
			delivered = minf(cargo, float(c["volume"]) - float(c["delivered"]))
			c["delivered"] = float(c["delivered"]) + delivered
			revenue = delivered * pay_price(cfg, c)
			if float(c["delivered"]) >= float(c["volume"]) - Economy.EPS:
				revenue += float(c["volume"]) * pay_price(cfg, c) * float(cfg.logistics["contracts"].get("completion_bonus", 0.0))
				active(state).erase(c)
				state.add_stat("contracts_completed", 1.0)
				state.logistics["events"].append({"type": "contract_done", "id": c["id"]})
			if revenue > 0.0:
				Economy.add_cash(state, revenue)
				state.add_stat("contract_revenue", revenue)
				state.add_stat("lifetime_revenue", revenue)
				state.add_stat("lifetime_profit", revenue)
	if delivered > 0.0:
		state.add_stat("liters_delivered", delivered)
		state.add_stat("deliveries", 1.0)
	truck["cargo"] = cargo - delivered
	truck["phase"] = BACK
	truck["t"] = trip_time(state, cfg, float(_job_distance(state, cfg, job)))
	truck["job"] = {}
	return revenue


static func _job_distance(state: GameState, cfg: GameConfig, job: Dictionary) -> float:
	if job.get("kind") == "contract":
		# The contract may be gone already: the region is kept on the truck's job.
		return float(cfg.get_region(str(job.get("region", ""))).get("distance", job.get("distance", 1.0)))
	return 1.0


## Truck is back: unsold cargo returns to the refinery tank (or, if the
## tank is full, is sold to the bulk market).
static func _return(state: GameState, cfg: GameConfig, truck: Dictionary) -> float:
	var revenue := 0.0
	var left: float = truck["cargo"]
	if left > Economy.EPS and truck["product"] in PRODUCTS:
		var key: String = truck["product"] + "_l"
		var cap := Industry.gasoline_capacity(state, cfg) if truck["product"] == "gasoline" else Industry.diesel_capacity(state, cfg)
		var back := clampf(cap - float(state.industry[key]), 0.0, left)
		state.industry[key] = float(state.industry[key]) + back
		if left - back > Economy.EPS:
			state.industry[key] = float(state.industry[key]) + (left - back)
			revenue = Industry.sell(state, cfg, truck["product"], left - back)
	truck["phase"] = IDLE
	truck["t"] = 0.0
	truck["cargo"] = 0.0
	truck["product"] = ""
	return revenue


## Advances the fleet and contracts by dt seconds. Returns revenue.
static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	if cfg.logistics.is_empty() or state.logistics.is_empty() or not is_finite(dt) or dt <= 0.0:
		return 0.0
	var lg := state.logistics
	# Contract deadlines run whether or not the trucks can move.
	for c in active(state).duplicate():
		c["time_left"] = float(c["time_left"]) - dt
		if float(c["time_left"]) <= 0.0:
			active(state).erase(c)
			state.add_stat("contracts_expired", 1.0)
			lg["events"].append({"type": "contract_expired", "id": c["id"]})
	if trucks(state).is_empty():
		lg["queue"] = []
		return 0.0
	var cost := cost_per_second(state, cfg) * dt
	if not Economy.spend(state, cost):
		lg["status"] = STATUS_NO_CASH
		return 0.0
	lg["status"] = STATUS_OK
	state.add_stat("operating_costs", cost)
	_enqueue(state, cfg)
	var revenue := 0.0
	for truck in trucks(state):
		var budget := dt
		var guard := 0
		while guard < 16:
			guard += 1
			if truck["phase"] == IDLE:
				if not _dispatch(state, cfg, truck):
					break
				# Contracts carry their region along for the trip back.
				if truck["job"].get("kind") == "contract":
					var c := get_active(state, truck["job"]["id"])
					truck["job"]["region"] = c.get("region", "")
				continue
			if float(truck["t"]) > budget:
				truck["t"] = float(truck["t"]) - budget
				break
			budget -= float(truck["t"])
			if truck["phase"] == OUT:
				revenue += _arrive(state, cfg, truck)
			else:
				revenue += _return(state, cfg, truck)
				_enqueue(state, cfg)
	return revenue


## Takes the events produced since the last call (contracts done/expired).
static func drain_events(state: GameState) -> Array:
	if state.logistics.is_empty():
		return []
	var ev: Array = state.logistics["events"]
	state.logistics["events"] = []
	return ev
