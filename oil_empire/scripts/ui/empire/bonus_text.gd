class_name BonusText
extends RefCounted
## Text of one percentage bonus, e.g. "+3% to sales prices". Stats that cut
## costs are stored as positive savings and shown with a minus.

const COST_STATS: Array[String] = ["running_costs", "production_costs", "transport_costs", "salary_costs", "build_costs", "supply_discount"]


static func text(stat: String, value: float) -> String:
	return UIKit.tr_key("BONUS_" + stat.to_upper()).format({"v": amount(stat, value)})


static func amount(stat: String, value: float) -> String:
	var v := -value if stat in COST_STATS else value
	if stat in ["offline_hours", "extra_trucks"]:
		return "%+d" % roundi(v)
	var p := v * 100.0
	return ("%+.1f%%" if absf(p - roundf(p)) > 0.05 else "%+.0f%%") % p


## All bonuses of a dictionary {stat: value}, joined.
static func list(mods: Dictionary) -> String:
	var out: Array[String] = []
	for k in mods:
		out.append(text(k, float(mods[k])))
	return " · ".join(out)
