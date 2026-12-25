class_name Staff
extends RefCounted
## Employees. Phase 2: the fuel attendant (upgrade "fuel_attendant").
##
## While hired, the attendant is paid a wage every tick (an operating
## expense). If the wage cannot be paid the attendant stops working for that
## tick; cash never goes negative. A working attendant refills the tank once
## fuel drops below `restock_below_ratio` of capacity, as far as cash allows.

const EV_RESTOCKED := "auto_restocked"


static func is_hired(state: GameState, cfg: GameConfig) -> bool:
	return Upgrades.effect_total(state, cfg, "auto_restock") >= 1.0


static func wage_per_second(cfg: GameConfig) -> float:
	return cfg.sub("employee", "wage_per_min") / 60.0


## Returns events: {type: "auto_restocked", liters, cost}.
static func step(state: GameState, cfg: GameConfig, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not is_hired(state, cfg) or not is_finite(dt) or dt <= 0.0:
		return events
	var wage := wage_per_second(cfg) * dt
	if not Economy.spend(state, wage):
		return events  # unpaid: does not work
	state.add_stat("wages_paid", wage)
	var capacity := Economy.tank_capacity(state, cfg)
	if state.fuel_l < capacity * cfg.sub("employee", "restock_below_ratio"):
		var r := Economy.buy_fuel(state, cfg, floorf(Economy.free_tank_space(state, cfg) + Economy.EPS))
		if r["ok"]:
			state.add_stat("auto_restocks", 1.0)
			events.append({"type": EV_RESTOCKED, "liters": r["liters"], "cost": r["cost"]})
	return events
