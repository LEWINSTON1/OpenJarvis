class_name GameState
extends RefCounted
## Complete mutable game state. Plain data only: no nodes, no signals.
##
## Everything that must survive a restart lives here and is serialized by
## to_dict()/from_dict(). Rules that change the state live in Economy,
## Upgrades and GarageSim so they can be unit-tested in isolation.

const STAT_KEYS: Array[String] = [
	"lifetime_revenue", "lifetime_profit", "liters_sold", "customers_served",
	"customers_lost", "fuel_purchased_l", "fuel_purchase_spent", "upgrades_bought",
	"wages_paid", "auto_restocks", "offline_revenue", "offline_seconds", "missions_claimed",
	"mission_rewards", "daily_claimed", "station_revenue", "operating_costs",
	"wells_drilled", "crude_produced", "crude_sold", "crude_refined", "gasoline_produced_l",
	"diesel_produced_l", "industry_revenue",
	"liters_delivered", "deliveries", "contracts_completed", "contracts_expired", "contract_revenue",
	"research_completed", "prestiges", "reputation_earned",
	"crude_bought", "crude_purchase_spent",
	"weekly_claimed", "objects_opened", "cafes_opened", "cafe_revenue", "cafe_served", "cafe_lost", "cafe_supplies",
	"site_revenue", "site_served", "cities_opened", "countries_opened", "objects_built", "city_stations", "city_revenue",
	"staff_hired", "salaries_paid", "events_decided", "companies_bought", "rivals_bought", "dividends", "loans_paid",
	"best_city_share", "best_total_share", "best_capitalization", "cities_led", "season_claimed", "offers_taken", "gifts_taken", "station_managers", "plots_bought",
]

var cash: float = 0.0
var fuel_l: float = 0.0
## Weighted average purchase cost of the fuel currently in the tank (USD/L).
var fuel_avg_cost: float = 0.0
## upgrade id -> level (int)
var upgrade_levels: Dictionary = {}
var stats: Dictionary = {}
## Garage simulation state, see GarageSim.
var sim: Dictionary = {}
var play_time_s: float = 0.0
var created_at_unix: int = 0
## Wall-clock time the game last ran (unix seconds) and the latest time ever
## seen. A clock that reads earlier than max_seen_unix was turned back.
var last_active_unix: int = 0
var max_seen_unix: int = 0
## Ids of missions whose reward was collected (each can be claimed once).
var claimed_missions: Array[String] = []
## Business stage reached (1 = garage only).
var stage: int = 1
## Owned stations: {type, levels: {upgrade_id: int}, fuel_l, cust_acc, status}.
var stations: Array[Dictionary] = []
## Daily missions: {day, picks: [template ids], baseline: {stat: value}, claimed: [ids]}.
var daily: Dictionary = {}
## Achievements already announced to the player (claims are in claimed_missions).
var seen_achievements: Array[String] = []
## Stages 3-4, see Industry.empty(): fields (with wells), crude, refinery,
## product stocks, auto-sell switches.
var industry: Dictionary = {}
## Stage 5, see Logistics.empty(): trucks, depot, fleet levels, contracts, queue.
var logistics: Dictionary = {}
## Research, see Research.empty(): {done: [ids], current: id, left_s}.
var research: Dictionary = {}
## Prestige: permanent Reputation points (never reset) and the stat values
## at the start of the current run (stage requirements count from there).
var reputation: float = 0.0
var run_start: Dictionary = {}
## Pricing and oil exchange, see Market.empty(): game clock, your price
## level, trader deals this period.
var market: Dictionary = {}
## Version 1.0, each block described in the class of the same name:
var player: Dictionary = {}      # Player: level, XP rewards, points, tokens, perks
var personnel: Dictionary = {}   # Personnel: people and job offers
var cafe: Dictionary = {}        # Cafe
var sites: Dictionary = {}       # Sites: service area
var land: Dictionary = {"owned": [], "on": {}}  # Land: plots and what stands on them
var cities: Dictionary = {}      # Cities: opened cities with land and objects
var world: Dictionary = {}       # Clockwork: world clock, speed; Events
var companies: Dictionary = {}   # Companies, Deals: rivals and targets
var finance: Dictionary = {}     # Finance: loans
var brand: Dictionary = {}       # Brand: look and reputation 0..100
var profile: Dictionary = {}     # Profile: nickname, avatar, journal
var boosts: Dictionary = {}      # Boosts: running bonuses, daily gift
var shop: Dictionary = {}        # ShopState: videos watched, purchases paid
## Weekly tasks, same format as `daily`.
var weekly: Dictionary = {}
## Tasks of the calendar season, see Season.
var season: Dictionary = {}
var corp: Dictionary = {}        # Corporation: strategy, history


static func new_game(cfg: GameConfig) -> GameState:
	var s := GameState.new()
	s.cash = cfg.num("starting_cash")
	s.fuel_l = cfg.num("starting_fuel_l")
	s.fuel_avg_cost = cfg.num("wholesale_price_per_l")
	s.created_at_unix = int(Time.get_unix_time_from_system())
	s.last_active_unix = s.created_at_unix
	s.max_seen_unix = s.created_at_unix
	s._ensure_defaults()
	Companies.ensure(s, cfg)
	return s


static func empty_sim() -> Dictionary:
	return {"arrival_timer": 0.0, "next_customer_id": 0, "queue": [], "serving": {}}


func to_dict() -> Dictionary:
	return {
		"cash": cash,
		"fuel_l": fuel_l,
		"fuel_avg_cost": fuel_avg_cost,
		"upgrade_levels": upgrade_levels.duplicate(true),
		"stats": stats.duplicate(true),
		"sim": sim.duplicate(true),
		"play_time_s": play_time_s,
		"created_at_unix": created_at_unix,
		"last_active_unix": last_active_unix,
		"max_seen_unix": max_seen_unix,
		"claimed_missions": claimed_missions.duplicate(),
		"stage": stage,
		"stations": stations.duplicate(true),
		"daily": daily.duplicate(true),
		"seen_achievements": seen_achievements.duplicate(),
		"industry": industry.duplicate(true),
		"logistics": logistics.duplicate(true),
		"research": research.duplicate(true),
		"reputation": reputation,
		"run_start": run_start.duplicate(),
		"market": market.duplicate(true),
		"player": player.duplicate(true),
		"personnel": personnel.duplicate(true),
		"cafe": cafe.duplicate(true),
		"sites": sites.duplicate(true),
		"land": land.duplicate(true),
		"cities": cities.duplicate(true),
		"world": world.duplicate(true),
		"companies": companies.duplicate(true),
		"finance": finance.duplicate(true),
		"brand": brand.duplicate(true),
		"weekly": weekly.duplicate(true),
		"profile": profile.duplicate(true),
		"boosts": boosts.duplicate(true),
		"shop": shop.duplicate(true),
		"season": season.duplicate(true),
		"corp": corp.duplicate(true),
	}


## Restores a state from saved data. Missing or invalid fields fall back to
## safe defaults; values are then sanitized against the config.
static func from_dict(d: Dictionary, cfg: GameConfig) -> GameState:
	var s := GameState.new()
	s.cash = _f(d.get("cash"), 0.0)
	s.fuel_l = _f(d.get("fuel_l"), 0.0)
	s.fuel_avg_cost = _f(d.get("fuel_avg_cost"), cfg.num("wholesale_price_per_l"))
	s.play_time_s = _f(d.get("play_time_s"), 0.0)
	s.created_at_unix = int(_f(d.get("created_at_unix"), 0.0))
	s.last_active_unix = int(_f(d.get("last_active_unix"), 0.0))
	s.max_seen_unix = int(_f(d.get("max_seen_unix"), float(s.last_active_unix)))
	var claimed: Variant = d.get("claimed_missions", [])
	if claimed is Array:
		for id in claimed:
			if id is String and not s.claimed_missions.has(id):
				s.claimed_missions.append(id)
	s.stage = maxi(1, int(_f(d.get("stage"), 1.0)))
	var raw_stations: Variant = d.get("stations", [])
	if raw_stations is Array:
		for st in raw_stations:
			if st is Dictionary and st.get("type") is String:
				var lv := {}
				if st.get("levels") is Dictionary:
					for k in st["levels"]:
						lv[str(k)] = maxi(0, int(_f(st["levels"][k], 0.0)))
				s.stations.append({
					"type": st["type"], "levels": lv,
					"fuel_l": maxf(0.0, _f(st.get("fuel_l"), 0.0)),
					"cust_acc": clampf(_f(st.get("cust_acc"), 0.0), 0.0, 1.0),
					"status": "ok",
					"own_supply": st.get("own_supply") is bool and st["own_supply"],
					"manager": StationManagers.parse(st.get("manager")),
					"auto": st.get("auto") is bool and st["auto"],
				})
	s.daily = _parse_tasks(d.get("daily"))
	s.weekly = _parse_tasks(d.get("weekly"))
	var seen: Variant = d.get("seen_achievements", [])
	if seen is Array:
		for id in seen:
			if id is String and not s.seen_achievements.has(id):
				s.seen_achievements.append(id)
	s.industry = Industry.parse(d.get("industry", {}))
	s.logistics = Logistics.parse(d.get("logistics", {}), s.stations.size())
	s.research = Research.parse(d.get("research", {}))
	s.market = Market.parse(d.get("market", {}))
	s.player = Player.parse(d.get("player"))
	s.personnel = Personnel.parse(d.get("personnel"))
	s.cafe = Cafe.parse(d.get("cafe"))
	s.sites = Sites.parse(d.get("sites"))
	s.land = Land.parse(d.get("land"))
	Land.ensure(s, cfg)
	s.cities = Cities.parse(d.get("cities"))
	s.world = Clockwork.parse(d.get("world"))
	s.companies = Companies.parse(d.get("companies"))
	s.finance = Finance.parse(d.get("finance"))
	s.brand = Brand.parse(d.get("brand"))
	s.profile = Profile.parse(d.get("profile"))
	s.boosts = Boosts.parse(d.get("boosts"))
	s.shop = ShopState.parse(d.get("shop"))
	s.season = Season.parse(d.get("season"))
	s.corp = Corporation.parse(d.get("corp"))
	# Saves from before 1.0 belong to someone who knows the garage already.
	if not d.has("player"):
		s.player["intro_done"] = true
	# Saves from before 1.1: stages already open do not pay again.
	if not (d.get("player") is Dictionary and d["player"].has("best_stage")):
		s.player["best_stage"] = s.stage
	s.reputation = maxf(0.0, floorf(_f(d.get("reputation"), 0.0)))
	var rs: Variant = d.get("run_start", {})
	if rs is Dictionary:
		for k in rs:
			s.run_start[str(k)] = maxf(0.0, _f(rs[k], 0.0))
	var levels: Variant = d.get("upgrade_levels", {})
	if levels is Dictionary:
		for id in levels:
			s.upgrade_levels[str(id)] = int(_f(levels[id], 0.0))
	var st: Variant = d.get("stats", {})
	if st is Dictionary:
		for key in STAT_KEYS:
			s.stats[key] = _f(st.get(key), 0.0)
	s.sim = _parse_sim(d.get("sim", {}))
	s._ensure_defaults()
	Companies.ensure(s, cfg)
	Economy.sanitize(s, cfg)
	return s


func stat(key: String) -> float:
	return float(stats.get(key, 0.0))


func add_stat(key: String, amount: float) -> void:
	stats[key] = stat(key) + amount


func _ensure_defaults() -> void:
	for key in STAT_KEYS:
		if not stats.has(key):
			stats[key] = 0.0
	if sim.is_empty():
		sim = empty_sim()
	if industry.is_empty():
		industry = Industry.empty()
	if logistics.is_empty():
		logistics = Logistics.empty()
	if research.is_empty():
		research = Research.empty()
	if market.is_empty():
		market = Market.empty()
	if player.is_empty():
		player = Player.empty()
	if personnel.is_empty():
		personnel = Personnel.empty()
	if cafe.is_empty():
		cafe = Cafe.empty()
	if world.is_empty():
		world = Clockwork.empty()
	if companies.is_empty():
		companies = Companies.empty()
	if finance.is_empty():
		finance = Finance.empty()
	if brand.is_empty():
		brand = Brand.empty()
	if profile.is_empty():
		profile = Profile.empty()
	if shop.is_empty():
		shop = ShopState.empty()
	if corp.is_empty():
		corp = Corporation.empty()
	if boosts.is_empty():
		boosts = Boosts.empty()


## Daily or weekly tasks from a save, {} if unusable.
static func _parse_tasks(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not raw.get("picks") is Array or not raw.get("baseline") is Dictionary:
		return {}
	var base := {}
	for k in raw["baseline"]:
		base[str(k)] = _f(raw["baseline"][k], 0.0)
	var only_text := func(v: Variant) -> Array:
		return v.filter(func(id: Variant) -> bool: return id is String) if v is Array else []
	return {"day": int(_f(raw.get("day"), 0.0)), "picks": only_text.call(raw["picks"]), "baseline": base,
		"stage": maxi(1, int(_f(raw.get("stage"), 1.0))), "claimed": only_text.call(raw.get("claimed"))}


static func _parse_sim(raw: Variant) -> Dictionary:
	var out := empty_sim()
	if not raw is Dictionary:
		return out
	out["arrival_timer"] = maxf(0.0, _f(raw.get("arrival_timer"), 0.0))
	out["next_customer_id"] = maxi(0, int(_f(raw.get("next_customer_id"), 0.0)))
	var queue: Variant = raw.get("queue", [])
	if queue is Array:
		for c in queue:
			if c is Dictionary and _f(c.get("demand"), 0.0) > 0.0:
				out["queue"].append({"id": int(_f(c.get("id"), 0.0)), "demand": _f(c.get("demand"), 0.0)})
	var serving: Variant = raw.get("serving", {})
	if serving is Dictionary and _f(serving.get("demand"), 0.0) > 0.0:
		out["serving"] = {
			"id": int(_f(serving.get("id"), 0.0)),
			"demand": _f(serving.get("demand"), 0.0),
			"dispensed": maxf(0.0, _f(serving.get("dispensed"), 0.0)),
			"overhead_left": maxf(0.0, _f(serving.get("overhead_left"), 0.0)),
		}
	return out


## Returns v as a finite float, or fallback.
static func _f(v: Variant, fallback: float) -> float:
	if (v is float or v is int) and is_finite(float(v)):
		return float(v)
	return fallback
