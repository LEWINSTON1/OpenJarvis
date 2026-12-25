class_name GameConfig
extends RefCounted
## Balance data loaded from res://data. Treated as read-only after loading.
##
## Gameplay code never hardcodes balance numbers: it asks GameConfig.

const GARAGE_PATH := "res://data/economy/garage.json"
const UPGRADES_PATH := "res://data/upgrades/garage_upgrades.json"
const MISSIONS_PATH := "res://data/missions/tutorial.json"
## Phase 3 data: file path -> [config field, array key inside the file ("" = whole object)].
const EXTRA_FILES := {
	"res://data/progression/stages.json": ["stages", "stages"],
	"res://data/stations/stations.json": ["stations", ""],
	"res://data/missions/daily.json": ["daily", ""],
	"res://data/missions/achievements.json": ["achievements", "achievements"],
	"res://data/industry/industry.json": ["industry", ""],
	"res://data/logistics/logistics.json": ["logistics", ""],
	"res://data/research/research.json": ["research", "projects"],
	"res://data/economy/market.json": ["market", ""],
	"res://data/missions/weekly.json": ["weekly", ""],
	"res://data/missions/season.json": ["seasons", "seasons"],
}
## Systems of version 1.0: data/empire/<name>.json, read with emp(name).
const EMPIRE_FILES: Array[String] = ["levels", "perks", "staff", "cafe", "sites", "cities", "world", "events", "companies", "brand", "boosts", "corporation", "offers", "land"]
## Modifier stats that bonuses may change (see mod() and Bonuses).
const MOD_STATS: Array[String] = [
	"station_traffic", "station_price", "well_output", "refinery_capacity", "truck_speed",
	"truck_capacity", "running_costs", "contract_price", "offline_hours", "revenue",
	"demand", "service_speed", "storage", "production_costs", "transport_costs", "extra_trucks",
	"city_income", "cafe_speed", "hot_drinks", "cold_drinks", "market_crude", "market_gasoline", "market_diesel",
	"supply_discount", "salary_costs", "build_costs", "staff_xp", "refinery_yield", "reputation",
]

## Numeric garage keys that must exist and be > 0.
const REQUIRED_POSITIVE_KEYS: Array[String] = [
	"base_tank_capacity_l", "wholesale_price_per_l", "retail_price_per_l",
	"buy_batch_l", "customer_interval_s", "queue_max", "base_pump_rate_lps",
	"income_window_s",
]
## Numeric garage keys that must exist and be >= 0.
const REQUIRED_NON_NEGATIVE_KEYS: Array[String] = [
	"starting_cash", "starting_fuel_l", "service_overhead_s",
]
## Stats an upgrade effect may modify (see Economy for how each is applied).
const KNOWN_STATS: Array[String] = ["pump_rate_bonus", "tank_capacity_bonus_l", "arrival_rate_bonus", "auto_restock", "queue_bonus", "overhead_cut_s"]
## Required numeric sub-section values: section -> {key: minimum (exclusive when > 0 required)}.
const SECTIONS := {
	"employee": {"wage_per_min": 0.0, "restock_below_ratio": 0.0},
	"offline": {"max_hours": 0.0, "min_seconds": 0.0, "live_gap_seconds": 0.0},
}
const MISSION_CONDITIONS: Array[String] = ["stat", "upgrade_level", "stage", "stations_owned", "level", "enterprises"]
const STATION_STATS: Array[String] = ["extra_pumps", "pump_rate_bonus", "arrival_rate_bonus", "tank_capacity_bonus"]
const STATION_TYPE_POSITIVE: Array[String] = [
	"price", "base_pumps", "pump_rate_lps", "customer_interval_s", "avg_demand_l",
	"retail_price_per_l", "tank_capacity_l",
]

var garage: Dictionary = {}
var upgrades: Array[Dictionary] = []
var missions: Array[Dictionary] = []
## Business stages, ordered by n (stage 1 first). Empty = only stage 1 exists.
var stages: Array[Dictionary] = []
## Stage 2 stations: {service_overhead_s, restock_below_ratio, max_pumps, types[], upgrades[]}.
var stations: Dictionary = {}
## Daily missions: {count, templates[]}.
var daily: Dictionary = {}
## Weekly tasks, same format as daily.
var weekly: Dictionary = {}
## Season tasks by calendar date, see Season.
var seasons: Array = []
var achievements: Array[Dictionary] = []
## Data of the 1.0 systems by file name; empty in small test configs, where
## those systems then stay inert.
var empire: Dictionary = {}
## Offers, products and seasonal events: {placements, products, events}.
var monetization: Dictionary = {}
## Stages 3-4: oil fields, wells, crude storage, refinery, market prices.
var industry: Dictionary = {}
## Stage 5: trucks, depot, fleet upgrades, contracts and regions.
var logistics: Dictionary = {}
## Pricing, rivals and the oil exchange (see Market).
var market: Dictionary = {}
## Research projects (tree via "requires").
var research: Array[Dictionary] = []
## Directions of the research tree: {id, icon, color}.
var research_branches: Array = []
## Runtime modifiers from research and reputation: stat -> summed bonus.
## Not balance data: GameManager sets them from the state with
## set_modifiers() whenever research or reputation change, so the pure
## modules (Stations, Industry, Logistics, Economy) can read them via mod().
var mods: Dictionary = {}
var errors: Array[String] = []
var _upgrades_by_id: Dictionary = {}


static func load_default() -> GameConfig:
	var cfg := GameConfig.new()
	var garage_data: Variant = cfg._read_json(GARAGE_PATH)
	var upgrade_data: Variant = cfg._read_json(UPGRADES_PATH)
	var upgrade_list: Array = []
	if upgrade_data is Dictionary and upgrade_data.get("upgrades") is Array:
		upgrade_list = upgrade_data["upgrades"]
	elif upgrade_data != null:
		cfg.errors.append("%s: missing 'upgrades' array" % UPGRADES_PATH)
	var mission_data: Variant = cfg._read_json(MISSIONS_PATH)
	var mission_list: Array = []
	if mission_data is Dictionary and mission_data.get("missions") is Array:
		mission_list = mission_data["missions"]
	elif mission_data != null:
		cfg.errors.append("%s: missing 'missions' array" % MISSIONS_PATH)
	var extra := {}
	for path in EXTRA_FILES:
		var field: String = EXTRA_FILES[path][0]
		var key: String = EXTRA_FILES[path][1]
		var data: Variant = cfg._read_json(path)
		if data == null:
			continue
		if key.is_empty():
			extra[field] = data if data is Dictionary else {}
		elif data is Dictionary and data.get(key) is Array:
			extra[field] = data[key]
		else:
			cfg.errors.append("%s: missing '%s' array" % [path, key])
	var tech: Variant = cfg._read_json("res://data/research/research.json")
	extra["research_branches"] = tech.get("branches", []) if tech is Dictionary else []
	extra["empire"] = {}
	for file in EMPIRE_FILES:
		var data: Variant = cfg._read_json("res://data/empire/%s.json" % file)
		extra["empire"][file] = data if data is Dictionary else {}
	for file in ["ads", "products", "live_events"]:
		var data: Variant = cfg._read_json("res://data/monetization/%s.json" % file)
		if data is Dictionary:
			data.erase("_comment")
			cfg.monetization.merge(data)
	cfg._setup(garage_data if garage_data is Dictionary else {}, upgrade_list, mission_list, extra)
	return cfg


## Builds a config from in-memory data (used by tests). `extra` may hold
## "stages", "stations", "daily", "achievements" in the file formats.
static func from_data(garage_data: Dictionary, upgrade_list: Array, mission_list: Array = [],
		extra: Dictionary = {}) -> GameConfig:
	var cfg := GameConfig.new()
	cfg._setup(garage_data, upgrade_list, mission_list, extra)
	return cfg


func is_valid() -> bool:
	return errors.is_empty()


## Numeric garage parameter.
func num(key: String) -> float:
	return float(garage.get(key, 0.0))


## Numeric value from a garage sub-section, e.g. sub("employee", "wage_per_min").
func sub(section: String, key: String) -> float:
	var d: Variant = garage.get(section, {})
	return float(d.get(key, 0.0)) if d is Dictionary else 0.0


func demand_pattern() -> Array:
	return garage.get("customer_demand_pattern_l", [])


func get_upgrade(id: String) -> Dictionary:
	return _upgrades_by_id.get(id, {})


func has_upgrade(id: String) -> bool:
	return _upgrades_by_id.has(id)


## Highest stage defined in the data.
func max_stage() -> int:
	return maxi(1, stages.size())


## Stage definition by number (1-based), or {}.
func get_stage(n: int) -> Dictionary:
	for st in stages:
		if int(st.get("n", 0)) == n:
			return st
	return {}


func station_types() -> Array:
	return stations.get("types", [])


func get_station_type(id: String) -> Dictionary:
	for t in station_types():
		if t is Dictionary and t.get("id") == id:
			return t
	return {}


func station_upgrades() -> Array:
	return stations.get("upgrades", [])


func get_station_upgrade(id: String) -> Dictionary:
	for u in station_upgrades():
		if u is Dictionary and u.get("id") == id:
			return u
	return {}


func station_num(key: String) -> float:
	return float(stations.get(key, 0.0))


## What a liter costs to buy now: the list price less supplier discounts.
func wholesale() -> float:
	return num("wholesale_price_per_l") * clampf(1.0 - mod("supply_discount"), 0.5, 1.6)


## Runtime modifier (research, reputation); 0 when none.
func mod(stat: String) -> float:
	return float(mods.get(stat, 0.0))


## What is left of a cost after the given cost bonuses (each a mod stat).
func cost_factor(stats: Array) -> float:
	var k := 1.0
	for s in stats:
		k *= maxf(0.1, 1.0 - mod(s))
	return k


## Data of a 1.0 system, e.g. emp("cafe"); {} when not loaded.
func emp(file: String) -> Dictionary:
	return empire.get(file, {})


## The entry with this id in a list of dictionaries, or {}.
static func find(list: Array, id: String) -> Dictionary:
	for e in list:
		if e["id"] == id:
			return e
	return {}


## Everything that opens with the player's level, in level order.
func features() -> Array:
	return emp("levels").get("features", [])


func get_feature(id: String) -> Dictionary:
	return find(features(), id)


## The first feature above level `lv`, or {}.
func next_feature(lv: int) -> Dictionary:
	for f in features():
		if int(f["level"]) > lv:
			return f
	return {}


func set_modifiers(values: Dictionary) -> void:
	mods = values.duplicate()


## Numeric market parameter (see data/economy/market.json).
func mk(key: String) -> float:
	return float(market.get(key, 0.0))


## Numeric value from a logistics sub-section, e.g. log_sub("truck", "capacity_l").
func log_sub(section: String, key: String) -> float:
	var d: Variant = logistics.get(section, {})
	return float(d.get(key, 0.0)) if d is Dictionary else 0.0


func logistics_upgrades() -> Array:
	return logistics.get("upgrades", [])


func get_logistics_upgrade(id: String) -> Dictionary:
	for u in logistics_upgrades():
		if u is Dictionary and u.get("id") == id:
			return u
	return {}


func regions() -> Array:
	return logistics.get("contracts", {}).get("regions", [])


func get_region(id: String) -> Dictionary:
	for r in regions():
		if r is Dictionary and r.get("id") == id:
			return r
	return {}


func get_research(id: String) -> Dictionary:
	for r in research:
		if r.get("id") == id:
			return r
	return {}


func ind(key: String) -> float:
	return float(industry.get(key, 0.0))


## Numeric value from an industry sub-section, e.g. ind_sub("market", "crude_per_bbl").
func ind_sub(section: String, key: String) -> float:
	var d: Variant = industry.get(section, {})
	return float(d.get(key, 0.0)) if d is Dictionary else 0.0


func field_types() -> Array:
	return industry.get("fields", [])


func get_field_type(id: String) -> Dictionary:
	for f in field_types():
		if f is Dictionary and f.get("id") == id:
			return f
	return {}


func refinery_upgrades() -> Array:
	return industry.get("refinery", {}).get("upgrades", [])


func get_refinery_upgrade(id: String) -> Dictionary:
	for u in refinery_upgrades():
		if u is Dictionary and u.get("id") == id:
			return u
	return {}


func get_achievement(id: String) -> Dictionary:
	for a in achievements:
		if a["id"] == id:
			return a
	return {}


func _setup(garage_data: Dictionary, upgrade_list: Array, mission_list: Array = [],
		extra: Dictionary = {}) -> void:
	garage = garage_data
	stages.clear()
	for st in extra.get("stages", []):
		if st is Dictionary:
			stages.append(st)
	stages.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("n", 0)) < int(b.get("n", 0)))
	# Stage requirements count from the start of the current run (prestige).
	for st in stages:
		if st.get("conditions") is Array:
			for c in st["conditions"]:
				if c is Dictionary and c.get("type") == "stat":
					c["run"] = true
	logistics = extra.get("logistics", {})
	market = extra.get("market", {})
	research.clear()
	research_branches = extra.get("research_branches", [])
	for r in extra.get("research", []):
		if r is Dictionary:
			research.append(r)
	stations = extra.get("stations", {})
	daily = extra.get("daily", {})
	weekly = extra.get("weekly", {})
	seasons = extra.get("seasons", [])
	empire = extra.get("empire", {})
	industry = extra.get("industry", {})
	achievements.clear()
	for a in extra.get("achievements", []):
		if a is Dictionary:
			achievements.append(a)
	missions.clear()
	for m in mission_list:
		if m is Dictionary:
			missions.append(m)
		else:
			errors.append("mission entry is not an object")
	upgrades.clear()
	_upgrades_by_id.clear()
	for entry in upgrade_list:
		if entry is Dictionary:
			upgrades.append(entry)
			_upgrades_by_id[str(entry.get("id", ""))] = entry
		else:
			errors.append("upgrade entry is not an object")
	_validate()


func _validate() -> void:
	for key in REQUIRED_POSITIVE_KEYS:
		if not _is_number(garage.get(key)) or float(garage[key]) <= 0.0:
			errors.append("garage.%s must be a number > 0" % key)
	for key in REQUIRED_NON_NEGATIVE_KEYS:
		if not _is_number(garage.get(key)) or float(garage[key]) < 0.0:
			errors.append("garage.%s must be a number >= 0" % key)
	var pattern: Variant = garage.get("customer_demand_pattern_l")
	if not pattern is Array or pattern.is_empty():
		errors.append("garage.customer_demand_pattern_l must be a non-empty array")
	else:
		for v in pattern:
			if not _is_number(v) or float(v) <= 0.0:
				errors.append("garage.customer_demand_pattern_l values must be > 0")
				break
	for def in upgrades:
		var id := str(def.get("id", ""))
		if id.is_empty():
			errors.append("upgrade without id")
			continue
		if not _is_number(def.get("base_cost")) or float(def["base_cost"]) <= 0.0:
			errors.append("upgrade %s: base_cost must be > 0" % id)
		if not _is_number(def.get("growth_rate")) or float(def["growth_rate"]) < 1.0:
			errors.append("upgrade %s: growth_rate must be >= 1" % id)
		if not _is_number(def.get("max_level")) or int(def["max_level"]) < 1:
			errors.append("upgrade %s: max_level must be >= 1" % id)
		var effect: Variant = def.get("effect")
		if not effect is Dictionary or not KNOWN_STATS.has(str(effect.get("stat", ""))) \
				or not _is_number(effect.get("per_level")):
			errors.append("upgrade %s: invalid effect" % id)
		for key in ["name_key", "desc_key"]:
			if str(def.get(key, "")).is_empty():
				errors.append("upgrade %s: missing %s" % [id, key])
		var prereqs: Variant = def.get("prerequisites", [])
		if not prereqs is Array:
			errors.append("upgrade %s: prerequisites must be an array" % id)
	for section in SECTIONS:
		var data: Variant = garage.get(section)
		if not data is Dictionary:
			errors.append("garage.%s section missing" % section)
			continue
		for key in SECTIONS[section]:
			if not _is_number(data.get(key)) or float(data[key]) <= SECTIONS[section][key]:
				errors.append("garage.%s.%s must be a number > %s" % [section, key, SECTIONS[section][key]])
	var reward_ids := {}
	_validate_reward_items(missions, "mission", reward_ids)
	_validate_reward_items(achievements, "achievement", reward_ids)
	_validate_stages()
	_validate_stations()
	_validate_daily(daily)
	_validate_daily(weekly)
	for s in seasons:
		_validate_daily(s)
	_validate_industry()
	_validate_logistics()
	_validate_research()
	if not empire.is_empty():
		_validate_empire()
	# Prerequisites must reference existing upgrades (checked after all ids are known).
	for def in upgrades:
		var prereqs: Variant = def.get("prerequisites", [])
		if prereqs is Array:
			for p in prereqs:
				if not p is Dictionary or not _upgrades_by_id.has(str(p.get("upgrade", ""))):
					errors.append("upgrade %s: unknown prerequisite" % def.get("id", "?"))


## Missions and achievements share one id space (claims are stored together).
func _validate_reward_items(items: Array, kind: String, ids: Dictionary) -> void:
	for m in items:
		var mid := str(m.get("id", ""))
		if mid.is_empty() or ids.has(mid):
			errors.append("%s id missing or duplicated: '%s'" % [kind, mid])
		ids[mid] = true
		if str(m.get("title_key", "")).is_empty():
			errors.append("%s %s: missing title_key" % [kind, mid])
		_validate_condition("%s %s" % [kind, mid], m.get("condition"))
		if m.has("level") and (not _is_number(m["level"]) or int(m["level"]) < 1):
			errors.append("%s %s: invalid level" % [kind, mid])
		var also: Variant = m.get("also", [])
		if also is Array:
			for c in also:
				_validate_condition("%s %s" % [kind, mid], c)
		else:
			errors.append("%s %s: 'also' must be an array" % [kind, mid])
		var reward: Variant = m.get("reward")
		if not reward is Dictionary or not _is_number(reward.get("cash")) or float(reward["cash"]) < 0.0:
			errors.append("%s %s: invalid reward" % [kind, mid])
		elif reward.has("bonus") and not (reward["bonus"] is Dictionary and str(reward["bonus"].get("stat", "")) in MOD_STATS):
			errors.append("%s %s: invalid bonus" % [kind, mid])


func _validate_condition(where: String, cond: Variant) -> void:
	if not cond is Dictionary or not MISSION_CONDITIONS.has(str(cond.get("type", ""))) \
			or not _is_number(cond.get("target")) or float(cond["target"]) <= 0.0:
		errors.append("%s: invalid condition" % where)
	elif cond["type"] == "stat" and not GameState.STAT_KEYS.has(str(cond.get("stat", ""))):
		errors.append("%s: unknown stat" % where)
	elif cond["type"] == "upgrade_level" and not _upgrades_by_id.has(str(cond.get("upgrade", ""))):
		errors.append("%s: unknown upgrade" % where)


func _validate_stages() -> void:
	for i in stages.size():
		var st := stages[i]
		if int(st.get("n", 0)) != i + 1:
			errors.append("stages must be numbered 1..N without gaps")
			return
		if str(st.get("name_key", "")).is_empty():
			errors.append("stage %d: missing name_key" % (i + 1))
		if not _is_number(st.get("cost")) or float(st["cost"]) < 0.0:
			errors.append("stage %d: invalid cost" % (i + 1))
		var conds: Variant = st.get("conditions", [])
		if not conds is Array:
			errors.append("stage %d: conditions must be an array" % (i + 1))
			continue
		for c in conds:
			_validate_condition("stage %d" % (i + 1), c)


func _validate_stations() -> void:
	if stations.is_empty():
		return
	for key in ["service_overhead_s", "restock_below_ratio", "max_pumps"]:
		if not _is_number(stations.get(key)) or float(stations[key]) <= 0.0:
			errors.append("stations.%s must be a number > 0" % key)
	var ids := {}
	for t in station_types():
		var tid := str(t.get("id", "")) if t is Dictionary else ""
		if tid.is_empty() or ids.has(tid):
			errors.append("station type id missing or duplicated: '%s'" % tid)
			continue
		for key in STATION_TYPE_POSITIVE:
			if not _is_number(t.get(key)) or float(t[key]) <= 0.0:
				errors.append("station %s: %s must be > 0" % [tid, key])
		for key in ["operating_cost_per_min", "operating_cost_per_pump_min"]:
			if not _is_number(t.get(key)) or float(t[key]) < 0.0:
				errors.append("station %s: %s must be >= 0" % [tid, key])
		var req := str(t.get("requires", ""))
		if not req.is_empty() and not ids.has(req):
			errors.append("station %s: requires an unknown or later station '%s'" % [tid, req])
		ids[tid] = true
	for u in station_upgrades():
		var uid := str(u.get("id", "")) if u is Dictionary else ""
		if uid.is_empty() or not STATION_STATS.has(str(u.get("stat", ""))):
			errors.append("station upgrade '%s': missing id or unknown stat" % uid)
			continue
		for key in ["per_level", "max_level", "cost_factor"]:
			if not _is_number(u.get(key)) or float(u[key]) <= 0.0:
				errors.append("station upgrade %s: %s must be > 0" % [uid, key])
		if not _is_number(u.get("growth")) or float(u["growth"]) < 1.0:
			errors.append("station upgrade %s: growth must be >= 1" % uid)


func _validate_daily(set_: Dictionary) -> void:
	if set_.is_empty():
		return
	var templates: Variant = set_.get("templates")
	if not templates is Array or templates.is_empty():
		errors.append("daily.templates must be a non-empty array")
		return
	if not _is_number(set_.get("count")) or int(set_["count"]) < 1 or int(set_["count"]) > templates.size():
		errors.append("daily.count must be between 1 and the number of templates")
	for t in templates:
		var tid := str(t.get("id", ""))
		if not GameState.STAT_KEYS.has(str(t.get("stat", ""))):
			errors.append("daily %s: unknown stat" % tid)
		for key in ["target", "reward"]:
			var arr: Variant = t.get(key)
			if not arr is Array or arr.is_empty():
				errors.append("daily %s: %s must be a non-empty array" % [tid, key])
				continue
			for v in arr:
				if not _is_number(v) or float(v) <= 0.0:
					errors.append("daily %s: %s values must be > 0" % [tid, key])
					break


func _validate_industry() -> void:
	if industry.is_empty():
		return
	for key in ["liters_per_barrel", "well_base_bbl_per_s"]:
		if not _is_number(industry.get(key)) or float(industry[key]) <= 0.0:
			errors.append("industry.%s must be > 0" % key)
	var sections := {
		"market": ["crude_per_bbl", "gasoline_per_l", "diesel_per_l"],
		"pumpjack": ["per_level", "max_level", "cost_factor", "growth"],
		"crude_storage": ["base_bbl", "per_level_bbl", "max_level", "base_cost", "growth"],
		"refinery": ["build_cost", "capacity_bbl_per_s", "gasoline_yield", "diesel_yield", "max_total_yield",
			"gasoline_storage_l", "diesel_storage_l", "crude_reserve_s"],
	}
	for section in sections:
		var d: Variant = industry.get(section)
		if not d is Dictionary:
			errors.append("industry.%s section missing" % section)
			continue
		for key in sections[section]:
			if not _is_number(d.get(key)) or float(d[key]) <= 0.0:
				errors.append("industry.%s.%s must be > 0" % [section, key])
	var r: Dictionary = industry.get("refinery", {})
	if _is_number(r.get("gasoline_yield")) and _is_number(r.get("diesel_yield")) and _is_number(r.get("max_total_yield")):
		if float(r["gasoline_yield"]) + float(r["diesel_yield"]) > float(r["max_total_yield"]) or float(r["max_total_yield"]) > 1.0:
			errors.append("industry.refinery: yields exceed max_total_yield (or max > 1)")
	for key in ["growth"]:
		for section in ["pumpjack", "crude_storage"]:
			if _is_number(industry.get(section, {}).get(key)) and float(industry[section][key]) < 1.0:
				errors.append("industry.%s.growth must be >= 1" % section)
	var ids := {}
	for f in field_types():
		var fid := str(f.get("id", "")) if f is Dictionary else ""
		if fid.is_empty() or ids.has(fid):
			errors.append("field id missing or duplicated: '%s'" % fid)
			continue
		for key in ["price", "max_wells", "well_cost", "output_multiplier"]:
			if not _is_number(f.get(key)) or float(f[key]) <= 0.0:
				errors.append("field %s: %s must be > 0" % [fid, key])
		if not _is_number(f.get("well_growth")) or float(f["well_growth"]) < 1.0:
			errors.append("field %s: well_growth must be >= 1" % fid)
		if not _is_number(f.get("well_cost_per_min")) or float(f["well_cost_per_min"]) < 0.0:
			errors.append("field %s: well_cost_per_min must be >= 0" % fid)
		var req := str(f.get("requires", ""))
		if not req.is_empty() and not ids.has(req):
			errors.append("field %s: requires an unknown or later field '%s'" % [fid, req])
		ids[fid] = true
	for u in refinery_upgrades():
		var uid := str(u.get("id", "")) if u is Dictionary else ""
		if uid.is_empty() or not str(u.get("stat", "")) in ["capacity_bonus", "yield_bonus", "storage_bonus"]:
			errors.append("refinery upgrade '%s': missing id or unknown stat" % uid)
			continue
		for key in ["per_level", "max_level", "cost_factor"]:
			if not _is_number(u.get(key)) or float(u[key]) <= 0.0:
				errors.append("refinery upgrade %s: %s must be > 0" % [uid, key])
		if not _is_number(u.get("growth")) or float(u["growth"]) < 1.0:
			errors.append("refinery upgrade %s: growth must be >= 1" % uid)


func _validate_logistics() -> void:
	if logistics.is_empty():
		return
	var sections := {
		"truck": ["price", "price_growth", "capacity_l", "trip_s", "load_s", "min_load_l"],
		"depot": ["base_trucks", "trucks_per_level", "max_level", "base_cost", "growth"],
	}
	for section in sections:
		var d: Variant = logistics.get(section)
		if not d is Dictionary:
			errors.append("logistics.%s section missing" % section)
			continue
		for key in sections[section]:
			if not _is_number(d.get(key)) or float(d[key]) <= 0.0:
				errors.append("logistics.%s.%s must be > 0" % [section, key])
	if not _is_number(logistics.get("truck", {}).get("cost_per_min")) or log_sub("truck", "cost_per_min") < 0.0:
		errors.append("logistics.truck.cost_per_min must be >= 0")
	for u in logistics_upgrades():
		var uid := str(u.get("id", "")) if u is Dictionary else ""
		if uid.is_empty() or not str(u.get("stat", "")) in ["capacity_bonus", "speed_bonus"]:
			errors.append("logistics upgrade '%s': missing id or unknown stat" % uid)
			continue
		for key in ["per_level", "max_level", "base_cost", "growth"]:
			if not _is_number(u.get(key)) or float(u[key]) <= 0.0:
				errors.append("logistics upgrade %s: %s must be > 0" % [uid, key])
	var c: Variant = logistics.get("contracts")
	if not c is Dictionary:
		errors.append("logistics.contracts section missing")
		return
	for key in ["board_size", "max_active", "volume_step_l"]:
		if not _is_number(c.get(key)) or float(c[key]) <= 0.0:
			errors.append("logistics.contracts.%s must be > 0" % key)
	for key in ["volume_l", "duration_s"]:
		var r: Variant = c.get(key)
		if not r is Array or r.size() != 2 or not _is_number(r[0]) or not _is_number(r[1]) \
				or float(r[0]) <= 0.0 or float(r[1]) < float(r[0]):
			errors.append("logistics.contracts.%s must be [min, max] with 0 < min <= max" % key)
	var prices: Variant = c.get("base_price")
	for product in ["gasoline", "diesel"]:
		if not prices is Dictionary or not _is_number(prices.get(product)) or float(prices[product]) <= 0.0:
			errors.append("logistics.contracts.base_price.%s must be > 0" % product)
	if regions().is_empty():
		errors.append("logistics.contracts.regions must not be empty")
	for r in regions():
		if not r is Dictionary or str(r.get("id", "")).is_empty() or not _is_number(r.get("distance")) \
				or float(r["distance"]) <= 0.0 or not _is_number(r.get("price_bonus")):
			errors.append("region entry invalid: %s" % [r])


func _validate_research() -> void:
	var ids := {}
	for r in research:
		var rid := str(r.get("id", ""))
		if rid.is_empty() or ids.has(rid):
			errors.append("research id missing or duplicated: '%s'" % rid)
			continue
		for key in ["cost", "time_s", "stage"]:
			if not _is_number(r.get(key)) or float(r[key]) <= 0.0:
				errors.append("research %s: %s must be > 0" % [rid, key])
		var e: Variant = r.get("effect")
		if not e is Dictionary or not str(e.get("stat", "")) in MOD_STATS or not _is_number(e.get("value")):
			errors.append("research %s: effect needs a known stat and a value" % rid)
		var req: Variant = r.get("requires", [])
		if not req is Array:
			errors.append("research %s: requires must be an array" % rid)
		else:
			for q in req:
				if not ids.has(str(q)):
					errors.append("research %s: requires unknown or later project '%s'" % [rid, q])
		ids[rid] = true


## Cross-references of the 1.0 data: known stats, existing ids.
func _validate_empire() -> void:
	for file in EMPIRE_FILES:
		if emp(file).is_empty():
			errors.append("empire.%s is empty" % file)
			return
	for src in emp("levels")["sources"]:
		if not GameState.STAT_KEYS.has(src["stat"]):
			errors.append("levels: unknown stat '%s'" % src["stat"])
	for e in emp("levels")["eras"]:
		for c in e["conditions"]:
			_validate_condition("era %d" % int(e["n"]), c)
	var last := 0
	for f in features():
		if int(f["level"]) < last:
			errors.append("levels: features must be sorted by level (%s)" % f["id"])
		last = int(f["level"])
	var seen := {}
	for p in emp("perks")["perks"]:
		_validate_effect("perk " + p["id"], p["effect"]["stat"], p["effect"]["value"])
		for q in p["requires"]:
			if not seen.has(q):
				errors.append("perk %s: requires unknown or later perk '%s'" % [p["id"], q])
		seen[p["id"]] = true
	for r in emp("staff")["roles"]:
		if get_feature(r["feature"]).is_empty():
			errors.append("staff %s: unknown feature" % r["id"])
		for e in r["effects"]:
			if not e["stat"] in ["work", "cleaning"]:
				_validate_effect("staff " + r["id"], e["stat"], e["base"])
	for p in emp("cafe")["products"]:
		for i in p["recipe"]:
			if find(emp("cafe")["ingredients"], i).is_empty():
				errors.append("cafe %s: unknown ingredient '%s'" % [p["id"], i])
	for s in emp("sites")["sites"]:
		if get_feature(s["feature"]).is_empty():
			errors.append("site %s: unknown feature" % s["id"])
		for stat in s.get("mods", {}):
			_validate_effect("site " + s["id"], stat, s["mods"][stat])
	var land := emp("land")
	for p in land["plots"]:
		if not land["sizes"].has(p["size"]) or float(p["price"]) <= 0.0:
			errors.append("plot %s: invalid size or price" % p["id"])
		for n in p["next_to"]:
			if find(land["plots"], n).is_empty():
				errors.append("plot %s: unknown neighbour '%s'" % [p["id"], n])
	for c in emp("cities")["cities"]:
		if find(emp("cities")["types"], c["type"]).is_empty():
			errors.append("city %s: unknown type" % c["id"])
	for e in emp("events")["events"]:
		for box in [e] + e.get("options", []) + _checked(e):
			for stat in box.get("mods", {}):
				if stat != "city_demand":
					_validate_effect("event " + e["id"], stat, box["mods"][stat])
	for part in ["parts", "weather"]:
		for w in emp("world")[part]:
			for stat in w["mods"]:
				_validate_effect("world " + w["id"], stat, w["mods"][stat])
	var companies := emp("companies")
	for d in companies["rivals"] + companies["targets"]:
		if not companies["owners"].has(d["owner"]):
			errors.append("company %s: unknown owner type" % d["id"])
		for city in (d["cities"].keys() if d.has("cities") else [d["city"]]):
			if find(emp("cities")["cities"], city).is_empty():
				errors.append("company %s: unknown city '%s'" % [d["id"], city])


## The good and the bad outcome of options that depend on a check.
static func _checked(e: Dictionary) -> Array:
	var out: Array = []
	for o in e.get("options", []):
		for k in ["pass", "fail"]:
			if o.has(k):
				out.append(o[k])
	return out


func _validate_effect(where: String, stat: Variant, value: Variant) -> void:
	if not str(stat) in MOD_STATS or not _is_number(value):
		errors.append("%s: unknown stat '%s' or bad value" % [where, stat])


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		errors.append("%s: file not found" % path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("%s:%d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


static func _is_number(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))
