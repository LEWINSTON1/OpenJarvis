class_name Personnel
extends RefCounted
## People the company employs (staff.json): one per company role, several in
## the cafe (places per cafe level). Everyone has a name, a talent, a level,
## a salary and experience in minutes worked. Bonuses count only while the
## salary is paid. Mark, the former owner, is the first station manager.

const MARK := "mark"
const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NO_CASH := Economy.R_NO_CASH
const R_FULL := "staff_full"
const R_LOCKED := "stage_locked"
const R_MAX := "max_level"
const R_NOT_READY := "staff_not_ready"
const R_NO_TOKENS := "no_tokens"


static func empty() -> Dictionary:
	return {"list": [{"id": MARK, "role": "manager", "name": 0, "talent": 1.0, "level": 1, "xp": 0.0, "paid": true, "raise": 0.0}],
		"seq": 1, "offers": {}}


static func parse(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.is_empty():
		return empty()
	var out := {"list": [], "seq": maxi(1, int(SafeParse.num(raw.get("seq"), 1.0))), "offers": SafeParse.like({}, raw.get("offers"))}
	for p in SafeParse.dicts(raw.get("list")):
		if not p.get("role") is String or not p.get("id") is String:
			continue
		out["list"].append({"id": p["id"], "role": p["role"], "name": maxi(0, int(SafeParse.num(p.get("name")))),
			"talent": SafeParse.num(p.get("talent"), 1.0, 0.5, 2.0), "level": maxi(1, int(SafeParse.num(p.get("level"), 1.0))),
			"xp": SafeParse.num(p.get("xp"), 0.0, 0.0), "paid": true, "raise": SafeParse.num(p.get("raise"), 0.0, 0.0, 2.0)})
	return out


static func roles(cfg: GameConfig, scope: String = "") -> Array:
	return cfg.emp("staff").get("roles", []).filter(func(r: Dictionary) -> bool: return scope.is_empty() or r["scope"] == scope)


static func role_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(cfg.emp("staff").get("roles", []), id)


static func list(state: GameState) -> Array:
	return state.personnel["list"]


static func in_role(state: GameState, role: String) -> Array:
	return list(state).filter(func(p: Dictionary) -> bool: return p["role"] == role)


static func find(state: GameState, id: String) -> Dictionary:
	for p in list(state):
		if p["id"] == id:
			return p
	return {}


## How many people the role can hold now.
static func places(state: GameState, cfg: GameConfig, role: String) -> int:
	var d := role_def(cfg, role)
	if d.is_empty():
		return 0
	if d["scope"] == "cafe":
		return int(Cafe.level_def(cfg, Cafe.level(state)).get("slots", {}).get(role, 0))
	return 1 if Progression.has_feature(state, cfg, d["feature"]) else 0


## Salary per minute.
static func salary(cfg: GameConfig, p: Dictionary) -> float:
	if p["id"] == MARK:
		return 0.0  # he stays for the love of the business
	return float(role_def(cfg, p["role"]).get("salary", 0.0)) * float(p["talent"]) \
		* (1.0 + float(cfg.emp("staff").get("salary_per_level", 0.0)) * (int(p["level"]) - 1)) \
		* (1.0 + float(p.get("raise", 0.0))) * cfg.cost_factor(["salary_costs"])


static func salaries_per_minute(state: GameState, cfg: GameConfig, scope: String = "") -> float:
	var total := 0.0
	for p in list(state):
		if scope.is_empty() or role_def(cfg, p["role"]).get("scope", "") == scope:
			total += salary(cfg, p)
	return total


## Value of effect `e` (an entry of role.effects) for this person.
static func effect_value(p: Dictionary, e: Dictionary, at_level: int = -1) -> float:
	var lv := int(p["level"]) if at_level < 0 else at_level
	return (float(e["base"]) + float(e["per_level"]) * (lv - 1)) * float(p["talent"])


## Sum of the "work" of paid people in a cafe role (1 = one average person).
static func work(state: GameState, cfg: GameConfig, role: String) -> float:
	var total := 0.0
	var d := role_def(cfg, role)
	for p in in_role(state, role):
		if p["paid"]:
			for e in d["effects"]:
				if e["stat"] == "work":
					total += effect_value(p, e)
	return total


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for p in state.personnel.get("list", []):
		if not p["paid"]:
			continue
		for e in role_def(cfg, p["role"]).get("effects", []):
			if not e["stat"] in ["work", "cleaning"]:
				Bonuses.add(out, e["stat"], effect_value(p, e))
	return out


# --- Hiring -----------------------------------------------------------------

## People offering themselves for a role: the same on every device for the
## same round; "others" (refresh) starts the next round.
static func candidates(state: GameState, cfg: GameConfig, role: String) -> Array[Dictionary]:
	var d := cfg.emp("staff")
	var turn := int(state.personnel["offers"].get(role, 0))
	var out: Array[Dictionary] = []
	var span: Array = d.get("talent", [1.0, 1.0])
	for i in int(d.get("candidates", 3)):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("staff:%s:%d:%d" % [role, turn, i])
		out.append({"id": "", "role": role, "name": 1 + (hash(role) + turn * 3 + i) % (int(d["names"]) - 1),
			"talent": snappedf(rng.randf_range(span[0], span[1]), 0.05), "level": 1, "xp": 0.0, "paid": true, "raise": 0.0})
	return out


static func hire_cost(cfg: GameConfig, p: Dictionary) -> float:
	return roundf(float(role_def(cfg, p["role"]).get("hire_cost", 0.0)) * float(p["talent"]))


static func check_hire(state: GameState, cfg: GameConfig, role: String, index: int) -> String:
	if role_def(cfg, role).is_empty() or index < 0 or index >= int(cfg.emp("staff")["candidates"]):
		return R_UNKNOWN
	var room := places(state, cfg, role)
	if room <= 0:
		return R_LOCKED
	if in_role(state, role).size() >= room:
		return R_FULL
	if state.cash + Economy.EPS < hire_cost(cfg, candidates(state, cfg, role)[index]):
		return R_NO_CASH
	return R_OK


static func hire(state: GameState, cfg: GameConfig, role: String, index: int) -> Dictionary:
	var reason := check_hire(state, cfg, role, index)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var p := candidates(state, cfg, role)[index]
	Economy.spend(state, hire_cost(cfg, p))
	p["id"] = "p%d" % int(state.personnel["seq"])
	state.personnel["seq"] = int(state.personnel["seq"]) + 1
	list(state).append(p)
	next_candidates(state, role)
	state.add_stat("staff_hired", 1.0)
	return {"ok": true, "reason": R_OK, "id": p["id"]}


static func next_candidates(state: GameState, role: String) -> void:
	state.personnel["offers"][role] = int(state.personnel["offers"].get(role, 0)) + 1


## Mark cannot be dismissed.
static func dismiss(state: GameState, id: String) -> bool:
	var p := find(state, id)
	if p.is_empty() or id == MARK:
		return false
	list(state).erase(p)
	return true


# --- Levels -----------------------------------------------------------------

static func xp_needed(cfg: GameConfig, p: Dictionary) -> float:
	return float(cfg.emp("staff")["xp_per_level"]) * int(p["level"])


static func train_cost(cfg: GameConfig, p: Dictionary) -> float:
	var d := cfg.emp("staff")
	return roundf(float(role_def(cfg, p["role"]).get("hire_cost", 0.0)) * pow(float(d["train_growth"]), int(p["level"])) * 0.5)


static func check_train(state: GameState, cfg: GameConfig, id: String, with_token: bool) -> String:
	var p := find(state, id)
	if p.is_empty():
		return R_UNKNOWN
	if int(p["level"]) >= int(cfg.emp("staff")["max_level"]):
		return R_MAX
	if with_token:
		return R_OK if int(state.player["tokens"]) > 0 else R_NO_TOKENS
	if float(p["xp"]) + Economy.EPS < xp_needed(cfg, p):
		return R_NOT_READY
	if state.cash + Economy.EPS < train_cost(cfg, p):
		return R_NO_CASH
	return R_OK


## Raises a person's level: experience and a fee, or one token for both.
static func train(state: GameState, cfg: GameConfig, id: String, with_token: bool = false) -> Dictionary:
	var reason := check_train(state, cfg, id, with_token)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var p := find(state, id)
	if with_token:
		Player.spend_token(state)
	else:
		Economy.spend(state, train_cost(cfg, p))
		p["xp"] = float(p["xp"]) - xp_needed(cfg, p)
	p["level"] = int(p["level"]) + 1
	return {"ok": true, "reason": R_OK, "level": p["level"]}


static func can_promote_mark(state: GameState, cfg: GameConfig) -> bool:
	var m := find(state, MARK)
	return not m.is_empty() and m["role"] == "manager" and int(m["level"]) >= int(cfg.emp("staff")["mark"]["promote_level"]) \
		and Progression.has_feature(state, cfg, "map") and in_role(state, "region_manager").is_empty()


## Mark becomes regional director; the manager's place is free again.
static func promote_mark(state: GameState, cfg: GameConfig) -> bool:
	if not can_promote_mark(state, cfg):
		return false
	find(state, MARK)["role"] = "region_manager"
	state.player["mark_promoted"] = true
	return true


# --- Simulation -------------------------------------------------------------

## Pays salaries and adds experience. Someone who cannot be paid does not
## work until they are.
static func step(state: GameState, cfg: GameConfig, dt: float) -> void:
	for p in list(state):
		var cost := salary(cfg, p) * dt / 60.0
		var paid := Economy.spend(state, cost)
		if paid:
			p["xp"] = float(p["xp"]) + dt / 60.0 * (1.0 + cfg.mod("staff_xp"))
			if cost > 0.0:
				state.add_stat("operating_costs", cost)
				state.add_stat("salaries_paid", cost)
		p["paid"] = paid
