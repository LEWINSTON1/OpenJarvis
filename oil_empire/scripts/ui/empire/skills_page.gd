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
	# Points to spend, big and golden.
	var top := GameCard.new("glass", Color("#6B46D6"), 14.0)
	add_child(top)
	var th := UIKit.hbox(top, 14)
	var badge := LevelBadge.new(int(st.player["points"]), 92)
	th.add_child(badge)
	var tt := UIKit.vbox(th, 2)
	tt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UIKit.text(tt, tr("PERK_POINTS").format({"n": int(st.player["points"])}), "SectionLabel")
	UIKit.text(tt, "PERK_HINT", "CaptionLabel")
	chips = {}
	var row := UIKit.hbox(self, 8)
	for b in BRANCHES:
		var pick := UIKit.button(row, "BRANCH_" + b.to_upper(), func() -> void:
			branch = b
			selected = ""
			rebuild(), "GhostButton" if b != branch else {"business": "GoldButton", "production": "AccentButton", "logistics": "TealButton"}[b], 72)
		pick.icon = UIFx.icon({"business": "income", "production": "refinery", "logistics": "truck"}[b])
		pick.expand_icon = true
		pick.add_theme_constant_override("icon_max_width", 40)
		pick.add_theme_font_size_override("font_size", 20)
		pick.autowrap_mode = TextServer.AUTOWRAP_OFF
		pick.clip_text = true
		chips[b] = pick
	if selected.is_empty():
		selected = _suggest()
	tree = PerkTree.new(branch)
	tree.selected = selected
	tree.picked.connect(func(id: String) -> void:
		selected = id
		rebuild())
	# The chosen skill: what it does, what it needs, and the button.
	var p := Perks.get_def(cfg, selected)
	var info := UIKit.vbox(_plate(GameCard.new("paper", tree.color(), 14.0)), 8)
	var h := UIKit.art_head(info, "", tree.color(), p["name_key"], BonusText.text(p["effect"]["stat"], float(p["effect"]["value"])), 104, p["icon"])
	h["caption"].theme_type_variation = "SectionLabel"
	h["caption"].add_theme_color_override("font_color", UITheme.SUCCESS)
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
		func() -> void: GameManager.buy_perk(selected), "BuyButton")
	buy_button.disabled = Perks.check(st, cfg, selected) != Perks.R_OK
	_plate(GameCard.new("glass", Color("#1A2B55"), 10.0)).add_child(tree)


func _plate(card: GameCard) -> GameCard:
	add_child(card)
	return card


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
