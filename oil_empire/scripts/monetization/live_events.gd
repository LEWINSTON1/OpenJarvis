class_name LiveEvents
extends RefCounted
## Seasonal events by calendar date (data/monetization/live_events.json).


static func is_on(e: Dictionary, month: int, day: int) -> bool:
	if not bool(e.get("enabled", false)):
		return false
	var at := month * 100 + day
	var a := _md(e["from"])
	var b := _md(e["to"])
	return (at >= a and at <= b) if a <= b else (at >= a or at <= b)


static func _md(text: String) -> int:
	var p := text.split("-")
	return int(p[0]) * 100 + int(p[1])


static func modifiers(cfg: GameConfig, unix: int) -> Dictionary:
	var out := {}
	var d := Time.get_datetime_dict_from_unix_time(unix)
	for e in cfg.monetization.get("events", []):
		if is_on(e, d["month"], d["day"]):
			for stat in e.get("mods", {}):
				Bonuses.add(out, stat, float(e["mods"][stat]))
	return out
