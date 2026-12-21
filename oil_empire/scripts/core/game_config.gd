class_name GameConfig
extends RefCounted
## Balance data loaded from res://data. Treated as read-only after loading.
##
## Gameplay code never hardcodes balance numbers: it asks GameConfig.

const GARAGE_PATH := "res://data/economy/garage.json"
const UPGRADES_PATH := "res://data/upgrades/garage_upgrades.json"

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
const KNOWN_STATS: Array[String] = ["pump_rate_bonus", "tank_capacity_bonus_l"]

var garage: Dictionary = {}
var upgrades: Array[Dictionary] = []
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
	cfg._setup(garage_data if garage_data is Dictionary else {}, upgrade_list)
	return cfg


## Builds a config from in-memory data (used by tests).
static func from_data(garage_data: Dictionary, upgrade_list: Array) -> GameConfig:
	var cfg := GameConfig.new()
	cfg._setup(garage_data, upgrade_list)
	return cfg


func is_valid() -> bool:
	return errors.is_empty()


## Numeric garage parameter.
func num(key: String) -> float:
	return float(garage.get(key, 0.0))


func demand_pattern() -> Array:
	return garage.get("customer_demand_pattern_l", [])


func get_upgrade(id: String) -> Dictionary:
	return _upgrades_by_id.get(id, {})


func has_upgrade(id: String) -> bool:
	return _upgrades_by_id.has(id)


func _setup(garage_data: Dictionary, upgrade_list: Array) -> void:
	garage = garage_data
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
	# Prerequisites must reference existing upgrades (checked after all ids are known).
	for def in upgrades:
		var prereqs: Variant = def.get("prerequisites", [])
		if prereqs is Array:
			for p in prereqs:
				if not p is Dictionary or not _upgrades_by_id.has(str(p.get("upgrade", ""))):
					errors.append("upgrade %s: unknown prerequisite" % def.get("id", "?"))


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
