class_name IconTile
extends Control
## An icon on a rounded, tinted tile with a darker lower edge. The tint
## follows the meaning of the icon, so money, fuel, people and buildings are
## recognized by colour as well.

const TINTS := {
	"cash": "#D5F3DE", "income": "#D5F3DE", "coins": "#D5F3DE", "bank": "#D5F3DE", "upgrade": "#D5F3DE", "report": "#DCEBFF",
	"fuel": "#FFE3BF", "gasoline": "#FFDAD3", "diesel": "#FFEDB8", "tank": "#FFE3BF", "dispenser": "#FFE3BF", "barrel": "#DDE4EE", "pumpjack": "#DDE4EE",
	"xp": "#E8DEFF", "perk": "#E8DEFF", "research": "#E8DEFF", "star": "#FFF0C2", "trophy": "#FFF0C2", "token": "#FFF0C2", "level": "#FFE3BF",
	"gift": "#FFDAD3", "event": "#FFF0C2", "boost": "#DCEBFF", "staff": "#DCEBFF", "worker": "#DCEBFF", "car": "#FFDAD3",
	"cafe": "#F4E0CC", "food": "#F4E0CC", "shop": "#FFDAD3", "wash": "#D8F2FB", "hotel": "#E8DEFF", "ev": "#D5F3DE", "map": "#D5F3DE", "globe": "#D8F2FB",
}
const DEFAULT := "#E9EEF6"

var texture: Texture2D:
	set(v):
		texture = v
		queue_redraw()
var tint := Color(DEFAULT)


func _init(icon_name: String, px: int = 68) -> void:
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_icon(icon_name)


func set_icon(icon_name: String) -> void:
	tint = Color(TINTS.get(icon_name, DEFAULT))
	texture = UIFx.icon(icon_name)


func _draw() -> void:
	var px := minf(size.x, size.y)
	var sb := UITheme._flat(tint, int(px * 0.28))
	sb.border_color = tint.darkened(0.16)
	sb.border_width_bottom = int(maxf(3.0, px * 0.07))
	var at := (size - Vector2(px, px)) * 0.5
	draw_style_box(sb, Rect2(at, Vector2(px, px)))
	if texture:
		var inner := px * 0.7
		draw_texture_rect(texture, Rect2(at + Vector2((px - inner) * 0.5, (px - inner) * 0.5 - px * 0.025), Vector2(inner, inner)), false)
