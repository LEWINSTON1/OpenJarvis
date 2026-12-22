class_name Portrait
extends Control
## A framed picture of a person: rounded photo, white mat, coloured frame.
## `live()` makes it follow the player's own avatar; `with_level()` adds the
## experience ring and the level badge.

var texture: Texture2D
var frame := UITheme.ACCENT
var level := 0
var ratio := 0.0
var badge: Texture2D
var _round := true


func _init(tex: Texture2D, px: float = 88.0, p_round: bool = true, p_frame: Color = UITheme.ACCENT) -> void:
	texture = tex
	_round = p_round
	frame = p_frame
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The player's portrait, kept up to date.
static func of_player(px: float = 88.0, p_round: bool = true) -> Portrait:
	var p := Portrait.new(Profile.texture(GameManager.state.profile["avatar"]), px, p_round)
	p.ready.connect(func() -> void:
		GameManager.profile_changed.connect(p.follow_player)
		GameManager.game_started.connect(p.follow_player))
	return p


func follow_player() -> void:
	texture = Profile.texture(GameManager.state.profile["avatar"])
	queue_redraw()


func set_level(lv: int, r: float) -> void:
	if lv == level and absf(r - ratio) < 0.002:
		return
	level = lv
	ratio = r
	queue_redraw()


func _shape(at: Vector2, side: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if _round:
		for i in 48:
			pts.append(at + Vector2(side, side) * 0.5 + Vector2.from_angle(TAU * i / 48.0) * side * 0.5)
		return pts
	var r := side * 0.2
	for corner in [[Vector2(side - r, r), -PI / 2], [Vector2(side - r, side - r), 0.0], [Vector2(r, side - r), PI / 2], [Vector2(r, r), PI]]:
		for i in 8:
			pts.append(at + corner[0] + Vector2.from_angle(corner[1] + PI / 2 * i / 7.0) * r)
	return pts


func _draw() -> void:
	var s := minf(size.x, size.y)
	var at := (size - Vector2(s, s)) * 0.5
	var w := maxf(3.0, s * 0.05)
	var c := at + Vector2(s, s) * 0.5
	var outer := _shape(at, s)
	draw_colored_polygon(outer, Color.WHITE)
	var inset := w * (1.7 if level > 0 else 1.35)
	var pic := _shape(at + Vector2(inset, inset), s - inset * 2.0)
	var uv := PackedVector2Array()
	for p in pic:
		uv.append((p - at - Vector2(inset, inset)) / (s - inset * 2.0))
	if texture:
		draw_polygon(pic, PackedColorArray([Color.WHITE]), uv, texture)
	if level > 0:
		draw_arc(c, s * 0.5 - w * 0.6, 0, TAU, 56, Color("#E7D6B4"), w * 1.2, true)
		if ratio > 0.004:
			draw_arc(c, s * 0.5 - w * 0.6, -PI / 2, -PI / 2 + TAU * ratio, 56, Color("#8B5CF6"), w * 1.2, true)
		var r := s * 0.21
		var b := at + Vector2(s - r * 0.8, s - r * 0.9)
		draw_circle(b, r + 3, Color.WHITE, true, -1.0, true)
		draw_circle(b, r, UITheme.ACCENT, true, -1.0, true)
		var font := UITheme.font(900)
		var fs := int(r * 1.15)
		var text := str(level)
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, b + Vector2(-tw * 0.5, fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	else:
		outer.append(outer[0])
		draw_polyline(outer, frame, w * 0.8, true)
	if badge:
		var side := s * 0.4
		var spot := at + Vector2(s - side * 0.92, s - side * 0.92)
		draw_circle(spot + Vector2(side, side) * 0.5, side * 0.56, Color.WHITE, true, -1.0, true)
		draw_texture_rect(badge, Rect2(spot + Vector2(side, side) * 0.12, Vector2(side, side) * 0.76), false)
