class_name SkillsPage
extends LiveBox
## Company › Skills: development points and the three branches of the tree.

const BRANCHES: Array[String] = ["business", "production", "logistics"]
var branch := "business"
var selected := ""
var tree: PerkTree
var buy_button: Button
var chips: Dictionary = {}


func _init() -> void:
	super(12)
	rebuild_on = ["perk"]


func build() -> void:
	var cfg: GameConfig = GameManager.config
	var st: GameState = GameManager.state
	var top := UIKit.card(self, "", 4)
	UIKit.text(top, tr("PERK_POINTS").format({"n": int(st.player["points"])}), "SectionLabel")
	UIKit.text(top, "PERK_HINT", "CaptionLabel")
	chips = UIKit.chips(self, BRANCHES.map(func(b: String) -> Array: return [b, "BRANCH_" + b.to_upper()]), branch, func(id: String) -> void:
		branch = id
		selected = ""
		rebuild())
	if selected.is_empty():
		selected = _suggest()
	var col := UIKit.card(self)
	tree = PerkTree.new(branch)
	tree.selected = selected
	tree.picked.connect(func(id: String) -> void:
		selected = id
		rebuild())
	# The chosen skill: what it does, what it needs, and the button.
	var p := Perks.get_def(cfg, selected)
	var info := UIKit.card(self, "CardAlt", 6)
	move_child(info.get_parent(), col.get_parent().get_index())
	UIKit.head(info, p["icon"], p["name_key"], BonusText.text(p["effect"]["stat"], float(p["effect"]["value"])), 52)["caption"] \
		.add_theme_color_override("font_color", UITheme.PRIMARY)
	var needs: Array[String] = []
	for q in p["requires"]:
		if not Perks.owned(st, q):
			needs.append(tr(Perks.get_def(cfg, q)["name_key"]))
	if Player.level(st) < int(p["level"]):
		needs.append(tr("LOCK_LEVEL_SHORT").format({"n": int(p["level"])}))
	if not needs.is_empty():
		UIKit.text(info, tr("PERK_NEEDS").format({"names": ", ".join(needs)}), "WarningLabel")
	var owned := Perks.owned(st, selected)
	buy_button = UIKit.button(info, tr("PERK_OWNED") if owned else tr("PERK_COST").format({"n": int(p["cost"])}) + " · " + tr("PERK_BUY").get_slice(" · ", 0),
		func() -> void: GameManager.buy_perk(selected))
	buy_button.disabled = Perks.check(st, cfg, selected) != Perks.R_OK
	col.add_child(tree)


## The first skill of the branch that can be learned now, else the first
## one not owned yet.
func _suggest() -> String:
	var best := ""
	for p in Perks.all(GameManager.config):
		if p["branch"] != branch:
			continue
		if Perks.check(GameManager.state, GameManager.config, p["id"]) == Perks.R_OK:
			return p["id"]
		if best.is_empty() and not Perks.owned(GameManager.state, p["id"]):
			best = p["id"]
	if best.is_empty():
		best = Perks.all(GameManager.config).filter(func(p: Dictionary) -> bool: return p["branch"] == branch)[0]["id"]
	return best
