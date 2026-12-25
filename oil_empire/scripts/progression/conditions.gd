class_name Conditions
extends RefCounted
## Condition evaluation shared by missions, achievements and stage unlocks.
## A condition is {type, target, ...}:
##   stat            state.stat(stat) >= target
##   upgrade_level   garage upgrade level >= target
##   stage           business stage >= target
##   stations_owned  number of owned stations >= target
##   level           player level >= target
##   enterprises     enterprises of every kind >= target
## Progress is always read from the state, never counted separately.


static func progress(state: GameState, cond: Dictionary) -> float:
	match str(cond.get("type", "")):
		"stat":
			var key := str(cond.get("stat", ""))
			# Stage requirements ("run": true) count from the last prestige.
			if cond.get("run", false):
				return maxf(0.0, state.stat(key) - float(state.run_start.get(key, 0.0)))
			return state.stat(key)
		"upgrade_level":
			return float(Upgrades.level(state, str(cond.get("upgrade", ""))))
		"stage":
			return float(state.stage)
		"stations_owned":
			return float(state.stations.size())
		"level":
			return float(Player.level(state))
		"enterprises":
			return float(Business.enterprise_count(state))
	return 0.0


static func target(cond: Dictionary) -> float:
	return float(cond.get("target", 0.0))


static func is_met(state: GameState, cond: Dictionary) -> bool:
	return progress(state, cond) >= target(cond) - Economy.EPS


static func all_met(state: GameState, conds: Array) -> bool:
	for c in conds:
		if not is_met(state, c):
			return false
	return true
