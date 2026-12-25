class_name TechTree
extends PerkTree
## A direction of the research tree, drawn like the skill tree: PerkTree with
## research projects for skills.

const ICONS := {"service_speed": "boost", "station_price": "price", "supply_discount": "handshake", "storage": "tank", "truck_speed": "truck", "truck_capacity": "barrel",
	"transport_costs": "road", "contract_price": "contract", "extra_trucks": "truckpark", "well_output": "pumpjack", "refinery_capacity": "refinery", "refinery_yield": "fuel",
	"salary_costs": "cash", "staff_xp": "xp", "station_traffic": "car", "running_costs": "service", "build_costs": "build", "offline_hours": "w_night", "city_income": "city",
	"reputation": "star", "demand": "news"}


static func branches(cfg: GameConfig) -> Array:
	return cfg.research_branches


func color() -> Color:
	return Color(GameConfig.find(branches(GameManager.config), branch).get("color", "#8B5CF6"))


func _perks() -> Array:
	var out: Array = []
	for r in GameManager.config.research:
		if r["branch"] == branch:
			out.append({"id": r["id"], "icon": ICONS.get(r["effect"]["stat"], "research"), "name_key": r["name_key"], "requires": r["requires"], "col": int(r["x"]), "row": _row(r)})
	return out


## Depth within the branch: one below the deepest project it needs.
func _row(r: Dictionary) -> int:
	var n := 0
	for q in r["requires"]:
		var d := GameManager.config.get_research(q)
		if d.get("branch", "") == branch:
			n = maxi(n, _row(d) + 1)
	return n


func _is_owned(id: String) -> bool:
	return Research.is_done(GameManager.state, id)


func _is_ready(id: String) -> bool:
	return Research.check_start(GameManager.state, GameManager.config, id) in [Research.R_OK, Research.R_NO_CASH, Research.R_BUSY]
