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
}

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
const KNOWN_STATS: Array[String] = ["pump_rate_bonus", "tank_capacity_bonus_l", "arrival_rate_bonus", "auto_restock"]
## Required numeric sub-section values: section -> {key: minimum (exclusive when > 0 required)}.
const SECTIONS := {
	"employee": {"wage_per_min": 0.0, "restock_below_ratio": 0.0},
	"offline": {"max_hours": 0.0, "min_seconds": 0.0, "live_gap_seconds": 0.0},
}
const MISSION_CONDITIONS: Array[String] = ["stat", "upgrade_level", "stage", "stations_owned"]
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
var achievements: Array[Dictionary] = []
## Stages 3-4: oil fields, wells, crude storage, refinery, market prices.
var industry: Dictionary = {}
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
	stations = extra.get("stations", {})
	daily = extra.get("daily", {})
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
	_validate_daily()
	_validate_industry()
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
		var reward: Variant = m.get("reward")
		if not reward is Dictionary or not _is_number(reward.get("cash")) or float(reward["cash"]) < 0.0:
			errors.append("%s %s: invalid reward" % [kind, mid])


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


func _validate_daily() -> void:
	if daily.is_empty():
		return
	var templates: Variant = daily.get("templates")
	if not templates is Array or templates.is_empty():
		errors.append("daily.templates must be a non-empty array")
		return
	if not _is_number(daily.get("count")) or int(daily["count"]) < 1 or int(daily["count"]) > templates.size():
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
