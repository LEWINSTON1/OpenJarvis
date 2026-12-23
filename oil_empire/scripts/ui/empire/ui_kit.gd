class_name UIKit
extends RefCounted
## Small layout builders shared by the 1.0 screens, so every page has the
## same cards, rows, chips and buttons.

## A card with a column inside (`variation`: "", "CardAlt", "glass", "tint"); returns the column (its parent is the card).
static func card(parent: Node, variation: String = "", separation: int = 10) -> VBoxContainer:
	var c := GameCard.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if variation == "CardAlt":
		c.remove_theme_stylebox_override("panel")
		c.theme_type_variation = variation
	elif not variation.is_empty():
		c.style(variation)
	parent.add_child(c)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", separation)
	c.add_child(col)
	return col


## A window in the middle of the dimmed screen with a coloured title plate on
## its upper edge. Returns {col, title, card, plate}.
static func modal(owner: Control, title: String, icon: String = "", color: Color = Color.TRANSPARENT, width: float = 620.0) -> Dictionary:
	owner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	owner.mouse_filter = Control.MOUSE_FILTER_STOP
	owner.add_to_group(TouchScroll.MODAL_GROUP)
	var c := color if color.a > 0.0 else Color("#2F6FD1")
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	owner.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	owner.add_child(center)
	var stack := vbox(center, -26)
	stack.custom_minimum_size.x = width
	var plate := GameCard.new("tint", c, 10.0)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	plate.custom_minimum_size.x = width - 70.0
	plate.z_index = 1
	stack.add_child(plate)
	var h := hbox(plate, 10)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	if not icon.is_empty():
		var pic := UIFx.icon_rect(icon, 66)
		h.add_child(pic)
	var t := text(h, title, "TitleLabel")
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 32)
	t.add_theme_color_override("font_outline_color", c.darkened(0.55))
	t.add_theme_constant_override("outline_size", 10)
	var body := GameCard.new("paper", c, 24.0)
	var sb := UISkin.own(body.get_theme_stylebox("panel"))
	sb.content_margin_top = 50
	body.add_theme_stylebox_override("panel", sb)
	stack.add_child(body)
	return {"col": vbox(body, 16), "title": t, "card": stack, "plate": plate}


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


static func bar(parent: Node, height: float = 14.0) -> ProgressBar:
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


## Like head(), with a picture of the thing itself instead of an icon;
## returns {row, title, caption, texts, art}.
static func art_head(parent: Node, art: String, color: Color, title: String, caption: String = "", px: float = 124.0, icon: String = "") -> Dictionary:
	var h := hbox(parent, 14)
	var pic := ArtPanel.new(art, px, color, icon)
	h.add_child(pic)
	var texts := vbox(h, 3)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := text(texts, title, "SectionLabel")
	var c := text(texts, caption, "CaptionLabel")
	c.visible = not caption.is_empty()
	return {"row": h, "title": t, "caption": c, "texts": texts, "art": pic}


## A ribbon above a group of cards: icon, name, and a line to the edge.
static func section(parent: Node, title: String, icon: String = "", color: Color = Color.TRANSPARENT) -> Label:
	var c := color if color.a > 0.0 else UITheme.accent()
	var ribbon := GameCard.new("tint", c, 5.0)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(ribbon)
	var h := hbox(ribbon, 8)
	if not icon.is_empty():
		h.add_child(UIFx.icon_rect(icon, 44))
	var l := UIFx.label(title, "SectionLabel")
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.add_theme_color_override("font_outline_color", c.darkened(0.55))
	l.add_theme_constant_override("outline_size", 8)
	h.add_child(l)
	var tail := Control.new()
	tail.custom_minimum_size.x = 8
	h.add_child(tail)
	return l


static func grid(parent: Node, columns: int = 2, gap: int = 10) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", gap)
	g.add_theme_constant_override("v_separation", gap)
	parent.add_child(g)
	return g


## A plaque: big icon, a number and what it is; returns the number's label.
static func plaque(parent: Node, icon: String, name_text: String, value: String, color: Color, px: float = 52.0) -> Label:
	var p := GameCard.new("glass", color, 9.0)
	parent.add_child(p)
	var h := hbox(p, 8)
	h.add_child(UIFx.icon_rect(icon, int(px)))
	var t := vbox(h, -3)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := text(t, value, "SectionLabel", false)
	v.clip_text = true
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var n := text(t, name_text, "CaptionLabel")
	n.add_theme_font_size_override("font_size", 17)
	n.add_theme_constant_override("line_spacing", -3)
	return v


## A row of round picture tabs. options: [[id, icon, text, color], ...].
static func tabs(parent: Node, options: Array, current: Variant, on_pick: Callable) -> Dictionary:
	var plate := GameCard.new("glass", UITheme.NAVY, 4.0)
	parent.add_child(plate)
	var h := hbox(plate, 0)
	var out := {}
	for o in options:
		var b := NavTab.new(o[2], o[1], o[3])
		b.active = o[0] == current
		b.pressed.connect(func() -> void: on_pick.call(o[0]))
		h.add_child(b)
		out[o[0]] = b
	return out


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
