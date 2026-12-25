class_name ConditionText
extends RefCounted
## Human-readable text for a Conditions entry: "Sales revenue  $1,200 / $4,000".

const MONEY_STATS: Array[String] = ["lifetime_revenue", "lifetime_profit", "station_revenue", "best_capitalization"]


static func label(cond: Dictionary) -> String:
	match str(cond.get("type", "")):
		"stat":
			return TranslationServer.translate("COND_STAT_" + str(cond["stat"]).to_upper())
		"upgrade_level":
			var def := GameManager.config.get_upgrade(str(cond["upgrade"]))
			return TranslationServer.translate("COND_UPGRADE").format({"name": TranslationServer.translate(def.get("name_key", ""))})
		"stage":
			return TranslationServer.translate("COND_STAGE")
		"stations_owned":
			return TranslationServer.translate("COND_STATIONS")
		"level":
			return TranslationServer.translate("COND_LEVEL")
		"enterprises":
			return TranslationServer.translate("PSTAT_ENTERPRISES")
	return ""


static func value(cond: Dictionary, v: float) -> String:
	if cond.get("type") == "stat" and MONEY_STATS.has(str(cond.get("stat", ""))):
		return NumberFormat.money_short(v)
	return NumberFormat.compact(floorf(v))


static func progress_text(state: GameState, cond: Dictionary) -> String:
	var t := Conditions.target(cond)
	return "%s / %s" % [value(cond, minf(Conditions.progress(state, cond), t)), value(cond, t)]
