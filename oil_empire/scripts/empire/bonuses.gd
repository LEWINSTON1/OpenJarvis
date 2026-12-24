class_name Bonuses
extends RefCounted
## The one place where every percentage bonus of the game is added up:
## research and Legacy, level, perks, staff, long-term goals, reputation,
## city objects, day time and weather, events, prices. The result goes into
## GameConfig.mods, which all rule modules read through mod(stat).
##
## Bonuses of one stat are summed; "demand" (how many customers come) is
## multiplied, so a price cut and a storm do not simply cancel out.

static func add(out: Dictionary, stat: String, value: float) -> void:
	if stat == "demand":
		out[stat] = (1.0 + float(out.get(stat, 0.0))) * (1.0 + value) - 1.0
	else:
		out[stat] = float(out.get(stat, 0.0)) + value


static func merge(out: Dictionary, more: Dictionary) -> void:
	for k in more:
		add(out, k, float(more[k]))


## Modifiers now, or (seconds > 0) their average over the time ahead, which
## is what offline credit uses. Running events are left out of an average:
## they end soon after the game closes.
static func collect(state: GameState, cfg: GameConfig, seconds: float = 0.0) -> Dictionary:
	var out := Research.modifiers(state, cfg)
	if not cfg.empire.is_empty():
		merge(out, Player.modifiers(state, cfg))
		merge(out, Perks.modifiers(state, cfg))
		merge(out, Personnel.modifiers(state, cfg))
		merge(out, goal_modifiers(state, cfg))
		merge(out, Brand.modifiers(state, cfg))
		merge(out, Cities.modifiers(state, cfg))
		merge(out, Cafe.modifiers(state, cfg))
		merge(out, Sites.modifiers(state, cfg))
		merge(out, Companies.modifiers(state))
		merge(out, Corporation.modifiers(state, cfg))
		if seconds > 0.0:
			merge(out, Clockwork.average_modifiers(state, cfg, seconds))
		else:
			merge(out, Clockwork.modifiers(state, cfg))
			merge(out, Events.modifiers(state, cfg))
			merge(out, Boosts.modifiers(state, cfg))
			merge(out, LiveEvents.modifiers(cfg, state.last_active_unix))
	merge(out, Market.average_modifiers(state, cfg, seconds) if seconds > 0.0 else Market.modifiers(state, cfg))
	return out


## Permanent bonuses of collected long-term goals (reward.bonus).
static func goal_modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for a in cfg.achievements:
		var b: Variant = a.get("reward", {}).get("bonus")
		if b is Dictionary and state.claimed_missions.has(a["id"]):
			add(out, b["stat"], float(b["value"]))
	return out
