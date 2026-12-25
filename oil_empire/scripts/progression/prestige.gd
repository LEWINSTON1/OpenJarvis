class_name Prestige
extends RefCounted
## Prestige ("Sell the company and start over", stage 6).
##
## (Shown to the player as "Legacy"; since 1.0 "Reputation" is the public
## opinion of the company, see Brand.)
##
## Reputation earned = floor(points_at_base * sqrt(run revenue / base_revenue))
## minus nothing: each run is scored on its own revenue. Every Reputation
## point adds bonus_per_point to all sales prices, forever.
##
## Reset: cash, fuel, garage upgrades, stations, oil fields, refinery,
## trucks, contracts, stage (back to 1), cafe, service area, cities, staff
## (except Mark), bought companies, stakes and loans.
## Kept: Legacy, corporation level and history, player level, skills, brand, research, statistics, achievements and claimed
## rewards (no reward is paid twice), daily missions, settings.

const R_OK := ""
const R_STAGE := "stage_locked"
const R_TOO_LOW := "reputation_too_low"


static func run_revenue(state: GameState) -> float:
	return maxf(0.0, state.stat("lifetime_revenue") - float(state.run_start.get("lifetime_revenue", 0.0)))


static func points_for(cfg: GameConfig, revenue: float) -> int:
	var base := cfg.sub("prestige", "base_revenue")
	if base <= 0.0 or revenue <= 0.0:
		return 0
	return int(floorf(cfg.sub("prestige", "points_at_base") * sqrt(revenue / base) + Economy.EPS))


static func pending_points(state: GameState, cfg: GameConfig) -> int:
	return points_for(cfg, run_revenue(state))


static func revenue_bonus(state: GameState, cfg: GameConfig) -> float:
	return state.reputation * cfg.sub("prestige", "bonus_per_point")


static func check(state: GameState, cfg: GameConfig) -> String:
	if not Progression.has_feature(state, cfg, "prestige"):
		return R_STAGE
	if pending_points(state, cfg) < 1:
		return R_TOO_LOW
	return R_OK


## Resets the run and adds the Reputation. Returns {ok, reason, points}.
static func activate(state: GameState, cfg: GameConfig) -> Dictionary:
	var reason := check(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "points": 0}
	var points := pending_points(state, cfg)
	state.reputation += points
	state.add_stat("prestiges", 1.0)
	state.add_stat("reputation_earned", float(points))
	var fresh := GameState.new_game(cfg)
	state.cash = fresh.cash
	state.fuel_l = fresh.fuel_l
	state.fuel_avg_cost = fresh.fuel_avg_cost
	state.upgrade_levels = {}
	state.sim = GameState.empty_sim()
	state.stage = 1
	state.stations.clear()
	state.industry = Industry.empty()
	state.logistics = Logistics.empty()
	state.cafe = Cafe.empty()
	state.sites = Sites.empty()
	state.land = Land.empty()
	state.cities = Cities.empty()
	state.finance = Finance.empty()
	state.companies = Companies.empty()
	Companies.ensure(state, cfg)
	# Mark stays, as station manager; everyone else leaves.
	var mark := Personnel.find(state, Personnel.MARK).duplicate()
	state.personnel = Personnel.empty()
	if not mark.is_empty():
		mark["role"] = "manager"
		Personnel.list(state)[0] = mark
	state.player["mark_promoted"] = false
	state.world["events"] = Events.empty()
	state.corp["strategy"] = "balance"
	state.corp["changed_at"] = -1.0
	# Research in progress is kept as well (it was paid for).
	state.run_start = state.stats.duplicate()
	return {"ok": true, "reason": R_OK, "points": points}
