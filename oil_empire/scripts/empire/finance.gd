class_name Finance
extends RefCounted
## Loans: {id, name_key, left, per_min, late}. Payments are taken from cash
## every step; a payment that cannot be made waits (nothing goes negative),
## and while it does the loan grows a little.

const LATE_GROWTH_PER_MIN := 0.002


static func empty() -> Dictionary:
	return {"seq": 0, "loans": []}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if raw is Dictionary:
		out["seq"] = maxi(0, int(SafeParse.num(raw.get("seq"))))
		for l in SafeParse.dicts(raw.get("loans")):
			var left := SafeParse.num(l.get("left"), 0.0, 0.0)
			var per := SafeParse.num(l.get("per_min"), 0.0, 0.0)
			if left > 0.0 and per > 0.0:
				out["loans"].append({"id": str(l.get("id", "")), "name_key": str(l.get("name_key", "")), "left": left, "per_min": per, "late": false})
	return out


static func loans(state: GameState) -> Array:
	return state.finance["loans"]


static func debt(state: GameState) -> float:
	var total := 0.0
	for l in loans(state):
		total += float(l["left"])
	return total


static func payments_per_minute(state: GameState) -> float:
	var total := 0.0
	for l in loans(state):
		total += minf(float(l["per_min"]), float(l["left"]))
	return total


static func add_loan(state: GameState, amount: float, minutes: float, name_key: String) -> void:
	if amount <= 0.0:
		return
	state.finance["seq"] = int(state.finance["seq"]) + 1
	loans(state).append({"id": "l%d" % state.finance["seq"], "name_key": name_key, "left": amount,
		"per_min": amount / maxf(1.0, minutes), "late": false})


## Pays off a loan at once.
static func repay(state: GameState, id: String) -> Dictionary:
	for l in loans(state):
		if l["id"] == id:
			if not Economy.spend(state, float(l["left"])):
				return {"ok": false, "reason": Economy.R_NO_CASH}
			loans(state).erase(l)
			return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "unknown"}


static func step(state: GameState, dt: float) -> void:
	for l in loans(state).duplicate():
		var due := minf(float(l["per_min"]) * dt / 60.0, float(l["left"]))
		if Economy.spend(state, due):
			l["left"] = float(l["left"]) - due
			l["late"] = false
			state.add_stat("loans_paid", due)
			if float(l["left"]) <= 0.005:
				loans(state).erase(l)
		else:
			l["late"] = true
			l["left"] = float(l["left"]) * (1.0 + LATE_GROWTH_PER_MIN * dt / 60.0)
