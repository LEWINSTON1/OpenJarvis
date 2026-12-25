class_name Land
extends RefCounted
## The player's land beside the highway (land.json): plots that are bought
## one after another, and which enterprise stands on which plot.
##
## Kept in state.land: {"owned": [plot ids], "on": {building id: plot id}}.
## A building is "cafe" or the id of a Site. Its level, staff and money stay
## in Cafe and Sites; this class only answers where it stands. A plot holds
## one building and a building fits a plot of its size or larger, so nothing
## can overlap.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_LEVEL := "plot_level"
const R_FAR := "plot_far"
const R_NO_CASH := Economy.R_NO_CASH
const R_NO_PLOT := "no_plot"
const R_TAKEN := "plot_taken"
const R_SMALL := "plot_small"
const CAFE := "cafe"
const SIZES := {"M": 1, "L": 2}


static func empty() -> Dictionary:
	return {"owned": [], "on": {}}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if raw is Dictionary:
		if raw.get("owned") is Array:
			for id in raw["owned"]:
				if id is String and not out["owned"].has(id):
					out["owned"].append(id)
		if raw.get("on") is Dictionary:
			for b in raw["on"]:
				if raw["on"][b] is String and not out["on"].values().has(raw["on"][b]):
					out["on"][str(b)] = raw["on"][b]
	return out


static func plots(cfg: GameConfig) -> Array:
	return cfg.emp("land").get("plots", [])


static func plot(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(plots(cfg), id)


static func owned(state: GameState, id: String) -> bool:
	return state.land["owned"].has(id)


## Building on a plot, or "".
static func building_on(state: GameState, plot_id: String) -> String:
	for b in state.land["on"]:
		if state.land["on"][b] == plot_id:
			return b
	return ""


## Plot of a building, or "".
static func plot_of(state: GameState, building: String) -> String:
	return str(state.land["on"].get(building, ""))


static func is_free(state: GameState, plot_id: String) -> bool:
	return owned(state, plot_id) and building_on(state, plot_id).is_empty()


## Plot size a building needs.
static func size_of(cfg: GameConfig, building: String) -> String:
	return "M" if building == CAFE else str(Sites.get_def(cfg, building).get("plot", "M"))


static func fits(cfg: GameConfig, building: String, plot_id: String) -> bool:
	var p := plot(cfg, plot_id)
	return not p.is_empty() and int(SIZES[p["size"]]) >= int(SIZES[size_of(cfg, building)])


static func area_m2(cfg: GameConfig, plot_id: String) -> int:
	var p := plot(cfg, plot_id)
	var d: Dictionary = cfg.emp("land")["sizes"][p["size"]]
	return int(float(d["w"]) * float(d["d"]) * float(cfg.emp("land")["m2_per_unit"]))


static func price(cfg: GameConfig, plot_id: String) -> float:
	return float(plot(cfg, plot_id).get("price", 0.0))


# --- Buying land --------------------------------------------------------------

static func check_buy(state: GameState, cfg: GameConfig, plot_id: String) -> String:
	var p := plot(cfg, plot_id)
	if p.is_empty() or owned(state, plot_id):
		return R_UNKNOWN
	if Player.level(state) < int(p["level"]):
		return R_LEVEL
	if not p["next_to"].is_empty() and not p["next_to"].any(func(n: String) -> bool: return owned(state, n)):
		return R_FAR
	return R_OK if state.cash + Economy.EPS >= price(cfg, plot_id) else R_NO_CASH


static func buy(state: GameState, cfg: GameConfig, plot_id: String) -> Dictionary:
	var reason := check_buy(state, cfg, plot_id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, price(cfg, plot_id))
	state.land["owned"].append(plot_id)
	state.add_stat("plots_bought", 1.0)
	return {"ok": true, "reason": R_OK}


# --- Placing buildings ----------------------------------------------------------

static func level_of(state: GameState, building: String) -> int:
	return Cafe.level(state) if building == CAFE else Sites.level(state, building)


## Every building of the land, the cafe first.
static func buildings(cfg: GameConfig) -> Array[String]:
	var out: Array[String] = [CAFE]
	for s in Sites.all(cfg):
		out.append(s["id"])
	return out


static func check_place(state: GameState, cfg: GameConfig, building: String, plot_id: String) -> String:
	if plot(cfg, plot_id).is_empty():
		return R_UNKNOWN
	if not fits(cfg, building, plot_id):
		return R_SMALL
	if not owned(state, plot_id) or not building_on(state, plot_id) in ["", building]:
		return R_TAKEN
	return R_OK


## Where a new building goes when the player names no plot: the smallest free
## plot that fits, else the cheapest fitting plot on sale. {plot, price} or {}.
static func best_plot(state: GameState, cfg: GameConfig, building: String) -> Dictionary:
	var best := {}
	var best_key := INF
	for p in plots(cfg):
		if not fits(cfg, building, p["id"]):
			continue
		var cost := 0.0
		if owned(state, p["id"]):
			if not is_free(state, p["id"]):
				continue
		elif check_buy(state, cfg, p["id"]) in [R_OK, R_NO_CASH]:
			cost = price(cfg, p["id"])
		else:
			continue
		var key := cost * 10.0 + int(SIZES[p["size"]])
		if key < best_key:
			best_key = key
			best = {"plot": p["id"], "price": cost}
	return best


## Price of the land a building still needs (0 when it stands or a free plot
## fits); -1 when no plot can be had now.
static func land_cost(state: GameState, cfg: GameConfig, building: String) -> float:
	if plots(cfg).is_empty() or level_of(state, building) > 0:
		return 0.0
	var b := best_plot(state, cfg, building)
	return -1.0 if b.is_empty() else float(b["price"])


## Puts a building on its plot, buying the plot when needed. The caller has
## checked the money (Sites.cost and Cafe.next_cost include the land).
static func settle(state: GameState, cfg: GameConfig, building: String, plot_id: String = "") -> void:
	if plots(cfg).is_empty() or not plot_of(state, building).is_empty():
		return
	if plot_id.is_empty() or check_place(state, cfg, building, plot_id) != R_OK:
		plot_id = str(best_plot(state, cfg, building).get("plot", ""))
	if plot_id.is_empty():
		return
	if not owned(state, plot_id):
		buy(state, cfg, plot_id)
	state.land["on"][building] = plot_id


## Moves a standing building to another free plot. Free of charge, so a plot
## chosen in haste never blocks a later enterprise.
static func move(state: GameState, cfg: GameConfig, building: String, plot_id: String) -> Dictionary:
	if level_of(state, building) < 1:
		return {"ok": false, "reason": R_UNKNOWN}
	var reason := check_place(state, cfg, building, plot_id)
	if reason == R_OK:
		state.land["on"][building] = plot_id
	return {"ok": reason == R_OK, "reason": reason}


## Gives every standing building a plot. Companies from before the land
## existed (saves up to 2.0) get the plots under their buildings for free.
static func ensure(state: GameState, cfg: GameConfig) -> void:
	if plots(cfg).is_empty():
		return
	state.land["owned"] = state.land["owned"].filter(func(id: String) -> bool: return not plot(cfg, id).is_empty())
	for b in state.land["on"].keys():
		if level_of(state, b) < 1 or not fits(cfg, b, state.land["on"][b]):
			state.land["on"].erase(b)
		elif not owned(state, state.land["on"][b]):
			state.land["owned"].append(state.land["on"][b])
	# Large ones first, so a small one never takes the last large plot.
	var homeless := buildings(cfg).filter(func(b: String) -> bool: return level_of(state, b) > 0 and plot_of(state, b).is_empty())
	homeless.sort_custom(func(a: String, b: String) -> bool: return SIZES[size_of(cfg, a)] > SIZES[size_of(cfg, b)])
	for b in homeless:
		for same_size in [true, false]:
			for p in plots(cfg):
				if plot_of(state, b).is_empty() and fits(cfg, b, p["id"]) and building_on(state, p["id"]).is_empty() \
						and (p["size"] == size_of(cfg, b)) == same_size:
					if not owned(state, p["id"]):
						state.land["owned"].append(p["id"])
					state.land["on"][b] = p["id"]


## What the land is worth (part of the company's value).
static func value(state: GameState, cfg: GameConfig) -> float:
	var v := 0.0
	for id in state.land["owned"]:
		v += float(plot(cfg, id).get("price", 0.0))
	return v
