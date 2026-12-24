class_name StrategySheet
extends Sheet
## The strategy of the whole company: four ways to run it, one at a time.

var buttons: Dictionary = {}
var _page: StrategyPage


class StrategyPage:
	extends LiveBox
	var sheet: StrategySheet

	func build() -> void:
		sheet.fill(self)


func _init() -> void:
	super("STRATEGY_TITLE", "company", UITheme.VIOLET)
	UIKit.text(body, "STRATEGY_HINT", "CaptionLabel")
	_page = StrategyPage.new(12)
	_page.sheet = self
	_page.rebuild_on = ["strategy"]
	body.add_child(_page)


func fill(box: LiveBox) -> void:
	var cfg: GameConfig = GameManager.config
	buttons.clear()
	for s in Corporation.strategies(cfg):
		var id: String = s["id"]
		var now := Corporation.strategy(GameManager.state) == id
		var card := GameCard.new("glass" if now else "paper", UITheme.GREEN.darkened(0.25) if now else Color(IconTile.TINTS.get(s["icon"], "#3B4FC4")), 14.0)
		box.add_child(card)
		var col := UIKit.vbox(card, 8)
		UIKit.head(col, s["icon"], "STRATEGY_" + id.to_upper(), tr("STRATEGY_%s_DESC" % id.to_upper()), 72)
		if not s["mods"].is_empty():
			UIKit.text(col, BonusText.list(s["mods"]), "")
		var b := UIKit.button(col, "", func() -> void: GameManager.set_strategy(id), "BuyButton", 70)
		buttons[id] = b
		box.live(func() -> void:
			var wait := Corporation.wait_left(GameManager.state, cfg)
			b.disabled = now or Corporation.check_strategy(GameManager.state, cfg, id) != Corporation.R_OK
			b.text = tr("STRATEGY_NOW") if now else (tr("STRATEGY_WAIT").format({"time": NumberFormat.duration(wait)}) if wait > 0.0 else tr("STRATEGY_CHOOSE")))
