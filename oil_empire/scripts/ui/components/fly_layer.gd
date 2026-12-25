class_name FlyLayer
extends Control
## Coins, stars and barrels that fly from where a reward was given to the
## place that counts them.

func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 90


func fly(icon: String, from: Vector2, to: Vector2, count: int, delay: float = 0.0) -> void:
	for i in count:
		var c := UIFx.icon_rect(icon, 52)
		c.pivot_offset = Vector2(26, 26)
		c.position = from - Vector2(26, 26)
		c.scale = Vector2.ZERO
		add_child(c)
		var spread := Vector2.from_angle(TAU * i / count + 0.4) * (70.0 + 26.0 * (i % 3))
		var tw := c.create_tween()
		tw.tween_interval(delay + i * 0.03)
		tw.tween_property(c, "scale", Vector2.ONE, 0.16)
		tw.parallel().tween_property(c, "position", c.position + spread, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tw.tween_property(c, "position", to - Vector2(26, 26), 0.42).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		tw.parallel().tween_property(c, "scale", Vector2.ONE * 0.6, 0.42)
		tw.tween_callback(c.queue_free)


## A sum that left (or came to) a counter drops below it and fades.
func sum(text: String, counter: Rect2) -> void:
	var l := UIFx.label(text, "SectionLabel")
	l.add_theme_color_override("font_color", Color("#FF8A78"))
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color("#3A0F14"))
	l.position = Vector2(counter.position.x + 40.0, counter.end.y - 6.0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y + 46.0, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55)
	tw.tween_callback(l.queue_free)


## Everything of one reward: {cash, xp, tokens}.
func reward(r: Dictionary, from: Vector2, cash_at: Vector2, profile_at: Vector2) -> void:
	if float(r.get("cash", 0.0)) > 0.0:
		fly("coins", from, cash_at, 8)
	if float(r.get("xp", 0.0)) > 0.0:
		fly("xp", from, profile_at, 5, 0.1)
	if int(r.get("tokens", 0)) > 0:
		fly("token", from, profile_at, mini(5, int(r["tokens"])), 0.2)
