class_name OfflineText
extends RefCounted
## Text of the "while you were away" window.

static func _t(key: String) -> String:
	return UIKit.tr_key(key)


static func body(r: Dictionary) -> String:
	var minutes := int(float(r["seconds"]) / 60.0)
	var duration := _t("OFFLINE_DURATION").format({"h": minutes / 60, "m": minutes % 60})
	var business: bool = Business.enterprise_count(GameManager.state, GameManager.config) > 1
	var out := _t("OFFLINE_BODY_BUSINESS" if business else "OFFLINE_BODY").format({"time": duration})
	if r.get("capped", false):
		out += "\n" + _t("OFFLINE_CAPPED").format({"h": int(OfflineProgress.max_seconds(GameManager.config) / 3600.0)})
	var problems: Array = r.get("problems", [])
	if float(r["liters_sold"]) <= 0.0 and float(r["revenue"]) <= 0.0:
		out += "\n" + _t("OFFLINE_TANK_EMPTY")
	elif not problems.is_empty():
		out += "\n" + _t("OFF_PROBLEMS") + ":"
		for p in problems:
			out += "\n• " + _t(p)
	else:
		out += "\n" + _t("OFF_NO_PROBLEMS")
	for e in r.get("events", []):
		out += "\n• " + _t("OFF_EVENT_ROW").format({"name": _t(EventCard.title_of(e["id"])).format({"who": _t("CORP_STAFF")}), "cash": ("+" if float(e["cash"]) >= 0.0 else "") + NumberFormat.money(e["cash"])})
	var news: Array = r.get("news", [])
	if not news.is_empty():
		out += "\n" + _t("OFF_NEWS") + ": " + MarketPage.news_text(news[-1])
	return out


static func rows(r: Dictionary) -> Array:
	var out: Array = [
		[_t("OFFLINE_SOLD"), _t("UNIT_LITERS").format({"value": NumberFormat.compact(r["liters_sold"])})],
		[_t("OFFLINE_REVENUE"), NumberFormat.money(r["revenue"])],
	]
	var oil := float(r.get("industry_revenue", 0.0))
	for part in [["OFFLINE_OIL_REVENUE", oil], ["OFF_CAFE", r.get("cafe_revenue", 0.0)], ["OFF_SITES", r.get("site_revenue", 0.0)],
			["OFF_CITIES", r.get("city_revenue", 0.0)], ["OFF_DIVIDENDS", r.get("dividends", 0.0)]]:
		if float(part[1]) > 0.0:
			out.append([_t(part[0]), NumberFormat.money(part[1])])
	for part in [["OFFLINE_FUEL_COST", r["fuel_cost"]], ["OFFLINE_WAGES", r["wages"]], ["OFF_SALARIES", r.get("salaries", 0.0)], ["OFFLINE_OPERATING", r.get("operating_costs", 0.0)]]:
		if float(part[1]) > 0.0:
			out.append([_t(part[0]), "-" + NumberFormat.money(part[1])])
	for part in [["OFF_DELIVERIES", r.get("deliveries", 0)], ["OFF_CONTRACTS", r.get("contracts", 0)]]:
		if int(part[1]) > 0:
			out.append([_t(part[0]), str(int(part[1]))])
	out.append([_t("OFF_ENTERPRISES"), str(Business.enterprise_count(GameManager.state, GameManager.config))])
	out.append([_t("OFFLINE_NET"), NumberFormat.money(r["net_cash"])])
	return out
