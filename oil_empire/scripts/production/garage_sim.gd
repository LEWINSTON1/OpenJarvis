class_name GarageSim
extends RefCounted
## Deterministic simulation of the Stage 1 garage: customers arrive at a
## fixed interval (shortened by the traffic upgrade), wait in a bounded queue, and are served one at a time by
## the dispenser. Fuel is limited by the tank; sales are booked through
## Economy. No randomness: demand follows the configured pattern so the
## result is reproducible (and can later be computed analytically offline).
##
## step() returns a list of events for the presentation layer:
##   {type: "arrived", id}
##   {type: "service_started", id}
##   {type: "served", id, liters, revenue, profit, partial}
##   {type: "lost", id, reason: "queue_full" | "no_fuel"}

const EV_ARRIVED := "arrived"
const EV_SERVICE_STARTED := "service_started"
const EV_SERVED := "served"
const EV_LOST := "lost"
const LOST_QUEUE_FULL := "queue_full"
const LOST_NO_FUEL := "no_fuel"

## Hard cap on loop iterations per step, guarding against infinite loops
## even with absurd config values or delta times. Time beyond the cap is
## dropped: long absences are handled by the offline system, not step().
const MAX_ITERATIONS := 64


static func step(state: GameState, cfg: GameConfig, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not is_finite(dt) or dt <= 0.0:
		return events
	# Split the step at customer arrival times so results do not depend on
	# the step size (a customer arriving mid-step only gets the remainder).
	var sim := state.sim
	var interval := Economy.arrival_interval(state, cfg)
	var time_left := dt
	var guard := 0
	while time_left > Economy.EPS and guard < MAX_ITERATIONS:
		guard += 1
		var until_arrival := maxf(0.0, interval - float(sim["arrival_timer"]))
		var segment := minf(time_left, until_arrival)
		_process_service(state, cfg, segment, events)
		sim["arrival_timer"] = float(sim["arrival_timer"]) + segment
		time_left -= segment
		if float(sim["arrival_timer"]) >= interval - Economy.EPS:
			sim["arrival_timer"] = maxf(0.0, float(sim["arrival_timer"]) - interval)
			_arrive(state, cfg, events)
	return events


static func _arrive(state: GameState, cfg: GameConfig, events: Array[Dictionary]) -> void:
	var sim := state.sim
	var queue: Array = sim["queue"]
	var pattern := cfg.demand_pattern()
	var id := int(sim["next_customer_id"])
	sim["next_customer_id"] = id + 1
	if state.fuel_l <= Economy.EPS:
		state.add_stat("customers_lost", 1.0)
		events.append({"type": EV_LOST, "id": id, "reason": LOST_NO_FUEL})
	elif queue.size() >= Economy.queue_max(state, cfg):
		state.add_stat("customers_lost", 1.0)
		events.append({"type": EV_LOST, "id": id, "reason": LOST_QUEUE_FULL})
	else:
		queue.append({"id": id, "demand": float(pattern[id % pattern.size()])})
		events.append({"type": EV_ARRIVED, "id": id})


static func _process_service(state: GameState, cfg: GameConfig, dt: float, events: Array[Dictionary]) -> void:
	var sim := state.sim
	var queue: Array = sim["queue"]
	var rate := Economy.pump_rate(state, cfg)
	var time_left := dt
	var guard := 0
	while time_left > Economy.EPS and guard < MAX_ITERATIONS:
		guard += 1
		var serving: Dictionary = sim["serving"]
		if serving.is_empty():
			if queue.is_empty():
				return
			var next: Dictionary = queue.pop_front()
			if state.fuel_l <= Economy.EPS:
				state.add_stat("customers_lost", 1.0)
				events.append({"type": EV_LOST, "id": next["id"], "reason": LOST_NO_FUEL})
				continue
			serving = {
				"id": next["id"], "demand": float(next["demand"]), "dispensed": 0.0,
				"overhead_left": Economy.service_overhead(state, cfg),
			}
			sim["serving"] = serving
			events.append({"type": EV_SERVICE_STARTED, "id": serving["id"]})
		# Car pulling in / paying: no fuel flows during the overhead.
		var overhead := float(serving["overhead_left"])
		if overhead > 0.0:
			var used := minf(overhead, time_left)
			serving["overhead_left"] = overhead - used
			time_left -= used
			continue
		var need := float(serving["demand"]) - float(serving["dispensed"])
		var pumped := minf(minf(need, rate * time_left), state.fuel_l)
		if pumped > 0.0:
			serving["dispensed"] = float(serving["dispensed"]) + pumped
			state.fuel_l = maxf(0.0, state.fuel_l - pumped)
			time_left -= pumped / rate
		var done := float(serving["dispensed"]) >= float(serving["demand"]) - Economy.EPS
		var dry := state.fuel_l <= Economy.EPS
		if done or dry:
			_complete(state, cfg, serving, not done, events)
			sim["serving"] = {}
			if dry:
				state.fuel_l = 0.0
		else:
			return


static func _complete(state: GameState, cfg: GameConfig, serving: Dictionary, partial: bool, events: Array[Dictionary]) -> void:
	var liters := float(serving["dispensed"])
	if liters <= Economy.EPS:
		state.add_stat("customers_lost", 1.0)
		events.append({"type": EV_LOST, "id": serving["id"], "reason": LOST_NO_FUEL})
		return
	var sale := Economy.record_sale(state, cfg, liters)
	state.add_stat("customers_served", 1.0)
	events.append({
		"type": EV_SERVED, "id": serving["id"], "liters": liters,
		"revenue": sale["revenue"], "profit": sale["profit"], "partial": partial,
	})
