class_name Backdrop
extends Control
## The ground of every screen: a deep gradient in the colour of the section,
## a glow from above and a faint pattern of drops, gears and barrels.

static var _pattern: Texture2D
var section := "home"
var _top := Color.BLACK
var _bottom := Color.BLACK
var _glow := Color.BLACK
var _tween: Tween


func _init(id: String = "home") -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	clip_contents = true
	_apply(id)


func _apply(id: String) -> void:
	section = id
	var c: Array = UITheme.SECTION.get(id, UITheme.SECTION["home"])
	_glow = c[0]
	_top = c[1]
	_bottom = c[2]
	queue_redraw()


## Changes the colours smoothly.
func show_section(id: String) -> void:
	if id == section:
		return
	var from := [_glow, _top, _bottom]
	_apply(id)
	if not is_visible_in_tree():
		return
	var to := [_glow, _top, _bottom]
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(func(k: float) -> void:
		_glow = from[0].lerp(to[0], k)
		_top = from[1].lerp(to[1], k)
		_bottom = from[2].lerp(to[2], k)
		queue_redraw(), 0.0, 1.0, 0.25)


static func pattern() -> Texture2D:
	if _pattern == null:
		var s := '<svg xmlns="http://www.w3.org/2000/svg" width="220" height="220"><g fill="#fff">'
		s += '<path d="M46 18c11 15 19 23 19 34a19 19 0 0 1-38 0c0-11 8-19 19-34z"/>'
		s += '<path d="M150 34h12l3 9 9 4 8-4 8 8-4 8 4 9 9 3v12l-9 3-4 9 4 8-8 8-8-4-9 4-3 9h-12l-3-9-9-4-8 4-8-8 4-8-4-9-9-3V71l9-3 4-9-4-8 8-8 8 4 9-4zM156 62a15 15 0 1 0 .1 0z" fill-rule="evenodd"/>'
		s += '<path d="M24 132h48a6 6 0 0 1 6 6v5H18v-5a6 6 0 0 1 6-6zM21 148h54v20H21zM18 173h60v5a6 6 0 0 1-6 6H24a6 6 0 0 1-6-6z"/>'
		s += '<path d="M158 140l8 17 19 2-14 13 4 19-17-10-17 10 4-19-14-13 19-2z"/></g></svg>'
		var im := Image.new()
		im.load_svg_from_string(s)
		_pattern = ImageTexture.create_from_image(im)
	return _pattern


func _draw() -> void:
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]), PackedColorArray([_top, _top, _bottom, _bottom]))
	draw_texture_rect(pattern(), Rect2(Vector2.ZERO, size), true, Color(1, 1, 1, 0.045))
	# Light from above.
	var c := Vector2(size.x * 0.5, 0)
	var pts := PackedVector2Array([c])
	var cols := PackedColorArray([Color(_glow.lightened(0.2), 0.34)])
	for i in 25:
		var a := PI * i / 24.0
		pts.append(c + Vector2(cos(a) * size.x * 0.95, sin(a) * minf(size.y * 0.62, 760.0)))
		cols.append(Color(_glow, 0.0))
	for i in 24:
		draw_polygon(PackedVector2Array([pts[0], pts[i + 1], pts[i + 2]]), PackedColorArray([cols[0], cols[i + 1], cols[i + 2]]))
