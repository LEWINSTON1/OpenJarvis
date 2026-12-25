class_name NumberFormat
extends RefCounted
## Compact, locale-neutral number formatting for idle-game magnitudes.

const SUFFIXES: Array[String] = ["", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc"]


## 999 -> "999", 1234 -> "1,234", 12345 -> "12.3K", 1.5e6 -> "1.50M"
static func compact(value: float, decimals_below_1000: int = 0) -> String:
	if not is_finite(value):
		return "0"
	var sign_text := "-" if value < 0.0 else ""
	var v := absf(value)
	if v < 1000.0:
		return sign_text + _fixed(v, decimals_below_1000)
	if v < 10000.0:
		return sign_text + _grouped(floorf(v))
	var tier := 0
	while v >= 1000.0 and tier < SUFFIXES.size() - 1:
		v /= 1000.0
		tier += 1
	var digits := 2 if v < 10.0 else (1 if v < 100.0 else 0)
	# Rounding may push e.g. 999.95K to "1000K": move to the next tier instead.
	if snappedf(v, pow(10.0, -digits)) >= 1000.0 and tier < SUFFIXES.size() - 1:
		v /= 1000.0
		tier += 1
		digits = 2
	return sign_text + _fixed(v, digits) + SUFFIXES[tier]


static func money(value: float) -> String:
	var v := absf(value) if is_finite(value) else 0.0
	var decimals := 2 if v < 100.0 else 0
	var text := compact(value, decimals)
	return ("-$" + text.substr(1)) if text.begins_with("-") else ("$" + text)


## Money without cents once the value is >= 10 (HUD rates, compact chips).
static func money_short(value: float) -> String:
	var v := absf(value) if is_finite(value) else 0.0
	if v < 10.0:
		return money(value)
	var text := compact(value, 0)
	return ("-$" + text.substr(1)) if text.begins_with("-") else ("$" + text)


static func _fixed(v: float, decimals: int) -> String:
	if decimals <= 0:
		return str(int(roundf(v)))
	return ("%." + str(decimals) + "f") % v


static func _grouped(v: float) -> String:
	var s := str(int(v))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out


## "4 min 05 s" / "1 h 20 min" (localized), for timers.
static func duration(seconds: float) -> String:
	var total := maxi(0, int(ceilf(seconds)))
	if total >= 3600:
		return TranslationServer.translate("UNIT_DURATION_HM").format({"h": total / 3600, "m": (total % 3600) / 60})
	if total < 60:
		return TranslationServer.translate("UNIT_DURATION_S").format({"s": total})
	if total % 60 == 0:
		return TranslationServer.translate("UNIT_DURATION_M").format({"m": total / 60})
	return TranslationServer.translate("UNIT_DURATION_MS").format({"m": total / 60, "s": "%02d" % (total % 60)})
