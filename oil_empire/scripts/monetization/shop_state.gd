class_name ShopState
extends RefCounted
## GameState.shop: when videos were watched and which store purchases were
## already paid out. Survives a company sale (prestige).


static func empty() -> Dictionary:
	return {"ads": {}, "orders": {}}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	if raw.get("ads") is Dictionary:
		for id in raw["ads"]:
			var u: Variant = raw["ads"][id]
			if u is Dictionary:
				out["ads"][str(id)] = {"day": int(SafeParse.num(u.get("day"), -1.0, -1.0, 1e7)), "n": int(SafeParse.num(u.get("n"), 0.0, 0.0, 1e6)), "last": int(SafeParse.num(u.get("last"), 0.0, 0.0, 1e11))}
	if raw.get("orders") is Dictionary:
		for token in raw["orders"]:
			out["orders"][str(token)] = str(raw["orders"][token])
	return out


## Pays a purchase that the store has verified. Each purchase token pays
## once, however often the store reports it. Returns {ok, reason, tokens}.
static func pay_order(state: GameState, cfg: GameConfig, product_id: String, purchase_token: String) -> Dictionary:
	var p := GameConfig.find(cfg.monetization.get("products", []), product_id)
	if p.is_empty() or purchase_token.is_empty():
		return {"ok": false, "reason": "unknown"}
	if state.shop["orders"].has(purchase_token):
		return {"ok": false, "reason": "already_paid"}
	state.shop["orders"][purchase_token] = product_id
	state.player["tokens"] = int(state.player["tokens"]) + int(p.get("tokens", 0))
	return {"ok": true, "reason": "", "tokens": int(p.get("tokens", 0))}
