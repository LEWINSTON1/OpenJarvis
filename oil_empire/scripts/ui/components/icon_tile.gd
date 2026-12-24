class_name IconTile
extends Control
## An icon on a coloured medallion with a gloss and a darker lower edge. The
## colour follows the meaning of the icon, so money, fuel, people and
## buildings are recognized by colour as well.

const TINTS := {
	"cash": "#1E9E58", "income": "#1E9E58", "coins": "#1E9E58", "bank": "#1E9E58", "upgrade": "#1E9E58", "report": "#2F6FD1", "price": "#1E8F86",
	"fuel": "#D9601A", "gasoline": "#C93A3A", "diesel": "#C98A12", "tank": "#D9601A", "dispenser": "#2F6FD1", "barrel": "#D98A1A", "pumpjack": "#C77A1C",
	"xp": "#6B46D6", "perk": "#6B46D6", "research": "#6B46D6", "star": "#7A4BD0", "trophy": "#B5492F", "token": "#6B46D6", "level": "#2F6FD1",
	"gift": "#7A4BD0", "event": "#3B4FC4", "boost": "#3B4FC4", "staff": "#2A7FB8", "worker": "#2A7FB8", "car": "#2A7FB8",
	"cafe": "#8A5230", "food": "#8A5230", "shop": "#2A9D8F", "wash": "#38A7D8", "hotel": "#7A4BD0", "ev": "#2F6FD1", "map": "#2A7FB8", "globe": "#3B4FC4",
	"rest": "#2F9E58", "office": "#2F6FD1", "restaurant": "#A83A4A", "dispatch": "#1E8F86", "warehouse": "#B9702A", "tankfarm": "#C9661C", "terminal": "#3F4FA8",
	"missions": "#C73E72", "calendar": "#C73E72", "industry": "#D98A1A", "refinery": "#4C5FB8", "truck": "#1E8F86", "company": "#D98A1A",
}
const DEFAULT := "#3F64A8"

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
	var at := (size - Vector2(px, px)) * 0.5
	draw_style_box(UISkin.box(tint.lightened(0.22), tint.darkened(0.06), {"radius": roundf(px * 0.28), "lip": maxf(3.0, roundf(px * 0.06)),
		"rim": tint.lightened(0.42), "rim_w": 2.0, "gloss": 0.22, "lip_color": tint.darkened(0.45)}), Rect2(at, Vector2(px, px)))
	if texture:
		var inner := px * 0.84
		draw_texture_rect(texture, Rect2(at + Vector2((px - inner) * 0.5, (px - inner) * 0.5 - px * 0.03), Vector2(inner, inner)), false)
