class_name Brand
extends RefCounted
## The company's brand (name, logo, colour) and its reputation, 0..100.
## Reputation follows the average of what customers and partners see (see
## parts()) and in turn brings customers and better contracts.
## Not to be confused with Legacy, the permanent points of Prestige.

const NAME_MAX := 18


static func empty() -> Dictionary:
	return {"name": "", "logo": "drop", "color": "#FF8A1E", "shape": "circle", "color2": "#FFFFFF", "reputation": 50.0, "clean": 1.0}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	out["name"] = clean_name(out["name"])
	out["reputation"] = clampf(out["reputation"], 0.0, 100.0)
	out["clean"] = clampf(out["clean"], 0.0, 1.0)
	if not Color.html_is_valid(out["color"]):
		out["color"] = "#FF8A1E"
	if not Color.html_is_valid(out["color2"]):
		out["color2"] = "#FFFFFF"
	return out


static func clean_name(s: String) -> String:
	return s.strip_escapes().strip_edges().left(NAME_MAX)


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("brand")


static func color(state: GameState) -> Color:
	return Color.html(str(state.brand.get("color", "#FF8A1E")))


static func set_look(state: GameState, cfg: GameConfig, company_name: String, logo: String, hex: String) -> bool:
	if not logo in data(cfg)["logos"] or not hex in data(cfg)["colors"]:
		return false
	state.brand["name"] = clean_name(company_name)
	state.brand["logo"] = logo
	state.brand["color"] = hex
	return true


## The shape behind the emblem and the colour of the emblem.
static func set_logo(state: GameState, cfg: GameConfig, shape: String, second: String) -> bool:
	if not shape in data(cfg)["shapes"] or not second in data(cfg)["colors"]:
		return false
	state.brand["shape"] = shape
	state.brand["color2"] = second
	return true


static func reputation(state: GameState) -> float:
	return float(state.brand.get("reputation", 50.0))


## What reputation is made of, each 0..1. Parts that do not apply yet (no
## cafe, no contracts) are left out.
static func parts(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	var interval := Economy.arrival_interval(state, cfg)
	var service := Economy.service_time(state, cfg)
	out["service"] = clampf(interval / service, 0.0, 1.0)
	out["speed"] = clampf(1.15 - service / 24.0, 0.0, 1.0)
	out["prices"] = clampf(0.6 + (Market.rival_average_for(state, cfg) - Market.price_ratio(state)) * 2.5, 0.0, 1.0)
	out["clean"] = float(state.brand["clean"])
	if Cafe.level(state) > 0:
		out["cafe"] = Cafe.quality(state, cfg)
	var done := state.stat("contracts_completed")
	var failed := state.stat("contracts_expired")
	if done + failed > 0.0:
		out["contracts"] = done / (done + failed)
	var ok := 1.0 if state.fuel_l >= 1.0 else 0.0
	for st in state.stations:
		ok += 1.0 if st.get("status", "ok") == Stations.STATUS_OK else 0.0
	out["supply"] = ok / (1.0 + state.stations.size())
	return out


static func target(state: GameState, cfg: GameConfig) -> float:
	var p := parts(state, cfg)
	var w: Dictionary = data(cfg)["weights"]
	var total := 0.0
	var sum := 0.0
	for k in p:
		total += float(w[k])
		sum += float(w[k]) * float(p[k])
	return clampf(100.0 * (sum / maxf(0.001, total) + cfg.mod("reputation")), 0.0, 100.0)


static func has_cleaner(state: GameState) -> bool:
	return Personnel.in_role(state, "engineer").any(func(p: Dictionary) -> bool: return p["paid"])


static func clean_cost(state: GameState, cfg: GameConfig) -> float:
	return roundf(maxf(float(data(cfg)["clean_floor"]), float(data(cfg)["clean_cost_min"]) * Business.total_profit(state, cfg)))


static func clean_up(state: GameState, cfg: GameConfig) -> Dictionary:
	if not Economy.spend(state, clean_cost(state, cfg)):
		return {"ok": false, "reason": Economy.R_NO_CASH}
	state.brand["clean"] = 1.0
	return {"ok": true, "reason": ""}


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	if data(cfg).is_empty():
		return {}
	var k := (reputation(state) - 50.0) / 50.0
	return {"demand": k * float(data(cfg)["demand_at_100"]), "contract_price": k * float(data(cfg)["contract_at_100"])}


static func step(state: GameState, cfg: GameConfig, dt: float) -> void:
	if data(cfg).is_empty():
		return
	var minutes := dt / 60.0
	if has_cleaner(state):
		state.brand["clean"] = minf(1.0, float(state.brand["clean"]) + minutes / 5.0)
	else:
		state.brand["clean"] = maxf(0.0, float(state.brand["clean"]) - minutes / float(data(cfg)["dirty_min"]))
	var follow := 1.0 - exp(-minutes / float(data(cfg)["follow_min"]))
	state.brand["reputation"] = clampf(lerpf(reputation(state), target(state, cfg), follow), 0.0, 100.0)
