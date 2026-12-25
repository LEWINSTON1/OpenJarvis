class_name GameCard
extends PanelContainer
## The panel every card is made of. `look`: "paper" (cream with a coloured
## edge), "glass" (dark, coloured) or "tint" (bright colour). It also sets
## the label colours that can be read on it.

var accent := Color.TRANSPARENT
var _look := "paper"


func _init(look: String = "paper", color: Color = Color.TRANSPARENT, margin: float = 18.0) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style(look, color, margin)


func style(look: String, color: Color = Color.TRANSPARENT, margin: float = 18.0) -> void:
	_look = look
	accent = color if color.a > 0.0 else UITheme.accent()
	var sb: StyleBox
	match look:
		"glass":
			sb = UISkin.glass(color if color.a > 0.0 else UITheme.NAVY, margin)
		"tint":
			sb = UISkin.tint(accent, margin)
		_:
			sb = UISkin.paper(accent, margin)
	add_theme_stylebox_override("panel", sb)
	theme = UITheme.paper_labels() if look == "paper" else UITheme.dark_labels()


## True when text on it must be dark.
func is_light() -> bool:
	return _look == "paper"
