class_name UIKit
extends RefCounted
## Small layout builders shared by the 1.0 screens, so every page has the
## same cards, rows, chips and buttons.

## A card with a column inside; returns the column (its parent is the card).
static func card(parent: Node, variation: String = "", separation: int = 10) -> VBoxContainer:
	var c := PanelContainer.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not variation.is_empty():
		c.theme_type_variation = variation
	parent.add_child(c)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", separation)
	c.add_child(col)
	return col


static func hbox(parent: Node, separation: int = 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	parent.add_child(h)
	return h


static func vbox(parent: Node, separation: int = 4) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", separation)
	parent.add_child(v)
	return v


static func text(parent: Node, t: String, variation: String = "", wrap: bool = true) -> Label:
	var l := UIFx.label(t, variation, wrap)
	if wrap:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l


## A button whose long text wraps instead of widening the screen.
static func button(parent: Node, t: String, action: Callable, variation: String = "AccentButton", height: float = 76.0) -> Button:
	var b := UIFx.button(t, variation)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, height)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


## A button of fixed width at the end of a row.
static func side_button(parent: Node, t: String, action: Callable, variation: String = "AccentButton", width: float = 176.0) -> Button:
	var b := button(parent, t, action, variation, 80.0)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size.x = width
	b.add_theme_font_size_override("font_size", UITheme.FS_BODY - 2)
	return b


## Label on the left, value on the right; returns the value label.
static func stat_row(parent: Node, name_text: String, value: String = "") -> Label:
	var h := hbox(parent)
	text(h, name_text, "CaptionLabel")
	var v := UIFx.label(value, "SectionLabel")
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(v)
	return v


static func bar(parent: Node, height: float = 10.0) -> ProgressBar:
	var p := ProgressBar.new()
	p.custom_minimum_size = Vector2(0, height)
	p.show_percentage = false
	p.max_value = 1.0
	p.step = 0.0
	parent.add_child(p)
	return p


## Icon, title and caption at the top of a card; returns {row, title, caption, texts}.
static func head(parent: Node, icon: String, title: String, caption: String = "", px: int = 56) -> Dictionary:
	var h := hbox(parent, 14)
	var pic := UIFx.icon_tile(icon, px + 12)
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(pic)
	var texts := vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := text(texts, title, "SectionLabel")
	var c := text(texts, caption, "CaptionLabel")
	c.visible = not caption.is_empty()
	return {"row": h, "title": t, "caption": c, "texts": texts, "icon": pic}


## Wrapping row of choice chips. options: [[id, text], ...]; on_pick(id).
static func chips(parent: Node, options: Array, current: Variant, on_pick: Callable, columns: int = 0) -> Dictionary:
	var flow: Container = HFlowContainer.new() if columns == 0 else GridContainer.new()
	if columns > 0:
		(flow as GridContainer).columns = columns
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(flow)
	var out := {}
	for o in options:
		var b := UIFx.button(str(o[1]), "ChipActive" if o[0] == current else "Chip")
		b.custom_minimum_size = Vector2(0, 58)
		b.pressed.connect(func() -> void: on_pick.call(o[0]))
		if columns > 0:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_child(b)
		out[o[0]] = b
	return out


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func tr_key(key: String) -> String:
	return TranslationServer.translate(key)


## "+$120" / "-$30" per minute amounts are money with a sign colour.
static func money_label(l: Label, v: float, key: String = "") -> void:
	l.text = NumberFormat.money_short(v) if key.is_empty() else tr_key(key).format({"value": NumberFormat.money_short(v)})
	l.add_theme_color_override("font_color", UITheme.SUCCESS if v >= 0.0 else UITheme.DANGER)


static func pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)
