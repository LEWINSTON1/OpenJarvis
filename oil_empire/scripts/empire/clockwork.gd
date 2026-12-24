class_name Clockwork
extends RefCounted
## Time of day, seasons and weather (world.json). All of it is a function of
## the world clock state.world.t, so a saved game continues with the same
## sky and offline time averages the same weather. The first day is sunny
## and has no effect on the economy.

static func empty() -> Dictionary:
	return {"t": 0.0, "speed": 1, "events": Events.empty()}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if raw is Dictionary:
		out["t"] = SafeParse.num(raw.get("t"), 0.0, 0.0)
		out["speed"] = clampi(int(SafeParse.num(raw.get("speed"), 1.0)), 0, 2)
		out["events"] = Events.parse(raw.get("events"))
	return out


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("world")


static func speed(state: GameState, cfg: GameConfig) -> float:
	var s: Array = data(cfg).get("speeds", [1.0])
	return float(s[clampi(int(state.world.get("speed", 1)), 0, s.size() - 1)])


static func now(state: GameState) -> float:
	return float(state.world.get("t", 0.0))


static func day(cfg: GameConfig, t: float) -> int:
	return int(t / float(data(cfg)["day_s"]))


## 0..1 through the day; 0 = morning begins (6:00).
static func day_phase(cfg: GameConfig, t: float) -> float:
	return fposmod(t / float(data(cfg)["day_s"]), 1.0)


## Clock shown to the player, "14:20".
static func time_text(cfg: GameConfig, t: float) -> String:
	var minutes := int(day_phase(cfg, t) * 1440.0 + 360.0) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60 / 10 * 10]


static func part_at(cfg: GameConfig, t: float) -> Dictionary:
	var parts: Array = data(cfg)["parts"]
	return parts[mini(int(day_phase(cfg, t) * parts.size()), parts.size() - 1)]


## The second half of the clock: evening and night.
static func is_evening(cfg: GameConfig, t: float) -> bool:
	return not cfg.empire.is_empty() and day_phase(cfg, t) >= 0.5


static func season_at(cfg: GameConfig, t: float) -> Dictionary:
	var list: Array = data(cfg)["seasons"]
	return list[(day(cfg, t) / int(data(cfg)["season_days"])) % list.size()]


static func weather_at(cfg: GameConfig, t: float) -> Dictionary:
	var list: Array = data(cfg)["weather"]
	if day(cfg, t) == 0:
		return list[0]
	var table: Dictionary = season_at(cfg, t)["table"]
	var total := 0.0
	for id in table:
		total += float(table[id])
	var k := int(t / float(data(cfg)["weather_s"]))
	var pick := (Market.noise(977, k) * 0.5 + 0.5) * total
	for w in list:
		pick -= float(table.get(w["id"], 0.0))
		if pick <= 0.0 and table.has(w["id"]):
			return w
	return list[0]


static func modifiers_at(cfg: GameConfig, t: float) -> Dictionary:
	var out := {}
	if day(cfg, t) == 0:
		return out
	Bonuses.merge(out, part_at(cfg, t)["mods"])
	Bonuses.merge(out, weather_at(cfg, t)["mods"])
	return out


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	return {} if data(cfg).is_empty() else modifiers_at(cfg, now(state))


## Time-weighted average over the next `seconds` of play.
static func average_modifiers(state: GameState, cfg: GameConfig, seconds: float) -> Dictionary:
	if data(cfg).is_empty() or seconds <= 0.0:
		return modifiers(state, cfg)
	var t := now(state)
	var end := t + seconds * speed(state, cfg)
	var out := {}
	while t < end - Economy.EPS:
		var next := minf(end, _next_change(cfg, t))
		var m := modifiers_at(cfg, t)
		for k in m:
			out[k] = float(out.get(k, 0.0)) + float(m[k]) * (next - t)
		t = next
	for k in out:
		out[k] = float(out[k]) / (seconds * speed(state, cfg))
	return out


## The next moment the part of the day or the weather can change.
static func _next_change(cfg: GameConfig, t: float) -> float:
	var part: float = float(data(cfg)["day_s"]) / data(cfg)["parts"].size()
	var w := float(data(cfg)["weather_s"])
	return minf((floorf(t / part + 0.0001) + 1.0) * part, (floorf(t / w + 0.0001) + 1.0) * w)


## Moves the clock. Returns true when day part or weather changed.
static func advance(state: GameState, cfg: GameConfig, dt: float) -> bool:
	if data(cfg).is_empty() or dt <= 0.0:
		return false
	var before := now(state)
	state.world["t"] = before + dt * speed(state, cfg)
	return now(state) >= _next_change(cfg, before)
