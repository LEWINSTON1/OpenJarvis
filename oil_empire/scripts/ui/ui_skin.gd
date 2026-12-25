class_name UISkin
extends RefCounted
## Draws the volumetric panels and buttons: a gradient face with a gloss, a
## coloured rim, a darker lip below and a soft shadow. Every look is a small
## vector picture turned into a nine-patch once and then reused, so a card
## costs the phone one textured quad.

static var _cache: Dictionary = {}


## Options: radius, lip (height), lip_color, rim (color), rim_w, gloss (0..1),
## shadow (0..1), square_top / square_bottom (panels glued to a screen edge),
## margin (content), margin_x, press (face sunk by the lip).
static func box(top: Color, bottom: Color, o: Dictionary = {}) -> StyleBoxTexture:
	var key := "%s|%s|%s" % [top.to_html(), bottom.to_html(), o]
	if _cache.has(key):
		return _cache[key]
	var r := float(o.get("radius", 24))
	var lip := float(o.get("lip", 6))
	var rim_w := float(o.get("rim_w", 3.0 if o.has("rim") else 0.0))
	var shade := float(o.get("shadow", 0.0))
	var pad := 8.0 if shade > 0.0 else 1.0
	var gloss := float(o.get("gloss", 0.0))
	var sunk := lip - 2.0 if o.get("press", false) and lip > 2.0 else 0.0
	var w := r * 2.0 + 16.0
	var h := r * 2.0 + 16.0 + lip
	var full := Vector2(w + pad * 2.0, h + pad * 2.0)
	var y0 := pad
	var y1 := pad + h
	if o.get("square_top", false):
		y0 -= r * 2.0 + pad + 4.0
	if o.get("square_bottom", false):
		y1 += r * 2.0 + pad + 4.0
	var s := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % [full.x, full.y, full.x, full.y]
	s += '<defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="%.1f" x2="0" y2="%.1f"><stop offset="0" stop-color="#%s" stop-opacity="%.3f"/><stop offset="1" stop-color="#%s" stop-opacity="%.3f"/></linearGradient>' % [pad, pad + h - lip, top.to_html(false), top.a, bottom.to_html(false), bottom.a]
	s += '<linearGradient id="s" gradientUnits="userSpaceOnUse" x1="0" y1="%.1f" x2="0" y2="%.1f"><stop offset="0" stop-color="#fff" stop-opacity="%.3f"/><stop offset="1" stop-color="#fff" stop-opacity="%.3f"/></linearGradient></defs>' % [pad, pad + r + 6.0, gloss, gloss * 0.12]
	for i in 6 if shade > 0.0 else 0:
		var g := 7.0 - i * 1.4
		s += _rect(pad - g, y0 - g + 3.0, w + g * 2.0, y1 - y0 + g * 2.0 - 3.0, r + g, "#0A1326", shade * 0.075)
	var lip_c: Color = o.get("lip_color", bottom.darkened(0.34))
	if lip > 0.0:
		s += _rect(pad, y0 + sunk, w, y1 - y0 - sunk, r, "#" + lip_c.to_html(false), lip_c.a)
	var face_h := y1 - y0 - lip
	if rim_w > 0.0:
		var rim: Color = o["rim"]
		s += _rect(pad, y0 + sunk, w, face_h, r, "#" + rim.to_html(false), rim.a)
	s += _rect(pad + rim_w, y0 + sunk + rim_w, w - rim_w * 2.0, face_h - rim_w * 2.0, maxf(2.0, r - rim_w), "url(#g)", 1.0)
	if gloss > 0.0:
		var gx := rim_w + 3.0
		s += _rect(pad + gx, y0 + sunk + gx, w - gx * 2.0, minf(r + 4.0, face_h * 0.46), maxf(2.0, r - gx), "url(#s)", 1.0)
	s += "</svg>"
	var im := Image.new()
	im.load_svg_from_string(s)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(im)
	sb.texture_margin_left = pad + r + 4.0
	sb.texture_margin_right = pad + r + 4.0
	sb.texture_margin_top = pad + r + 4.0
	sb.texture_margin_bottom = pad + r + 4.0 + lip
	sb.set_expand_margin_all(pad)
	var m := float(o.get("margin", 14))
	var mx := float(o.get("margin_x", m))
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = m + sunk
	sb.content_margin_bottom = m + lip - sunk
	_cache[key] = sb
	return sb


static func _rect(x: float, y: float, w: float, h: float, r: float, fill: String, a: float) -> String:
	return '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="%s" fill-opacity="%.3f"/>' % [x, y, w, h, r, fill, a]


## A copy that can be changed (margins).
static func own(sb: StyleBoxTexture) -> StyleBoxTexture:
	return sb.duplicate()


## A button face of `c`: lighter on top, deeper below.
static func button(c: Color, state: String, radius: float = 22.0, margin: float = 13.0) -> StyleBoxTexture:
	var o := {"radius": radius, "lip": 7, "gloss": 0.34, "margin": margin, "margin_x": 16, "shadow": 0.6,
		"rim": c.lightened(0.34), "rim_w": 2.0, "lip_color": c.darkened(0.42)}
	match state:
		"disabled":
			var d := Color("#8C99AE")
			o["rim"] = Color("#A9B4C5")
			o["lip_color"] = Color("#5F6C82")
			o["gloss"] = 0.12
			return box(d.lightened(0.05), d.darkened(0.08), o)
		"pressed", "hover_pressed":
			o["press"] = true
			return box(c, c.darkened(0.14), o)
		"hover":
			return box(c.lightened(0.2), c, o)
	return box(c.lightened(0.14), c.darkened(0.08), o)


## The light card: cream paper with a coloured edge.
static func paper(accent: Color, margin: float = 18.0) -> StyleBoxTexture:
	return box(Color("#FFFFFF"), Color("#FFF1D8"), {"radius": 26, "lip": 8, "lip_color": accent.darkened(0.22), "rim": accent.lerp(Color.WHITE, 0.25),
		"rim_w": 3.0, "margin": margin, "shadow": 1.0})


## A dark glass panel of the given hue.
static func glass(c: Color, margin: float = 14.0, radius: float = 24.0) -> StyleBoxTexture:
	return box(c.lightened(0.1), c.darkened(0.22), {"radius": radius, "lip": 6, "lip_color": c.darkened(0.55), "rim": c.lightened(0.28), "rim_w": 2.5,
		"margin": margin, "shadow": 1.0, "gloss": 0.1})


## A coloured panel (ribbons, headers, active tabs).
static func tint(c: Color, margin: float = 14.0, radius: float = 24.0) -> StyleBoxTexture:
	return box(c.lightened(0.12), c.darkened(0.14), {"radius": radius, "lip": 6, "lip_color": c.darkened(0.45), "rim": c.lightened(0.35), "rim_w": 2.5,
		"margin": margin, "shadow": 0.8, "gloss": 0.24})
