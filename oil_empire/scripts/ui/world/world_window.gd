class_name WorldWindow
extends Control
## A window onto the shared 3D world (WorldHub) for one screen: its own
## isometric camera on one of WorldHub.VIEWS. A sideways swipe pans the
## camera along the road (up/down swipes still scroll the screen). Views with
## "z" and "zoom" (home) pan freely with one finger and zoom with two.
## Floating texts of the world are drawn on top.

## Looking down at about 38°, turned 25° from the road, so the road runs
## nearly across the screen and the lots along it fit a wide window.
const CAM_OFFSET := Vector3(23.7, 40.0, 50.7)
const PAN_THRESHOLD := 14.0

var view_id := "home"
var container: SubViewportContainer
var viewport: SubViewport
var camera: Camera3D
var overlay: Control
var pan := 0.0
## Full-screen windows: the view keeps its width ("width" of the preset)
## whatever the height, and has no fade at the bottom.
var full := false
## Part of the height covered from below by a panel; the picture slides up so
## its centre stays visible.
var covered := 0.0
var _covered_now := 0.0
## Icons floating over places of the world: {id, pos, icon, alert}. A tap on
## one (or on its place) is reported with `picked`.
var markers: Array[Dictionary] = []
signal picked(id: String)
## The camera glides when its preset changes (a new building widens home).
var _view_size := 0.0
var _view_pos := Vector3.ZERO
var _pan_target := 0.0
## North-south pan and zoom factor of views that allow them.
var pan_z := 0.0
var _pulled := false
## A swipe up that began near the lower edge of a free view.
signal pulled_up
var zoom := 1.0
var _pan_z_target := 0.0
var _zoom_target := 1.0
## Finger index -> position while touching; the distance of two fingers.
var _fingers := {}
var _pinch := 0.0
var _press_pan_z := 0.0
var _moved := false
## A place kept in the middle whatever the pan (a chosen plot): {pos, size}.
var _focus := {}
var _press := Vector2.ZERO
var _press_pan := 0.0
var _tracking := false
var _panning := false
var _drift := false
var _time := 0.0


func _init(view: String = "home", drift: bool = false) -> void:
	view_id = view
	_drift = drift
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	container = SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	viewport = SubViewport.new()
	viewport.name = "View"
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	viewport.msaa_3d = Viewport.MSAA_4X if Toon.high_quality else Viewport.MSAA_DISABLED
	viewport.transparent_bg = false
	container.add_child(viewport)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 1.0
	camera.far = 300.0
	viewport.add_child(camera)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)


## Set by developer tools that only need the last frame.
static var no_draw := false
var _still_for := 0.0


func _ready() -> void:
	_attach()


func _attach() -> void:
	var hub := WorldHub.instance
	if hub == null:
		call_deferred("_attach")
		return
	viewport.world_3d = hub.world_3d_shared()
	if not hub.quality_changed.is_connected(_on_quality):
		hub.quality_changed.connect(_on_quality)
	_on_quality(Toon.high_quality)
	_place_camera()


func _on_quality(high: bool) -> void:
	viewport.msaa_3d = Viewport.MSAA_4X if high else Viewport.MSAA_DISABLED


## A window that fills the screen behind the interface.
static func full_screen(view: String, drift: bool = false) -> WorldWindow:
	var w := WorldWindow.new(view, drift)
	w.full = true
	w.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	w.camera.keep_aspect = Camera3D.KEEP_WIDTH
	return w


## The marker (or marked place) under a point of this window, or "".
func marker_at(p: Vector2) -> String:
	var best := ""
	var best_d := 80.0
	for m in markers:
		var d := minf(p.distance_to(_on_screen(m["pos"]) - Vector2(0, 20)), p.distance_to(_on_screen(m["pos"] * Vector3(1, 0.3, 1))))
		if d < best_d:
			best_d = d
			best = m["id"]
	return best


func _on_screen(p3: Vector3) -> Vector2:
	return camera.unproject_position(p3) * (size.y / maxf(viewport.size.y, 1.0))


## The point of the ground under a point of this window.
func ground_at(p: Vector2) -> Vector3:
	var at := p * (maxf(viewport.size.y, 1.0) / maxf(size.y, 1.0))
	var from := camera.project_ray_origin(at)
	var dir := camera.project_ray_normal(at)
	return from - dir * (from.y / dir.y)


## Keeps a place in the middle of the uncovered part until clear_focus().
func focus_on(pos: Vector3, width: float) -> void:
	_focus = {"pos": pos, "size": width}


func clear_focus() -> void:
	_focus = {}


func is_free_view() -> bool:
	return view().has("z")


func zoom_by(factor: float) -> void:
	var v := view()
	if v.has("zoom"):
		_zoom_target = clampf(_zoom_target * factor, v["zoom"].x / v["size"], v["zoom"].y / v["size"])


## Back to the garage in the usual size, or out to see all the land.
func reset_camera() -> void:
	_pan_target = 0.0
	_pan_z_target = 0.0
	_zoom_target = 1.0


func is_moved() -> bool:
	return absf(_pan_target) > 1.0 or absf(_pan_z_target) > 1.0 or absf(_zoom_target - 1.0) > 0.05


## Remembers where the camera is, for the next start of the game.
func camera_state() -> Array:
	return [_pan_target, _pan_z_target, _zoom_target]


func restore_camera(raw: Variant) -> void:
	if raw is Array and raw.size() == 3 and raw.all(func(v: Variant) -> bool: return v is float or v is int):
		var v := view()
		_pan_target = clampf(float(raw[0]), -v["pan"], v["pan"])
		_pan_z_target = clampf(float(raw[1]), -80.0, 80.0)
		_zoom_target = clampf(float(raw[2]), 0.4, 2.0)
		pan = _pan_target
		pan_z = _pan_z_target
		zoom = _zoom_target


func set_view(view: String) -> void:
	view_id = view
	pan = 0.0
	_pan_target = 0.0
	_view_size = 0.0
	_place_camera()


func view() -> Dictionary:
	var v := WorldHub.view_of(view_id)
	if not full:
		return v
	var out := {"pos": v.get("full_pos", v["pos"]), "size": v.get("width", v["size"] * 1.5), "pan": v["pan"]}
	for k in ["z", "zoom"]:
		if v.has(k):
			out[k] = v[k]
	if v.has("z"):  # on a wide tablet the motorway must stay in the picture
		out["size"] *= clampf(size.x / maxf(size.y, 1.0) / 0.55, 1.0, 1.5)
	return out


func _place_camera() -> void:
	var v := view()
	var focus: Vector3 = (_view_pos if _view_size > 0.0 else v["pos"]) + Vector3(pan, 0, pan_z)
	if _view_size <= 0.0:
		_view_size = v["size"]
		_view_pos = v["pos"]
	var width := _view_size * zoom
	camera.size = width
	camera.v_offset = -_covered_now * 0.5 * (width * size.y / maxf(size.x, 1.0) if full else width)
	if is_inside_tree() and camera.is_inside_tree():
		camera.look_at_from_position(focus + CAM_OFFSET, focus, Vector3.UP)
	else:
		camera.transform = Transform3D(Basis.looking_at(-CAM_OFFSET, Vector3.UP), focus + CAM_OFFSET)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# Under an open window the picture stands still: half the work saved.
	var top: Control = UINav.main.top_dialog() if is_instance_valid(UINav.main) else null
	var still := top != null and top.is_visible_in_tree() and not top.is_ancestor_of(self)
	_still_for = _still_for + delta if still else 0.0
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if _still_for > 0.5 or no_draw else SubViewport.UPDATE_WHEN_VISIBLE
	if _still_for > 0.5:
		return
	if WorldHub.instance:
		WorldHub.instance.active_view = view_id
		WorldHub.instance.focus_x = _view_pos.x + pan
		# Half the width, the slant of the picture, and a margin.
		WorldHub.instance.focus_reach = 26.0 + camera.size * (0.62 if full else 1.1)
	_time += delta
	var v := view()
	var limit: float = v["pan"]
	var focused := not _focus.is_empty()
	if focused:
		v = _focus
	if _view_size > 0.0:
		var g := clampf(delta * 2.5, 0.0, 1.0)
		_view_size = lerpf(_view_size, v["size"], g)
		_view_pos = _view_pos.lerp(v["pos"], g)
	if _drift:
		_pan_target = sin(_time * 0.12) * limit
	_covered_now = lerpf(_covered_now, covered, clampf(delta * 8.0, 0.0, 1.0))
	var glide := clampf(delta * (2.5 if focused else 10.0), 0.0, 1.0)
	pan = lerpf(pan, 0.0 if focused else clampf(_pan_target, -limit, limit), glide)
	pan_z = lerpf(pan_z, 0.0 if focused else _pan_z_target, glide)
	zoom = lerpf(zoom, 1.0 if focused else _zoom_target, glide)
	_place_camera()
	overlay.queue_redraw()


# --- Sideways pan by finger -------------------------------------------------

func _input(event: InputEvent) -> void:
	_forget_fingers(event)
	if not is_visible_in_tree() or float(view()["pan"]) <= 0.0 or not _focus.is_empty():
		return
	if _zoom_input(event):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tracking = get_global_rect().has_point(event.position) and not _modal_open()
			_panning = false
			_pulled = false
			_press = event.position
			_press_pan = _pan_target
			_press_pan_z = _pan_z_target
		else:
			if _panning:
				get_viewport().set_input_as_handled()
			if _pulled:  # after the button under the finger has seen the release
				_pulled = false
				pulled_up.emit.call_deferred()
			_tracking = false
			_panning = false
	elif event is InputEventMouseMotion and _tracking:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_tracking = false
			_panning = false
			return
		var d: Vector2 = event.position - _press
		if not _panning:
			var free := covered <= 0.0 and _press.y < size.y * FREE_PART and is_free_view()
			if free and d.length() < PAN_THRESHOLD:
				return
			if not free and (absf(d.x) < PAN_THRESHOLD or absf(d.x) < absf(d.y)):
				if absf(d.y) >= PAN_THRESHOLD:
					_tracking = false  # a vertical swipe: the screen scrolls
					if d.y < 0.0 and covered <= 0.0 and is_free_view():
						_pulled = true
				return
			_panning = true
		# Dragging right moves the world right (the camera goes left).
		var world_per_px := camera.size / maxf(size.x if full else size.y, 1.0)
		_pan_target = _press_pan - d.x * world_per_px * 1.1
		if is_free_view():
			# Up and down moves over the ground, which the camera sees at a slant;
			# the turned camera also shifts it a little sideways.
			var v := view()
			var dz := d.y * world_per_px / 0.62
			_pan_z_target = clampf(_press_pan_z - dz * 0.9, v["z"].x - v["pos"].z, v["z"].y - v["pos"].z)
			_pan_target = clampf(_pan_target - dz * 0.42, -v["pan"], v["pan"])
		get_viewport().set_input_as_handled()


## Share of the height, from the top, where a vertical swipe moves the map;
## below it a swipe up opens the drawer as on any screen.
const FREE_PART := 0.72


## Runs before every early return: a finger lifted while a drawer opened or
## the screen changed must not count as still down, or the next touch would
## pass for a pinch and be swallowed. (iPhones number every touch anew, so a
## forgotten finger is never overwritten.)
func _forget_fingers(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not event.pressed:
		_fingers.erase(event.index)
		_pinch = 0.0
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_fingers.clear()  # comes with the first finger only


## Two fingers, the wheel or a trackpad pinch change the size of the picture.
func _zoom_input(event: InputEvent) -> bool:
	if not is_free_view() or covered > 0.0:
		return false
	if event is InputEventScreenTouch:
		if event.pressed and get_global_rect().has_point(event.position) and not _modal_open():
			_fingers[event.index] = event.position
		else:
			_fingers.erase(event.index)
		_pinch = 0.0
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		_fingers[event.index] = event.position
		if _fingers.size() == 2:
			var f: Array = _fingers.values()
			var d: float = (f[0] as Vector2).distance_to(f[1])
			if _pinch > 0.0 and d > 1.0:
				zoom_by(_pinch / d)
			_pinch = d
	elif event is InputEventMagnifyGesture:
		zoom_by(1.0 / maxf(event.factor, 0.1))
		return true
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and not _modal_open():
		zoom_by(0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.11)
		return true
	if _fingers.size() >= 2:  # no pan and no tap while pinching
		_tracking = false
		_panning = true
		get_viewport().set_input_as_handled()
		return true
	return false


func is_panning() -> bool:
	return _panning


func _modal_open() -> bool:
	for node in get_tree().get_nodes_in_group(TouchScroll.MODAL_GROUP):
		if node is CanvasItem and node.is_visible_in_tree() and not node.is_ancestor_of(self) and node.is_greater_than(self):
			return true
	return false


# --- Floating texts -----------------------------------------------------------

## Soft fade of the picture's bottom edge into the screen background.
const FADE_PX := 36.0


func _draw_overlay() -> void:
	var bottom := size.y
	if WorldHub.instance and WorldHub.instance.sky:
		_draw_weather(WorldHub.instance.sky)
	if not full:
		var clear := Color(UITheme.ground(), 0.0)
		overlay.draw_polygon(PackedVector2Array([Vector2(0, bottom - FADE_PX), Vector2(size.x, bottom - FADE_PX), Vector2(size.x, bottom), Vector2(0, bottom)]),
			PackedColorArray([clear, clear, UITheme.ground(), UITheme.ground()]))
	var hub := WorldHub.instance
	if hub == null or camera == null or not camera.is_inside_tree():
		return
	var font := get_theme_default_font()
	var fs := UITheme.FS_LABEL
	var scale_k := size.y / maxf(viewport.size.y, 1.0)
	_draw_gauges(hub, scale_k)
	_draw_markers()
	for f in hub.floaters:
		var p3: Vector3 = f["pos"]
		if camera.is_position_behind(p3):
			continue
		var t: float = f["t"]
		var p := camera.unproject_position(p3) * scale_k - Vector2(0, t * 50.0)
		if not Rect2(Vector2.ZERO, size).grow(40).has_point(p):
			continue
		var c: Color = f["color"]
		c.a = clampf(1.5 - t, 0.0, 1.0)
		var text: String = f["text"]
		var pop := 1.0 + 0.25 * maxf(0.0, 0.25 - t) * 4.0
		var size_now := int(fs * pop)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now).x
		overlay.draw_string_outline(font, p - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, 8, Color(1, 1, 1, c.a))
		overlay.draw_string(font, p - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, c)


## Bobbing pins: what can be improved or needs attention right here.
func _draw_markers() -> void:
	for i in markers.size():
		var m := markers[i]
		if not m.get("show", true):
			continue
		var p := _on_screen(m["pos"]) + Vector2(0, sin(_time * 3.2 + i) * 6.0 - 24.0)
		if not Rect2(Vector2.ZERO, size).grow(30).has_point(p):
			continue
		var c := UITheme.DANGER if m.get("alert", false) else UITheme.SUCCESS
		overlay.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, 20), p + Vector2(9, 20), p + Vector2(0, 34)]), c)
		overlay.draw_circle(p + Vector2(0, 3), 28, Color(0.1, 0.1, 0.2, 0.18), true, -1.0, true)
		overlay.draw_circle(p, 27, c, true, -1.0, true)
		overlay.draw_circle(p, 22, Color.WHITE, true, -1.0, true)
		overlay.draw_texture_rect(UIFx.icon(m["icon"]), Rect2(p - Vector2(16, 16), Vector2(32, 32)), false)


# --- Refuelling bubbles ---------------------------------------------------------

const GAUGE_R := 27.0
var _gauge_shown := {}


## A round bubble over each car being filled: a green ring that closes as
## the fuel goes in. Shown values ease toward the game's, so the ring runs
## smoothly between simulation steps.
func _draw_gauges(hub: WorldHub, scale_k: float) -> void:
	var seen := {}
	var r := GAUGE_R * clampf(scale_k * 1.4, 0.8, 1.3)
	for g in hub.gauges:
		var node: Node3D = g["node"]
		if not is_instance_valid(node):
			continue
		var p3 := node.global_position + Vector3(0, float(g["height"]), 0)
		if camera.is_position_behind(p3):
			continue
		var p := camera.unproject_position(p3) * scale_k
		if not Rect2(Vector2.ZERO, size).grow(40).has_point(p):
			continue
		var id := node.get_instance_id()
		seen[id] = true
		var target: float = g["progress"]
		var shown: float = _gauge_shown.get(id, 0.0)
		shown = target if target < shown - 0.3 else lerpf(shown, target, 0.35)
		_gauge_shown[id] = shown
		_draw_bubble(p, r, shown, UIFx.icon(g["icon"]))
	for id in _gauge_shown.keys():
		if not seen.has(id):
			_gauge_shown.erase(id)


func _draw_bubble(p: Vector2, r: float, progress: float, icon: Texture2D) -> void:
	var o := overlay
	# Tail pointing at the car, soft shadow, white disc.
	o.draw_colored_polygon(PackedVector2Array([p + Vector2(-7, r - 4), p + Vector2(7, r - 4), p + Vector2(0, r + 10)]), Color.WHITE)
	o.draw_circle(p + Vector2(0, 3), r + 2, Color(0.1, 0.15, 0.25, 0.18))
	o.draw_circle(p, r + 1, Color.WHITE)
	var ring_r := r - 6.0
	o.draw_arc(p, ring_r, 0.0, TAU, 40, Color("#E3E8EF"), 7.0, true)
	if progress > 0.001:
		var done := progress >= 0.999
		var c := Color("#2BC36B") if not done else Color("#1FAF5A")
		o.draw_arc(p, ring_r, -PI * 0.5, -PI * 0.5 + TAU * progress, maxi(8, int(48 * progress)), c, 7.0, true)
	var icon_size := Vector2.ONE * (r * 0.95)
	o.draw_texture_rect(icon, Rect2(p - icon_size * 0.5, icon_size), false)


# --- Weather --------------------------------------------------------------------

static var _puff_texture: GradientTexture2D


## A soft round spot, stretched into a drifting bank of fog.
static func _puff() -> GradientTexture2D:
	if _puff_texture == null:
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		_puff_texture = GradientTexture2D.new()
		_puff_texture.gradient = g
		_puff_texture.fill = GradientTexture2D.FILL_RADIAL
		_puff_texture.fill_from = Vector2(0.5, 0.5)
		_puff_texture.fill_to = Vector2(1.0, 0.5)
	return _puff_texture


## Rain, snow, fog and gusts over the picture, by the sky's amounts.
func _draw_weather(sky: WorldSky) -> void:
	if sky.fog > 0.02:
		overlay.draw_rect(Rect2(Vector2.ZERO, size), Color(0.86, 0.9, 0.94, 0.34 * sky.fog))
		for i in 6:
			var y := size.y * (0.02 + 0.15 * i)
			var x := fmod(_time * (14.0 + i * 5.0) + i * 330.0, size.x * 1.8) - size.x * 0.8
			overlay.draw_texture_rect(_puff(), Rect2(x, y, size.x * 0.8, 130), false, Color(1, 1, 1, 0.5 * sky.fog))
	if sky.rain > 0.02:
		var lines := PackedVector2Array()
		for i in 70:
			var speed := 620.0 + (i % 7) * 60.0
			var p := Vector2(fmod(i * 97.3 + _time * -90.0 + 9000.0, size.x + 60.0) - 30.0, fmod(i * 61.7 + _time * speed, size.y + 40.0) - 30.0)
			lines.append(p)
			lines.append(p + Vector2(-5, 26))
		overlay.draw_rect(Rect2(Vector2.ZERO, size), Color(0.25, 0.35, 0.5, 0.10 * sky.rain))
		overlay.draw_multiline(lines, Color(0.85, 0.93, 1.0, 0.65 * sky.rain), 2.0)
	if sky.snow > 0.02:
		for i in 60:
			var p := Vector2(fmod(i * 83.1 + sin(_time * 0.8 + i) * 22.0 + 60.0, size.x), fmod(i * 47.9 + _time * (46.0 + (i % 5) * 16.0), size.y + 20.0) - 10.0)
			overlay.draw_circle(p, 2.5 + (i % 3), Color(1, 1, 1, 0.9 * sky.snow))
	if sky.wind > 0.02:
		for i in 9:
			var x := fmod(_time * (420.0 + i * 40.0) + i * 211.0, size.x + 300.0) - 200.0
			var y := size.y * (0.12 + 0.1 * i) + sin(_time * 2.0 + i) * 8.0
			overlay.draw_polyline(PackedVector2Array([Vector2(x, y), Vector2(x + 60, y - 5), Vector2(x + 130, y + 2)]), Color(1, 1, 1, 0.55 * sky.wind), 3.0, true)
