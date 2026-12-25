class_name LockInfo
extends RefCounted
## Everything the player is told about a feature that is not open yet: what
## it will be, the level it needs and how far that is.

static func is_open(id: String) -> bool:
	return Progression.has_feature(GameManager.state, GameManager.config, id)


## Lines under the feature's name, e.g. "Required: level 12".
static func lines(id: String) -> Array[String]:
	var cfg: GameConfig = GameManager.config
	var f := cfg.get_feature(id)
	var need := int(f.get("level", 1))
	var now := Player.level(GameManager.state)
	var out: Array[String] = [UIKit.tr_key("LOCK_NEED").format({"n": need}), UIKit.tr_key("LOCK_NOW").format({"n": now})]
	if now < need:
		out.append(UIKit.tr_key("LOCK_LEFT").format({"n": need - now}))
	if f.has("stage") and GameManager.state.stage < int(f["stage"]):
		var n := int(f["stage"])
		out.append(UIKit.tr_key("LOCK_STAGE").format({"n": n, "name": UIKit.tr_key(cfg.get_stage(n).get("name_key", ""))}))
	return out


## 0..1 progress towards the level (0.99 when only the stage is missing).
static func progress(id: String) -> float:
	var need := int(GameManager.config.get_feature(id).get("level", 1))
	var cfg: GameConfig = GameManager.config
	return clampf(Player.xp(GameManager.state, cfg) / maxf(1.0, Player.xp_for(cfg, need)), 0.0, 0.99 if not is_open(id) else 1.0)


## A card for a locked feature with icon, description and progress.
static func card(parent: Node, id: String) -> VBoxContainer:
	var f: Dictionary = GameManager.config.get_feature(id)
	var card_ := GameCard.new("glass", Color("#46597C"), 13.0)
	parent.add_child(card_)
	var col := UIKit.vbox(card_, 8)
	var h := UIKit.art_head(col, UIFx.art_for(f["icon"]), UITheme.SKY, f["name_key"], UIKit.tr_key(f["desc_key"]), 124, f["icon"])
	h["art"].set_state("", true)
	UIKit.text(col, " · ".join(lines(id)), "CaptionLabel").add_theme_color_override("font_color", UITheme.GOLD)
	var bar := UIKit.bar(col, 20)
	bar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.GOLD))
	bar.value = progress(id)
	return col


## Dialog shown when a locked tab or feature is tapped.
static func dialog(id: String) -> InfoDialog:
	var f: Dictionary = GameManager.config.get_feature(id)
	return InfoDialog.new(UIKit.tr_key(f["name_key"]),
		UIKit.tr_key("LOCK_TITLE") + ".\n" + UIKit.tr_key(f["desc_key"]) + "\n\n" + "\n".join(lines(id)), [])
