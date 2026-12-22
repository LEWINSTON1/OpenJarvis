class_name WorldWindow
extends Control
## A window onto the shared 3D world (WorldHub) for one screen: its own
## isometric camera on one of WorldHub.VIEWS. A sideways swipe pans the
## camera along the road (up/down swipes still scroll the screen). Floating
## texts of the world are drawn on top.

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
var _pan_target := 0.0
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


func set_view(view: String) -> void:
	view_id = view
	pan = 0.0
	_pan_target = 0.0
	_place_camera()


func view() -> Dictionary:
	return WorldHub.VIEWS.get(view_id, WorldHub.VIEWS["home"])


func _place_camera() -> void:
	var v := view()
	var focus: Vector3 = v["pos"] + Vector3(pan, 0, 0)
	camera.size = v["size"]
	if is_inside_tree() and camera.is_inside_tree():
		camera.look_at_from_position(focus + CAM_OFFSET, focus, Vector3.UP)
	else:
		camera.transform = Transform3D(Basis.looking_at(-CAM_OFFSET, Vector3.UP), focus + CAM_OFFSET)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	var limit: float = view()["pan"]
	if _drift:
		_pan_target = sin(_time * 0.12) * limit
	pan = lerpf(pan, clampf(_pan_target, -limit, limit), clampf(delta * 10.0, 0.0, 1.0))
	_place_camera()
	overlay.queue_redraw()


# --- Sideways pan by finger -------------------------------------------------

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or float(view()["pan"]) <= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tracking = get_global_rect().has_point(event.position) and not _modal_open()
			_panning = false
			_press = event.position
			_press_pan = _pan_target
		else:
			if _panning:
				get_viewport().set_input_as_handled()
			_tracking = false
			_panning = false
	elif event is InputEventMouseMotion and _tracking:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_tracking = false
			_panning = false
			return
		var d: Vector2 = event.position - _press
		if not _panning:
			if absf(d.x) < PAN_THRESHOLD or absf(d.x) < absf(d.y):
				if absf(d.y) >= PAN_THRESHOLD:
					_tracking = false  # a vertical swipe: the screen scrolls
				return
			_panning = true
		# Dragging right moves the world right (the camera goes left).
		var world_per_px := camera.size / maxf(size.y, 1.0)
		_pan_target = _press_pan - d.x * world_per_px * 1.1
		get_viewport().set_input_as_handled()


func is_panning() -> bool:
	return _panning


func _modal_open() -> bool:
	for node in get_tree().get_nodes_in_group(TouchScroll.MODAL_GROUP):
		if node is CanvasItem and node.is_visible_in_tree():
			return true
	return false


# --- Floating texts -----------------------------------------------------------

## Soft fade of the picture's bottom edge into the screen background.
const FADE_PX := 36.0


func _draw_overlay() -> void:
	var bottom := size.y
	var clear := Color(UITheme.BG, 0.0)
	overlay.draw_polygon(PackedVector2Array([Vector2(0, bottom - FADE_PX), Vector2(size.x, bottom - FADE_PX), Vector2(size.x, bottom), Vector2(0, bottom)]),
		PackedColorArray([clear, clear, UITheme.BG, UITheme.BG]))
	var hub := WorldHub.instance
	if hub == null or camera == null or not camera.is_inside_tree():
		return
	var font := get_theme_default_font()
	var fs := UITheme.FS_LABEL
	var scale_k := size.y / maxf(viewport.size.y, 1.0)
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
