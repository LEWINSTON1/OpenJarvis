class_name Progression
extends RefCounted
## Business stages (data/progression/stages.json). The next stage opens
## when all its conditions are met and the player pays its cost; stages
## never go back. Features ("stations", ...) are revealed by stage.

const R_OK := ""
const R_MAX := "max_stage"
const R_NOT_READY := "not_ready"
const R_NO_CASH := Economy.R_NO_CASH


## The next stage definition, or {} at the last stage.
static func next_stage(state: GameState, cfg: GameConfig) -> Dictionary:
	return cfg.get_stage(state.stage + 1)


static func has_feature(state: GameState, cfg: GameConfig, feature: String) -> bool:
	for n in range(1, state.stage + 1):
		if feature in cfg.get_stage(n).get("unlocks", []):
			return true
	# Features of 1.0 that open with the player's level alone.
	var f := cfg.get_feature(feature)
	return not f.is_empty() and not f.has("stage") and Player.level(state) >= int(f["level"])


static func check_unlock(state: GameState, cfg: GameConfig) -> String:
	var st := next_stage(state, cfg)
	if st.is_empty():
		return R_MAX
	if not Conditions.all_met(state, st.get("conditions", [])):
		return R_NOT_READY
	if state.cash + Economy.EPS < float(st.get("cost", 0.0)):
		return R_NO_CASH
	return R_OK


## Returns {ok, reason, stage}.
static func unlock_next(state: GameState, cfg: GameConfig) -> Dictionary:
	var reason := check_unlock(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "stage": state.stage}
	Economy.spend(state, float(next_stage(state, cfg).get("cost", 0.0)))
	state.stage += 1
	var reward := stage_reward(cfg, state.stage)
	# After a prestige the stages open again, but pay only the first time.
	if state.stage > int(state.player["best_stage"]):
		Missions.pay_extras(state, reward)
		state.player["best_stage"] = state.stage
	else:
		reward = {}
	return {"ok": true, "reason": R_OK, "stage": state.stage, "reward": reward}


## XP and golden barrels for opening stage n the first time.
static func stage_reward(cfg: GameConfig, n: int) -> Dictionary:
	return cfg.get_stage(n).get("reward", {})


## Clamps a loaded stage to the stages that exist.
static func sanitize(state: GameState, cfg: GameConfig) -> void:
	state.stage = clampi(state.stage, 1, cfg.max_stage())
